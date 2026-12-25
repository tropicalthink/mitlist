package services

import (
	"context"
	"errors"
	"fmt"
	"math"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// RecipeService implements business logic for recipes and cookbooks.
//
// A recipe is always owned by one user. Beyond the owner it can be read by
// members of the household it is shared with (visibility "household") and by
// anyone holding an explicit recipe_shares row. There is no server-wide public
// recipe — see migration 000058.
type RecipeService struct {
	recipeRepo repositories.RecipeRepoIface
	groupRepo  GroupMembershipChecker
	userRepo   UserLookup
	hub        *sse.Hub
}

// UserLookup is the minimal user read a service needs to confirm someone
// exists before referencing them.
type UserLookup interface {
	GetByID(ctx context.Context, id uuid.UUID) (*models.User, error)
}

// NewRecipeService creates a new RecipeService.
func NewRecipeService(recipeRepo repositories.RecipeRepoIface, groupRepo GroupMembershipChecker, userRepo UserLookup) *RecipeService {
	return &RecipeService{recipeRepo: recipeRepo, groupRepo: groupRepo, userRepo: userRepo}
}

// SetHub injects the SSE hub for the meals a recipe deletion takes with it.
func (s *RecipeService) SetHub(h *sse.Hub) { s.hub = h }

func (s *RecipeService) requireMembership(ctx context.Context, userID, groupID uuid.UUID) error {
	return requireGroupMember(ctx, s.groupRepo, groupID, userID)
}

// requireOwner allows the recipe's owner, unless the request is narrowed to
// other households (an integration credential for one of them).
func (s *RecipeService) requireOwner(ctx context.Context, recipe *models.Recipe, userID uuid.UUID) error {
	if recipe.UserID != userID || repositories.OutsideGroupScope(ctx, recipe.GroupID) {
		return &api.PermissionDeniedError{Action: "modify recipe"}
	}
	return nil
}

func (s *RecipeService) requireCollectionOwner(ctx context.Context, collection *models.Collection, userID uuid.UUID) error {
	if collection.UserID != userID || repositories.OutsideGroupScope(ctx, collection.GroupID) {
		return &api.PermissionDeniedError{Action: "modify collection"}
	}
	return nil
}

// requireCollectionReader allows the owner, or any member of the household the
// cookbook is shared with. Renaming, deleting and re-sharing stay owner-only
// via requireCollectionOwner.
func (s *RecipeService) requireCollectionReader(ctx context.Context, collection *models.Collection, userID uuid.UUID) error {
	if collection.UserID == userID && !repositories.OutsideGroupScope(ctx, collection.GroupID) {
		return nil
	}
	if collection.GroupID != nil {
		return s.requireMembership(ctx, userID, *collection.GroupID)
	}
	return &api.PermissionDeniedError{Action: "view collection"}
}

// applyVisibility normalises and validates the requested visibility, and proves
// the user actually belongs to any household they are sharing into. Callers
// must run it before every create and update so a recipe can never name a
// household its owner has left.
func (s *RecipeService) applyVisibility(ctx context.Context, userID uuid.UUID, recipe *models.Recipe) error {
	switch recipe.Visibility {
	case "":
		recipe.Visibility = models.RecipeVisibilityPrivate
	case models.RecipeVisibilityPrivate, models.RecipeVisibilityHousehold:
	default:
		return &api.ValidationError{Field: "visibility", Message: "must be 'private' or 'household'"}
	}

	if recipe.Visibility == models.RecipeVisibilityPrivate {
		recipe.GroupID = nil
		return nil
	}
	if recipe.GroupID == nil {
		return &api.ValidationError{Field: "group_id", Message: "group_id is required to share with a household"}
	}
	return s.requireMembership(ctx, userID, *recipe.GroupID)
}

// ------------------------------------------------------------------
// Recipes
// ------------------------------------------------------------------

// CreateRecipe creates a new recipe owned by the user.
func (s *RecipeService) CreateRecipe(ctx context.Context, userID uuid.UUID, recipe *models.Recipe) error {
	if err := s.prepareNewRecipe(ctx, userID, recipe); err != nil {
		return err
	}
	if done, err := s.recipeMadeBefore(ctx, recipe); done || err != nil {
		return err
	}
	if err := s.recipeRepo.CreateRecipe(ctx, recipe); err != nil {
		return err
	}
	s.publishRecipe("recipe:created", recipe)
	return nil
}

// publishRecipe tells the household a recipe is shared with that it is new,
// changed or gone; a recipe only its owner reads is nobody else's news.
func (s *RecipeService) publishRecipe(eventType string, recipe *models.Recipe) {
	if !recipe.SharedWithHousehold() {
		return
	}
	publishDomainEvent(s.hub, eventType, *recipe.GroupID, map[string]string{"recipe_id": recipe.ID.String()})
}

// CreateRecipeWithContent creates a recipe owned by the user together with its
// ingredients and steps, in one transaction: a recipe never exists half
// written.
func (s *RecipeService) CreateRecipeWithContent(ctx context.Context, userID uuid.UUID, recipe *models.Recipe, ingredients []models.RecipeIngredient, steps []models.RecipeStep) error {
	if err := s.prepareNewRecipe(ctx, userID, recipe); err != nil {
		return err
	}
	if done, err := s.recipeMadeBefore(ctx, recipe); done || err != nil {
		return err
	}
	for i := range ingredients {
		readTypedIngredient(&ingredients[i])
	}
	if err := s.recipeRepo.CreateRecipeWithContent(ctx, recipe, ingredients, steps); err != nil {
		return err
	}
	s.publishRecipe("recipe:created", recipe)
	return nil
}

// readTypedIngredient reads an ingredient sent as its words alone ("2 red
// onions", typed into the recipe form) with ParseIngredient, the reader
// imports use, so a typed line and an imported one come out alike. An
// ingredient sent with a name is kept as sent.
func readTypedIngredient(ing *models.RecipeIngredient) {
	if strings.TrimSpace(ing.Name) != "" || strings.TrimSpace(ing.RawText) == "" {
		return
	}
	read := ParseIngredient(ing.RawText)
	ing.Name = read.Name
	if ing.Quantity == "" && read.Quantity > 0 {
		ing.Quantity = amountText(read.Quantity)
	}
	if ing.Unit == "" {
		ing.Unit = read.Unit
	}
	if ing.Note == "" {
		ing.Note = read.Note
	}
}

// amountText writes an amount the way quantity columns hold it: "2", "0.5".
func amountText(v float64) string {
	return strconv.FormatFloat(math.Round(v*100)/100, 'f', -1, 64)
}

// withRanges fills each ingredient's QuantityMax from the words it was
// written with ("2-3 tbsp vinegar" is 2 to 3), read with ParseIngredient
// whenever ingredients are sent. The range is not stored, so recipes saved
// before the app showed ranges have them too. An ingredient whose amount
// or unit was changed since (no longer the line's low end) keeps one
// amount.
func withRanges(ings []models.RecipeIngredient) []models.RecipeIngredient {
	for i := range ings {
		ing := &ings[i]
		low, err := strconv.ParseFloat(ing.Quantity, 64)
		if err != nil || ing.RawText == "" {
			continue
		}
		read := ParseIngredient(ing.RawText)
		if read.QuantityMax <= read.Quantity || math.Abs(low-read.Quantity) > 0.005 ||
			!strings.EqualFold(strings.TrimSpace(ing.Unit), read.Unit) {
			continue
		}
		ing.QuantityMax = amountText(read.QuantityMax)
	}
	return ings
}

// recipeMadeBefore answers a request sent again with the recipe its first
// try saved (createOnce).
func (s *RecipeService) recipeMadeBefore(ctx context.Context, recipe *models.Recipe) (bool, error) {
	return createOnce(ctx, "recipe", &recipe.ID, func(id uuid.UUID) error {
		made, err := s.recipeRepo.GetRecipeByID(ctx, id)
		if err == nil {
			*recipe = *made
		}
		return err
	})
}

func (s *RecipeService) prepareNewRecipe(ctx context.Context, userID uuid.UUID, recipe *models.Recipe) error {
	recipe.UserID = userID
	if recipe.Title == "" {
		return api.ErrValidation
	}
	if err := fitRecipeNumbers(recipe); err != nil {
		return err
	}
	recipe.Tags = normalizeTags(recipe.Tags)
	return s.applyVisibility(ctx, userID, recipe)
}

// maxRecipeNumber bounds servings and minutes: far past any real recipe, well
// inside the INTEGER columns that hold them.
const maxRecipeNumber = 100_000

// fitRecipeNumbers refuses servings and times a recipe cannot have, and drops
// a rating that is not on a five-point scale. The rating is the clipped
// site's, carried by the app into the recipe it saves: a site rating out of
// 100 sent "87", which NUMERIC(3,2) cannot hold, and the whole recipe failed
// to save over it.
func fitRecipeNumbers(recipe *models.Recipe) error {
	for _, n := range []struct {
		field string
		value int
	}{{"servings", recipe.Servings}, {"prep_time", recipe.PrepTime}, {"cook_time", recipe.CookTime}} {
		if n.value < 0 || n.value > maxRecipeNumber {
			return &api.ValidationError{Field: n.field, Message: fmt.Sprintf("%s must be between 0 and %d", n.field, maxRecipeNumber)}
		}
	}
	if recipe.RatingValue < 0 || recipe.RatingValue > 5 {
		recipe.RatingValue = 0
	}
	if recipe.RatingCount < 0 || recipe.RatingCount > math.MaxInt32 {
		recipe.RatingCount = 0
	}
	return nil
}

// normalizeTags folds tags to trimmed lowercase and drops empties and
// duplicates. The tag filter is an exact jsonb containment match with the
// handler lowercasing the query, and the scraper already stores this shape;
// hand-entered tags have to land the same way or they can never be filtered.
func normalizeTags(tags []string) []string {
	seen := make(map[string]struct{}, len(tags))
	out := make([]string, 0, len(tags))
	for _, t := range tags {
		t = strings.ToLower(strings.TrimSpace(t))
		if t == "" {
			continue
		}
		if _, dup := seen[t]; dup {
			continue
		}
		seen[t] = struct{}{}
		out = append(out, t)
	}
	return out
}

// GetRecipe returns a recipe if the user owns it, is a member of the household
// it is shared with, or holds an explicit share.
func (s *RecipeService) GetRecipe(ctx context.Context, userID, recipeID uuid.UUID) (*models.Recipe, error) {
	recipe, err := s.recipeRepo.GetRecipeByID(ctx, recipeID)
	if err != nil {
		if err.Error() == "recipe not found" {
			return nil, api.ErrNotFound
		}
		return nil, err
	}
	if err := canReadRecipe(ctx, s.groupRepo, s.recipeRepo, userID, recipe); err != nil {
		return nil, err
	}
	return recipe, nil
}

// recipeShareLookup is the explicit-share read canReadRecipe needs.
type recipeShareLookup interface {
	GetRecipeShareByUser(ctx context.Context, recipeID, userID uuid.UUID) (*models.RecipeShare, error)
}

// canReadRecipe is the one rule for who may open a recipe: its owner, a member
// of the household it is shared with, or someone holding an explicit share.
// Anyone else gets a *api.PermissionDeniedError; other repository errors are
// returned as they are.
func canReadRecipe(ctx context.Context, groups GroupMembershipChecker, shares recipeShareLookup, userID uuid.UUID, recipe *models.Recipe) error {
	// The owner reads their own recipe, unless the request is narrowed to
	// other households than the one it is shared with.
	if recipe.UserID == userID && !repositories.OutsideGroupScope(ctx, recipe.GroupID) {
		return nil
	}

	// SharedWithHousehold is false for a household recipe whose group has been
	// deleted, so an orphan stays owner-only instead of falling through as
	// readable. A non-member falls through to the explicit-share check below;
	// any other repo error aborts rather than being swallowed.
	if recipe.SharedWithHousehold() {
		err := requireGroupMember(ctx, groups, *recipe.GroupID, userID)
		if err == nil {
			return nil
		}
		if !errors.Is(err, api.ErrPermissionDenied) {
			return err
		}
	}

	_, err := shares.GetRecipeShareByUser(ctx, recipe.ID, userID)
	if err == nil {
		return nil
	}
	if err.Error() == "recipe share not found" {
		return &api.PermissionDeniedError{Action: "view recipe"}
	}
	return err
}

// recipesOfMealsForMember are the recipes of the household's meals of some
// days, for a composite read whose caller proves membership in groupID. The
// repository still enforces owner, household-visibility and explicit-share
// rules.
func (s *RecipeService) recipesOfMealsForMember(ctx context.Context, userID, groupID uuid.UUID, from, to time.Time) (map[uuid.UUID]*models.Recipe, error) {
	return s.recipeRepo.GetReadableRecipesOfMeals(ctx, userID, groupID, from, to)
}

// ListRecipes returns the user's own recipes and, when filter.GroupID names a
// household they belong to, everything shared with that household.
func (s *RecipeService) ListRecipes(ctx context.Context, userID uuid.UUID, filter repositories.RecipeFilter) ([]models.Recipe, error) {
	var recipes []models.Recipe
	err := s.readWithGroup(ctx, userID, filter.GroupID, func(ctx context.Context) (err error) {
		recipes, err = s.recipeRepo.ListRecipes(ctx, userID, filter)
		return err
	})
	if err != nil {
		return nil, err
	}
	return recipes, nil
}

// readWithGroup runs read beside the check that userID lives in groupID, when
// one is named, whose refusal comes first.
func (s *RecipeService) readWithGroup(ctx context.Context, userID uuid.UUID, groupID *uuid.UUID, read func(context.Context) error) error {
	return trip.Together(ctx, func(ctx context.Context) error {
		if groupID == nil {
			return nil
		}
		return s.requireMembership(ctx, userID, *groupID)
	}, read)
}

// ListTags returns the tags in use across the recipes the caller can see, so
// the client can render a filter bar over the whole library rather than over
// whichever page it happens to have loaded.
func (s *RecipeService) ListTags(ctx context.Context, userID uuid.UUID, groupID *uuid.UUID, limit int) ([]models.RecipeTagCount, error) {
	var tags []models.RecipeTagCount
	err := s.readWithGroup(ctx, userID, groupID, func(ctx context.Context) (err error) {
		tags, err = s.recipeRepo.ListDistinctTags(ctx, userID, groupID, limit)
		return err
	})
	if err != nil {
		return nil, err
	}
	return tags, nil
}

// CreateIngredient adds an ingredient to an existing recipe.
func (s *RecipeService) CreateIngredient(ctx context.Context, ing *models.RecipeIngredient) error {
	readTypedIngredient(ing)
	return s.recipeRepo.CreateIngredient(ctx, ing)
}

// CreateStep adds a step to an existing recipe.
func (s *RecipeService) CreateStep(ctx context.Context, step *models.RecipeStep) error {
	return s.recipeRepo.CreateStep(ctx, step)
}

func (s *RecipeService) ListIngredientsForRecipe(ctx context.Context, userID, recipeID uuid.UUID) ([]models.RecipeIngredient, error) {
	var ings []models.RecipeIngredient
	err := s.readWithRecipe(ctx, userID, recipeID, func(ctx context.Context) (err error) {
		ings, err = s.recipeRepo.ListIngredients(ctx, recipeID)
		return err
	})
	if err != nil {
		return nil, err
	}
	return withRanges(ings), nil
}

// readWithRecipe runs read beside the check that userID may open the recipe,
// whose refusal comes first: what was read is not to be given out then.
func (s *RecipeService) readWithRecipe(ctx context.Context, userID, recipeID uuid.UUID, read func(context.Context) error) error {
	return trip.Together(ctx, func(ctx context.Context) error {
		_, err := s.GetRecipe(ctx, userID, recipeID)
		return err
	}, read)
}

func (s *RecipeService) ListStepsForRecipe(ctx context.Context, userID, recipeID uuid.UUID) ([]models.RecipeStep, error) {
	var steps []models.RecipeStep
	err := s.readWithRecipe(ctx, userID, recipeID, func(ctx context.Context) (err error) {
		steps, err = s.recipeRepo.ListSteps(ctx, recipeID)
		return err
	})
	if err != nil {
		return nil, err
	}
	return steps, nil
}

// UpdateRecipe updates a recipe (owner only).
func (s *RecipeService) UpdateRecipe(ctx context.Context, userID uuid.UUID, recipe *models.Recipe) error {
	return s.UpdateRecipeWithContent(ctx, userID, recipe, nil, nil)
}

// UpdateRecipeWithContent updates a recipe (owner only) and, for each of
// ingredients and steps that is not nil, replaces the recipe's own with it,
// in one transaction.
func (s *RecipeService) UpdateRecipeWithContent(ctx context.Context, userID uuid.UUID, recipe *models.Recipe, ingredients *[]models.RecipeIngredient, steps *[]models.RecipeStep) error {
	existing, err := s.recipeRepo.GetRecipeByID(ctx, recipe.ID)
	if err != nil {
		if err.Error() == "recipe not found" {
			return api.ErrNotFound
		}
		return err
	}
	if err := s.requireOwner(ctx, existing, userID); err != nil {
		return err
	}
	if err := fitRecipeNumbers(recipe); err != nil {
		return err
	}
	recipe.Tags = normalizeTags(recipe.Tags)
	if err := s.applyVisibility(ctx, userID, recipe); err != nil {
		return err
	}
	recipe.UserID = existing.UserID
	if ingredients != nil {
		for i := range *ingredients {
			readTypedIngredient(&(*ingredients)[i])
		}
	}
	if ingredients == nil && steps == nil {
		err = s.recipeRepo.UpdateRecipe(ctx, recipe)
	} else {
		err = s.recipeRepo.UpdateRecipeWithContent(ctx, recipe, ingredients, steps)
	}
	if err != nil {
		return err
	}
	// The household it was shared with hears of it too when it is moved or
	// made private: it is gone from their kitchen.
	if existing.SharedWithHousehold() &&
		(!recipe.SharedWithHousehold() || *recipe.GroupID != *existing.GroupID) {
		s.publishRecipe("recipe:deleted", existing)
	}
	s.publishRecipe("recipe:updated", recipe)
	return nil
}

// DeleteRecipe removes a recipe (owner only).
func (s *RecipeService) DeleteRecipe(ctx context.Context, userID, recipeID uuid.UUID) error {
	existing, err := s.recipeRepo.GetRecipeByID(ctx, recipeID)
	if err != nil {
		if err.Error() == "recipe not found" {
			return api.ErrNotFound
		}
		return err
	}
	if err := s.requireOwner(ctx, existing, userID); err != nil {
		return err
	}
	plans, err := s.recipeRepo.DeleteRecipe(ctx, recipeID)
	if err != nil {
		return err
	}
	// Its planned meals went with it, and a leftovers night no longer names
	// it; housemates' apps and widgets follow.
	for _, p := range plans {
		event := "meal_plan:deleted"
		if p.Kind == models.MealKindLeftovers {
			event = "meal_plan:updated"
		}
		publishDomainEvent(s.hub, event, p.GroupID, map[string]string{"meal_plan_id": p.ID.String()})
	}
	s.publishRecipe("recipe:deleted", existing)
	return nil
}

// ShareRecipe shares a recipe with another user (owner only).
func (s *RecipeService) ShareRecipe(ctx context.Context, userID, recipeID, sharedWithUserID uuid.UUID, permission string) error {
	err := trip.Together(ctx, func(ctx context.Context) error {
		recipe, err := s.recipeRepo.GetRecipeByID(ctx, recipeID)
		if err != nil {
			if err.Error() == "recipe not found" {
				return api.ErrNotFound
			}
			return err
		}
		return s.requireOwner(ctx, recipe, userID)
	}, func(ctx context.Context) error {
		// Confirm the recipient exists. Without this the endpoint happily
		// stored a share row for any UUID posted at it.
		if _, err := s.userRepo.GetByID(ctx, sharedWithUserID); err != nil {
			return refusal(err, &api.ValidationError{Field: "shared_with_user_id", Message: "unknown user"})
		}
		return nil
	})
	if err != nil {
		return err
	}
	if permission == "" {
		permission = "view"
	}
	share := &models.RecipeShare{
		RecipeID:         recipeID,
		SharedWithUserID: sharedWithUserID,
		Permission:       permission,
	}
	return s.recipeRepo.CreateRecipeShare(ctx, share)
}

// ------------------------------------------------------------------
// Collections
// ------------------------------------------------------------------

// CreateCollection creates a new cookbook. A group_id shares it with that
// household, which the caller must belong to.
func (s *RecipeService) CreateCollection(ctx context.Context, userID uuid.UUID, collection *models.Collection) error {
	collection.UserID = userID
	if collection.Name == "" {
		return api.ErrValidation
	}
	if collection.GroupID != nil {
		if err := s.requireMembership(ctx, userID, *collection.GroupID); err != nil {
			return err
		}
	}
	return s.recipeRepo.CreateCollection(ctx, collection)
}

// GetCollection returns a cookbook the caller owns or shares a household with.
func (s *RecipeService) GetCollection(ctx context.Context, userID, collectionID uuid.UUID) (*models.Collection, error) {
	collection, err := s.recipeRepo.GetCollectionByID(ctx, collectionID)
	if err != nil {
		if err.Error() == "collection not found" {
			return nil, api.ErrNotFound
		}
		return nil, err
	}
	if err := s.requireCollectionReader(ctx, collection, userID); err != nil {
		return nil, err
	}
	return collection, nil
}

// ListCollections returns the user's own cookbooks plus, when groupID names a
// household they belong to, the ones shared with it.
func (s *RecipeService) ListCollections(ctx context.Context, userID uuid.UUID, groupID *uuid.UUID, limit, offset int) ([]models.Collection, error) {
	if groupID != nil {
		if err := s.requireMembership(ctx, userID, *groupID); err != nil {
			return nil, err
		}
	}
	return s.recipeRepo.ListCollections(ctx, userID, groupID, limit, offset)
}

// ListCollectionRecipes returns the recipes in a cookbook the caller can read,
// leaving out any the caller cannot open now. Such an entry is hidden rather
// than removed: in a shared cookbook other readers may still open it, and the
// reader gets it back when they rejoin the household or the owner re-shares
// it. A page can therefore hold fewer than limit recipes.
func (s *RecipeService) ListCollectionRecipes(ctx context.Context, userID, collectionID uuid.UUID, limit, offset int) ([]models.Recipe, error) {
	var filed []models.Recipe
	err := trip.Together(ctx, func(ctx context.Context) error {
		_, err := s.GetCollection(ctx, userID, collectionID)
		return err
	}, func(ctx context.Context) (err error) {
		filed, err = s.recipeRepo.ListRecipesByCollection(ctx, collectionID, limit, offset)
		return err
	})
	if err != nil {
		return nil, err
	}
	hidden := make([]bool, len(filed))
	asks := make([]func(context.Context) error, len(filed))
	for i := range filed {
		asks[i] = func(ctx context.Context) error {
			err := canReadRecipe(ctx, s.groupRepo, s.recipeRepo, userID, &filed[i])
			hidden[i] = errors.Is(err, api.ErrPermissionDenied)
			if hidden[i] {
				return nil
			}
			return err
		}
	}
	if err := trip.Together(ctx, asks...); err != nil {
		return nil, err
	}
	readable := make([]models.Recipe, 0, len(filed))
	for i := range filed {
		if !hidden[i] {
			readable = append(readable, filed[i])
		}
	}
	return readable, nil
}

// UpdateCollection makes change to a cookbook: its name, or which household it
// is shared with (owner only).
func (s *RecipeService) UpdateCollection(ctx context.Context, userID, collectionID uuid.UUID, change func(*models.Collection)) (*models.Collection, error) {
	collection, err := s.GetCollection(ctx, userID, collectionID)
	if err != nil {
		return nil, err
	}
	if err := s.requireCollectionOwner(ctx, collection, userID); err != nil {
		return nil, err
	}
	change(collection)
	if collection.GroupID != nil {
		if err := s.requireMembership(ctx, userID, *collection.GroupID); err != nil {
			return nil, err
		}
	}
	return collection, s.recipeRepo.UpdateCollection(ctx, collection)
}

// DeleteCollection removes a collection (owner only).
func (s *RecipeService) DeleteCollection(ctx context.Context, userID, collectionID uuid.UUID) error {
	existing, err := s.recipeRepo.GetCollectionByID(ctx, collectionID)
	if err != nil {
		if err.Error() == "collection not found" {
			return api.ErrNotFound
		}
		return err
	}
	if err := s.requireCollectionOwner(ctx, existing, userID); err != nil {
		return err
	}
	return s.recipeRepo.DeleteCollection(ctx, collectionID)
}

// AddToCollection files a recipe into a cookbook. Any member of a shared
// cookbook's household may add to it — that is the point of sharing one.
//
// GetRecipe is what stops a caller filing a recipe that does not exist or that
// they cannot see; before 000058 this checked neither.
func (s *RecipeService) AddToCollection(ctx context.Context, userID, collectionID, recipeID uuid.UUID) error {
	if err := trip.Together(ctx, func(ctx context.Context) error {
		_, err := s.GetCollection(ctx, userID, collectionID)
		return err
	}, func(ctx context.Context) error {
		_, err := s.GetRecipe(ctx, userID, recipeID)
		return err
	}); err != nil {
		return err
	}
	cr := &models.CollectionRecipe{
		CollectionID: collectionID,
		RecipeID:     recipeID,
	}
	return s.recipeRepo.CreateCollectionRecipe(ctx, cr)
}

// RemoveFromCollection takes a recipe out of a cookbook. Symmetric with
// AddToCollection: whoever may file into a shared cookbook may also unfile.
func (s *RecipeService) RemoveFromCollection(ctx context.Context, userID, collectionID, recipeID uuid.UUID) error {
	collection, err := s.recipeRepo.GetCollectionByID(ctx, collectionID)
	if err != nil {
		if err.Error() == "collection not found" {
			return api.ErrNotFound
		}
		return err
	}
	if err := s.requireCollectionReader(ctx, collection, userID); err != nil {
		return err
	}
	err = s.recipeRepo.DeleteCollectionRecipe(ctx, collectionID, recipeID)
	if err != nil && err.Error() == "collection recipe not found" {
		return &api.NotFoundError{Resource: "collection recipe", ID: recipeID.String()}
	}
	return err
}

// compile-time interface check helpers
var (
	_ = pgx.ErrNoRows
)
