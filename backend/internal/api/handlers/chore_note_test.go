package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

func (w choreTurnsWorld) subtasks(t *testing.T, chore models.Chore, titles ...string) (ids map[string]string) {
	t.Helper()
	router, _ := newChoreRouter(t)
	ids = map[string]string{}
	for _, title := range titles {
		rec := execRequest(t, router, http.MethodPost, "/api/v1/chores/"+chore.ID.String()+"/subtasks", map[string]any{"title": title}, w.tok)
		requireStatus(t, rec, http.StatusCreated)
		var s models.ChoreSubtask
		parseJSONResponse(t, rec, &s)
		ids[title] = s.ID.String()
	}
	return ids
}

func (w choreTurnsWorld) tick(t *testing.T, id string, on bool) {
	t.Helper()
	w.send(t, http.MethodPatch, "subtasks/"+id, map[string]any{"completed": on}, http.StatusOK)
}

func (w choreTurnsWorld) ticked(t *testing.T, chore models.Chore) (titles []string) {
	t.Helper()
	router, _ := newChoreRouter(t)
	_, all := readSubtasks(t, router, w.tok, chore.ID)
	for _, title := range []string{"Sink", "Toilet", "Floor"} {
		if all[title] {
			titles = append(titles, title)
		}
	}
	return titles
}

// The parts of a chore are to do again with its next turn, and an undo puts
// the ticks back as they stood, whatever was ticked since.
func TestChoreTicks_BelongToOneTurn(t *testing.T) {
	for _, assignment := range []string{"round-robin", "no-assignment"} {
		for _, end := range []string{"complete", "skip"} {
			if assignment == "no-assignment" && end == "skip" {
				continue // nobody's turn cannot be skipped
			}
			t.Run(assignment+" "+end, func(t *testing.T) {
				w := newChoreTurnsWorld(t)
				chore := w.createChore(t, map[string]any{"name": "Bathroom", "frequency": "daily", "assignment_type": assignment})
				part := w.subtasks(t, chore, "Sink", "Toilet", "Floor")
				w.tick(t, part["Sink"], true)
				w.tick(t, part["Floor"], true)

				w.post(t, "/api/v1/chores/"+chore.ID.String()+"/"+end)
				assert.Empty(t, w.ticked(t, chore), "the next turn starts with all of it to do")

				w.tick(t, part["Toilet"], true)
				w.post(t, "/api/v1/chores/"+chore.ID.String()+"/"+end)
				w.post(t, "/api/v1/chores/"+chore.ID.String()+"/undo")
				assert.Equal(t, []string{"Toilet"}, w.ticked(t, chore), "the second turn's ticks")
				w.post(t, "/api/v1/chores/"+chore.ID.String()+"/undo")
				assert.Equal(t, []string{"Sink", "Floor"}, w.ticked(t, chore), "the first turn's ticks")
			})
		}
	}
}

// A tick meant for a turn that has ended does not land on the next one's, and
// one sent late says when it was made.
func TestChoreTicks_SentLate(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Bathroom", "frequency": "daily"})
	part := w.subtasks(t, chore, "Sink", "Toilet")
	turn := w.plan(t, "plan")["Bathroom"].PendingAssignment.ID.String()
	at := time.Now().Add(-3 * time.Hour).UTC().Truncate(time.Second)
	path := "subtasks/" + part["Sink"] + "?assignment_id=" + turn + "&ticked_at=" + at.Format(time.RFC3339)

	w.as(w.bob).send(t, http.MethodPatch, path, map[string]any{"completed": true}, http.StatusOK)
	sink := w.plan(t, "plan")["Bathroom"].Subtasks[0]
	assert.Equal(t, w.bob.ID, *sink.TickedBy)
	assert.WithinDuration(t, at, *sink.TickedAt, time.Second)
	w.send(t, http.MethodPatch, "subtasks/"+part["Sink"], map[string]any{"title": "The sink"}, http.StatusOK)
	assert.Equal(t, w.bob.ID, *w.plan(t, "plan")["Bathroom"].Subtasks[0].TickedBy, "a new name is not a new tick")

	w.post(t, "/api/v1/chores/"+chore.ID.String()+"/complete")
	w.send(t, http.MethodPatch, path, map[string]any{"completed": true}, http.StatusConflict)
	for _, s := range w.plan(t, "plan")["Bathroom"].Subtasks {
		assert.False(t, s.Completed)
		assert.Nil(t, s.TickedBy)
	}
}

