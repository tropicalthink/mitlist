package handlers

import (
	"io"
	"net/http"
	"strconv"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// ChoreHandler exposes chore and assignment endpoints.
type ChoreHandler struct {
	service *services.ChoreService
}

// NewChoreHandler creates a new ChoreHandler.
func NewChoreHandler(service *services.ChoreService) *ChoreHandler {
	return &ChoreHandler{service: service}
}

// RegisterRoutes mounts all chore routes.
func (h *ChoreHandler) RegisterRoutes(r chi.Router) {
	r.Post("/chores", middleware.Hasty(h.CreateChore))
	r.Get("/chores", h.ListChores)
	r.Get("/chores/current", h.ListCurrentChores)
	r.Get("/chores/load", h.GetChoreLoad)
	r.Get("/chores/away", h.ListAway)
	r.Put("/chores/away", middleware.Hasty(h.SetAway))
	r.Delete("/chores/away", middleware.Hasty(h.ClearAway))
	r.Get("/chores/{id}/details", h.GetChoreDetails)
	r.Get("/chores/{id}", h.GetChore)
	r.Patch("/chores/{id}", middleware.Hasty(h.UpdateChore))
	r.Delete("/chores/{id}", middleware.Hasty(h.DeleteChore))
	r.Post("/chores/{id}/rotate", middleware.Hasty(h.RotateChore))
	r.Post("/chores/{id}/complete", middleware.Hasty(h.CompleteChore))
	r.Post("/chores/{id}/skip", middleware.Hasty(h.SkipChore))
	r.Post("/chores/{id}/offer", middleware.Hasty(h.AnswerOffer))
	r.Patch("/chores/{id}/pending", middleware.Hasty(h.RescheduleChore))
	r.Post("/chores/{id}/undo", middleware.Hasty(h.UndoLastChoreExecution))
	r.Put("/chores/{id}/turns/{turn_id}/thanks", middleware.Hasty(h.Thank))
	r.Delete("/chores/{id}/turns/{turn_id}/thanks", middleware.Hasty(h.TakeThanksBack))
	r.Get("/chores/{id}/assignments", h.GetAssignments)
	r.Get("/chores/{id}/subtasks", h.ListSubtasks)
	r.Post("/chores/{id}/subtasks", middleware.Hasty(h.CreateSubtask))
	r.Put("/chores/{id}/subtasks/reorder", middleware.Hasty(h.ReorderSubtasks))
	r.Patch("/chores/subtasks/{subtask_id}", middleware.Hasty(h.UpdateSubtask))
	r.Delete("/chores/subtasks/{subtask_id}", middleware.Hasty(h.DeleteSubtask))
	r.Post("/chores/{id}/add-supplies-to-list", middleware.Hasty(h.AddSuppliesToList))

	r.Put("/cleaning-plans/{id}", middleware.Hasty(h.SaveCleaningPlan))
	r.Delete("/cleaning-plans/{id}", middleware.Hasty(h.StopCleaningPlan))
	r.Put("/cleaning-plans/{id}/swaps/{swap_id}", middleware.Hasty(h.SwapCleaningWeek))
	r.Delete("/cleaning-plans/{id}/swaps/{swap_id}", middleware.Hasty(h.UndoCleaningSwap))
}

// CreateChore POST /api/v1/chores
func (h *ChoreHandler) CreateChore(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	var req struct {
		GroupID          uuid.UUID   `json:"group_id"`
		Name             string      `json:"name"`
		Description      *string     `json:"description"`
		RotationType     string      `json:"rotation_type"`
		Frequency        string      `json:"frequency"`
		PeriodInterval   int         `json:"period_interval"`
		PeriodConfig     []string    `json:"period_config"`
		StartDate        *time.Time  `json:"start_date"`
		TrackDateOnly    bool        `json:"track_date_only"`
		Rollover         bool        `json:"rollover"`
		AssignmentType   string      `json:"assignment_type"`
		AssignmentConfig []uuid.UUID `json:"assignment_config"`
		IsActive         *bool       `json:"is_active"`
		Supplies         []string    `json:"supplies"`
		Category         *string     `json:"category"`
		Effort           *int        `json:"effort"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	isActive := true
	if req.IsActive != nil {
		isActive = *req.IsActive
	}
	chore := &models.Chore{
		GroupID:          req.GroupID,
		Name:             req.Name,
		Description:      req.Description,
		RotationType:     req.RotationType,
		Frequency:        req.Frequency,
		PeriodInterval:   req.PeriodInterval,
		PeriodConfig:     req.PeriodConfig,
		StartDate:        req.StartDate,
		TrackDateOnly:    req.TrackDateOnly,
		Rollover:         req.Rollover,
		AssignmentType:   req.AssignmentType,
		AssignmentConfig: req.AssignmentConfig,
		IsActive:         isActive,
		Supplies:         req.Supplies,
		Category:         req.Category,
		Effort:           req.Effort,
	}
	if err := h.service.CreateChore(r.Context(), user, chore); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, chore)
}

// ListChores GET /api/v1/chores
func (h *ChoreHandler) ListChores(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "valid group_id required"})
		return
	}

	limit, offset := parsePagination(r)

	chores, err := h.service.ListChores(r.Context(), user, groupID, limit, offset)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, chores)
}

// ListCurrentChores GET /api/v1/chores/current
func (h *ChoreHandler) ListCurrentChores(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "valid group_id required"})
		return
	}

	limit, offset := parsePagination(r)
	dueSoonDays, _ := strconv.Atoi(r.URL.Query().Get("due_soon_days"))
	if dueSoonDays < 0 {
		dueSoonDays = 0
	}

	// The whole plan goes to an app that asks (include=plan): what was put
	// away, who did what lately, and what to offer.
	plan, cleaning := wantsInclude(r, "plan"), wantsInclude(r, "cleaning")
	var chores []models.CurrentChore
	var cleaningPlan *models.CleaningPlan
	switch {
	case cleaning:
		plan = true
		chores, cleaningPlan, err = h.service.ListCleaning(r.Context(), user, groupID, limit, offset, dueSoonDays)
	case plan:
		chores, err = h.service.ListChorePlan(r.Context(), user, groupID, limit, offset, dueSoonDays)
	default:
		chores, err = h.service.ListCurrentChores(r.Context(), user, groupID, limit, offset, dueSoonDays)
	}
	if err != nil {
		api.RespondError(w, err)
		return
	}
	// Who a turn was passed on from goes only to a reader that asks
	// (include=handoffs, plans/072 thread 6).
	handoffs := wantsInclude(r, "handoffs")
	for i := range chores {
		a := chores[i].PendingAssignment
		if a == nil || a.HandedReason == nil {
			continue
		}
		// An app from before turns could be given or taken knows no such reason.
		swapped := *a.HandedReason == models.HandedGiven || *a.HandedReason == models.HandedTaken
		if !handoffs || swapped && !plan {
			a.HandedFrom, a.HandedReason, a.AwayEndsOn = nil, nil, nil
		}
	}
	if cleaning {
		// Beside the household's cleaning plan (plans/076), null without one:
		// one answer, so that the two are of the same moment.
		api.RespondJSON(w, http.StatusOK, struct {
			Chores []models.CurrentChore `json:"chores"`
			Plan   *models.CleaningPlan  `json:"cleaning_plan"`
		}{chores, cleaningPlan})
		return
	}
	api.RespondJSON(w, http.StatusOK, chores)
}

// GetChoreLoad GET /api/v1/chores/load
func (h *ChoreHandler) GetChoreLoad(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "valid group_id required"})
		return
	}

	days, _ := strconv.Atoi(r.URL.Query().Get("days"))

	load, err := h.service.GetChoreLoad(r.Context(), user, groupID, days)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, load)
}

// ListAway GET /api/v1/chores/away?group_id= : the household's time away
// that is not over yet.
func (h *ChoreHandler) ListAway(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "valid group_id required"})
		return
	}
	// include=ended (plans/072, thread 6) adds the reader's own time away that
	// ended lately and passed turns on; an older app does not ask.
	away, err := h.service.ListAway(r.Context(), user, groupID, wantsInclude(r, "ended"))
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, away)
}

// SetAway PUT /api/v1/chores/away {group_id, starts_on, ends_on}: the caller
// is away those days (the household's dates, both included).
func (h *ChoreHandler) SetAway(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	var req struct {
		GroupID  uuid.UUID `json:"group_id"`
		StartsOn string    `json:"starts_on"`
		EndsOn   string    `json:"ends_on"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	away, err := h.service.SetAway(r.Context(), user, req.GroupID, req.StartsOn, req.EndsOn)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, away)
}

// ClearAway DELETE /api/v1/chores/away?group_id= : the caller is home again.
func (h *ChoreHandler) ClearAway(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "valid group_id required"})
		return
	}
	if err := h.service.ClearAway(r.Context(), user, groupID); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}

