package handlers

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/notifcopy"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/mitlist-app/mitlist/pkg/parsing"
)

// RecipeHandler exposes recipe and collection endpoints.
type RecipeHandler struct {
	service   *services.RecipeService
	scrapeSvc *services.RecipeScrapingService
	clipCache *services.RecipeClipCache
	listSvc   *services.ListService
	cooks     *services.RecipeCookService
}

// NewRecipeHandler creates a new RecipeHandler.
func NewRecipeHandler(service *services.RecipeService, scrapeSvc *services.RecipeScrapingService, listSvc ...*services.ListService) *RecipeHandler {
	h := &RecipeHandler{service: service, scrapeSvc: scrapeSvc, clipCache: services.NewRecipeClipCache(6*time.Hour, 500)}
	if len(listSvc) > 0 {
		h.listSvc = listSvc[0]
	}
	return h
}

// SetCookService injects the cooked history (plans/064). Without it the
// cook routes are not registered and recipe reads carry no cook counts,
// as on a server from before them. Call it before RegisterRoutes.
func (h *RecipeHandler) SetCookService(svc *services.RecipeCookService) {
	h.cooks = svc
}

// A recipe holds so many ingredients and steps at most. No cookbook's recipe
// comes near; without a limit one request could put thousands of lines on a
// shopping list (add-to-list).
const (
	maxRecipeIngredients = 400
	maxRecipeSteps       = 300
)

func recipeFits(ingredients, steps int) error {
	if ingredients > maxRecipeIngredients {
		return &api.ValidationError{Field: "ingredients", Message: fmt.Sprintf("a recipe has at most %d ingredients", maxRecipeIngredients)}
	}
	if steps > maxRecipeSteps {
		return &api.ValidationError{Field: "steps", Message: fmt.Sprintf("a recipe has at most %d steps", maxRecipeSteps)}
	}
	return nil
}

func lenOf[T any](rows *[]T) int {
	if rows == nil {
		return 0
	}
	return len(*rows)
}

// A person imports a few links in a row; each one has this server fetch a
// page, and may start a browser for it. So many a person may ask for.
const (
	clipBurst  = 30
	clipRefill = 3.0 / 60.0 // per second: 3 a minute
)

func (h *RecipeHandler) RegisterRoutes(r chi.Router) {
	r.Post("/recipes", middleware.Hasty(h.CreateRecipe))
	r.Get("/recipes", h.ListRecipes)
	r.Get("/recipes/tags", h.ListRecipeTags)
	r.Get("/recipes/{id}", h.GetRecipe)
	r.Patch("/recipes/{id}", middleware.Hasty(h.UpdateRecipe))
	r.Delete("/recipes/{id}", middleware.Hasty(h.DeleteRecipe))
	r.Post("/recipes/{id}/share", middleware.Hasty(h.ShareRecipe))
	r.Post("/recipes/{id}/share-link", middleware.Hasty(h.CreateShareLink))
	r.Delete("/recipes/{id}/share-link", middleware.Hasty(h.RevokeShareLink))
	r.Post("/shared-recipes/{token}/save", middleware.Hasty(h.SaveSharedRecipe))
	r.Get("/recipes/{id}/ingredients", h.GetRecipeIngredients)
	r.Get("/recipes/{id}/steps", h.GetRecipeSteps)
	r.Post("/recipes/{id}/add-to-list", middleware.Hasty(h.AddToList))
	r.Post("/recipes/{id}/add-missing-to-list", middleware.Hasty(h.AddMissingToList))
	r.Post("/recipes/clip", h.ClipRecipe)
	if h.cooks != nil {
		r.Get("/recipes/cooks", h.ListCooks)
		r.Post("/recipes/{id}/cooks", middleware.Hasty(h.RecordCook))
		r.Delete("/recipes/{id}/cooks/{cook_id}", middleware.Hasty(h.UndoCook))
	}

	r.Post("/collections", middleware.Hasty(h.CreateCollection))
	r.Get("/collections", h.ListCollections)
	r.Get("/collections/{id}", h.GetCollection)
	r.Patch("/collections/{id}", middleware.Hasty(h.UpdateCollection))
	r.Delete("/collections/{id}", middleware.Hasty(h.DeleteCollection))
	r.Get("/collections/{id}/recipes", h.GetCollectionRecipes)
	r.Post("/collections/{id}/recipes", middleware.Hasty(h.AddToCollection))
	r.Delete("/collections/{id}/recipes/{recipe_id}", middleware.Hasty(h.RemoveFromCollection))
}

