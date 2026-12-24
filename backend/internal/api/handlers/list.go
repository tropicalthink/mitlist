package handlers

import (
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// userFromContext retrieves the current user from context using the api package key.
func userFromContext(r *http.Request) (*models.User, bool) {
	if !middleware.Settled(r) {
		return nil, false
	}
	return api.UserFromContext(r.Context())
}

// readerFromContext is userFromContext for a handler that needs only to know
// who it is: it does not wait for the session's check where it only reads or
// is middleware.Hasty.
func readerFromContext(r *http.Request) (*models.User, bool) {
	if !middleware.Settled(r) {
		return nil, false
	}
	return api.ReaderFromContext(r.Context())
}

// ListHandler handles list-related HTTP endpoints.
type ListHandler struct {
	service        *services.ListService
	financeService *services.FinanceService
}

// NewListHandler creates a new ListHandler.
func NewListHandler(service *services.ListService, financeService *services.FinanceService) *ListHandler {
	return &ListHandler{service: service, financeService: financeService}
}

// RegisterRoutes mounts all list, shopping, and product routes.
func (h *ListHandler) RegisterRoutes(r chi.Router) {
	r.Post("/lists", middleware.Hasty(h.CreateList))
	r.Get("/lists", h.ListLists)
	r.Post("/shopping-locations", middleware.Hasty(h.CreateShoppingLocation))
	r.Get("/shopping-locations", h.ListShoppingLocations)
	r.Post("/products", middleware.Hasty(h.CreateProduct))
	r.Get("/products", h.ListProducts)
	r.Get("/lists/{id}", h.GetList)
	r.Patch("/lists/{id}", middleware.Hasty(h.UpdateList))
	r.Put("/lists/{id}/reminder", middleware.Hasty(h.SetListReminder))
	r.Delete("/lists/{id}", middleware.Hasty(h.DeleteList))
	r.Post("/lists/{id}/items", middleware.Hasty(h.CreateItem))
	r.Get("/lists/{id}/items", h.ListItems)
	r.Post("/lists/{id}/items/clear", middleware.Hasty(h.ClearItems))
	r.Post("/lists/{id}/items/add", middleware.Hasty(h.AddItemAmount))
	r.Post("/lists/{id}/items/remove", middleware.Hasty(h.RemoveItemAmount))
	r.Patch("/lists/{id}/items/{item_id}", middleware.Hasty(h.UpdateItem))
	r.Delete("/lists/{id}/items/{item_id}", middleware.Hasty(h.DeleteItem))
	r.Post("/lists/{id}/items/{item_id}/restore", middleware.Hasty(h.RestoreItem))
	r.Post("/lists/{id}/reorder", middleware.Hasty(h.ReorderItems))
	r.Get("/lists/{id}/cost-summary", h.GetCostSummary)
	r.Post("/lists/{id}/generate-expense", middleware.Hasty(h.GenerateExpense))
	r.Get("/shopping/trip", h.GetShoppingTrip)
	r.Post("/shopping/complete", middleware.Hasty(h.BulkCompleteItems))
	r.Post("/lists/{id}/archive", middleware.Hasty(h.ArchiveList))
	r.Post("/lists/{id}/unarchive", middleware.Hasty(h.UnarchiveList))
	r.Post("/lists/{id}/items/{item_id}/claim", middleware.Hasty(h.ClaimItem))
	r.Post("/lists/{id}/items/{item_id}/unclaim", middleware.Hasty(h.UnclaimItem))
}

// CreateList handles POST /api/v1/lists.
func (h *ListHandler) CreateList(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	var req struct {
		GroupID uuid.UUID `json:"group_id"`
		Name    string    `json:"name"`
		Type    string    `json:"type"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	list := &models.List{
		GroupID: req.GroupID,
		Name:    req.Name,
		Type:    req.Type,
	}
	if err := h.service.CreateList(r.Context(), user, list); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, list)
}

// ListLists handles GET /api/v1/lists.
func (h *ListHandler) ListLists(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupIDStr := r.URL.Query().Get("group_id")
	if groupIDStr == "" {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "group_id is required"})
		return
	}

	groupID, err := uuid.Parse(groupIDStr)
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "invalid UUID"})
		return
	}

	limit, offset := parsePagination(r)
	lists, err := h.service.ListLists(r.Context(), user, groupID, limit, offset)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, lists)
}

func (h *ListHandler) CreateShoppingLocation(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	var req struct {
		GroupID   uuid.UUID `json:"group_id"`
		Name      string    `json:"name"`
		SortOrder int       `json:"sort_order"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	location := &models.ShoppingLocation{GroupID: req.GroupID, Name: req.Name, SortOrder: req.SortOrder}
	if err := h.service.CreateShoppingLocation(r.Context(), user, location); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, location)
}

func (h *ListHandler) ListShoppingLocations(w http.ResponseWriter, r *http.Request) {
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
	locations, err := h.service.ListShoppingLocations(r.Context(), user, groupID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, locations)
}

func (h *ListHandler) CreateProduct(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	var req struct {
		GroupID  uuid.UUID  `json:"group_id"`
		Name     string     `json:"name"`
		Barcode  string     `json:"barcode"`
		Unit     string     `json:"unit"`
		StoreID  *uuid.UUID `json:"store_id"`
		MinStock float64    `json:"min_stock"`
		InStock  float64    `json:"in_stock"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	product := &models.Product{
		GroupID: req.GroupID, Name: req.Name, Barcode: req.Barcode, Unit: req.Unit,
		StoreID: req.StoreID, MinStock: req.MinStock, InStock: req.InStock,
	}
	if err := h.service.CreateProduct(r.Context(), user, product); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, product)
}

func (h *ListHandler) ListProducts(w http.ResponseWriter, r *http.Request) {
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
	searchQuery := r.URL.Query().Get("search")
	var products []models.Product
	if searchQuery != "" {
		products, err = h.service.SearchProducts(r.Context(), user, groupID, searchQuery)
	} else {
		products, err = h.service.ListProducts(r.Context(), user, groupID)
	}
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, products)
}

// GetList handles GET /api/v1/lists/{id}.
func (h *ListHandler) GetList(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	list, err := h.service.GetList(r.Context(), user, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, list)
}

// UpdateList handles PATCH /api/v1/lists/{id}.
func (h *ListHandler) UpdateList(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	var req struct {
		Name string  `json:"name"`
		Type *string `json:"type"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	list, err := h.service.UpdateList(r.Context(), user, id, req.Name, req.Type)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, list)
}

// SetListReminder handles PUT /api/v1/lists/{id}/reminder.
// Body: {"remind_at": "<RFC3339>"} schedules a reminder; {"remind_at": null}
// (or an empty string) clears it.
func (h *ListHandler) SetListReminder(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	var req struct {
		RemindAt *string `json:"remind_at"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	var remindAt *time.Time
	if req.RemindAt != nil && strings.TrimSpace(*req.RemindAt) != "" {
		parsed, err := time.Parse(time.RFC3339, strings.TrimSpace(*req.RemindAt))
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "remind_at", Message: "invalid RFC3339 timestamp"})
			return
		}
		parsed = parsed.UTC()
		remindAt = &parsed
	}

	list, err := h.service.SetListReminder(r.Context(), user, id, remindAt)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, list)
}

// DeleteList handles DELETE /api/v1/lists/{id}.
func (h *ListHandler) DeleteList(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	if err := h.service.DeleteList(r.Context(), user, id); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// CreateItem handles POST /api/v1/lists/{id}/items.
func (h *ListHandler) CreateItem(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	listID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	var req struct {
		Name            string     `json:"name"`
		Quantity        float64    `json:"quantity"`
		Unit            string     `json:"unit"`
		Note            string     `json:"note"`
		PriceCents      *int       `json:"price_cents"`
		ProductID       *uuid.UUID `json:"product_id"`
		StoreID         *uuid.UUID `json:"store_id"`
		CanonicalItemID *uuid.UUID `json:"canonical_item_id"`
		// What the line is for (plans/072 threads; "item_links" in
		// /oauth/providers): kept only when it names the household's own
		// meal or chore.
		ForMealPlanID *uuid.UUID `json:"for_meal_plan_id"`
		ForChoreID    *uuid.UUID `json:"for_chore_id"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	item := &models.ListItem{
		ForMealPlanID:   req.ForMealPlanID,
		ForChoreID:      req.ForChoreID,
		ListID:          listID,
		Name:            req.Name,
		Quantity:        req.Quantity,
		Unit:            req.Unit,
		Note:            req.Note,
		PriceCents:      req.PriceCents,
		ProductID:       req.ProductID,
		StoreID:         req.StoreID,
		CanonicalItemID: req.CanonicalItemID,
		AddedBy:         &user.ID,
	}
	if err := h.service.CreateItem(r.Context(), user, item); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, item)
}

// ListItems handles GET /api/v1/lists/{id}/items.
func (h *ListHandler) ListItems(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	listID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	limit, offset := parsePagination(r)
	items, err := h.service.ListItems(r.Context(), user, listID, limit, offset)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, items)
}

