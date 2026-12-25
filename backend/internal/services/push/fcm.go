package push

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"sync"
	"time"

	"github.com/google/uuid"
	"golang.org/x/oauth2"
	"golang.org/x/oauth2/google"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/notifcopy"
	"github.com/mitlist-app/mitlist/internal/watch"
)

// MobileSender delivers to one Android or iOS device. An error that
// errors.Is ErrDeviceUnregistered means the provider no longer knows the
// token, so it is forgotten. A sender retries a passing failure itself.
type MobileSender interface {
	SendNotification(ctx context.Context, device models.DeviceToken, payload string) error
	SendWidgetRefresh(ctx context.Context, device models.DeviceToken, groupID uuid.UUID) error
}

// ErrDeviceUnregistered means the device token is gone for good.
var ErrDeviceUnregistered = errors.New("push: device token is no longer registered")

// ErrProviderUnavailable means FCM (or APNs) failed in a way worth one more
// try: a 429 or a 5xx.
var ErrProviderUnavailable = errors.New("push: provider temporarily unavailable")

// FCMClient sends prepared messages through the FCM v1 API with a service
// account. The API server uses it with its own Firebase project; the push
// relay uses it with the official one.
type FCMClient struct {
	serviceAccount string
	endpoint       string
	client         *http.Client

	once  sync.Once
	creds *google.Credentials
	err   error
}

// NewFCMClient returns nil when either value is empty.
func NewFCMClient(projectID, serviceAccountJSON string) *FCMClient {
	if projectID == "" || serviceAccountJSON == "" {
		return nil
	}
	return &FCMClient{
		serviceAccount: serviceAccountJSON,
		endpoint:       fmt.Sprintf("https://fcm.googleapis.com/v1/projects/%s/messages:send", projectID),
		client:         &http.Client{Timeout: 10 * time.Second},
	}
}

// NewDirectFCM is the MobileSender for a server with its own Firebase
// credentials. It returns nil when they are not configured.
func NewDirectFCM(projectID, serviceAccountJSON string) MobileSender {
	client := NewFCMClient(projectID, serviceAccountJSON)
	if client == nil {
		return nil
	}
	return directFCM{fcm: client}
}

type directFCM struct{ fcm *FCMClient }

func (d directFCM) Watch() { d.fcm.Watch() }

func (d directFCM) SendNotification(ctx context.Context, device models.DeviceToken, payload string) error {
	return d.fcm.SendRetrying(ctx, notificationMessage(device, payload))
}

func (d directFCM) SendWidgetRefresh(ctx context.Context, device models.DeviceToken, groupID uuid.UUID) error {
	return d.fcm.SendRetrying(ctx, widgetRefreshMessage(device.Token, groupID))
}

// FCMMessage is the body of an FCM v1 messages:send request.
type FCMMessage struct {
	Message struct {
		Token        string            `json:"token"`
		Notification *FCMNotification  `json:"notification,omitempty"`
		Data         map[string]string `json:"data,omitempty"`
		Android      *FCMAndroidConfig `json:"android,omitempty"`
		APNS         *FCMAPNSConfig    `json:"apns,omitempty"`
	} `json:"message"`
}

type FCMNotification struct {
	Title string `json:"title"`
	Body  string `json:"body"`
}

type FCMAndroidConfig struct {
	CollapseKey  string                  `json:"collapse_key,omitempty"`
	Priority     string                  `json:"priority,omitempty"`
	Notification *FCMAndroidNotification `json:"notification,omitempty"`
}

// FCMAndroidNotification is how Android shows a notification.
type FCMAndroidNotification struct {
	// Tag makes a newer notification take the place of an older one with the
	// same tag that nobody has opened, as apns-collapse-id does on an iPhone.
	// The collapse key only merges what has not reached the phone yet.
	Tag string `json:"tag,omitempty"`
}

// AndroidAlert is the Android side of a notification about collapseKey.
func AndroidAlert(collapseKey string) *FCMAndroidConfig {
	return &FCMAndroidConfig{CollapseKey: collapseKey, Notification: &FCMAndroidNotification{Tag: collapseKey}}
}

type FCMAPNSConfig struct {
	Headers map[string]string `json:"headers"`
	Payload map[string]any    `json:"payload,omitempty"`
}

// CollapseKey is the key that makes a newer notification about the same
// thing replace the older one on the device, or "" when nothing should
// collapse. payload is the notification JSON the server sends.
func CollapseKey(payload string) string {
	var parsed struct {
		Data map[string]any `json:"data"`
	}
	_ = json.Unmarshal([]byte(payload), &parsed)
	data := make(map[string]string, 2)
	for _, key := range []string{"entity_type", "id"} {
		if value, ok := parsed.Data[key].(string); ok {
			data[key] = value
		}
	}
	return notificationCollapseKey(data)
}

func notificationCollapseKey(data map[string]string) string {
	entityType := data["entity_type"]
	entityID := data["id"]
	if entityType == "" || entityID == "" {
		return ""
	}
	key := entityType + ":" + entityID
	if len(key) > 64 {
		return key[:64]
	}
	return key
}

