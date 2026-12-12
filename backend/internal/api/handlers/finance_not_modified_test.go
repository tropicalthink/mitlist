package handlers

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
)

// Opening Money read up to 500 expenses and the summary every visit, whether
// or not anything had changed (plans/064). The answers carry an ETag; an app
// that sends it back is told 304 and nothing else until something changes.
// An app that sends none gets the full answer, as before.
func TestFinanceReads_NotModifiedUntilSomethingChanges(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	addExpense := func(cents int) {
		rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
			"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": cents, "currency": "USD", "description": "Groceries",
			"split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID},
		}, tok)
		requireStatus(t, rec, http.StatusCreated)
	}
	get := func(path, etag string) *httptest.ResponseRecorder {
		req := buildRequest(t, "GET", path, nil, tok)
		if etag != "" {
			req.Header.Set("If-None-Match", etag)
		}
		rec := httptest.NewRecorder()
		router.ServeHTTP(rec, req)
		return rec
	}
	addExpense(4250)

	for _, path := range []string{
		"/api/v1/expenses?group_id=" + h.group.ID.String() + "&limit=500&offset=0",
		"/api/v1/finance/summary?group_id=" + h.group.ID.String(),
	} {
		first := get(path, "")
		requireStatus(t, first, http.StatusOK)
		etag := first.Header().Get("ETag")
		require.NotEmpty(t, etag, path)

		same := get(path, etag)
		require.Equal(t, http.StatusNotModified, same.Code, path)
		require.Empty(t, same.Body.String(), path)

		addExpense(1000)
		changed := get(path, etag)
		requireStatus(t, changed, http.StatusOK)
		require.NotEqual(t, etag, changed.Header().Get("ETag"), path)
	}
}