// UpdateItem handles PATCH /api/v1/lists/{id}/items/{item_id}.
func (h *ListHandler) UpdateItem(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	itemID, err := uuid.Parse(chi.URLParam(r, "item_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "item_id", Message: "invalid UUID"})
		return
	}
	// An item is found by its own id; the list named beside it is only where
	// to look first.
	listID, _ := uuid.Parse(chi.URLParam(r, "id"))

	var req struct {
		Name       *string    `json:"name,omitempty"`
		Quantity   *float64   `json:"quantity,omitempty"`
		Unit       *string    `json:"unit,omitempty"`
		Note       *string    `json:"note,omitempty"`
		PriceCents *int       `json:"price_cents,omitempty"`
		ProductID  *uuid.UUID `json:"product_id,omitempty"`
		StoreID    *uuid.UUID `json:"store_id,omitempty"`
		Checked    *bool      `json:"checked,omitempty"`
		Position   *int       `json:"position,omitempty"`
		// CanonicalItemID is the grocery link the edited words have, when the
		// app knows it.
		CanonicalItemID *uuid.UUID `json:"canonical_item_id,omitempty"`
		// ForMealPlanID and ForChoreID set what the line is for (plans/072
		// threads); left out, they stay.
		ForMealPlanID *uuid.UUID `json:"for_meal_plan_id,omitempty"`
		ForChoreID    *uuid.UUID `json:"for_chore_id,omitempty"`
		// TickedByExpenseID is the expense whose receipt ticks the item
		// (plans/072 thread 3): with the tick, or alone on an item already
		// ticked that has none (the receipt's expense synced after the tick).
		TickedByExpenseID *uuid.UUID `json:"ticked_by_expense_id,omitempty"`
		// ExpectedUpdatedAt enables optimistic concurrency: the client sends the
		// updated_at it based its edit on. If the server's row has moved on since
		// (another member edited it), we return 409 with the current item instead
		// of silently clobbering their change.
		ExpectedUpdatedAt *time.Time `json:"expected_updated_at,omitempty"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	// The edit applies to the item as it is now, read once.
	var conflict *models.ListItem
	item, err := h.service.PatchItem(r.Context(), user, listID, itemID, func(existing *models.ListItem) error {
		// Optimistic-concurrency check. Compared at second granularity: the client
		// stores updated_at in Drift, whose default DateTime storage is unix
		// SECONDS, so the round-tripped base loses sub-second precision. Truncating
		// both sides to the second avoids a false conflict on every edit while still
		// catching genuine concurrent edits (which differ by seconds).
		if req.ExpectedUpdatedAt != nil &&
			existing.UpdatedAt.Truncate(time.Second).
				After(req.ExpectedUpdatedAt.Truncate(time.Second)) {
			current := *existing
			conflict = &current
			return errItemChanged
		}
		if req.Name != nil {
			// Other words name another thing: the old grocery link would tick
			// this row off a receipt and count its purchases as the old item.
			if !sameItemWords(existing.Name, *req.Name) {
				existing.CanonicalItemID = nil
			}
			existing.Name = *req.Name
		}
		if req.CanonicalItemID != nil {
			existing.CanonicalItemID = req.CanonicalItemID
		}
		if req.Quantity != nil {
			existing.Quantity = *req.Quantity
		}
		if req.Unit != nil {
			existing.Unit = *req.Unit
		}
		if req.Note != nil {
			existing.Note = *req.Note
		}
		if req.PriceCents != nil {
			existing.PriceCents = req.PriceCents
		}
		if req.ProductID != nil {
			existing.ProductID = req.ProductID
		}
		if req.StoreID != nil {
			existing.StoreID = req.StoreID
		}
		// A tick or untick clears the receipt that ticked it; the receipt's
		// own tick names it again below.
		ticks := false
		if req.Checked != nil {
			if *req.Checked != existing.Checked {
				existing.TickedByExpenseID = nil
				ticks = *req.Checked
			}
			existing.Checked = *req.Checked
		}
		if req.TickedByExpenseID != nil &&
			(ticks || (req.Checked == nil && existing.Checked && existing.TickedByExpenseID == nil)) {
			existing.TickedByExpenseID = req.TickedByExpenseID
		}
		if req.Position != nil {
			existing.Position = *req.Position
		}
		if req.ForMealPlanID != nil {
			existing.ForMealPlanID = req.ForMealPlanID
		}
		if req.ForChoreID != nil {
			existing.ForChoreID = req.ForChoreID
		}
		return nil
	})
	if conflict != nil {
		api.RespondJSON(w, http.StatusConflict, map[string]any{
			"error":   "conflict",
			"message": "This item was changed by someone else.",
			"current": conflict,
		})
		return
	}
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, item)
}

// errItemChanged stops an item edit based on an older copy of the item.
var errItemChanged = errors.New("list item changed since the edit began")

// sameItemWords reports whether two item names are the same words, ignoring
// case and spacing, as the app compares them.
func sameItemWords(a, b string) bool {
	return strings.EqualFold(strings.Join(strings.Fields(a), " "), strings.Join(strings.Fields(b), " "))
}

// ClearItems handles POST /api/v1/lists/{id}/items/clear.
func (h *ListHandler) ClearItems(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	listID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	var req struct {
		OnlyChecked bool `json:"only_checked"`
	}
	if r.Body != nil {
		_ = decodeJSON(r, &req)
	}

	deleted, err := h.service.ClearItems(r.Context(), user, listID, req.OnlyChecked)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	// The ids let the device that cleared drop what it never saw checked:
	// it skips the event its own write publishes.
	api.RespondJSON(w, http.StatusOK, map[string]any{"deleted": len(deleted), "deleted_ids": deleted})
}

// AddItemAmount handles POST /api/v1/lists/{id}/items/add.
func (h *ListHandler) AddItemAmount(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	listID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	var req struct {
		Name            string     `json:"name"`
		Amount          float64    `json:"amount"`
		Unit            string     `json:"unit"`
		Note            string     `json:"note"`
		CanonicalItemID *uuid.UUID `json:"canonical_item_id"`
		// A line for no meal or chore takes these (plans/072 threads).
		ForMealPlanID *uuid.UUID `json:"for_meal_plan_id"`
		ForChoreID    *uuid.UUID `json:"for_chore_id"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	item, err := h.service.AddItemAmount(r.Context(), user, listID, req.Name, req.Amount, req.Unit, req.Note, req.CanonicalItemID,
		models.ListItemLinks{ForMealPlanID: req.ForMealPlanID, ForChoreID: req.ForChoreID})
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, item)
}

// RemoveItemAmount handles POST /api/v1/lists/{id}/items/remove.
func (h *ListHandler) RemoveItemAmount(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	listID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	var req struct {
		Name   string  `json:"name"`
		Amount float64 `json:"amount"`
		Unit   string  `json:"unit"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	item, removed, err := h.service.RemoveItemAmount(r.Context(), user, listID, req.Name, req.Amount, req.Unit)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if item == nil {
		api.RespondJSON(w, http.StatusOK, map[string]any{"removed": false, "item": nil})
		return
	}
	api.RespondJSON(w, http.StatusOK, map[string]any{"removed": removed, "item": item})
}

// DeleteItem handles DELETE /api/v1/lists/{id}/items/{item_id}.
func (h *ListHandler) DeleteItem(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	itemID, err := uuid.Parse(chi.URLParam(r, "item_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "item_id", Message: "invalid UUID"})
		return
	}
	// An item is found by its own id; the list named beside it is only where
	// to look first.
	listID, _ := uuid.Parse(chi.URLParam(r, "id"))

	if err := h.service.DeleteItem(r.Context(), user, listID, itemID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// RestoreItem handles POST /api/v1/lists/{id}/items/{item_id}/restore: puts a
// deleted item back (the app's undo). Idempotent; 404 when the list has no
// such item.
func (h *ListHandler) RestoreItem(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	listID, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	itemID, err := parseUUIDParam(r, "item_id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	item, err := h.service.RestoreItem(r.Context(), user, listID, itemID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, item)
}

// ReorderItems handles POST /api/v1/lists/{id}/reorder.
func (h *ListHandler) ReorderItems(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	listID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	var req struct {
		ItemIDs []uuid.UUID `json:"item_ids"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	if err := h.service.ReorderItems(r.Context(), user, listID, req.ItemIDs); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// GetCostSummary handles GET /api/v1/lists/{id}/cost-summary.
func (h *ListHandler) GetCostSummary(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	listID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	summary, err := h.service.GetCostSummary(r.Context(), user, listID)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, summary)
}

// GenerateExpense handles POST /api/v1/lists/{id}/generate-expense.
func (h *ListHandler) GenerateExpense(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	listID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	// The body is optional: without one the expense is named after the list.
	var req struct {
		Description string `json:"description"`
	}
	if r.ContentLength != 0 {
		if err := decodeJSON(r, &req); err != nil {
			api.RespondError(w, err)
			return
		}
	}

	expense, created, err := h.service.GenerateExpenseFromList(r.Context(), user, listID, req.Description)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	// 200 with the expense already recorded for these items: the shopping
	// is charged once, however many phones press it.
	status := http.StatusOK
	if created {
		status = http.StatusCreated
	}
	api.RespondJSON(w, status, expense)
}

// GetShoppingTrip handles GET /api/v1/shopping/trip.
func (h *ListHandler) GetShoppingTrip(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	listIDsStr := r.URL.Query()["list_id"]
	if len(listIDsStr) == 0 {
		api.RespondError(w, &api.ValidationError{Field: "list_id", Message: "at least one list_id is required"})
		return
	}

	listIDs := make([]uuid.UUID, 0, len(listIDsStr))
	for _, idStr := range listIDsStr {
		id, err := uuid.Parse(idStr)
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "list_id", Message: "invalid UUID: " + idStr})
			return
		}
		listIDs = append(listIDs, id)
	}

	trip, err := h.service.GetShoppingTrip(r.Context(), user, listIDs)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, map[string]any{"lists": trip})
}