// notificationMessage turns the server's notification JSON (title, body,
// data) into an FCM message for device: an alert with the data flattened to
// strings and the whole payload under "payload" for the app. A phone shows
// the alert itself while the app is in the background, so when data carries
// copy the alert is written in the owner's language, as the app's inbox
// writes it; otherwise it is the title and body as sent.
func notificationMessage(device models.DeviceToken, rawPayload string) FCMMessage {
	var parsed struct {
		Title string          `json:"title"`
		Body  string          `json:"body"`
		Data  json.RawMessage `json:"data"`
	}
	_ = json.Unmarshal([]byte(rawPayload), &parsed)

	var rawData map[string]any
	if len(parsed.Data) > 0 {
		_ = json.Unmarshal(parsed.Data, &rawData)
	}
	title, body := parsed.Title, parsed.Body
	if sentCopy, ok := notificationCopy(rawData["copy"]); ok {
		if localTitle, localBody, ok := notifcopy.Render(device.Language, sentCopy); ok {
			title, body = localTitle, localBody
		}
	}

	var msg FCMMessage
	msg.Message.Token = device.Token
	if title != "" || body != "" {
		msg.Message.Notification = &FCMNotification{Title: title, Body: body}
	}
	msg.Message.Data = make(map[string]string, len(rawData)+1)
	for key, value := range rawData {
		switch typed := value.(type) {
		case string:
			msg.Message.Data[key] = typed
		default:
			encoded, marshalErr := json.Marshal(typed)
			if marshalErr == nil {
				msg.Message.Data[key] = string(encoded)
			}
		}
	}
	if collapseKey := notificationCollapseKey(msg.Message.Data); collapseKey != "" {
		msg.Message.Android = AndroidAlert(collapseKey)
		msg.Message.APNS = &FCMAPNSConfig{Headers: map[string]string{
			"apns-collapse-id": collapseKey,
		}}
	}
	// Always include the raw payload so the app can handle it.
	msg.Message.Data["payload"] = rawPayload
	return msg
}

// notificationCopy reads the copy in a payload's data: a JSON string, as
// NotificationService sends it, or an object, as a stored notification's data
// holds it.
func notificationCopy(value any) (models.NotificationCopy, bool) {
	var raw []byte
	switch typed := value.(type) {
	case string:
		raw = []byte(typed)
	case map[string]any:
		raw, _ = json.Marshal(typed)
	default:
		return models.NotificationCopy{}, false
	}
	var parsed models.NotificationCopy
	return parsed, json.Unmarshal(raw, &parsed) == nil
}

type permanentFCMError struct {
	status int
}

func (e *permanentFCMError) Error() string {
	return fmt.Sprintf("FCM HTTP %d (device token is no longer registered)", e.status)
}

func (e *permanentFCMError) Is(target error) bool { return target == ErrDeviceUnregistered }

type transientFCMError struct {
	status int
}

func (e *transientFCMError) Error() string {
	return fmt.Sprintf("FCM HTTP %d (transient provider failure)", e.status)
}

func (e *transientFCMError) Is(target error) bool { return target == ErrProviderUnavailable }

func (e *transientFCMError) Unwrap() error {
	return watch.As(watch.HTTPKind(e.status), errors.New("FCM is busy"))
}

// SendRetrying sends msg and tries once more after a transient failure.
func (c *FCMClient) SendRetrying(ctx context.Context, msg FCMMessage) error {
	err := c.Send(ctx, msg)
	if errors.Is(err, ErrProviderUnavailable) {
		return c.Send(ctx, msg)
	}
	return err
}

// credentials lazily initialises the Google credential from the service
// account JSON.
func (c *FCMClient) credentials(context.Context) (*google.Credentials, error) {
	c.once.Do(func() {
		c.creds, c.err = google.CredentialsFromJSONWithType(
			// Not the first push's own context: the token source keeps it for
			// good. And a client with a limit: Google not answering would hold
			// up every push behind the one asking for a token.
			context.WithValue(context.Background(), oauth2.HTTPClient, &http.Client{Timeout: 10 * time.Second}),
			[]byte(c.serviceAccount),
			google.ServiceAccount,
			"https://www.googleapis.com/auth/firebase.messaging",
		)
	})
	return c.creds, c.err
}

// Send sends one prepared message and classifies failures: an unregistered
// token is ErrDeviceUnregistered, a 429 or 5xx ErrProviderUnavailable.
func (c *FCMClient) Send(ctx context.Context, msg FCMMessage) error {
	return watched(watch.PushFCM, c.send(ctx, msg))
}

func (c *FCMClient) send(ctx context.Context, msg FCMMessage) error {
	creds, err := c.credentials(ctx)
	if err != nil {
		return watch.As(watch.Credentials, fmt.Errorf("FCM credentials: %w", err))
	}

	tok, err := creds.TokenSource.Token()
	if err != nil {
		return tokenKind(fmt.Errorf("FCM token: %w", err))
	}

	body, err := json.Marshal(msg)
	if err != nil {
		return fmt.Errorf("FCM marshal: %w", err)
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, c.endpoint, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+tok.AccessToken)
	req.Header.Set("Content-Type", "application/json")

	resp, err := c.client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()

	if resp.StatusCode >= 400 {
		responseBody, _ := io.ReadAll(io.LimitReader(resp.Body, 64*1024))
		var providerError struct {
			Error struct {
				Status  string `json:"status"`
				Details []struct {
					ErrorCode string `json:"errorCode"`
				} `json:"details"`
			} `json:"error"`
		}
		_ = json.Unmarshal(responseBody, &providerError)
		for _, detail := range providerError.Error.Details {
			switch detail.ErrorCode {
			case "UNREGISTERED":
				return &permanentFCMError{status: resp.StatusCode}
			case "SENDER_ID_MISMATCH":
				// A phone of another app or project, not our key.
				return watch.As(watch.Recipient, fmt.Errorf("FCM HTTP %d %s", resp.StatusCode, detail.ErrorCode))
			}
		}
		if resp.StatusCode == http.StatusTooManyRequests || resp.StatusCode >= 500 {
			return &transientFCMError{status: resp.StatusCode}
		}
		kind := watch.HTTPKind(resp.StatusCode)
		if resp.StatusCode == http.StatusBadRequest {
			kind = watch.Recipient // this token, or this one message
		}
		return watch.As(kind, fmt.Errorf("FCM HTTP %d", resp.StatusCode))
	}
	return nil
}
