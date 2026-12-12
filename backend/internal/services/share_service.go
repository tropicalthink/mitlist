package services

import (
	"context"
	"fmt"
	"net/url"
	"regexp"
	"strings"
	"unicode/utf8"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/validation"
)

var (
	// urlRegex matches HTTP/HTTPS URLs.
	urlRegex = regexp.MustCompile(`https?://[^\s]+`)
)

// ParsedShare holds extracted data from shared text.
type ParsedShare struct {
	Title string   `json:"title"`
	URL   string   `json:"url,omitempty"`
	Lines []string `json:"lines"`
}

// ShareService parses shared text and creates domain entities.
type ShareService struct {
	listRepo   repositories.ListRepo
	recipeRepo repositories.RecipeRepoIface
	groupRepo  repositories.GroupRepo
	hub        *sse.Hub
}

// SetHub injects the SSE hub so a list created from shared text reaches the
// household's other devices and home screen widgets.
func (s *ShareService) SetHub(h *sse.Hub) { s.hub = h }

// NewShareService creates a new ShareService.
func NewShareService(listRepo repositories.ListRepo, recipeRepo repositories.RecipeRepoIface, groupRepo repositories.GroupRepo) *ShareService {
	return &ShareService{
		listRepo:   listRepo,
		recipeRepo: recipeRepo,
		groupRepo:  groupRepo,
	}
}

// ParseSharedText extracts URLs, title, and lines from raw shared text.
func (s *ShareService) ParseSharedText(text string) (*ParsedShare, error) {
	if strings.TrimSpace(text) == "" {
		return nil, &api.ValidationError{Field: "text", Message: "shared text cannot be empty"}
	}
	if utf8.RuneCountInString(text) > validation.MaxContentLength {
		return nil, &api.ValidationError{Field: "text", Message: fmt.Sprintf("shared text cannot be longer than %d characters", validation.MaxContentLength)}
	}

	result := &ParsedShare{
		Lines: []string{},
	}

	// Extract URL.
	matches := urlRegex.FindAllString(text, -1)
	if len(matches) > 0 {
		result.URL = matches[0]
	}

	// Split into lines and clean.
	rawLines := strings.Split(text, "\n")
	for _, line := range rawLines {
		line = strings.TrimSpace(line)
		if line == "" {
			continue
		}
		// Skip if line is exactly the URL.
		if line == result.URL {
			continue
		}
		result.Lines = append(result.Lines, line)
	}

	// Determine title: first non-URL, non-empty line.
	if len(result.Lines) > 0 {
		result.Title = result.Lines[0]
		result.Lines = result.Lines[1:]
	}

	if result.Title == "" {
		if result.URL != "" {
			if u, err := url.Parse(result.URL); err == nil && u.Host != "" {
				result.Title = u.Host
			} else {
				result.Title = "Shared link"
			}
		} else {
			result.Title = "Shared items"
		}
	}

	return result, nil
}

// CreateListFromShare creates a list with items from shared text.
func (s *ShareService) CreateListFromShare(ctx context.Context, userID uuid.UUID, groupID uuid.UUID, text string) (*models.List, []models.ListItem, error) {
	parsed, err := s.ParseSharedText(text)
	if err != nil {
		return nil, nil, err
	}

	// The same limits as adding items by hand. The title is made up from
	// the text, so it is shortened rather than refused.
	if len(parsed.Lines) > maxSharedListItems {
		return nil, nil, &api.ValidationError{Field: "text", Message: fmt.Sprintf("a shared list can have at most %d items", maxSharedListItems)}
	}
	for _, line := range parsed.Lines {
		if err := validation.MaxLength(line, validation.MaxItemNameLength, "text"); err != nil {
			return nil, nil, &api.ValidationError{Field: "text", Message: fmt.Sprintf("an item cannot be longer than %d characters", validation.MaxItemNameLength)}
		}
	}
	if err := requireGroupMember(ctx, s.groupRepo, groupID, userID); err != nil {
		return nil, nil, err
	}

	list := &models.List{
		GroupID: groupID,
		Name:    truncateRunes(parsed.Title, validation.MaxListNameLength),
		Type:    "shopping",
	}
	if err := s.listRepo.CreateList(ctx, list); err != nil {
		return nil, nil, fmt.Errorf("create list: %w", err)
	}
	publishDomainEvent(s.hub, "list:created", groupID, map[string]string{"list_id": list.ID.String()})

	var items []models.ListItem
	for i, line := range parsed.Lines {
		item := &models.ListItem{
			ListID:   list.ID,
			Name:     line,
			Quantity: 1,
			Position: i,
			AddedBy:  &userID,
		}
		if err := s.listRepo.CreateItem(ctx, item); err != nil {
			return nil, nil, fmt.Errorf("create list item: %w", err)
		}
		publishListItemEvent(s.hub, "list:item_created", groupID, list.ID, item.ID)
		items = append(items, *item)
	}

	return list, items, nil
}

// maxSharedListItems is the most items one shared text may add to a list.
const maxSharedListItems = 200

// truncateRunes shortens s to at most n characters.
func truncateRunes(s string, n int) string {
	if utf8.RuneCountInString(s) <= n {
		return s
	}
	return strings.TrimSpace(string([]rune(s)[:n]))
}

// CreateRecipeFromShare creates a recipe from shared text.
func (s *ShareService) CreateRecipeFromShare(ctx context.Context, userID uuid.UUID, text string) (*models.Recipe, error) {
	parsed, err := s.ParseSharedText(text)
	if err != nil {
		return nil, err
	}

	// The link is the recipe's source; the description keeps the shared
	// words as they were, in the sharer's language.
	recipe := &models.Recipe{
		UserID:      userID,
		Title:       truncateRunes(parsed.Title, validation.MaxTitleLength),
		Description: text,
		SourceURL:   parsed.URL,
	}
	if err := s.recipeRepo.CreateRecipe(ctx, recipe); err != nil {
		return nil, fmt.Errorf("create recipe: %w", err)
	}

	return recipe, nil
}
