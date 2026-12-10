// Command push-relay runs the push relay (plans/056 2c): it holds the official
// FCM and APNs credentials and forwards pushes that registered self-hosted
// servers send it. It is its own binary and deploys apart from the API.
//
// Environment:
//
//	RELAY_ADDR                     listen address (default :8090)
//	RELAY_DATA_DIR                 where instances.json lives (required)
//	FIREBASE_PROJECT_ID            official Firebase project (required)
//	FIREBASE_SERVICE_ACCOUNT_JSON  its service account JSON (required)
//	APNS_KEY_P8, APNS_KEY_ID, APNS_TEAM_ID, APNS_BUNDLE_ID, APNS_SANDBOX
//	                               WidgetKit pushes (optional)
//	RELAY_REVOKED_INSTANCES        comma-separated instance ids to refuse
//	RELAY_TRUST_PROXY              true behind a proxy that sets X-Real-IP
//	RELAY_INSTANCE_PER_MINUTE, RELAY_INSTANCE_BURST,
//	RELAY_TOKEN_PER_MINUTE, RELAY_TOKEN_BURST,
//	RELAY_REGISTER_PER_HOUR, RELAY_MAX_INSTANCES
//	                               limits (defaults: pushrelay.DefaultLimits)
package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/mitlist-app/mitlist/internal/pushrelay"
	"github.com/mitlist-app/mitlist/internal/services/push"
)

func main() {
	log := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	if err := run(log); err != nil {
		log.Error("push relay stopped", "err", err)
		os.Exit(1)
	}
}

func run(log *slog.Logger) error {
	fcm := push.NewFCMClient(os.Getenv("FIREBASE_PROJECT_ID"), os.Getenv("FIREBASE_SERVICE_ACCOUNT_JSON"))
	if fcm == nil {
		return errors.New("FIREBASE_PROJECT_ID and FIREBASE_SERVICE_ACCOUNT_JSON are required")
	}
	dataDir := os.Getenv("RELAY_DATA_DIR")
	if dataDir == "" {
		return errors.New("RELAY_DATA_DIR is required")
	}
	bundleID := envOr("APNS_BUNDLE_ID", "me.mitlist")
	apns, err := push.NewAPNSClient(os.Getenv("APNS_KEY_P8"), os.Getenv("APNS_KEY_ID"), os.Getenv("APNS_TEAM_ID"), bundleID, os.Getenv("APNS_SANDBOX") == "true")
	if err != nil {
		return err
	}
	limits, err := limitsFromEnv()
	if err != nil {
		return err
	}
	srv, err := pushrelay.NewServer(pushrelay.Config{
		DataDir:    dataDir,
		Provider:   provider{fcm: fcm, apns: apns},
		Log:        log,
		Limits:     limits,
		Revoked:    strings.Split(os.Getenv("RELAY_REVOKED_INSTANCES"), ","),
		TrustProxy: os.Getenv("RELAY_TRUST_PROXY") == "true",
	})
	if err != nil {
		return err
	}

	httpServer := &http.Server{
		Addr:              envOr("RELAY_ADDR", ":8090"),
		Handler:           srv.Handler(),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       10 * time.Second,
		WriteTimeout:      40 * time.Second,
		IdleTimeout:       90 * time.Second,
	}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	errs := make(chan error, 1)
	go func() { errs <- httpServer.ListenAndServe() }()
	log.Info("push relay listening", "addr", httpServer.Addr, "instances", srv.Instances(), "widgetkit", apns != nil)

	select {
	case err := <-errs:
		return err
	case <-ctx.Done():
	}
	shutdown, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	return httpServer.Shutdown(shutdown)
}

// provider sends through the official FCM project and, when configured,
// APNs for WidgetKit.
type provider struct {
	fcm  *push.FCMClient
	apns *push.APNSClient
}

func (p provider) SendFCM(ctx context.Context, msg push.FCMMessage) error {
	return p.fcm.SendRetrying(ctx, msg)
}

func (p provider) SendWidgetKit(ctx context.Context, token string) error {
	if p.apns == nil {
		return pushrelay.ErrUnsupported
	}
	return p.apns.SendWidgetPush(ctx, token)
}

func limitsFromEnv() (pushrelay.Limits, error) {
	l := pushrelay.DefaultLimits()
	for name, target := range map[string]*float64{
		"RELAY_INSTANCE_PER_MINUTE": &l.InstancePerMinute,
		"RELAY_INSTANCE_BURST":      &l.InstanceBurst,
		"RELAY_TOKEN_PER_MINUTE":    &l.TokenPerMinute,
		"RELAY_TOKEN_BURST":         &l.TokenBurst,
		"RELAY_REGISTER_PER_HOUR":   &l.RegisterPerHour,
	} {
		if raw := os.Getenv(name); raw != "" {
			v, err := strconv.ParseFloat(raw, 64)
			if err != nil || v <= 0 {
				return l, errors.New(name + " must be a positive number")
			}
			*target = v
		}
	}
	if raw := os.Getenv("RELAY_MAX_INSTANCES"); raw != "" {
		v, err := strconv.Atoi(raw)
		if err != nil || v < 0 {
			return l, errors.New("RELAY_MAX_INSTANCES must be a whole number")
		}
		l.MaxInstances = v
	}
	return l, nil
}

func envOr(name, fallback string) string {
	if v := os.Getenv(name); v != "" {
		return v
	}
	return fallback
}
