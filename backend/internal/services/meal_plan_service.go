package services

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/replay"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/mitlist-app/mitlist/pkg/parsing"
)

// MealPlanService implements business logic for meal plans.
type MealPlanService struct {
	mealPlanRepo     repositories.MealPlanRepoIface
	groupRepo        repositories.GroupRepo
	recipeRepo       repositories.RecipeRepoIface
	listRepo         repositories.ListRepo
	resolveCanonical CanonicalNameResolver
	dispatcher       NotificationDispatcher
	hub              *sse.Hub
}

// SetHub injects the SSE hub for household meal-plan changes.
func (s *MealPlanService) SetHub(h *sse.Hub) { s.hub = h }

// SetCanonicalNameResolver enables immediate grocery linking for ingredients
// generated into a shopping list.
func (s *MealPlanService) SetCanonicalNameResolver(resolve CanonicalNameResolver) {
	s.resolveCanonical = resolve
}

// SetDispatcher enables preference-aware in-app, push, and email notifications.
func (s *MealPlanService) SetDispatcher(dispatcher NotificationDispatcher) {
	s.dispatcher = dispatcher
}

func (s *MealPlanService) notifyChanged(ctx context.Context, userID uuid.UUID, mp *models.MealPlan) {
	if s.dispatcher == nil {
		return
	}
	changed := *mp
	tellAfter(ctx, userID, func(ctx context.Context) { s.tellChanged(ctx, userID, &changed) })
}

func (s *MealPlanService) tellChanged(ctx context.Context, userID uuid.UUID, mp *models.MealPlan) {
	payload := models.NotificationPayload{
		Screen:     models.ScreenMealPlan,
		EntityType: models.EntityTypeMealPlan,
		ID:         mp.ID.String(),
		GroupID:    mp.GroupID.String(),
	}
	actorName := "A household member"
	if profiles, err := s.groupRepo.ListMemberProfilesByGroup(ctx, mp.GroupID); err == nil {
		for _, profile := range profiles {
			if profile.UserID == userID && strings.TrimSpace(profile.DisplayName) != "" {
				actorName = profile.DisplayName
				break
			}
		}
	}
	householdName := "your household"
	if group, err := s.groupRepo.GetGroupByID(ctx, mp.GroupID); err == nil && strings.TrimSpace(group.Name) != "" {
		householdName = group.Name
	}
	payload.ActorName = actorName
	payload.EntityName = "Meal plan"
	// The recipe name is what the household digest lists when several changes
	// are batched into one notification ("Pasta, Curry, Tacos"). Every member
	// gets this, so it names only a recipe shared with the household.
	// Leftovers and eating out name no dish of their own.
	if id := mp.CookedRecipeID(); id != nil {
		if recipe, err := s.recipeRepo.GetRecipeByID(ctx, *id); err == nil && recipe.SharedWithHousehold() && *recipe.GroupID == mp.GroupID {
			payload.ItemName = strings.TrimSpace(recipe.Title)
		}
	}
	payload.Copy = models.NewNotificationCopy(models.NotificationTemplateMealPlanChanged, map[string]string{
		"actor_name": actorName,
		"group_name": householdName,
	})
	_ = s.dispatcher.DispatchToGroup(
		ctx,
		mp.GroupID,
		userID,
		models.NotificationTypeMealPlanChanged,
		"Meal plan updated",
		actorName+" updated the meal plan in "+householdName+".",
		payload,
	)
}

// NewMealPlanService creates a new MealPlanService.
func NewMealPlanService(mealPlanRepo repositories.MealPlanRepoIface, groupRepo repositories.GroupRepo, recipeRepo repositories.RecipeRepoIface, listRepo repositories.ListRepo) *MealPlanService {
	return &MealPlanService{mealPlanRepo: mealPlanRepo, groupRepo: groupRepo, recipeRepo: recipeRepo, listRepo: listRepo}
}

