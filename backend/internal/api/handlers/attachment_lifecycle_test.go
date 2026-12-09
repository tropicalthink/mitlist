package handlers

import (
	"context"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/container"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// storedFilesWorld serves the attachment, pinwall, list and household routes
// as the API server wires them, over one local-disk store with a 10 GB
// household quota, for a household with an admin.
type storedFilesWorld struct {
	cnt   *container.Container
	api   chi.Router
	group *models.Group
	admin *models.User
	token string
}

func newStoredFilesWorld(t *testing.T) storedFilesWorld {
	t.Helper()
	clearTables(t)
	cfg := &config.Config{
		StorageLocalPath: t.TempDir(), SecretKey: "test-secret", PublicAPIURL: "http://localhost", APIPrefix: "/api",
		MaxFileSizeBytes: 10 << 20, MaxStoragePerGroupGB: 10,
	}
	cnt := container.New(cfg, testDB, logger.New("test"))
	// The event hub holds a pooled connection for LISTEN until closed, and an
	// unreleased connection keeps the test pool from closing.
	t.Cleanup(cnt.SSEHub().Close)
	require.NotNil(t, cnt.Storage().Local())

	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Route("/api/v1", func(r chi.Router) {
		NewAttachmentHandler(cnt.AttachmentService()).RegisterRoutes(r)
		NewPinwallHandler(cnt.PinwallService()).RegisterRoutes(r)
		NewListHandler(cnt.ListService(), nil).RegisterRoutes(r)
		NewGroupHandler(cnt.GroupService()).RegisterRoutes(r)
	})

	admin := createTestUser(t, "files-admin@example.com", "Password123!")
	group := createGroceryTestGroup(t, admin.ID, "Files")
	return storedFilesWorld{cnt: cnt, api: r, group: group, admin: admin, token: generateTestToken(admin.ID)}
}

// storeFile puts a ready attachment of size bytes in the household, file and
// all, as a finished upload leaves it.
func (w storedFilesWorld) storeFile(t *testing.T, size int) *models.Attachment {
	t.Helper()
	id := uuid.New()
	a := &models.Attachment{
		ID: id, GroupID: w.group.ID, UserID: w.admin.ID, Purpose: "photo",
		ObjectKey:   "groups/" + w.group.ID.String() + "/attachments/" + id.String() + "/photo.jpg",
		ContentType: "image/jpeg", ByteSize: int64(size), Status: models.AttachmentStatusReady,
	}
	require.NoError(t, w.cnt.Storage().Upload(a.ObjectKey, make([]byte, size), a.ContentType))
	require.NoError(t, repositories.NewAttachmentRepository(testDB).Create(context.Background(), a))
	return a
}

func (w storedFilesWorld) isStored(t *testing.T, a *models.Attachment) bool {
	t.Helper()
	_, err := w.cnt.Storage().Download(context.Background(), a.ObjectKey)
	return err == nil
}

func (w storedFilesWorld) usedBytes(t *testing.T) int64 {
	t.Helper()
	rec := execRequest(t, w.api, "GET", "/api/v1/attachments/storage-usage?group_id="+w.group.ID.String(), nil, w.token)
	requireStatus(t, rec, http.StatusOK)
	var usage struct {
		UsedBytes int64 `json:"used_bytes"`
	}
	parseJSONResponse(t, rec, &usage)
	return usage.UsedBytes
}

// A household whose quota is 3 GB or more can finish an upload: the quota
// once failed to encode as a 32-bit parameter at finalize, after the upload
// intent had been fixed for the same reason.
func TestAnUploadFinishesUnderAQuotaAboveTwoGigabytes(t *testing.T) {
	w := newStoredFilesWorld(t)

	rec := execRequest(t, w.api, "POST", "/api/v1/attachments/upload-intent", map[string]any{
		"group_id": w.group.ID, "purpose": "list_item_photo", "filename": "note.txt",
		"content_type": "text/plain", "byte_size": 12,
	}, w.token)
	requireStatus(t, rec, http.StatusCreated)
	var intent struct {
		ObjectKey  string `json:"object_key"`
		Attachment struct {
			ID uuid.UUID `json:"id"`
		} `json:"attachment"`
	}
	parseJSONResponse(t, rec, &intent)
	require.NoError(t, w.cnt.Storage().Upload(intent.ObjectKey, []byte("hello world!"), "text/plain"))

	rec = execRequest(t, w.api, "POST", "/api/v1/attachments/"+intent.Attachment.ID.String()+"/finalize",
		map[string]any{"group_id": w.group.ID}, w.token)
	requireStatus(t, rec, http.StatusOK)
	require.Equal(t, int64(12), w.usedBytes(t))
}

// A deleted pinwall note takes its photos with it: the file and the room it
// took in the household's storage. A photo another note still shows stays.
func TestDeletingAPinwallNoteDeletesItsPhotos(t *testing.T) {
	w := newStoredFilesWorld(t)
	ctx := context.Background()
	pins := repositories.NewPinwallRepository(testDB)
	links := repositories.NewPinwallAttachmentRepository(testDB)
	note := func() *models.PinwallPost {
		p := &models.PinwallPost{GroupID: w.group.ID, UserID: w.admin.ID, Content: "note"}
		require.NoError(t, pins.CreatePost(ctx, p))
		return p
	}
	doomed, kept := note(), note()
	own, shared := w.storeFile(t, 3000), w.storeFile(t, 500)
	require.NoError(t, links.Add(ctx, doomed.ID, own.ID))
	require.NoError(t, links.Add(ctx, doomed.ID, shared.ID))
	require.NoError(t, links.Add(ctx, kept.ID, shared.ID))
	require.Equal(t, int64(3500), w.usedBytes(t))

	rec := execRequest(t, w.api, "DELETE", "/api/v1/pinwall/posts/"+doomed.ID.String()+"?group_id="+w.group.ID.String(), nil, w.token)
	requireStatus(t, rec, http.StatusNoContent)

	require.False(t, w.isStored(t, own), "the deleted note's photo is still stored")
	require.Equal(t, int64(500), w.usedBytes(t))
	require.True(t, w.isStored(t, shared))
}

// A deleted list takes the photos of its items with it, those of items
// already deleted from it included.
func TestDeletingAListDeletesItsItemPhotos(t *testing.T) {
	w := newStoredFilesWorld(t)
	ctx := context.Background()
	lists := newTestListRepo()
	links := repositories.NewListItemAttachmentRepository(testDB)
	list := &models.List{GroupID: w.group.ID, Name: "Shop", Type: "shopping"}
	require.NoError(t, lists.CreateList(ctx, list))
	item := func(name string) *models.ListItem {
		it := &models.ListItem{ListID: list.ID, Name: name, AddedBy: &w.admin.ID}
		require.NoError(t, lists.CreateItem(ctx, it))
		return it
	}
	milk, eggs := item("milk"), item("eggs")
	milkPhoto, eggsPhoto := w.storeFile(t, 2000), w.storeFile(t, 700)
	require.NoError(t, links.Add(ctx, milk.ID, milkPhoto.ID))
	require.NoError(t, links.Add(ctx, eggs.ID, eggsPhoto.ID))
	require.NoError(t, lists.SoftDeleteItem(ctx, eggs.ID))
	require.Equal(t, int64(2700), w.usedBytes(t))

	rec := execRequest(t, w.api, "DELETE", "/api/v1/lists/"+list.ID.String(), nil, w.token)
	require.Less(t, rec.Code, 300, rec.Body.String())

	require.False(t, w.isStored(t, milkPhoto), "the deleted list's item photo is still stored")
	require.False(t, w.isStored(t, eggsPhoto), "the photo of an item deleted earlier is still stored")
	require.Equal(t, int64(0), w.usedBytes(t))
}

// A deleted household leaves none of its files behind in storage.
func TestDeletingAHouseholdDeletesItsFiles(t *testing.T) {
	w := newStoredFilesWorld(t)
	photo := w.storeFile(t, 1200)

	rec := execRequest(t, w.api, "DELETE", "/api/v1/groups/"+w.group.ID.String(), nil, w.token)
	require.Less(t, rec.Code, 300, rec.Body.String())

	require.Eventually(t, func() bool { return !w.isStored(t, photo) }, 5*time.Second, 20*time.Millisecond,
		"the deleted household's photo is still stored")
}

// A long file name in a script of several bytes a letter still uploads: the
// name was cut mid-letter into a key the database refused.
func TestAnUploadWithALongNonLatinFileNameStarts(t *testing.T) {
	w := newStoredFilesWorld(t)

	rec := execRequest(t, w.api, "POST", "/api/v1/attachments/upload-intent", map[string]any{
		"group_id": w.group.ID, "purpose": "list_item_photo", "filename": "IMG_" + strings.Repeat("截图", 30) + ".jpg",
		"content_type": "image/jpeg", "byte_size": 10,
	}, w.token)
	requireStatus(t, rec, http.StatusCreated)
}
