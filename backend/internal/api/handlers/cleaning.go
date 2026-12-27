package handlers

import (
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
)

// SaveCleaningPlan PUT /api/v1/cleaning-plans/{id}
//
// Makes the household's cleaning plan with an id of the app's own, changes it,
// or starts one that was stopped again. What is left out stays as it is; the
// open week stays in any case (plans/076).
func (h *ChoreHandler) SaveCleaningPlan(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid plan id"})
		return
	}
	var req struct {
		GroupID    uuid.UUID   `json:"group_id"`
		EveryWeeks *int        `json:"every_weeks"`
		Share      *bool       `json:"share"`
		Everyone   *bool       `json:"everyone"`
		People     []uuid.UUID `json:"people"`
		NextNo     *int        `json:"next_no"`
		WeekOn     *string     `json:"week_on"`
		SwapsOn    *string     `json:"swaps_on"`
		Areas      []struct {
			ID       uuid.UUID `json:"id"`
			Name     string    `json:"name"`
			Category *string   `json:"category"`
			Position int       `json:"position"`
			Parts    []struct {
				ID       uuid.UUID `json:"id"`
				Title    string    `json:"title"`
				Position int       `json:"position"`
			} `json:"parts"`
		} `json:"areas"`
		RemovedAreas []uuid.UUID `json:"removed_areas"`
		RemovedParts []uuid.UUID `json:"removed_parts"`
		Takes        []uuid.UUID `json:"takes"`
	}
	if err := decodeJSON(r, &req); err != nil || req.GroupID == uuid.Nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	to := models.CleaningPlanChanges{
		EveryWeeks: req.EveryWeeks, Share: req.Share, Everyone: req.Everyone, People: req.People, NextNo: req.NextNo,
		RemovedAreas: req.RemovedAreas, RemovedParts: req.RemovedParts, Takes: req.Takes,
	}
	if to.WeekOn, err = dateOf(req.WeekOn); err != nil {
		api.RespondError(w, &api.ValidationError{Field: "week_on", Message: "week_on must be a date (YYYY-MM-DD)"})
		return
	}
	if to.SwapsOn, err = dateOf(req.SwapsOn); err != nil {
		api.RespondError(w, &api.ValidationError{Field: "swaps_on", Message: "swaps_on must be a date (YYYY-MM-DD)"})
		return
	}
	for _, a := range req.Areas {
		area := models.CleaningAreaChanges{ID: a.ID, Name: a.Name, Category: a.Category, Position: a.Position}
		for _, p := range a.Parts {
			area.Parts = append(area.Parts, models.CleaningPart{ID: p.ID, Title: p.Title, Position: p.Position})
		}
		to.Areas = append(to.Areas, area)
	}
	respondDone(w, h.service.SaveCleaningPlan(r.Context(), user, req.GroupID, id, to))
}

func dateOf(s *string) (*time.Time, error) {
	if s == nil {
		return nil, nil
	}
	d, err := time.Parse(time.DateOnly, *s)
	return &d, err
}

// respondDone answers a change that has nothing to say.
func respondDone(w http.ResponseWriter, err error) {
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}

// StopCleaningPlan DELETE /api/v1/cleaning-plans/{id}: the plan ends and the
// chores that went into it are back. Saving it again starts it again.
func (h *ChoreHandler) StopCleaningPlan(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid plan id"})
		return
	}
	respondDone(w, h.service.StopCleaningPlan(r.Context(), user, id))
}

// SwapCleaningWeek PUT /api/v1/cleaning-plans/{id}/swaps/{swap_id}
//
// Two people change places in the week that starts on week_on; the id is the
// app's own, so a retry is the same swap.
func (h *ChoreHandler) SwapCleaningWeek(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	plan, swap, ok := planAndSwap(w, r)
	if !ok {
		return
	}
	var req struct {
		WeekOn string    `json:"week_on"`
		A      uuid.UUID `json:"a"`
		B      uuid.UUID `json:"b"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	on, err := time.Parse(time.DateOnly, req.WeekOn)
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "week_on", Message: "week_on must be a date (YYYY-MM-DD)"})
		return
	}
	respondDone(w, h.service.SwapCleaningWeek(r.Context(), user, plan, swap, on, req.A, req.B))
}

// UndoCleaningSwap DELETE /api/v1/cleaning-plans/{id}/swaps/{swap_id}
func (h *ChoreHandler) UndoCleaningSwap(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	if plan, swap, ok := planAndSwap(w, r); ok {
		respondDone(w, h.service.UndoCleaningSwap(r.Context(), user, plan, swap))
	}
}

func planAndSwap(w http.ResponseWriter, r *http.Request) (plan, swap uuid.UUID, ok bool) {
	plan, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid plan id"})
		return plan, swap, false
	}
	if swap, err = uuid.Parse(chi.URLParam(r, "swap_id")); err != nil {
		api.RespondError(w, &api.ValidationError{Field: "swap_id", Message: "invalid swap id"})
		return plan, swap, false
	}
	return plan, swap, true
}
