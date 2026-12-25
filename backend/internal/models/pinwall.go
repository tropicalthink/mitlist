package models

import (
	"time"

	"github.com/google/uuid"
)

// PinwallPost is a user-authored note in a household pinwall.
type PinwallPost struct {
	ID               uuid.UUID  `json:"id"`
	GroupID          uuid.UUID  `json:"group_id"`
	UserID           uuid.UUID  `json:"user_id"`
	Content          string     `json:"content"`
	CreatedAt        time.Time  `json:"created_at"`
	RemindAt         *time.Time `json:"remind_at,omitempty"`
	ReminderSentAt   *time.Time `json:"reminder_sent_at,omitempty"`
	LinkedEntityType *string    `json:"linked_entity_type,omitempty"`
	LinkedEntityID   *uuid.UUID `json:"linked_entity_id,omitempty"`
	// PosX/PosY place the note on the shared cork board, in the board's fixed
	// logical coordinate space. Nil means the note has never been positioned;
	// the client then lays it out on its grid.
	PosX *float64 `json:"pos_x,omitempty"`
	PosY *float64 `json:"pos_y,omitempty"`
	// Color and Size are the note's chosen presentation. Nil means no explicit
	// choice: the client derives a palette color from the note id and renders
	// the default size. See ValidPinwallNoteColors / ValidPinwallNoteSizes.
	Color *string `json:"color,omitempty"`
	Size  *string `json:"size,omitempty"`
	// Media is the note's photos, newest first. The list reads (the board and
	// the Home aggregate) fill it, so a client needs no request per note; an
	// empty list means no photos. Absent everywhere else, and from servers
	// older than the field: a client then asks per note.
	Media *[]PinwallPostMedia `json:"media,omitempty"`
}

// PinwallLink is what a new note asks to link to: a chore, list or expense
// of the note's household. The repository stores it only when it names one,
// and the reads leave out a link whose entity is gone.
type PinwallLink struct {
	Type string
	ID   uuid.UUID
}

// PinwallReminderEdit is the reminder an edit gives a note: At is the new
// time, nil to clear it. An edit that leaves the reminder alone carries none.
type PinwallReminderEdit struct {
	At *time.Time
}

// PinwallPostEdit is an edit of a note: what is nil stays as it is, and an
// empty colour or size clears it.
type PinwallPostEdit struct {
	Content, Color, Size *string
	Reminder             *PinwallReminderEdit
}

// PinwallPostMedia is one photo on a note, with a URL signed for this
// response.
type PinwallPostMedia struct {
	AttachmentID string    `json:"attachment_id"`
	ContentType  string    `json:"content_type"`
	ByteSize     int64     `json:"byte_size"`
	CreatedAt    time.Time `json:"created_at"`
	URL          string    `json:"url"`
}

// ValidPinwallNoteColors are the sticky-note palette names a client may pick.
// They are palette *keys*, not raw color values, so light/dark themes each
// resolve them to their own shade.
var ValidPinwallNoteColors = map[string]bool{
	"yellow":   true,
	"peach":    true,
	"mint":     true,
	"sky":      true,
	"blush":    true,
	"lavender": true,
}

// ValidPinwallNoteSizes are the card sizes a client may pick.
var ValidPinwallNoteSizes = map[string]bool{
	"small":  true,
	"medium": true,
	"large":  true,
}
