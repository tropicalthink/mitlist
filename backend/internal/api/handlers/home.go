package handlers

import (
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

type HomeHandler struct {
	service *services.HomeService
}

func NewHomeHandler(service *services.HomeService) *HomeHandler {
	return &HomeHandler{service: service}
}

func (h *HomeHandler) RegisterRoutes(r chi.Router) {
	r.Get("/groups/{id}/home", h.GetSnapshot)
}

// recipeHomeMealsOnly keeps today's recipe meals, for apps that read every
// meal as a recipe (include=entries asks for the rest).
func recipeHomeMealsOnly(meals []models.HomeMeal) []models.HomeMeal {
	out := make([]models.HomeMeal, 0, len(meals))
	for _, m := range meals {
		if m.Plan.IsRecipeMeal() {
			out = append(out, m)
		}
	}
	return out
}

func (h *HomeHandler) GetSnapshot(w http.ResponseWriter, r *http.Request) {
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

	date, err := time.Parse("2006-01-02", r.URL.Query().Get("date"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "date", Message: "invalid date format, expected YYYY-MM-DD"})
		return
	}

	snapshot, err := h.service.GetSnapshot(r.Context(), user, groupID, date,
		models.ParseActivityIncludes(r.URL.Query().Get("include")))
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if !wantsInclude(r, includeMealEntries) {
		snapshot.TodayMeals = recipeHomeMealsOnly(snapshot.TodayMeals)
	}
	snapshot.Activities = activityFor(r, snapshot.Activities)
	api.RespondJSON(w, http.StatusOK, snapshot)
}