func (s *MealPlanService) requireMembership(ctx context.Context, userID, groupID uuid.UUID) error {
	// Previously swallowed all repo errors; now uses canonical fail-closed helper
	// (authorized behavior change per reviewer ruling).
	return requireGroupMember(ctx, s.groupRepo, groupID, userID)
}

// readableRecipe returns the recipe when userID may open it, by the same rule
// as GET /recipes/{id}: a recipe you can see is one you can plan.
func (s *MealPlanService) readableRecipe(ctx context.Context, userID, recipeID uuid.UUID) (*models.Recipe, error) {
	recipe, err := s.recipeRepo.GetRecipeByID(ctx, recipeID)
	if err != nil {
		if err.Error() == "recipe not found" {
			// Deleted by its owner, or never there: the plan has nothing to cook.
			return nil, &api.NotFoundError{Resource: "recipe", ID: recipeID.String()}
		}
		return nil, err
	}
	if err := canReadRecipe(ctx, s.groupRepo, s.recipeRepo, userID, recipe); err != nil {
		return nil, err
	}
	return recipe, nil
}

// CreateMealPlan creates a new meal plan.
func (s *MealPlanService) CreateMealPlan(ctx context.Context, user *models.User, mp *models.MealPlan) error {
	if err := s.createMealPlanAhead(ctx, user, mp); !errors.Is(err, trip.ErrWaits) {
		return err
	}
	if err := s.requireMembership(ctx, user.ID, mp.GroupID); err != nil {
		return err
	}
	if err := validateMealEntry(mp); err != nil {
		return err
	}
	if mp.RecipeID != nil {
		if _, err := s.readableRecipe(ctx, user.ID, *mp.RecipeID); err != nil {
			return err
		}
	}
	mealDefaults(mp)
	if done, err := createOnce(ctx, "meal plan", &mp.ID, func(id uuid.UUID) error {
		made, err := s.mealPlanRepo.GetMealPlanByID(ctx, id)
		if err == nil {
			*mp = *made
			publishDomainEvent(s.hub, "meal_plan:created", mp.GroupID, map[string]string{"meal_plan_id": mp.ID.String()})
		}
		return err
	}); done || err != nil {
		return err
	}
	if err := s.validatePlan(ctx, mp); err != nil {
		return err
	}
	mp.CreatedBy = &user.ID
	if err := s.mealPlanRepo.CreateMealPlan(ctx, mp); err != nil {
		return err
	}
	s.tell(ctx, "meal_plan:created", user, mp)
	return nil
}

func mealDefaults(mp *models.MealPlan) {
	if mp.Slot == "" {
		mp.Slot = "dinner"
	}
	if mp.Servings == 0 {
		mp.Servings = 1
	}
}

// createMealPlanAhead makes a meal in one round trip where nothing about it
// has to be looked up first (trip.ErrWaits).
func (s *MealPlanService) createMealPlanAhead(ctx context.Context, user *models.User, mp *models.MealPlan) error {
	meal := *mp
	meal.CreatedBy = &user.ID
	if meal.ID = replay.Next(ctx, "meal plan"); meal.ID == uuid.Nil || validateMealEntry(&meal) != nil {
		return trip.ErrWaits
	}
	if mealDefaults(&meal); checkServings(meal.Servings) != nil {
		return trip.ErrWaits
	}
	if err := s.mealPlanRepo.CreateMealPlanAhead(ctx, user.ID, &meal); err != nil {
		return err
	}
	*mp = meal
	s.tell(ctx, "meal_plan:created", user, mp)
	return nil
}

// tell says what user did to a meal.
func (s *MealPlanService) tell(ctx context.Context, event string, user *models.User, mp *models.MealPlan) {
	publishDomainEvent(s.hub, event, mp.GroupID, map[string]string{"meal_plan_id": mp.ID.String()})
	s.notifyChanged(ctx, user.ID, mp)
}

