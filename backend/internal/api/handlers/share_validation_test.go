package handlers

import (
	"context"
	"net/http"
	"strings"
	"testing"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// Sharing text into mitlist keeps the limits of adding things by hand: no
// item longer than an item may be, no list of thousands, no text past the
// content limit. A title made up from the text is shortened, not refused.
func TestShare_ValidatesLikeTheApp(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	clearTables(t)
	router, _ := newShareRouter(t)
	user := createTestUser(t, "share-limits@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := &models.Group{ID: uuid.New(), Name: "Share Group", CreatedBy: user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	share := func(path, text string) int {
		body := map[string]any{"text": text}
		if path == "/share-target/lists" {
			body["group_id"] = group.ID.String()
		}
		return execRequest(t, router, http.MethodPost, path, body, token).Code
	}

	many := "Groceries\n" + strings.Repeat("eggs\n", 201)
	require.Equal(t, http.StatusBadRequest, share("/share-target/lists", many), "201 items")
	require.Equal(t, http.StatusBadRequest, share("/share-target/lists", "Groceries\n"+strings.Repeat("x", 201)), "an item past 200 characters")
	require.Equal(t, http.StatusBadRequest, share("/share-target/recipes", strings.Repeat("y", 10001)), "text past the content limit")

	longTitle := strings.Repeat("t", 150) + "\nmilk"
	rec := execRequest(t, router, http.MethodPost, "/share-target/lists", map[string]any{"group_id": group.ID.String(), "text": longTitle}, token)
	requireStatus(t, rec, http.StatusCreated)
	var resp struct {
		List models.List `json:"list"`
	}
	parseJSONResponse(t, rec, &resp)
	require.Equal(t, 100, utf8.RuneCountInString(resp.List.Name))
}