// GetChore GET /api/v1/chores/{id}
func (h *ChoreHandler) GetChore(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	chore, err := h.service.GetChore(r.Context(), user, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, chore)
}

// GetChoreDetails GET /api/v1/chores/{id}/details
func (h *ChoreHandler) GetChoreDetails(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}
	dueSoonDays, _ := strconv.Atoi(r.URL.Query().Get("due_soon_days"))
	if dueSoonDays < 0 {
		dueSoonDays = 0
	}

	details, err := h.service.GetChoreDetails(r.Context(), user, id, dueSoonDays)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, details)
}

// UpdateChore PATCH /api/v1/chores/{id}
func (h *ChoreHandler) UpdateChore(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	var req struct {
		Name             string      `json:"name"`
		Description      *string     `json:"description"`
		RotationType     string      `json:"rotation_type"`
		Frequency        string      `json:"frequency"`
		PeriodInterval   int         `json:"period_interval"`
		PeriodConfig     []string    `json:"period_config"`
		StartDate        *time.Time  `json:"start_date"`
		TrackDateOnly    *bool       `json:"track_date_only"`
		Rollover         *bool       `json:"rollover"`
		AssignmentType   string      `json:"assignment_type"`
		AssignmentConfig []uuid.UUID `json:"assignment_config"`
		IsActive         *bool       `json:"is_active"`
		Supplies         []string    `json:"supplies"`
		Category         *string     `json:"category"`
		Effort           *int        `json:"effort"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	chore, err := h.service.EditChore(r.Context(), user, id, func(existing *models.Chore) *models.Chore {
		trackDateOnly := existing.TrackDateOnly
		if req.TrackDateOnly != nil {
			trackDateOnly = *req.TrackDateOnly
		}
		rollover := existing.Rollover
		if req.Rollover != nil {
			rollover = *req.Rollover
		}
		isActive := existing.IsActive
		if req.IsActive != nil {
			isActive = *req.IsActive
		}
		supplies := existing.Supplies
		if req.Supplies != nil {
			supplies = req.Supplies
		}
		return &models.Chore{
			ID:               id,
			Name:             req.Name,
			Description:      req.Description,
			RotationType:     req.RotationType,
			Frequency:        req.Frequency,
			PeriodInterval:   req.PeriodInterval,
			PeriodConfig:     req.PeriodConfig,
			StartDate:        req.StartDate,
			TrackDateOnly:    trackDateOnly,
			Rollover:         rollover,
			AssignmentType:   req.AssignmentType,
			AssignmentConfig: req.AssignmentConfig,
			IsActive:         isActive,
			Supplies:         supplies,
			Category:         req.Category,
			Effort:           req.Effort,
		}
	})
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, chore)
}

// DeleteChore DELETE /api/v1/chores/{id}
func (h *ChoreHandler) DeleteChore(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	if err := h.service.DeleteChore(r.Context(), user, id); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}

// RotateChore POST /api/v1/chores/{id}/rotate
func (h *ChoreHandler) RotateChore(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	if err := h.service.RotateChore(r.Context(), user, id); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}

// CompleteChore POST /api/v1/chores/{id}/complete
func (h *ChoreHandler) CompleteChore(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	var req struct {
		Notes *string `json:"notes"`
		// The turn the caller saw; a home screen widget sends it, so a tap
		// replayed late does not complete whoever holds the turn now.
		AssignmentID *uuid.UUID `json:"assignment_id"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	// The turn, as a query parameter too: the app sends it there, so a server
	// that predates the field ignores it instead of refusing the body.
	if raw := r.URL.Query().Get("assignment_id"); raw != "" {
		parsed, err := uuid.Parse(raw)
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "assignment_id", Message: "invalid assignment id"})
			return
		}
		req.AssignmentID = &parsed
	}
	// When the turn was done, for a tap queued and sent later. A query
	// parameter, so a server that predates it ignores it instead of refusing
	// the body; one that does not parse counts as now.
	var doneAt *time.Time
	if at, err := time.Parse(time.RFC3339, r.URL.Query().Get("completed_at")); err == nil {
		doneAt = &at
	}

	// Who did it, when somebody else did and has not said so: a query
	// parameter for the same reason (such a server credits the caller, so the
	// app offers it only where /oauth/providers says "chore_plan").
	var doneBy *uuid.UUID
	if raw := r.URL.Query().Get("done_by"); raw != "" {
		parsed, err := uuid.Parse(raw)
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "done_by", Message: "invalid member id"})
			return
		}
		doneBy = &parsed
	}

	if err := h.service.CompleteChoreTurnBy(r.Context(), user, id, req.AssignmentID, doneAt, doneBy, req.Notes); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}

