package models

import (
	"time"

	"github.com/google/uuid"
)

// Recipe visibility values. A recipe is always readable by its owner; these
// say who else can see it. There is deliberately no server-wide "public" —
// see migration 000058.
const (
	// RecipeVisibilityPrivate is owner-only, plus anyone in recipe_shares.
	RecipeVisibilityPrivate = "private"
	// RecipeVisibilityHousehold is readable by every member of GroupID.
	RecipeVisibilityHousehold = "household"
)

// Recipe represents a user's recipe.
type Recipe struct {
	ID     uuid.UUID `json:"id"`
	UserID uuid.UUID `json:"user_id"`
	// GroupID is the household this recipe is shared with. Nil when the
	// recipe is private, or when the household it belonged to was deleted —
	// in which case Visibility may still read "household" but nobody but the
	// owner can see it. Readers must check both fields, never Visibility alone.
	GroupID          *uuid.UUID `json:"group_id,omitempty"`
	Visibility       string     `json:"visibility"`
	Title            string     `json:"title"`
	Description      string     `json:"description"`
	DescriptionShort string     `json:"description_short"`
	Author           string     `json:"author"`
	RatingValue      float64    `json:"rating_value"`
	RatingCount      int        `json:"rating_count"`
	NutritionJSON    string     `json:"nutrition_json"`
	VideoURL         string     `json:"video_url"`
	EquipmentJSON    string     `json:"equipment_json"`
	SourceURL        string     `json:"source_url"`
	ImageURL         string     `json:"image_url"`
	ImageOptions     []string   `json:"image_options"`
	Tags             []string   `json:"tags"`
	PrepTime         int        `json:"prep_time"`
	CookTime         int        `json:"cook_time"`
	// TotalTime is the whole time in minutes as the source gave it, 0 when
	// unknown. Not prep plus cook: many pages give only a total.
	TotalTime int `json:"total_time"`
	Servings  int `json:"servings"`
	// ShareToken is the capability that makes a share link work. Deliberately
	// never serialised with the recipe: a household member can already read the
	// recipe, but handing them the token would let them reshare it to the
	// world. Only the owner sees it, and only in the share-link response.
	ShareToken          *string    `json:"-"`
	ShareTokenCreatedAt *time.Time `json:"-"`
	CreatedAt           time.Time  `json:"created_at"`
	UpdatedAt           time.Time  `json:"updated_at"`
	// CookCount and LastCookedAt are how often the household the read names
	// cooked this recipe (plans/064). Left out when the read names no
	// household, so an app can tell "never cooked" from "not known".
	CookCount    *int       `json:"cook_count,omitempty"`
	LastCookedAt *time.Time `json:"last_cooked_at,omitempty"`
}

// SharedWithHousehold reports whether this recipe is readable by members of a
// household. It is false for a household recipe whose group has been deleted,
// so callers cannot accidentally treat an orphan as shared.
func (r *Recipe) SharedWithHousehold() bool {
	return r.Visibility == RecipeVisibilityHousehold && r.GroupID != nil
}

// RecipeTagCount is one entry in the tag filter bar: a tag and how many of the
// recipes in scope carry it.
type RecipeTagCount struct {
	Tag   string `json:"tag"`
	Count int    `json:"count"`
}

// RecipeIngredient is an ingredient in a recipe.
type RecipeIngredient struct {
	ID       uuid.UUID `json:"id"`
	RecipeID uuid.UUID `json:"recipe_id"`
	Name     string    `json:"name"`
	Quantity string    `json:"quantity"`
	// QuantityMax is the high end of a range the line writes ("2-3 tbsp"
	// is "3"), read from RawText each time the ingredient is sent and not
	// stored; empty for one amount.
	QuantityMax string `json:"quantity_max,omitempty" db:"-"`
	Unit        string `json:"unit"`
	RawText     string `json:"raw_text"`
	// Note is the preparation or remark after the name ("finely chopped");
	// Section is the group heading the line sits under ("For the sauce").
	// Empty when the source had none.
	Note     string `json:"note"`
	Section  string `json:"section"`
	Position int    `json:"position"`
}

// RecipeStep is a step in a recipe.
type RecipeStep struct {
	ID          uuid.UUID `json:"id"`
	RecipeID    uuid.UUID `json:"recipe_id"`
	Name        string    `json:"name"`
	Description string    `json:"description"`
	Position    int       `json:"position"`
}

// RecipeShare represents a recipe shared with another user.
type RecipeShare struct {
	ID               uuid.UUID `json:"id"`
	RecipeID         uuid.UUID `json:"recipe_id"`
	SharedWithUserID uuid.UUID `json:"shared_with_user_id"`
	Permission       string    `json:"permission"`
	CreatedAt        time.Time `json:"created_at"`
}