// ------------------------------------------------------------------
// Recipes
// ------------------------------------------------------------------

type createIngredientRequest struct {
	Name     string `json:"name"`
	Quantity string `json:"quantity"`
	Unit     string `json:"unit"`
	RawText  string `json:"raw_text"`
	Note     string `json:"note"`
	Section  string `json:"section"`
}

type createStepRequest struct {
	Name        string `json:"name"`
	Description string `json:"description"`
}

// ingredientModels and stepModels turn a request's content into rows, in
// the order sent; create and edit share them so both keep the same fields.
func ingredientModels(reqs []createIngredientRequest) []models.RecipeIngredient {
	out := make([]models.RecipeIngredient, 0, len(reqs))
	for _, ing := range reqs {
		out = append(out, models.RecipeIngredient{
			Name:     ing.Name,
			Quantity: ing.Quantity,
			Unit:     ing.Unit,
			RawText:  ing.RawText,
			Note:     ing.Note,
			Section:  ing.Section,
		})
	}
	return out
}

func stepModels(reqs []createStepRequest) []models.RecipeStep {
	out := make([]models.RecipeStep, 0, len(reqs))
	for _, step := range reqs {
		out = append(out, models.RecipeStep{Name: step.Name, Description: step.Description})
	}
	return out
}

// optionalGroupID reads a `group_id` query parameter. Absent is not an error —
// it just means "my own recipes only". A malformed one is, so a typo'd
// household never silently narrows the result to a personal library.
func optionalGroupID(r *http.Request) (*uuid.UUID, error) {
	raw := strings.TrimSpace(r.URL.Query().Get("group_id"))
	if raw == "" {
		return nil, nil
	}
	id, err := uuid.Parse(raw)
	if err != nil {
		return nil, &api.ValidationError{Field: "group_id", Message: "invalid UUID"}
	}
	return &id, nil
}

// queryTags reads repeated `?tag=` params, or one comma-separated `?tags=`.
func queryTags(r *http.Request) []string {
	out := make([]string, 0)
	for _, t := range r.URL.Query()["tag"] {
		if t = strings.TrimSpace(t); t != "" {
			out = append(out, strings.ToLower(t))
		}
	}
	for _, t := range strings.Split(r.URL.Query().Get("tags"), ",") {
		if t = strings.TrimSpace(t); t != "" {
			out = append(out, strings.ToLower(t))
		}
	}
	return out
}

type createRecipeRequest struct {
	// Visibility is "private" (default) or "household"; GroupID names the
	// household for the latter. Replaces the old server-wide is_public flag.
	GroupID          *uuid.UUID                `json:"group_id"`
	Visibility       string                    `json:"visibility"`
	Title            string                    `json:"title"`
	Description      string                    `json:"description"`
	DescriptionShort string                    `json:"description_short"`
	Author           string                    `json:"author"`
	RatingValue      float64                   `json:"rating_value"`
	RatingCount      int                       `json:"rating_count"`
	NutritionJSON    string                    `json:"nutrition_json"`
	VideoURL         string                    `json:"video_url"`
	EquipmentJSON    string                    `json:"equipment_json"`
	SourceURL        string                    `json:"source_url"`
	ImageURL         string                    `json:"image_url"`
	ImageOptions     []string                  `json:"image_options"`
	Tags             []string                  `json:"tags"`
	PrepTime         int                       `json:"prep_time"`
	CookTime         int                       `json:"cook_time"`
	TotalTime        int                       `json:"total_time"`
	Servings         int                       `json:"servings"`
	Ingredients      []createIngredientRequest `json:"ingredients,omitempty"`
	Steps            []createStepRequest       `json:"steps,omitempty"`
}

