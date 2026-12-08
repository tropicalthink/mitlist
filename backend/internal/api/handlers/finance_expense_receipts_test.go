package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	storagesvc "github.com/mitlist-app/mitlist/internal/services/storage"
)

// receiptRouters serves the finance, receipt and attachment routes over one
// local-disk store, wired as the API server wires them.
type receiptRouters struct {
	api     chi.Router
	storage *storagesvc.Service
}

func newReceiptRouters(t *testing.T) receiptRouters {
	t.Helper()
	cfg := &config.Config{
		StorageLocalPath: t.TempDir(), SecretKey: "test-secret", PublicAPIURL: "http://localhost", APIPrefix: "/api",
		MaxStoragePerGroupGB: 10,
	}
	storage := storagesvc.New(cfg)
	require.NotNil(t, storage.Local())
	attRepo := repositories.NewAttachmentRepository(testDB)
	attachments := services.NewAttachmentService(cfg, attRepo, newTestGroupRepo(), storage)
	finance := services.NewFinanceService(newTestFinanceRepo(), newTestGroupRepo())
	finance.SetAttachments(attachments)
	receipts := services.NewExpenseReceiptService(newTestFinanceRepo(), newTestGroupRepo(), attRepo,
		repositories.NewExpenseAttachmentRepository(testDB), storage)

	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Route("/api/v1", func(r chi.Router) {
		NewFinanceHandler(finance).RegisterRoutes(r)
		NewExpenseReceiptHandler(receipts).RegisterRoutes(r)
		NewAttachmentHandler(attachments).RegisterRoutes(r)
	})
	return receiptRouters{api: r, storage: storage}
}

// A deleted expense takes its receipt photos with it: the file, the
// attachment, and the room they took in the household's storage. A photo
// another expense still shows stays.
func TestDeletingAnExpenseDeletesItsReceipts(t *testing.T) {
	routers := newReceiptRouters(t)
	h := newFinanceHousehold(t)
	adminTok := generateTestToken(h.admin.ID)
	ctx := context.Background()
	gid := h.group.ID.String()

	newExpense := func(description string) string {
		rec := execRequest(t, routers.api, "POST", "/api/v1/expenses", map[string]any{
			"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 4000, "currency": "USD", "description": description,
			"split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID},
		}, adminTok)
		requireStatus(t, rec, http.StatusCreated)
		var e models.Expense
		parseJSONResponse(t, rec, &e)
		return e.ID.String()
	}
	newReceipt := func(size int) *models.Attachment {
		id := uuid.New()
		a := &models.Attachment{
			ID: id, GroupID: h.group.ID, UserID: h.admin.ID, Purpose: "expense_receipt",
			ObjectKey:   "groups/" + gid + "/attachments/" + id.String() + "/receipt.jpg",
			ContentType: "image/jpeg", ByteSize: int64(size), Status: models.AttachmentStatusReady,
		}
		require.NoError(t, routers.storage.Upload(a.ObjectKey, make([]byte, size), a.ContentType))
		require.NoError(t, repositories.NewAttachmentRepository(testDB).Create(ctx, a))
		return a
	}
	attach := func(expenseID string, a *models.Attachment) {
		rec := execRequest(t, routers.api, "POST", "/api/v1/expenses/"+expenseID+"/receipts",
			map[string]any{"group_id": h.group.ID, "attachment_id": a.ID}, adminTok)
		requireStatus(t, rec, http.StatusNoContent)
	}
	usedBytes := func() int64 {
		rec := execRequest(t, routers.api, "GET", "/api/v1/attachments/storage-usage?group_id="+gid, nil, adminTok)
		requireStatus(t, rec, http.StatusOK)
		var usage struct {
			UsedBytes int64 `json:"used_bytes"`
		}
		parseJSONResponse(t, rec, &usage)
		return usage.UsedBytes
	}

	groceries, dinner := newExpense("Groceries"), newExpense("Dinner")
	own := newReceipt(3000)
	shared := newReceipt(500)
	attach(groceries, own)
	attach(groceries, shared)
	attach(dinner, shared)
	require.Equal(t, int64(3500), usedBytes())

	rec := execRequest(t, routers.api, "DELETE", "/api/v1/expenses/"+groceries, nil, adminTok)
	require.Less(t, rec.Code, 300, rec.Body.String())

	rec = execRequest(t, routers.api, "GET", "/api/v1/attachments/"+own.ID.String()+"/url?group_id="+gid, nil, adminTok)
	requireStatus(t, rec, http.StatusNotFound)
	_, err := routers.storage.Download(ctx, own.ObjectKey)
	require.Error(t, err, "the deleted expense's receipt file is still stored")
	require.Equal(t, int64(500), usedBytes())

	rec = execRequest(t, routers.api, "GET", "/api/v1/expenses/"+dinner+"/receipts?group_id="+gid, nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var left []map[string]any
	parseJSONResponse(t, rec, &left)
	require.Len(t, left, 1)
	require.Equal(t, shared.ID.String(), left[0]["attachment_id"])
	_, err = routers.storage.Download(ctx, shared.ObjectKey)
	require.NoError(t, err)
}
