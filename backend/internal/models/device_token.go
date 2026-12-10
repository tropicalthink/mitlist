package models

import (
	"time"

	"github.com/google/uuid"
)

// DeviceToken holds an FCM registration token for a mobile device.
type DeviceToken struct {
	ID        uuid.UUID `json:"id"`
	UserID    uuid.UUID `json:"user_id"`
	Platform  string    `json:"platform"` // "android" | "ios"
	Token     string    `json:"token"`
	CreatedAt time.Time `json:"created_at"`
	// RelayKey seals notifications sent through the push relay; never
	// returned by the API.
	RelayKey []byte `json:"-"`
	// Language is the owner's app language, read with the token so a relayed
	// push's placeholder is in it.
	Language string `json:"-"`
}