func (h *RecipeHandler) CreateRecipe(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	var req createRecipeRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}

	recipe := &models.Recipe{
		Title:            req.Title,
		Description:      req.Description,
		DescriptionShort: req.DescriptionShort,
		Author:           req.Author,
		RatingValue:      req.RatingValue,
		RatingCount:      req.RatingCount,
		NutritionJSON:    req.NutritionJSON,
		VideoURL:         req.VideoURL,
		EquipmentJSON:    req.EquipmentJSON,
		SourceURL:        req.SourceURL,
		ImageURL:         req.ImageURL,
		ImageOptions:     req.ImageOptions,
		Tags:             req.Tags,
		PrepTime:         req.PrepTime,
		CookTime:         req.CookTime,
		TotalTime:        req.TotalTime,
		Servings:         req.Servings,
		GroupID:          req.GroupID,
		Visibility:       req.Visibility,
	}

	if err := recipeFits(len(req.Ingredients), len(req.Steps)); err != nil {
		api.RespondError(w, err)
		return
	}
	if err := h.service.CreateRecipeWithContent(r.Context(), userID, recipe, ingredientModels(req.Ingredients), stepModels(req.Steps)); err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusCreated, recipe)
}

func (h *RecipeHandler) ListRecipes(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	groupID, err := optionalGroupID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	limit, offset := parsePagination(r)
	read := func(ctx context.Context) ([]models.Recipe, error) {
		return h.service.ListRecipes(ctx, userID, repositories.RecipeFilter{
			GroupID: groupID,
			Tags:    queryTags(r),
			Search:  r.URL.Query().Get("q"),
			Limit:   limit,
			Offset:  offset,
		})
	}
	var recipes []models.Recipe
	if h.cooks != nil && groupID != nil {
		recipes, err = h.cooks.AddStats(r.Context(), *groupID, read)
	} else {
		recipes, err = read(r.Context())
	}
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, recipes)
}

// ListRecipeTags backs the tag filter bar. Counts cover everything the caller
// can see, not just the page they have loaded.
func (h *RecipeHandler) ListRecipeTags(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	groupID, err := optionalGroupID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	limit, _ := parsePagination(r)
	tags, err := h.service.ListTags(r.Context(), userID, groupID, limit)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, tags)
}

func (h *RecipeHandler) GetRecipe(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	read := func(ctx context.Context) (*models.Recipe, error) { return h.service.GetRecipe(ctx, userID, id) }
	var recipe *models.Recipe
	if h.cooks != nil {
		asked, badGroup := optionalGroupID(r)
		if badGroup != nil {
			api.RespondError(w, badGroup)
			return
		}
		recipe, err = h.cooks.AddRecipeStats(r.Context(), userID, id, asked, read)
	} else {
		recipe, err = read(r.Context())
	}
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, recipe)
}

type updateRecipeRequest struct {
	Title            *string  `json:"title,omitempty"`
	Description      *string  `json:"description,omitempty"`
	DescriptionShort *string  `json:"description_short,omitempty"`
	Author           *string  `json:"author,omitempty"`
	RatingValue      *float64 `json:"rating_value,omitempty"`
	RatingCount      *int     `json:"rating_count,omitempty"`
	NutritionJSON    *string  `json:"nutrition_json,omitempty"`
	VideoURL         *string  `json:"video_url,omitempty"`
	EquipmentJSON    *string  `json:"equipment_json,omitempty"`
	SourceURL        *string  `json:"source_url,omitempty"`
	ImageURL         *string  `json:"image_url,omitempty"`
	ImageOptions     []string `json:"image_options,omitempty"`
	Tags             []string `json:"tags,omitempty"`
	PrepTime         *int     `json:"prep_time,omitempty"`
	CookTime         *int     `json:"cook_time,omitempty"`
	TotalTime        *int     `json:"total_time,omitempty"`
	Servings         *int     `json:"servings,omitempty"`
	// Visibility and GroupID move a recipe between private and household.
	// Sending visibility "private" clears the group server-side.
	Visibility *string    `json:"visibility,omitempty"`
	GroupID    *uuid.UUID `json:"group_id,omitempty"`
	// Ingredients and Steps, when sent, replace the recipe's own (an empty
	// list clears them); left out, they stay as they are.
	Ingredients *[]createIngredientRequest `json:"ingredients,omitempty"`
	Steps       *[]createStepRequest       `json:"steps,omitempty"`
}

