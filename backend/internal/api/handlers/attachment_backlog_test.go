package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
)

// startUpload asks for an upload intent and returns the attachment id and
// object key, as the app does before it sends the bytes.
func (w storedFilesWorld) startUpload(t *testing.T, size int) (uuid.UUID, string) {
	t.Helper()
	rec := execRequest(t, w.api, "POST", "/api/v1/attachments/upload-intent", map[string]any{
		"group_id": w.group.ID, "purpose": "list_item_photo", "filename": "note.txt",
		"content_type": "text/plain", "byte_size": size,
	}, w.token)
	requireStatus(t, rec, http.StatusCreated)
	var intent struct {
		ObjectKey  string `json:"object_key"`
		Attachment struct {
			ID uuid.UUID `json:"id"`
		} `json:"attachment"`
	}
	parseJSONResponse(t, rec, &intent)
	return intent.Attachment.ID, intent.ObjectKey
}

// A finalize whose answer was lost is retried; the upload is finished, and
// the retry says so instead of failing.
func TestARetriedFinalizeSucceeds(t *testing.T) {
	w := newStoredFilesWorld(t)
	id, key := w.startUpload(t, 12)
	require.NoError(t, w.cnt.Storage().Upload(key, []byte("hello world!"), "text/plain"))

	for range 2 {
		rec := execRequest(t, w.api, "POST", "/api/v1/attachments/"+id.String()+"/finalize",
			map[string]any{"group_id": w.group.ID}, w.token)
		requireStatus(t, rec, http.StatusOK)
	}
	require.Equal(t, int64(12), w.usedBytes(t), "the retry charges nothing more")
}

// A photo uploaded and never attached (the sheet was closed) is deleted once
// it has waited long enough for an offline attach; an attached one stays.
func TestAnUploadNeverAttachedIsReaped(t *testing.T) {
	w := newStoredFilesWorld(t)
	ctx := context.Background()
	stray := w.storeFile(t, 100)
	recent := w.storeFile(t, 100)
	kept := w.storeFile(t, 100)
	_, err := testDB.Exec(ctx, `UPDATE attachments SET created_at = NOW() - INTERVAL '8 days' WHERE id = ANY($1)`,
		[]uuid.UUID{stray.ID, kept.ID})
	require.NoError(t, err)
	lists := newTestListRepo()
	list := &models.List{GroupID: w.group.ID, Name: "Photos", Type: "shopping"}
	require.NoError(t, lists.CreateList(ctx, list))
	item := &models.ListItem{ListID: list.ID, Name: "milk", AddedBy: &w.admin.ID}
	require.NoError(t, lists.CreateItem(ctx, item))
	require.NoError(t, repositories.NewListItemAttachmentRepository(testDB).Add(ctx, item.ID, kept.ID))
	require.Equal(t, int64(300), w.usedBytes(t))

	_, err = w.cnt.AttachmentService().CleanupExpiredUploads(ctx)
	require.NoError(t, err)

	require.False(t, w.isStored(t, stray), "the stray upload's file is deleted")
	require.True(t, w.isStored(t, recent), "a recent upload may still be attached")
	require.True(t, w.isStored(t, kept), "an attached photo stays")
	require.Equal(t, int64(200), w.usedBytes(t), "the stray upload's bytes go back to the household")
}

// An upload still in flight when its household is deleted lands its file
// after the delete. The file is deleted once its upload URL has expired.
func TestAFileUploadedIntoADeletedHouseholdIsDeleted(t *testing.T) {
	w := newStoredFilesWorld(t)
	ctx := context.Background()
	_, key := w.startUpload(t, 12)

	rec := execRequest(t, w.api, "DELETE", "/api/v1/groups/"+w.group.ID.String(), nil, w.token)
	require.Less(t, rec.Code, 300, rec.Body.String())
	// The upload's PUT arrives after the delete, and after the delete's own
	// sweep of the household's files.
	time.Sleep(500 * time.Millisecond)
	require.NoError(t, w.cnt.Storage().Upload(key, []byte("hello world!"), "text/plain"))

	_, err := testDB.Exec(ctx, `UPDATE stored_file_deletions SET delete_after = NOW() - INTERVAL '1 minute'`)
	require.NoError(t, err)
	_, err = w.cnt.AttachmentService().CleanupExpiredUploads(ctx)
	require.NoError(t, err)
	_, err = w.cnt.Storage().Download(ctx, key)
	require.Error(t, err, "the late file is deleted")
	keys, err := repositories.NewAttachmentRepository(testDB).DueFileDeletions(ctx, time.Now(), 10)
	require.NoError(t, err)
	require.Empty(t, keys)
}

// A deleted household's files were deleted once, beside the answer: what a
// restart or a storage outage cut short stayed for good, known to nobody.
func TestADeletedHouseholdsFilesAreQueued(t *testing.T) {
	w := newStoredFilesWorld(t)
	ctx := context.Background()
	key := w.storeFile(t, 100).ObjectKey
	rec := execRequest(t, w.api, "DELETE", "/api/v1/groups/"+w.group.ID.String(), nil, w.token)
	require.Less(t, rec.Code, 300, rec.Body.String())
	keys, err := repositories.NewAttachmentRepository(testDB).DueFileDeletions(ctx, time.Now().Add(time.Second), 10)
	require.NoError(t, err)
	require.Equal(t, []string{key}, keys)
}