// PatchMealPlan makes an edit of a meal and answers with it.
func (s *MealPlanService) PatchMealPlan(ctx context.Context, user *models.User, id uuid.UUID, patch models.MealPlanPatch) (*models.MealPlan, error) {
	// What the edit sets is checked by itself, on a meal that is fine.
	alone := models.MealPlan{Kind: models.MealKindLeftovers, Servings: 1}
	patch.Apply(&alone)
	if validateMealEntry(&alone) == nil && checkServings(alone.Servings) == nil {
		checked := patch
		if patch.Kind != nil {
			checked.Kind, checked.RecipeID = &alone.Kind, alone.RecipeID
		}
		if checked.Note = alone.Note; checked.Note == nil && patch.Note != nil {
			checked.Note = new(string) // nothing but spaces: no note
		}
		mp, err := s.mealPlanRepo.UpdateMealPlanAhead(ctx, user.ID, id, checked)
		if err == nil {
			s.tell(ctx, "meal_plan:updated", user, mp)
		}
		if !errors.Is(err, trip.ErrWaits) {
			return mp, err
		}
	}
	mp, err := s.GetMealPlan(ctx, user, id)
	if err != nil {
		return nil, err
	}
	patch.Apply(mp)
	return mp, s.UpdateMealPlan(ctx, user, mp)
}

// validatePlan refuses a plan that serves nobody or is cooked by someone
// outside its household: the shopping list scales by servings, and a cook is
// the member whose turn the plan is.
// maxPlanServings is the most people one planned meal (or one recipe added to
// a list) serves: a large party, far inside the INTEGER column.
const maxPlanServings = 1000

// validateMealEntry checks a meal's kind against its recipe and note: a
// recipe meal names its recipe, eating out names none, leftovers may name
// the recipe they reuse. A blank note is no note.
func validateMealEntry(mp *models.MealPlan) error {
	switch mp.Kind {
	case "", models.MealKindRecipe:
		mp.Kind = models.MealKindRecipe
		if mp.RecipeID == nil || *mp.RecipeID == uuid.Nil {
			return &api.ValidationError{Field: "recipe_id", Message: "a recipe meal needs a recipe"}
		}
	case models.MealKindLeftovers:
		if mp.RecipeID != nil && *mp.RecipeID == uuid.Nil {
			mp.RecipeID = nil
		}
	case models.MealKindOut:
		if mp.RecipeID != nil && *mp.RecipeID != uuid.Nil {
			return &api.ValidationError{Field: "recipe_id", Message: "eating out has no recipe"}
		}
		mp.RecipeID = nil
	default:
		return &api.ValidationError{Field: "kind", Message: "kind must be recipe, leftovers or out"}
	}
	if mp.Note != nil {
		note := strings.TrimSpace(*mp.Note)
		if utf8.RuneCountInString(note) > models.MaxMealNoteLength {
			return &api.ValidationError{Field: "note", Message: fmt.Sprintf("note must be at most %d characters", models.MaxMealNoteLength)}
		}
		mp.Note = &note
		if note == "" {
			mp.Note = nil
		}
	}
	return nil
}

func checkServings(n int) error {
	if n <= 0 || n > maxPlanServings {
		return &api.ValidationError{Field: "servings", Message: fmt.Sprintf("servings must be between 1 and %d", maxPlanServings)}
	}
	return nil
}

func (s *MealPlanService) validatePlan(ctx context.Context, mp *models.MealPlan) error {
	if err := checkServings(mp.Servings); err != nil {
		return err
	}
	if mp.CookUserID != nil {
		cook, err := memberNamed(ctx, s.groupRepo, mp.GroupID, *mp.CookUserID)
		if err != nil {
			var denied *api.PermissionDeniedError
			if errors.As(err, &denied) {
				return &api.ValidationError{Field: "cook_user_id", Message: "the cook must be a member of the household"}
			}
			return err
		}
		mp.CookUserID = &cook
	}
	return nil
}