func (h *RecipeHandler) UpdateRecipe(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	var req updateRecipeRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}

	existing, err := h.service.GetRecipe(r.Context(), userID, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	if req.Title != nil {
		existing.Title = *req.Title
	}
	if req.Description != nil {
		existing.Description = *req.Description
	}
	if req.DescriptionShort != nil {
		existing.DescriptionShort = *req.DescriptionShort
	}
	if req.Author != nil {
		existing.Author = *req.Author
	}
	if req.RatingValue != nil {
		existing.RatingValue = *req.RatingValue
	}
	if req.RatingCount != nil {
		existing.RatingCount = *req.RatingCount
	}
	if req.NutritionJSON != nil {
		existing.NutritionJSON = *req.NutritionJSON
	}
	if req.VideoURL != nil {
		existing.VideoURL = *req.VideoURL
	}
	if req.EquipmentJSON != nil {
		existing.EquipmentJSON = *req.EquipmentJSON
	}
	if req.SourceURL != nil {
		existing.SourceURL = *req.SourceURL
	}
	if req.ImageURL != nil {
		existing.ImageURL = *req.ImageURL
	}
	if req.ImageOptions != nil {
		existing.ImageOptions = req.ImageOptions
	}
	if req.Tags != nil {
		existing.Tags = req.Tags
	}
	if req.PrepTime != nil {
		existing.PrepTime = *req.PrepTime
	}
	if req.CookTime != nil {
		existing.CookTime = *req.CookTime
	}
	if req.TotalTime != nil {
		existing.TotalTime = *req.TotalTime
	}
	if req.Servings != nil {
		existing.Servings = *req.Servings
	}
	if req.Visibility != nil {
		existing.Visibility = *req.Visibility
	}
	if req.GroupID != nil {
		existing.GroupID = req.GroupID
	}

	var ingredients *[]models.RecipeIngredient
	if req.Ingredients != nil {
		rows := ingredientModels(*req.Ingredients)
		ingredients = &rows
	}
	var steps *[]models.RecipeStep
	if req.Steps != nil {
		rows := stepModels(*req.Steps)
		steps = &rows
	}
	if err := recipeFits(lenOf(ingredients), lenOf(steps)); err != nil {
		api.RespondError(w, err)
		return
	}
	if err := h.service.UpdateRecipeWithContent(r.Context(), userID, existing, ingredients, steps); err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, existing)
}

func (h *RecipeHandler) DeleteRecipe(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	if err := h.service.DeleteRecipe(r.Context(), userID, id); err != nil {
		api.RespondError(w, err)
		return
	}

	w.WriteHeader(http.StatusNoContent)
}

type recipeShareRequest struct {
	SharedWithUserID uuid.UUID `json:"shared_with_user_id"`
	Permission       string    `json:"permission"`
}

func (h *RecipeHandler) ShareRecipe(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	var req recipeShareRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}

	if err := h.service.ShareRecipe(r.Context(), userID, id, req.SharedWithUserID, req.Permission); err != nil {
		api.RespondError(w, err)
		return
	}

	w.WriteHeader(http.StatusNoContent)
}

type addToListRequest struct {
	ListID        uuid.UUID   `json:"list_id"`
	Servings      *int        `json:"servings,omitempty"`
	IngredientIDs []uuid.UUID `json:"ingredient_ids,omitempty"`
}

