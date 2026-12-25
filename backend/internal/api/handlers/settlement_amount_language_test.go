package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

type sentNotification struct {
	to      []uuid.UUID
	body    string
	payload models.NotificationPayload
}

type capturingDispatcher struct{ sent []sentNotification }

func (d *capturingDispatcher) DispatchToGroup(context.Context, uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	return nil
}

func (d *capturingDispatcher) DispatchToUsers(_ context.Context, to []uuid.UUID, _ uuid.UUID, _, _, body string, payload models.NotificationPayload) error {
	d.sent = append(d.sent, sentNotification{to: to, body: body, payload: payload})
	return nil
}

// A settlement notification writes its amount the way its recipient writes
// money, in their app language, not "20.00 EUR".
func TestASettlementNotificationWritesTheAmountInTheRecipientsLanguage(t *testing.T) {
	h := newFinanceHousehold(t)
	ctx := context.Background()
	_, err := testDB.Exec(ctx, "UPDATE groups SET currency = 'EUR' WHERE id = $1", h.group.ID)
	require.NoError(t, err)
	_, err = testDB.Exec(ctx, "UPDATE users SET language = 'de' WHERE id = $1", h.member.ID)
	require.NoError(t, err)

	svc := services.NewFinanceService(newTestFinanceRepo(), newTestGroupRepo())
	sent := &capturingDispatcher{}
	svc.SetDispatcher(sent)
	svc.SetUsers(newTestUserRepo())
	router := chi.NewRouter()
	router.Use(testAuthMiddleware)
	router.Route("/api/v1", NewFinanceHandler(svc).RegisterRoutes)

	// The admin records that the member paid them 20.00; the member confirms.
	code, s := recordSettlement(t, router, h.group.ID, h.member.ID, h.admin.ID, 2000, generateTestToken(h.admin.ID))
	require.Equal(t, http.StatusCreated, code)
	newsSaved(t)
	rec := execRequest(t, router, "POST", "/api/v1/finance/settlements/"+s.ID.String()+"/confirm", nil, generateTestToken(h.member.ID))
	requireStatus(t, rec, http.StatusOK)

	newsSaved(t)
	require.Len(t, sent.sent, 2)
	toMember, toAdmin := sent.sent[0], sent.sent[1]
	require.Equal(t, []uuid.UUID{h.member.ID}, toMember.to)
	require.Equal(t, "20,00\u00a0€", toMember.payload.Copy.Params["amount"])
	require.Contains(t, toMember.body, "20,00\u00a0€")
	require.Equal(t, []uuid.UUID{h.admin.ID}, toAdmin.to)
	require.Equal(t, "€20.00", toAdmin.payload.Copy.Params["amount"], "no language reported reads as English")
}