// GetMealPlan returns a meal plan if the user is a member of the group.
func (s *MealPlanService) GetMealPlan(ctx context.Context, user *models.User, mealPlanID uuid.UUID) (*models.MealPlan, error) {
	mp, err := s.mealPlanRepo.GetMealPlanByID(ctx, mealPlanID)
	if err != nil {
		if err.Error() == "meal plan not found" {
			return nil, api.ErrNotFound
		}
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, mp.GroupID); err != nil {
		return nil, err
	}
	return mp, nil
}

// ListMealPlans returns meal plans for a group in a date range.
func (s *MealPlanService) ListMealPlans(ctx context.Context, user *models.User, groupID uuid.UUID, from, to time.Time) ([]models.MealPlan, error) {
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	return s.listMealPlansForMember(ctx, groupID, from, to)
}

// listMealPlansForMember is for composite services that have already proved
// membership in groupID.
func (s *MealPlanService) listMealPlansForMember(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.MealPlan, error) {
	return s.mealPlanRepo.ListMealPlansByGroup(ctx, groupID, from, to)
}

// UpdateMealPlan updates a meal plan. A plan is the household's, so any member
// may move it or change its servings; only choosing a different recipe asks
// whether the caller can open that recipe.
func (s *MealPlanService) UpdateMealPlan(ctx context.Context, user *models.User, mp *models.MealPlan) error {
	existing, err := s.mealPlanRepo.GetMealPlanByID(ctx, mp.ID)
	if err != nil {
		if err.Error() == "meal plan not found" {
			return api.ErrNotFound
		}
		return err
	}
	if err := s.requireMembership(ctx, user.ID, existing.GroupID); err != nil {
		return err
	}
	if mp.GroupID != existing.GroupID {
		return &api.ValidationError{Field: "group_id", Message: "group cannot be changed"}
	}
	if err := validateMealEntry(mp); err != nil {
		return err
	}
	if mp.RecipeID != nil && (existing.RecipeID == nil || *mp.RecipeID != *existing.RecipeID) {
		if _, err := s.readableRecipe(ctx, user.ID, *mp.RecipeID); err != nil {
			return err
		}
	}
	if err := s.validatePlan(ctx, mp); err != nil {
		return err
	}
	if err := s.mealPlanRepo.UpdateMealPlan(ctx, mp); err != nil {
		return err
	}
	publishDomainEvent(s.hub, "meal_plan:updated", existing.GroupID, map[string]string{"meal_plan_id": mp.ID.String()})
	s.notifyChanged(ctx, user.ID, mp)
	return nil
}

// DeleteMealPlan removes a meal plan.
func (s *MealPlanService) DeleteMealPlan(ctx context.Context, user *models.User, mealPlanID uuid.UUID) error {
	mp, err := s.mealPlanRepo.DeleteMealPlanAhead(ctx, user.ID, mealPlanID)
	if err == nil {
		s.tell(ctx, "meal_plan:deleted", user, mp)
	}
	if !errors.Is(err, trip.ErrWaits) {
		return err
	}
	mp, err = s.mealPlanRepo.GetMealPlanByID(ctx, mealPlanID)
	if err != nil {
		if err.Error() == "meal plan not found" {
			return api.ErrNotFound
		}
		return err
	}
	if err := s.requireMembership(ctx, user.ID, mp.GroupID); err != nil {
		return err
	}
	if err := s.mealPlanRepo.DeleteMealPlan(ctx, mealPlanID); err != nil {
		return err
	}
	publishDomainEvent(s.hub, "meal_plan:deleted", mp.GroupID, map[string]string{"meal_plan_id": mp.ID.String()})
	s.notifyChanged(ctx, user.ID, mp)
	return nil
}