func (h *RecipeHandler) AddToList(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	if h.listSvc == nil {
		api.RespondError(w, &api.ValidationError{Message: "list integration is not configured"})
		return
	}
	recipeID, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	var req addToListRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	if req.ListID == uuid.Nil {
		api.RespondError(w, &api.ValidationError{Field: "list_id", Message: "list_id is required"})
		return
	}
	if req.Servings != nil && (*req.Servings <= 0 || *req.Servings > 1000) {
		api.RespondError(w, &api.ValidationError{Field: "servings", Message: "servings must be between 1 and 1000"})
		return
	}

	ctx := services.WithMembershipMemo(r.Context())
	recipe, ingredients, err := h.recipeForList(ctx, user, recipeID, func(ctx context.Context) error {
		// Adding to the list asks for it again, and answers for it.
		_, _ = h.listSvc.GetList(ctx, user, req.ListID)
		return nil
	})
	if err != nil {
		api.RespondError(w, err)
		return
	}

	// Filter to selected ingredients if specified
	selected := ingredients
	if len(req.IngredientIDs) > 0 {
		idSet := make(map[uuid.UUID]struct{}, len(req.IngredientIDs))
		for _, id := range req.IngredientIDs {
			idSet[id] = struct{}{}
		}
		selected = make([]models.RecipeIngredient, 0, len(req.IngredientIDs))
		for _, ing := range ingredients {
			if _, ok := idSet[ing.ID]; ok {
				selected = append(selected, ing)
			}
		}
	}

	// Calculate scaling factor
	scale := 1.0
	if req.Servings != nil && recipe.Servings > 0 {
		scale = float64(*req.Servings) / float64(recipe.Servings)
	}

	batchInputs := make([]services.ListItemAmountInput, 0, len(selected))
	note := recipeListNote(user, recipe.Title)
	for _, ing := range selected {
		qty := parseIngredientAmount(ing.Quantity) * scale
		if qty <= 0 {
			qty = 1 * scale
		}
		input := services.ListItemAmountInput{
			Name:   ing.Name,
			Amount: qty,
			Unit:   ing.Unit,
			Note:   note,
		}
		batchInputs = append(batchInputs, input)
	}
	added, err := h.listSvc.AddItemsBatch(ctx, user, req.ListID, batchInputs)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, map[string]any{"added": added})
}

type addMissingToListRequest struct {
	ListID uuid.UUID `json:"list_id"`
}

func (h *RecipeHandler) AddMissingToList(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	if h.listSvc == nil {
		api.RespondError(w, &api.ValidationError{Message: "list integration is not configured"})
		return
	}
	recipeID, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	var req addMissingToListRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	if req.ListID == uuid.Nil {
		api.RespondError(w, &api.ValidationError{Field: "list_id", Message: "list_id is required"})
		return
	}

	// The list's items too, for what is already on it.
	ctx := services.WithMembershipMemo(r.Context())
	var existingItems []models.ListItem
	recipe, ingredients, err := h.recipeForList(ctx, user, recipeID, func(ctx context.Context) (err error) {
		existingItems, err = h.listSvc.ListItems(ctx, user, req.ListID, 0, 0)
		return err
	})
	if err != nil {
		api.RespondError(w, err)
		return
	}

	// Only rows still waiting to be bought count as present. A checked row was
	// bought last time; AddItemsBatch restores it with the recipe's amount.
	existingNames := make(map[string]struct{}, len(existingItems))
	for _, item := range existingItems {
		if item.Checked {
			continue
		}
		existingNames[normalizeName(item.Name)] = struct{}{}
	}

	skipped := make([]string, 0)
	batchInputs := make([]services.ListItemAmountInput, 0)
	note := recipeListNote(user, recipe.Title)
	for _, ing := range ingredients {
		if _, exists := existingNames[normalizeName(ing.Name)]; exists {
			skipped = append(skipped, ing.Name)
			continue
		}
		qty := parseIngredientAmount(ing.Quantity)
		if qty <= 0 {
			qty = 1
		}
		input := services.ListItemAmountInput{
			Name:   ing.Name,
			Amount: qty,
			Unit:   ing.Unit,
			Note:   note,
		}
		batchInputs = append(batchInputs, input)
	}
	var added []models.ListItem
	if len(batchInputs) > 0 {
		added, err = h.listSvc.AddItemsBatch(ctx, user, req.ListID, batchInputs)
		if err != nil {
			api.RespondError(w, err)
			return
		}
	}
	api.RespondJSON(w, http.StatusOK, map[string]any{"added": added, "skipped": skipped})
}

// recipeForList reads a recipe user may open and its ingredients, and runs
// theList, what its list needs read, beside them.
func (h *RecipeHandler) recipeForList(ctx context.Context, user *models.User, recipeID uuid.UUID, theList func(context.Context) error) (recipe *models.Recipe, ingredients []models.RecipeIngredient, err error) {
	err = trip.Together(ctx, func(ctx context.Context) (err error) {
		recipe, err = h.service.GetRecipe(ctx, user.ID, recipeID)
		return err
	}, func(ctx context.Context) (err error) {
		ingredients, err = h.service.ListIngredientsForRecipe(ctx, user.ID, recipeID)
		return err
	}, theList)
	return recipe, ingredients, err
}

