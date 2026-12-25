package handlers

import (
	"context"
	"encoding/csv"
	"net/http"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
)

// You > Data > Export expenses is read in a spreadsheet: amounts in the
// currency's units, the payer's name, and the day the household wrote the
// expense on, not the UTC instant (a Berlin expense on the 11th is stored as
// 23:00 UTC on the 10th).
func TestFinanceExportCSVReadsLikeTheApp(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	ctx := context.Background()
	_, err := testDB.Exec(ctx, "UPDATE groups SET time_zone = 'Europe/Berlin' WHERE id = $1", h.group.ID)
	require.NoError(t, err)
	_, err = testDB.Exec(ctx, "UPDATE users SET first_name = 'Aylin', last_name = 'Demir' WHERE id = $1", h.admin.ID)
	require.NoError(t, err)
	adminTok := generateTestToken(h.admin.ID)

	rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 4250, "currency": "USD", "description": "Groceries",
		"date":           "2026-12-10T23:00:00Z",
		"split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID},
	}, adminTok)
	requireStatus(t, rec, http.StatusCreated)

	rec = execRequest(t, router, "GET", "/api/v1/finance/export/csv?group_id="+h.group.ID.String(), nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	rows, err := csv.NewReader(strings.NewReader(rec.Body.String())).ReadAll()
	require.NoError(t, err)
	require.Len(t, rows, 2)
	byColumn := map[string]string{}
	for i, name := range rows[0] {
		byColumn[name] = rows[1][i]
	}
	require.Equal(t, "2026-12-11", byColumn["date"])
	require.Equal(t, "42.50", byColumn["amount"])
	require.Equal(t, "USD", byColumn["currency"])
	require.Equal(t, "Aylin Demir", byColumn["paid_by"])
	require.Equal(t, "Groceries", byColumn["description"])
}

// A spreadsheet reads none of a person's words as a formula, whatever stands
// before them; ordinary words are left as written.
func TestExportedCellsAreNeverFormulas(t *testing.T) {
	row := []string{"=1+1", "+1", "-1", "@SUM(A1)", "\t=1+1", "\r=1+1", " =1+1", "\n@x", "Milk", " milk", "5-a-day", "a=b", ""}
	sanitizeCSVRow(row)
	for i, cell := range row[:8] {
		require.True(t, strings.HasPrefix(cell, "'"), "cell %d: %q", i, cell)
	}
	require.Equal(t, []string{"Milk", " milk", "5-a-day", "a=b", ""}, row[8:])
}