// AnswerOffer POST /api/v1/chores/{id}/offer
func (h *ChoreHandler) AnswerOffer(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	// What was offered, as the person read it, and whether they want it.
	var req struct {
		Kind      string `json:"kind"`
		EveryDays int    `json:"every_days"`
		Weekday   string `json:"weekday"`
		Yes       bool   `json:"yes"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	offer := choreschedule.Offer{Kind: req.Kind, EveryDays: req.EveryDays, Weekday: req.Weekday}
	if err := h.service.AnswerOffer(r.Context(), user, id, offer, req.Yes); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}

// Thank PUT /api/v1/chores/{id}/turns/{turn_id}/thanks
func (h *ChoreHandler) Thank(w http.ResponseWriter, r *http.Request) { h.thank(w, r, true) }

// TakeThanksBack DELETE /api/v1/chores/{id}/turns/{turn_id}/thanks
func (h *ChoreHandler) TakeThanksBack(w http.ResponseWriter, r *http.Request) { h.thank(w, r, false) }

func (h *ChoreHandler) thank(w http.ResponseWriter, r *http.Request, thanks bool) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}
	turn, err := uuid.Parse(chi.URLParam(r, "turn_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "turn_id", Message: "invalid turn id"})
		return
	}
	if err := h.service.Thank(r.Context(), user, id, turn, thanks); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}

// SkipChore POST /api/v1/chores/{id}/skip
func (h *ChoreHandler) SkipChore(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	var req struct {
		SkipReason *string `json:"skip_reason"`
	}
	if err := decodeJSON(r, &req); err != nil && err != io.EOF {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	// The turn the caller skipped, so a skip replayed late does not skip
	// whoever holds the turn now. A query parameter, so a server that
	// predates it ignores it instead of refusing the body.
	var turn *uuid.UUID
	if raw := r.URL.Query().Get("assignment_id"); raw != "" {
		parsed, err := uuid.Parse(raw)
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "assignment_id", Message: "invalid assignment id"})
			return
		}
		turn = &parsed
	}

	// When it was skipped, for a tap queued and sent later (as for complete).
	var doneAt *time.Time
	if at, err := time.Parse(time.RFC3339, r.URL.Query().Get("completed_at")); err == nil {
		doneAt = &at
	}

	if err := h.service.SkipChoreTurn(r.Context(), user, id, turn, doneAt, req.SkipReason); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}

// RescheduleChore PATCH /api/v1/chores/{id}/pending
func (h *ChoreHandler) RescheduleChore(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	var req struct {
		DueDate    *time.Time `json:"due_date"`
		AssigneeID *uuid.UUID `json:"assignee_id"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	if err := h.service.RescheduleChore(r.Context(), user, id, req.DueDate, req.AssigneeID); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}

// UndoLastChoreExecution POST /api/v1/chores/{id}/undo
func (h *ChoreHandler) UndoLastChoreExecution(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	// The turn the caller takes back, so an undo sent after a housemate
	// finished the next turn does not take theirs back.
	var turn *uuid.UUID
	if raw := r.URL.Query().Get("assignment_id"); raw != "" {
		parsed, err := uuid.Parse(raw)
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "assignment_id", Message: "invalid assignment id"})
			return
		}
		turn = &parsed
	}

	if err := h.service.UndoChoreTurn(r.Context(), user, id, turn); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}

