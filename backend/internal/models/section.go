package models

import "github.com/google/uuid"

// Section is a named part of a big household, a floor or a kitchen
// (plans/064). MemberIDs are the people in it who live in the household now;
// ListIDs its lists that are not archived.
type Section struct {
	ID        uuid.UUID   `json:"id"`
	GroupID   uuid.UUID   `json:"group_id"`
	Name      string      `json:"name"`
	MemberIDs []uuid.UUID `json:"member_ids"`
	ListIDs   []uuid.UUID `json:"list_ids"`
}
