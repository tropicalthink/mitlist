package handlers

import (
	"context"
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// zoneAtTwoInTheMorning names a fixed zone whose clock reads about 02:00 now.
func zoneAtTwoInTheMorning(now time.Time) string {
	offset := (2 - now.UTC().Hour() + 24) % 24
	if offset > 14 {
		offset -= 24
	}
	switch {
	case offset > 0:
		return fmt.Sprintf("Etc/GMT-%d", offset)
	case offset < 0:
		return fmt.Sprintf("Etc/GMT+%d", -offset)
	}
	return "Etc/GMT"
}

// A housemate answering a payment at two in the morning does not wake the
// person who recorded it: like housemates' digests, it waits for 07:00.
func TestFinanceSettlementNewsWaitsOutTheNight(t *testing.T) {
	h := newFinanceHousehold(t)
	ctx := context.Background()
	now := time.Now()
	_, err := testDB.Exec(ctx, `UPDATE groups SET time_zone = $2 WHERE id = $1`, h.group.ID, zoneAtTwoInTheMorning(now))
	require.NoError(t, err)
	notif := services.NewNotificationService(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), newTestPushService())
	svc := services.NewFinanceService(newTestFinanceRepo(), newTestGroupRepo())
	svc.SetDispatcher(notif)
	router := chi.NewRouter()
	router.Use(testAuthMiddleware)
	router.Route("/api/v1", NewFinanceHandler(svc).RegisterRoutes)
	memberTok, otherTok := generateTestToken(h.member.ID), generateTestToken(h.other.ID)

	rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.other.ID, "amount": 6000, "currency": "USD", "description": "Taxi",
		"split_user_ids": []uuid.UUID{h.member.ID, h.other.ID},
	}, otherTok)
	requireStatus(t, rec, http.StatusCreated)
	code, s := recordSettlement(t, router, h.group.ID, h.member.ID, h.other.ID, 3000, memberTok)
	require.Equal(t, http.StatusCreated, code)
	rec = execRequest(t, router, "POST", "/api/v1/finance/settlements/"+s.ID.String()+"/confirm", nil, otherTok)
	requireStatus(t, rec, http.StatusOK)

	count := func(user uuid.UUID, nType string) int {
		var n int
		require.NoError(t, testDB.QueryRow(ctx,
			`SELECT count(*) FROM notifications WHERE user_id = $1 AND type = $2`, user, nType).Scan(&n))
		return n
	}
	require.Zero(t, count(h.other.ID, models.NotificationTypeSettlementRequested), "the payment woke its receiver in the night")
	require.Zero(t, count(h.member.ID, models.NotificationTypeSettlementConfirmed), "the answer woke its recorder in the night")

	jobs.NewActivityNotificationDigest(testDB, notif, logger.New("test")).RunAt(now.Add(5*time.Hour + 30*time.Minute))
	require.Equal(t, 1, count(h.other.ID, models.NotificationTypeSettlementRequested), "the payment arrives in the morning")
	require.Equal(t, 1, count(h.member.ID, models.NotificationTypeSettlementConfirmed), "the answer arrives in the morning")
	require.Zero(t, count(h.admin.ID, models.NotificationTypeSettlementConfirmed), "only the recorder hears the answer")
}