// Collection is a recipe collection — a "cookbook" in the UI.
type Collection struct {
	ID     uuid.UUID `json:"id"`
	UserID uuid.UUID `json:"user_id"`
	// GroupID is nil for a personal cookbook, or the household every member
	// can read and add to.
	GroupID *uuid.UUID `json:"group_id,omitempty"`
	Name    string     `json:"name"`
	// RecipeCount is derived, not stored. The client has always parsed it;
	// until 000058 the server never sent it, so every cookbook read "No recipes".
	RecipeCount int       `json:"recipe_count"`
	CreatedAt   time.Time `json:"created_at"`
	UpdatedAt   time.Time `json:"updated_at"`
}

// CollectionRecipe links a recipe to a collection.
type CollectionRecipe struct {
	ID           uuid.UUID `json:"id"`
	CollectionID uuid.UUID `json:"collection_id"`
	RecipeID     uuid.UUID `json:"recipe_id"`
	AddedAt      time.Time `json:"added_at"`
}

// MealKind is what a planned meal is: a recipe to cook, leftovers (of a
// recipe, or of nothing in particular) or eating out.
type MealKind string

const (
	MealKindRecipe    MealKind = "recipe"
	MealKindLeftovers MealKind = "leftovers"
	MealKindOut       MealKind = "out"
)

// MaxMealNoteLength is the longest note a planned meal keeps, in characters
// (the column's CHECK).
const MaxMealNoteLength = 200

// MealPlan represents a planned meal for a specific date and slot.
//
// Kind says what it is. A recipe meal always has RecipeID; leftovers may name
// the recipe they reuse; eating out never has one. Only a recipe meal is
// cooked, so only it adds ingredients to a list. Note is a short line a
// person added. Clients that do not know kinds never get a meal that is not
// a recipe (IsRecipeMeal), so for them RecipeID is always set.
type MealPlan struct {
	ID         uuid.UUID  `json:"id"`
	GroupID    uuid.UUID  `json:"group_id"`
	Date       time.Time  `json:"date"`
	Slot       string     `json:"slot"`
	Kind       MealKind   `json:"kind"`
	RecipeID   *uuid.UUID `json:"recipe_id"`
	Note       *string    `json:"note,omitempty"`
	Servings   int        `json:"servings"`
	CookUserID *uuid.UUID `json:"cook_user_id,omitempty"`
	// CreatedBy is who planned it, for the household's feed. Written on
	// create only.
	CreatedBy *uuid.UUID `json:"-"`
	CreatedAt time.Time  `json:"created_at"`
	UpdatedAt time.Time  `json:"updated_at"`
}

// MealPlanPatch is an edit of a planned meal: what is nil stays as it is. A
// Kind replaces kind, recipe and note together.
type MealPlanPatch struct {
	Date       *time.Time
	Slot       *string
	Kind       *MealKind
	RecipeID   *uuid.UUID
	Note       *string
	Servings   *int
	CookUserID *uuid.UUID
}

// Apply makes the edit to mp.
func (p MealPlanPatch) Apply(mp *MealPlan) {
	if p.Date != nil {
		mp.Date = *p.Date
	}
	if p.Slot != nil {
		mp.Slot = *p.Slot
	}
	if p.Kind != nil {
		mp.Kind, mp.RecipeID, mp.Note = *p.Kind, p.RecipeID, p.Note
	} else {
		if p.RecipeID != nil {
			mp.RecipeID = p.RecipeID
		}
		if p.Note != nil {
			mp.Note = p.Note
		}
	}
	if p.Servings != nil {
		mp.Servings = *p.Servings
	}
	if p.CookUserID != nil {
		mp.CookUserID = p.CookUserID
	}
}

// IsRecipeMeal reports whether the meal is a recipe to cook: the only kind
// a client that predates kinds can read, and the only one whose ingredients
// go on a list.
func (mp *MealPlan) IsRecipeMeal() bool {
	return mp.Kind == MealKindRecipe || mp.Kind == ""
}

// CookedRecipeID is the recipe the meal cooks, nil for leftovers and eating
// out.
func (mp *MealPlan) CookedRecipeID() *uuid.UUID {
	if !mp.IsRecipeMeal() {
		return nil
	}
	return mp.RecipeID
}

// RecipeMealsOnly keeps the recipe meals of plans, for clients that do not
// know other kinds.
func RecipeMealsOnly(plans []MealPlan) []MealPlan {
	out := plans[:0:0]
	for i := range plans {
		if plans[i].IsRecipeMeal() {
			out = append(out, plans[i])
		}
	}
	return out
}
