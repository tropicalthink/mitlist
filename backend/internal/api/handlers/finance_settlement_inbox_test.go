package handlers

import (
	"context"
	"fmt"
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
)

// "Confirm this payment" leaves the inbox once there is nothing to confirm:
// answered on Home or Money, or taken back by whoever sent it. It used to stay
// unread under "Needs you".
func TestAnsweredSettlementLeavesTheInbox(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok, memberTok := generateTestToken(h.admin.ID), generateTestToken(h.member.ID)

	for _, c := range []struct{ name, method, path, token string }{
		{"confirmed", "POST", "/confirm", adminTok},
		{"declined", "POST", "/decline", adminTok},
		{"taken back", "DELETE", "", memberTok},
	} {
		code, payment := recordSettlement(t, router, h.group.ID, h.member.ID, h.admin.ID, 500, memberTok)
		require.Equal(t, http.StatusCreated, code, c.name)
		asked := func(id uuid.UUID) uuid.UUID {
			row := uuid.New()
			_, err := testDB.Exec(context.Background(), `
				INSERT INTO notifications (id, user_id, group_id, type, title, body, data, is_read, created_at)
				VALUES ($1, $2, $3, 'settlement_requested', 'Settlement to confirm', '', $4, false, now())`,
				row, h.admin.ID, h.group.ID, fmt.Sprintf(`{"id":%q}`, id))
			require.NoError(t, err)
			return row
		}
		this, other := asked(payment.ID), asked(uuid.New())

		rec := execRequest(t, router, c.method, "/api/v1/finance/settlements/"+payment.ID.String()+c.path, nil, c.token)
		require.Less(t, rec.Code, 300, "%s: %s", c.name, rec.Body.String())

		read := func(id uuid.UUID) (is bool) {
			require.NoError(t, testDB.QueryRow(context.Background(), `SELECT is_read FROM notifications WHERE id = $1`, id).Scan(&is))
			return is
		}
		require.True(t, read(this), c.name)
		require.False(t, read(other), "%s: another payment still waits", c.name)
	}
}