// recipeListNote is the note on list items added from a recipe, in the
// adder's language, as the app writes it.
func recipeListNote(user *models.User, title string) string {
	language := ""
	if user.Language != nil {
		language = *user.Language
	}
	return notifcopy.RecipeListNote(language, title)
}

func normalizeName(name string) string {
	return strings.Join(strings.Fields(strings.ToLower(name)), " ")
}

func parseIngredientAmount(raw string) float64 {
	return parsing.ParseIngredientAmount(raw)
}

type recipeClipRequest struct {
	URL string `json:"url"`
	// Text is a recipe written out (a caption, a video description, a
	// pasted message), read instead of fetching URL; URL is then its source.
	Text string `json:"text,omitempty"`
}

// maxClipTextBytes bounds a pasted recipe: a long YouTube description is
// about 5,000 characters.
const maxClipTextBytes = 20000

// videoWithoutRecipeResponse answers a video whose post has no recipe
// text: the app saves the link with what is known of the video.
type videoWithoutRecipeResponse struct {
	Error   string                      `json:"error"`
	Message string                      `json:"message"`
	Clip    services.RecipeClipResponse `json:"clip"`
}

func (h *RecipeHandler) GetRecipeIngredients(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	ingredients, err := h.service.ListIngredientsForRecipe(r.Context(), userID, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, ingredients)
}

func (h *RecipeHandler) GetRecipeSteps(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	steps, err := h.service.ListStepsForRecipe(r.Context(), userID, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, steps)
}

func (h *RecipeHandler) ClipRecipe(w http.ResponseWriter, r *http.Request) {
	_ = RequireUser(w, r) // authentication only; clip data is not user-specific

	if h.scrapeSvc == nil {
		api.RespondError(w, &api.ValidationError{Field: "url", Message: "recipe scraping is not configured"})
		return
	}

	var req recipeClipRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	if strings.TrimSpace(req.Text) != "" {
		if len(req.Text) > maxClipTextBytes {
			api.RespondError(w, &api.ValidationError{Field: "text", Message: "text is too long"})
			return
		}
		clip, err := services.ParseRecipeText(req.Text)
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "text", Message: "no recipe found in this text"})
			return
		}
		clip.SourceURL = strings.TrimSpace(req.URL)
		api.RespondJSON(w, http.StatusOK, clip)
		return
	}
	if req.URL == "" {
		api.RespondError(w, &api.ValidationError{Field: "url", Message: "url is required"})
		return
	}

	if !middleware.CheckLimit("ratelimit:clip:user:"+middleware.UserIDFromContext(r.Context()), clipBurst, clipRefill) {
		w.Header().Set("Retry-After", "20")
		api.RespondJSON(w, http.StatusTooManyRequests, map[string]string{"error": "rate limit exceeded"})
		return
	}
	clip, err := h.clipCache.Clip(r.Context(), req.URL, h.scrapeSvc.ScrapeRecipe)
	var noRecipe *services.VideoWithoutRecipeError
	if errors.As(err, &noRecipe) {
		api.RespondJSON(w, http.StatusUnprocessableEntity, videoWithoutRecipeResponse{
			Error:   "video_without_recipe",
			Message: "This video has no recipe text. The link can still be saved.",
			Clip:    noRecipe.Clip,
		})
		return
	}
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "url", Message: err.Error()})
		return
	}

	api.RespondJSON(w, http.StatusOK, clip)
}

// ------------------------------------------------------------------
// Collections
// ------------------------------------------------------------------

type createCollectionRequest struct {
	Name string `json:"name"`
	// GroupID shares the cookbook with a household; omit it to keep it personal.
	GroupID *uuid.UUID `json:"group_id,omitempty"`
}

func (h *RecipeHandler) CreateCollection(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	var req createCollectionRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}

	collection := &models.Collection{
		Name:    req.Name,
		GroupID: req.GroupID,
	}

	if err := h.service.CreateCollection(r.Context(), userID, collection); err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusCreated, collection)
}

func (h *RecipeHandler) ListCollections(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	groupID, err := optionalGroupID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	limit, offset := parsePagination(r)
	collections, err := h.service.ListCollections(r.Context(), userID, groupID, limit, offset)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, collections)
}

func (h *RecipeHandler) GetCollection(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	collection, err := h.service.GetCollection(r.Context(), userID, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, collection)
}