// BulkCompleteItems handles POST /api/v1/shopping/complete.
func (h *ListHandler) BulkCompleteItems(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	var req struct {
		ItemIDs []uuid.UUID `json:"item_ids"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	if len(req.ItemIDs) == 0 {
		api.RespondError(w, &api.ValidationError{Field: "item_ids", Message: "item_ids is required"})
		return
	}

	completed, err := h.service.BulkCompleteItems(r.Context(), user, req.ItemIDs)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, map[string]any{"completed": completed})
}

func (h *ListHandler) ArchiveList(w http.ResponseWriter, r *http.Request) {
	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	if err := h.service.SetListArchived(r.Context(), user, id, true); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (h *ListHandler) UnarchiveList(w http.ResponseWriter, r *http.Request) {
	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	if err := h.service.SetListArchived(r.Context(), user, id, false); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (h *ListHandler) ClaimItem(w http.ResponseWriter, r *http.Request) {
	itemID, err := parseUUIDParam(r, "item_id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	listID, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if err := h.service.ClaimItem(r.Context(), user, listID, itemID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (h *ListHandler) UnclaimItem(w http.ResponseWriter, r *http.Request) {
	itemID, err := parseUUIDParam(r, "item_id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	listID, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if err := h.service.UnclaimItem(r.Context(), user, listID, itemID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
