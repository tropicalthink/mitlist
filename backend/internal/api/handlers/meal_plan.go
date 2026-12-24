package handlers

import (
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// MealPlanHandler exposes meal plan endpoints.
type MealPlanHandler struct {
	service *services.MealPlanService
}

// NewMealPlanHandler creates a new MealPlanHandler.
func NewMealPlanHandler(service *services.MealPlanService) *MealPlanHandler {
	return &MealPlanHandler{service: service}
}

func (h *MealPlanHandler) RegisterRoutes(r chi.Router) {
	r.Post("/meal-plans", middleware.Hasty(h.CreateMealPlan))
	r.Get("/meal-plans", h.ListMealPlans)
	r.Get("/meal-plans/{id}", h.GetMealPlan)
	r.Patch("/meal-plans/{id}", middleware.Hasty(h.UpdateMealPlan))
	r.Delete("/meal-plans/{id}", middleware.Hasty(h.DeleteMealPlan))
	r.Post("/meal-plans/generate-shopping-list", middleware.Hasty(h.GenerateShoppingList))
}

// createMealPlanRequest: an app that predates kinds sends only recipe_id, a
// recipe meal. kind and note are new; an older server refuses them, so the
// app sends them only where /oauth/providers reports meal_plan_entries.
type createMealPlanRequest struct {
	GroupID    uuid.UUID       `json:"group_id"`
	Date       string          `json:"date"`
	Slot       string          `json:"slot"`
	Kind       models.MealKind `json:"kind"`
	RecipeID   *uuid.UUID      `json:"recipe_id"`
	Note       *string         `json:"note"`
	Servings   int             `json:"servings"`
	CookUserID *uuid.UUID      `json:"cook_user_id"`
}

func (h *MealPlanHandler) CreateMealPlan(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	var req createMealPlanRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}

	date, err := time.Parse("2006-01-02", req.Date)
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "date", Message: "invalid date format, expected YYYY-MM-DD"})
		return
	}

	mp := &models.MealPlan{
		GroupID:    req.GroupID,
		Date:       date,
		Slot:       req.Slot,
		Kind:       req.Kind,
		RecipeID:   req.RecipeID,
		Note:       req.Note,
		Servings:   req.Servings,
		CookUserID: req.CookUserID,
	}

	if err := h.service.CreateMealPlan(r.Context(), user, mp); err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusCreated, mp)
}

func (h *MealPlanHandler) ListMealPlans(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "invalid UUID"})
		return
	}

	fromStr := r.URL.Query().Get("from")
	toStr := r.URL.Query().Get("to")
	if fromStr == "" || toStr == "" {
		api.RespondError(w, &api.ValidationError{Field: "from,to", Message: "from and to dates are required"})
		return
	}

	from, err := time.Parse("2006-01-02", fromStr)
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "from", Message: "invalid date format, expected YYYY-MM-DD"})
		return
	}
	to, err := time.Parse("2006-01-02", toStr)
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "to", Message: "invalid date format, expected YYYY-MM-DD"})
		return
	}

	plans, err := h.service.ListMealPlans(r.Context(), user, groupID, from, to)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if !wantsInclude(r, includeMealEntries) {
		plans = models.RecipeMealsOnly(plans)
	}

	api.RespondJSON(w, http.StatusOK, plans)
}

func (h *MealPlanHandler) GetMealPlan(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	mp, err := h.service.GetMealPlan(r.Context(), user, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if !mp.IsRecipeMeal() && !wantsInclude(r, includeMealEntries) {
		api.RespondError(w, api.ErrNotFound)
		return
	}

	api.RespondJSON(w, http.StatusOK, mp)
}

// updateMealPlanRequest: with kind, the patch sets what the meal is as a
// whole (kind, recipe_id and note together; one left out is cleared).
// Without it, recipe_id and note change only when sent (an empty note
// clears it).
type updateMealPlanRequest struct {
	Date       *string          `json:"date,omitempty"`
	Slot       *string          `json:"slot,omitempty"`
	Kind       *models.MealKind `json:"kind,omitempty"`
	RecipeID   *uuid.UUID       `json:"recipe_id,omitempty"`
	Note       *string          `json:"note,omitempty"`
	Servings   *int             `json:"servings,omitempty"`
	CookUserID *uuid.UUID       `json:"cook_user_id,omitempty"`
}

func (h *MealPlanHandler) UpdateMealPlan(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	var req updateMealPlanRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}

	existing, err := h.service.GetMealPlan(r.Context(), user, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	if req.Date != nil {
		date, err := time.Parse("2006-01-02", *req.Date)
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "date", Message: "invalid date format"})
			return
		}
		existing.Date = date
	}
	if req.Slot != nil {
		existing.Slot = *req.Slot
	}
	switch {
	case req.Kind != nil:
		existing.Kind = *req.Kind
		existing.RecipeID = req.RecipeID
		existing.Note = req.Note
	default:
		if req.RecipeID != nil {
			existing.RecipeID = req.RecipeID
		}
		if req.Note != nil {
			existing.Note = req.Note
		}
	}
	if req.Servings != nil {
		existing.Servings = *req.Servings
	}
	if req.CookUserID != nil {
		existing.CookUserID = req.CookUserID
	}

	if err := h.service.UpdateMealPlan(r.Context(), user, existing); err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, existing)
}

func (h *MealPlanHandler) DeleteMealPlan(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	if err := h.service.DeleteMealPlan(r.Context(), user, id); err != nil {
		api.RespondError(w, err)
		return
	}

	w.WriteHeader(http.StatusNoContent)
}

// GenerateShoppingList handles POST /api/v1/meal-plans/generate-shopping-list.
func (h *MealPlanHandler) GenerateShoppingList(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	var req struct {
		GroupID uuid.UUID  `json:"group_id"`
		From    string     `json:"from"`
		To      string     `json:"to"`
		ListID  *uuid.UUID `json:"list_id,omitempty"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}

	from, err := time.Parse("2006-01-02", req.From)
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "from", Message: "invalid date format, expected YYYY-MM-DD"})
		return
	}
	to, err := time.Parse("2006-01-02", req.To)
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "to", Message: "invalid date format, expected YYYY-MM-DD"})
		return
	}

	list, items, err := h.service.GenerateShoppingList(r.Context(), user, req.GroupID, from, to, req.ListID)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, map[string]any{
		"list":  list,
		"items": items,
	})
}
