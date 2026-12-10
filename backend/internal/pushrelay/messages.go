package pushrelay

import (
	"github.com/mitlist-app/mitlist/internal/services/push"
)

// placeholders is the only text the relay ever puts on a screen. The real
// notification travels encrypted for the app to open; until it does (or
// when it cannot), this is what the person sees.
var placeholders = map[string]string{
	"en": "New activity in your household",
	"de": "Neues in deinem Haushalt",
	"es": "Novedades en tu hogar",
	"fr": "Du nouveau dans ton foyer",
	"nl": "Nieuwe activiteit in je huishouden",
}

// alertMessage shows the placeholder and carries the ciphertext as data
// "c" (type "relay"). mutable-content lets an iOS notification service
// extension replace the text with the decrypted one.
func alertMessage(req PushRequest) push.FCMMessage {
	body, ok := placeholders[req.Lang]
	if !ok {
		body = placeholders["en"]
	}
	var msg push.FCMMessage
	msg.Message.Token = req.Token
	msg.Message.Notification = &push.FCMNotification{Body: body}
	msg.Message.Data = map[string]string{"type": "relay"}
	var apns *push.FCMAPNSConfig
	if req.Ciphertext != "" {
		msg.Message.Data["c"] = req.Ciphertext
		apns = &push.FCMAPNSConfig{
			Headers: map[string]string{},
			Payload: map[string]any{"aps": map[string]any{"mutable-content": 1}},
		}
	}
	if req.Collapse != "" {
		msg.Message.Android = &push.FCMAndroidConfig{CollapseKey: req.Collapse}
		if apns == nil {
			apns = &push.FCMAPNSConfig{Headers: map[string]string{}}
		}
		apns.Headers["apns-collapse-id"] = req.Collapse
	}
	msg.Message.APNS = apns
	return msg
}

// refreshMessage is the silent widget refresh (plans/047 C6), the same
// shape a server with its own Firebase project sends, minus the household
// id: the app does not read it and the relay has no need to see it.
func refreshMessage(req PushRequest) push.FCMMessage {
	var msg push.FCMMessage
	msg.Message.Token = req.Token
	msg.Message.Data = map[string]string{"type": push.WidgetRefreshType}
	msg.Message.Android = &push.FCMAndroidConfig{CollapseKey: req.Collapse, Priority: "normal"}
	headers := map[string]string{
		"apns-push-type": "background",
		"apns-priority":  "5",
	}
	if req.Collapse != "" {
		headers["apns-collapse-id"] = req.Collapse
	}
	msg.Message.APNS = &push.FCMAPNSConfig{
		Headers: headers,
		Payload: map[string]any{"aps": map[string]any{"content-available": 1}},
	}
	return msg
}
