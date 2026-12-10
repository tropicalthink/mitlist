package services

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"

	"github.com/mitlist-app/mitlist/internal/models"
)

// "Today" ends at the household's midnight: at 20:00 in Kolkata a turn due
// at 01:00 the next local day is not due today, though it is the same UTC day.
func TestDueStatus_HouseholdDay(t *testing.T) {
	kolkata, _ := time.LoadLocation("Asia/Kolkata")
	now := time.Date(2027, time.January, 10, 20, 0, 0, 0, kolkata)
	tomorrowEarly := time.Date(2027, time.January, 11, 1, 0, 0, 0, kolkata)
	tonight := time.Date(2027, time.January, 10, 23, 0, 0, 0, kolkata)
	earlier := time.Date(2027, time.January, 10, 9, 0, 0, 0, kolkata)

	assert.Equal(t, "due_soon", dueStatus(&models.ChoreAssignment{DueDate: &tomorrowEarly}, now, 3))
	assert.Equal(t, "due_today", dueStatus(&models.ChoreAssignment{DueDate: &tonight}, now, 3))
	assert.Equal(t, "overdue", dueStatus(&models.ChoreAssignment{DueDate: &earlier}, now, 3))
}