// GenerateShoppingList creates a shopping list from meal plans in a date range.
// A recipe's ingredients are its content, so a plan whose recipe the caller
// cannot open adds nothing to their list; it does not stop the rest.
func (s *MealPlanService) GenerateShoppingList(ctx context.Context, user *models.User, groupID uuid.UUID, from, to time.Time, listID *uuid.UUID) (*models.List, []models.ListItem, error) {
	var (
		plans         []models.MealPlan
		recipes       map[uuid.UUID]*models.Recipe // those the caller may open
		ingredientsOf map[uuid.UUID][]models.RecipeIngredient
		targetList    *models.List
		existingItems []models.ListItem
		listErr       error
	)
	err := trip.Together(ctx, func(ctx context.Context) error {
		return s.requireMembership(ctx, user.ID, groupID)
	}, func(ctx context.Context) (err error) {
		if plans, err = s.mealPlanRepo.ListMealPlansByGroup(ctx, groupID, from, to); err != nil {
			return fmt.Errorf("failed to list meal plans: %w", err)
		}
		return nil
	}, func(ctx context.Context) (err error) {
		recipes, err = s.recipeRepo.GetReadableRecipesOfMeals(ctx, user.ID, groupID, from, to)
		return err
	}, func(ctx context.Context) (err error) {
		if ingredientsOf, err = s.recipeRepo.ListIngredientsOfMeals(ctx, groupID, from, to); err != nil {
			return fmt.Errorf("failed to list ingredients: %w", err)
		}
		return nil
	}, func(ctx context.Context) error {
		if listID != nil {
			targetList, listErr = s.listRepo.GetListByID(ctx, *listID)
		}
		return nil
	}, func(ctx context.Context) (err error) {
		if listID != nil {
			if existingItems, err = s.listRepo.ListItemsByList(ctx, *listID, 0, 0); err != nil {
				return fmt.Errorf("failed to list existing items: %w", err)
			}
		}
		return nil
	})
	if err != nil {
		return nil, nil, err
	}
	// Leftovers and eating out are not cooked: they add nothing to a list,
	// even leftovers that name the recipe they reuse.
	plans = models.RecipeMealsOnly(plans)
	if len(plans) == 0 {
		return nil, nil, &api.ValidationError{Message: "no meal plans in selected date range"}
	}

	// Collect all ingredients scaled by servings. Recipes spell the same
	// ingredient differently ("Onion", "onion "), so lines merge on a
	// normalised name and keep the first spelling seen.
	type ingredientKey struct {
		name string
		unit string
	}
	ingredientMap := make(map[ingredientKey]float64)
	displayNames := make(map[ingredientKey]ingredientKey)
	// The order ingredients are first met in (plan by plan, recipe order):
	// the order they join the list in.
	var keyOrder []ingredientKey
	// The planned meal each line is for (plans/072 threads): the first meal
	// that needs it, the one the shop has to be in for first.
	mealOf := make(map[ingredientKey]uuid.UUID)

	for _, plan := range plans {
		recipe, ok := recipes[*plan.RecipeID]
		if !ok || recipe == nil {
			continue
		}
		ingredients := ingredientsOf[*plan.RecipeID]

		scale := 1.0
		if recipe.Servings > 0 && plan.Servings > 0 {
			scale = float64(plan.Servings) / float64(recipe.Servings)
		}

		for _, ing := range ingredients {
			key := ingredientKey{name: normalizeItemName(ing.Name), unit: normalizeItemName(ing.Unit)}
			if _, seen := displayNames[key]; !seen {
				displayNames[key] = ingredientKey{name: strings.TrimSpace(ing.Name), unit: strings.TrimSpace(ing.Unit)}
				keyOrder = append(keyOrder, key)
				mealOf[key] = plan.ID
			}
			qty := parseIngredientAmount(ing.Quantity) * scale
			if qty <= 0 {
				qty = 1 * scale
			}
			ingredientMap[key] += qty
		}
	}

	if len(ingredientMap) == 0 {
		return nil, nil, &api.ValidationError{Message: "no ingredients found in meal plans"}
	}

	// Get or create the target list
	if listID != nil {
		if listErr != nil {
			return nil, nil, refusal(listErr, &api.NotFoundError{Resource: "list", ID: listID.String()})
		}
		if targetList.GroupID != groupID {
			return nil, nil, &api.PermissionDeniedError{Message: "list does not belong to this group"}
		}
	} else {
		targetList = &models.List{
			GroupID: groupID,
			Name:    fmt.Sprintf("Shopping %s", from.Format("2006-01-02")),
			Type:    "shopping",
		}
		if err := s.listRepo.CreateList(ctx, targetList); err != nil {
			return nil, nil, fmt.Errorf("failed to create list: %w", err)
		}
		publishDomainEvent(s.hub, "list:created", groupID, map[string]string{"list_id": targetList.ID.String()})
	}

	// Only rows still waiting to be bought count as "already there". A checked
	// row on a reused list was bought last time; it is restored instead.
	openNames := make(map[string]struct{}, len(existingItems))
	openCanonicalIDs := make(map[uuid.UUID]struct{}, len(existingItems))
	checkedByName := make(map[string]*models.ListItem, len(existingItems))
	for i := range existingItems {
		item := &existingItems[i]
		name := normalizeItemName(item.Name)
		if item.Checked {
			if _, ok := checkedByName[name]; !ok {
				checkedByName[name] = item
			}
			continue
		}
		openNames[name] = struct{}{}
		if item.CanonicalItemID != nil {
			openCanonicalIDs[*item.CanonicalItemID] = struct{}{}
		}
	}

	names := make([]string, len(keyOrder))
	for i, key := range keyOrder {
		names[i] = displayNames[key].name
	}
	links := s.resolveCanonical.all(ctx, groupID, names)

	// Add ingredients to list
	toCreate := make([]models.ListItem, 0, len(ingredientMap))
	restored := make([]models.ListItem, 0)
	for nth, key := range keyOrder {
		qty := ingredientMap[key]
		if _, exists := openNames[key.name]; exists {
			continue
		}
		if previous, ok := checkedByName[key.name]; ok {
			previous.Checked = false
			previous.Quantity = qty
			previous.Unit = displayNames[key].unit
			restored = append(restored, *previous)
			// Back on the list: the same ingredient in another unit is
			// already there, as for any open row.
			delete(checkedByName, key.name)
			openNames[key.name] = struct{}{}
			continue
		}
		mealID := mealOf[key]
		item := models.ListItem{
			ListID:        targetList.ID,
			Name:          displayNames[key].name,
			Quantity:      qty,
			Unit:          displayNames[key].unit,
			AddedBy:       &user.ID,
			Position:      -1, // after the list's last row
			ForMealPlanID: &mealID,
		}
		if item.CanonicalItemID = links[nth]; item.CanonicalItemID != nil {
			if _, exists := openCanonicalIDs[*item.CanonicalItemID]; exists {
				continue
			}
		}
		toCreate = append(toCreate, item)
	}
	writes := make([]func(context.Context) error, 0, len(restored)+1)
	for i := range restored {
		writes = append(writes, func(ctx context.Context) error {
			if err := s.listRepo.UpdateItem(ctx, &restored[i]); err != nil {
				return fmt.Errorf("failed to restore item: %w", err)
			}
			return nil
		})
	}
	if len(toCreate) > 0 {
		writes = append(writes, func(ctx context.Context) error {
			if err := s.listRepo.CreateItems(ctx, toCreate); err != nil {
				return fmt.Errorf("failed to create items: %w", err)
			}
			return nil
		})
	}
	if err := trip.Together(ctx, writes...); err != nil {
		return nil, nil, err
	}
	for _, item := range toCreate {
		publishListItemEvent(s.hub, "list:item_created", groupID, targetList.ID, item.ID)
	}
	for _, item := range restored {
		publishListItemEvent(s.hub, "list:item_updated", groupID, targetList.ID, item.ID)
	}
	createdItems := append(toCreate, restored...)

	return targetList, createdItems, nil
}

// normalizeItemName folds case and whitespace so "Onion " and "onion" are one
// ingredient and match one list row.
func normalizeItemName(name string) string {
	return strings.Join(strings.Fields(strings.ToLower(name)), " ")
}

func parseIngredientAmount(raw string) float64 {
	return parsing.ParseIngredientAmount(raw)
}
