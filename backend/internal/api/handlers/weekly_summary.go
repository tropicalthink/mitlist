package handlers

import (
	"net/http"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// WeeklySummaryHandler exposes the household weekly summary.
type WeeklySummaryHandler struct {
	service *services.WeeklySummaryService
}

// NewWeeklySummaryHandler creates a new WeeklySummaryHandler.
func NewWeeklySummaryHandler(service *services.WeeklySummaryService) *WeeklySummaryHandler {
	return &WeeklySummaryHandler{service: service}
}

// RegisterRoutes mounts weekly summary routes.
func (h *WeeklySummaryHandler) RegisterRoutes(r chi.Router) {
	r.Get("/groups/{id}/weekly-summary", h.GetWeeklySummary)
}

// GetWeeklySummary handles GET /api/v1/groups/{id}/weekly-summary.
//
// The optional `tz` query parameter is the reader's IANA zone and only
// affects which calendar days the daily sparkline counts in; without a known
// zone the household's is used. (Older apps send `tz_offset`, a fixed UTC
// offset that is wrong for the days before a daylight-saving change; it is
// ignored.)
func (h *WeeklySummaryHandler) GetWeeklySummary(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	summary, err := h.service.GetWeeklySummary(r.Context(), user, groupID, r.URL.Query().Get("tz"))
	if err != nil {
		api.RespondError(w, err)
		return
	}

	if !mayReadMoney(r) && summary.Story != nil {
		story := *summary.Story
		story.BillsAhead = []models.WeekBill{}
		summary.Story = &story
	}

	api.RespondJSON(w, http.StatusOK, summary)
}