// GetAssignments GET /api/v1/chores/{id}/assignments
func (h *ChoreHandler) GetAssignments(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	limit, offset := parsePagination(r)

	assignments, err := h.service.GetAssignments(r.Context(), user, id, limit, offset)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, assignments)
}

// ListSubtasks GET /api/v1/chores/{id}/subtasks
func (h *ChoreHandler) ListSubtasks(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	subtasks, err := h.service.ListSubtasks(r.Context(), user, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, subtasks)
}

// CreateSubtask POST /api/v1/chores/{id}/subtasks
func (h *ChoreHandler) CreateSubtask(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	choreID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	var req struct {
		Title string `json:"title"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	subtask := &models.ChoreSubtask{
		ChoreID: choreID,
		Title:   req.Title,
	}
	subtask, err = h.service.CreateSubtask(r.Context(), user, subtask)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, subtask)
}

// UpdateSubtask PATCH /api/v1/chores/subtasks/{subtask_id}
func (h *ChoreHandler) UpdateSubtask(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	subtaskID, err := uuid.Parse(chi.URLParam(r, "subtask_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "subtask_id", Message: "invalid subtask id"})
		return
	}

	var req struct {
		Title     *string `json:"title"`
		Completed *bool   `json:"completed"`
		Position  *int    `json:"position"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	changes := models.SubtaskChanges{Title: req.Title, Completed: req.Completed, Position: req.Position}
	// The turn it is ticked for, and when, for a tick queued and sent later:
	// query parameters, so a server that predates them ignores them instead of
	// refusing the body. A time that does not parse counts as now.
	if raw := r.URL.Query().Get("assignment_id"); raw != "" {
		turn, err := uuid.Parse(raw)
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "assignment_id", Message: "invalid assignment id"})
			return
		}
		changes.Turn = &turn
	}
	changes.At, _ = time.Parse(time.RFC3339, r.URL.Query().Get("ticked_at"))
	subtask, err := h.service.UpdateSubtask(r.Context(), user, subtaskID, changes)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, subtask)
}

// DeleteSubtask DELETE /api/v1/chores/subtasks/{subtask_id}
func (h *ChoreHandler) DeleteSubtask(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	subtaskID, err := uuid.Parse(chi.URLParam(r, "subtask_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "subtask_id", Message: "invalid subtask id"})
		return
	}

	if err := h.service.DeleteSubtask(r.Context(), user, subtaskID); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}

// ReorderSubtasks PUT /api/v1/chores/{id}/subtasks/reorder
func (h *ChoreHandler) ReorderSubtasks(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	choreID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	var req struct {
		SubtaskIDs []uuid.UUID `json:"subtask_ids"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	if err := h.service.ReorderSubtasks(r.Context(), user, choreID, req.SubtaskIDs); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}

// AddSuppliesToList POST /api/v1/chores/{id}/add-supplies-to-list
func (h *ChoreHandler) AddSuppliesToList(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	choreID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid chore id"})
		return
	}

	var req struct {
		ListID uuid.UUID `json:"list_id"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	if err := h.service.AddSuppliesToList(r.Context(), user, choreID, req.ListID); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusNoContent, nil)
}