// The one read says which turn each done one was, whose, and who said thanks.
func TestChoreThanks(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Bins", "frequency": "daily", "assignment_type": "round-robin", "assignment_config": []uuid.UUID{w.bob.ID}})
	w.post(t, "/api/v1/chores/"+chore.ID.String()+"/complete")
	done := w.plan(t, "plan")["Bins"].Marks
	require.Len(t, done, 1)
	assert.Equal(t, w.bob.ID, *done[0].For, "it was Bob's turn")
	assert.Empty(t, done[0].Thanks)

	path := chore.ID.String() + "/turns/" + done[0].ID.String() + "/thanks"
	thanks := func() []uuid.UUID { return w.plan(t, "plan")["Bins"].Marks[0].Thanks }
	w.send(t, http.MethodPut, path, nil, http.StatusBadRequest)
	w.as(w.bob).send(t, http.MethodPut, path, nil, http.StatusNoContent)
	w.as(w.bob).send(t, http.MethodPut, path, nil, http.StatusNoContent)
	w.as(w.carol).send(t, http.MethodPut, path, nil, http.StatusNoContent)
	assert.Equal(t, []uuid.UUID{w.bob.ID, w.carol.ID}, thanks(), "once each")
	w.as(w.carol).send(t, http.MethodDelete, path, nil, http.StatusNoContent)
	w.as(w.carol).send(t, http.MethodDelete, path, nil, http.StatusNoContent)
	assert.Equal(t, []uuid.UUID{w.bob.ID}, thanks())
	stranger := createTestUser(t, "stranger-thanks@example.com", "Password123!")
	w.as(stranger).send(t, http.MethodPut, path, nil, http.StatusForbidden)
	w.as(w.bob).send(t, http.MethodPut, chore.ID.String()+"/turns/"+uuid.NewString()+"/thanks", nil, http.StatusNotFound)

	w.post(t, "/api/v1/chores/"+chore.ID.String()+"/undo")
	w.as(w.bob).send(t, http.MethodPut, path, nil, http.StatusConflict)
	w.post(t, "/api/v1/chores/"+chore.ID.String()+"/complete")
	assert.Empty(t, thanks(), "thanks for a turn taken back went with it")
}

// The one read of the household's chores carries what the note says and no
// more: a chore without subtasks says so, and a time done long ago is told
// without its turn.
func TestChorePlan_CarriesTheNote(t *testing.T) {
	w := newChoreTurnsWorld(t)
	bath := w.createChore(t, map[string]any{"name": "Bathroom", "frequency": "daily", "assignment_type": "round-robin"})
	w.createChore(t, map[string]any{"name": "Bins", "frequency": "daily", "assignment_type": "round-robin"})
	part := w.subtasks(t, bath, "Sink", "Floor")
	w.post(t, "/api/v1/chores/"+bath.ID.String()+"/complete")
	_, err := testDB.Exec(context.Background(), `UPDATE chore_completions SET completed_at = NOW() - INTERVAL '20 days' WHERE assignment_id IN (SELECT id FROM chore_assignments WHERE chore_id = $1)`, bath.ID)
	require.NoError(t, err)
	w.post(t, "/api/v1/chores/"+bath.ID.String()+"/complete")
	w.tick(t, part["Floor"], true)

	plan := w.plan(t, "plan")
	assert.NotNil(t, plan["Bins"].Subtasks)
	assert.Empty(t, plan["Bins"].Subtasks)
	parts := plan["Bathroom"].Subtasks
	require.Len(t, parts, 2)
	assert.Equal(t, "Sink", parts[0].Title)
	assert.False(t, parts[0].Completed)
	assert.True(t, parts[1].Completed)
	assert.NotNil(t, parts[1].TickedBy)
	assert.WithinDuration(t, time.Now(), *parts[1].TickedAt, time.Minute)
	marks := plan["Bathroom"].Marks
	require.Len(t, marks, 2)
	assert.Equal(t, uuid.Nil, marks[0].ID)
	assert.NotEqual(t, uuid.Nil, marks[1].ID)
	assert.Nil(t, w.plan(t, "")["Bins"].Subtasks, "nobody asked")
}