// GetCollectionRecipes returns the recipes belonging to a collection.
func (h *RecipeHandler) GetCollectionRecipes(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	limit, offset := parsePagination(r)
	recipes, err := h.service.ListCollectionRecipes(r.Context(), userID, id, limit, offset)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, recipes)
}

type updateCollectionRequest struct {
	Name *string `json:"name,omitempty"`
	// GroupID shares the cookbook with a household. Shared is an explicit
	// state, so unsharing needs its own flag rather than a null group_id,
	// which JSON cannot distinguish from "unchanged".
	GroupID     *uuid.UUID `json:"group_id,omitempty"`
	MakePrivate bool       `json:"make_private,omitempty"`
}

func (h *RecipeHandler) UpdateCollection(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	var req updateCollectionRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}

	collection, err := h.service.UpdateCollection(r.Context(), userID, id, func(c *models.Collection) {
		if req.Name != nil {
			c.Name = *req.Name
		}
		if req.MakePrivate {
			c.GroupID = nil
		} else if req.GroupID != nil {
			c.GroupID = req.GroupID
		}
	})
	if err != nil {
		api.RespondError(w, err)
		return
	}

	api.RespondJSON(w, http.StatusOK, collection)
}

func (h *RecipeHandler) DeleteCollection(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	if err := h.service.DeleteCollection(r.Context(), userID, id); err != nil {
		api.RespondError(w, err)
		return
	}

	w.WriteHeader(http.StatusNoContent)
}

type addToCollectionRequest struct {
	RecipeID uuid.UUID `json:"recipe_id"`
}

func (h *RecipeHandler) AddToCollection(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	collectionID, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	var req addToCollectionRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}

	if err := h.service.AddToCollection(r.Context(), userID, collectionID, req.RecipeID); err != nil {
		api.RespondError(w, err)
		return
	}

	w.WriteHeader(http.StatusNoContent)
}

func (h *RecipeHandler) RemoveFromCollection(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	collectionID, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	recipeID, err := parseUUIDParam(r, "recipe_id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	if err := h.service.RemoveFromCollection(r.Context(), userID, collectionID, recipeID); err != nil {
		api.RespondError(w, err)
		return
	}

	w.WriteHeader(http.StatusNoContent)
}

// ------------------------------------------------------------------
// Cooked history (plans/064)
// ------------------------------------------------------------------

type recordCookRequest struct {
	ID         uuid.UUID  `json:"id"`
	GroupID    uuid.UUID  `json:"group_id"`
	CookedAt   *time.Time `json:"cooked_at"`
	Servings   *int       `json:"servings"`
	MealPlanID *uuid.UUID `json:"meal_plan_id"`
}

// RecordCook stores one cook of a recipe: 201 when new, 200 with the cook
// already stored when the same id (an outbox replay) or a planned meal
// already cooked comes again.
func (h *RecipeHandler) RecordCook(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	recipeID, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	var req recordCookRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	cook, created, err := h.cooks.Record(r.Context(), userID, recipeID, services.RecordCook{
		ID:         req.ID,
		GroupID:    req.GroupID,
		CookedAt:   req.CookedAt,
		Servings:   req.Servings,
		MealPlanID: req.MealPlanID,
	})
	if err != nil {
		api.RespondError(w, err)
		return
	}
	status := http.StatusOK
	if created {
		status = http.StatusCreated
	}
	api.RespondJSON(w, status, cook)
}

// UndoCook removes one cook, as the Undo after recording it does.
func (h *RecipeHandler) UndoCook(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	recipeID, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	cookID, err := parseUUIDParam(r, "cook_id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if err := h.cooks.Undo(r.Context(), userID, recipeID, cookID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// ListCooks returns the household's cooks since ?since (RFC 3339; a year
// back when left out), newest first, of the recipes the caller can open.
func (h *RecipeHandler) ListCooks(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	groupID, err := optionalGroupID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if groupID == nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "is required"})
		return
	}
	var since *time.Time
	if raw := strings.TrimSpace(r.URL.Query().Get("since")); raw != "" {
		t, err := time.Parse(time.RFC3339, raw)
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "since", Message: "must be an RFC 3339 time"})
			return
		}
		since = &t
	}
	cooks, err := h.cooks.List(r.Context(), userID, *groupID, since)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, cooks)
}
