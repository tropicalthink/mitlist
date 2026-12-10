package handlers

import (
	"context"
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

// The board lists its notes with their photos, so opening it costs one
// request instead of one more per note.
func TestPinwallList_CarriesEachNotesPhotos(t *testing.T) {
	clearTables(t)
	ctx := context.Background()

	user := createTestUser(t, "pinwalllist@example.com", "Password123!")
	groupRepo := newTestGroupRepo()
	group := &models.Group{Name: "Board", CreatedBy: user.ID}
	require.NoError(t, groupRepo.CreateGroup(ctx, group))
	require.NoError(t, groupRepo.CreateMembership(ctx, &models.GroupMembership{
		GroupID: group.ID, UserID: user.ID, Role: "member",
	}))

	pinRepo := repositories.NewPinwallRepository(testDB)
	attRepo := repositories.NewAttachmentRepository(testDB)
	postAttachRepo := repositories.NewPinwallAttachmentRepository(testDB)
	newPost := func(content string) *models.PinwallPost {
		p := &models.PinwallPost{GroupID: group.ID, UserID: user.ID, Content: content}
		require.NoError(t, pinRepo.CreatePost(ctx, p))
		return p
	}
	attach := func(p *models.PinwallPost, status models.AttachmentStatus) *models.Attachment {
		a := &models.Attachment{
			GroupID:     group.ID,
			UserID:      user.ID,
			Purpose:     "pinwall_media",
			ObjectKey:   "groups/" + group.ID.String() + "/attachments/" + uuid.New().String() + "/img.jpg",
			ContentType: "image/jpeg",
			ByteSize:    10,
			Status:      status,
		}
		require.NoError(t, attRepo.Create(ctx, a))
		require.NoError(t, postAttachRepo.Add(ctx, p.ID, a.ID))
		return a
	}
	twoPhotos := newPost("two photos")
	first := attach(twoPhotos, models.AttachmentStatusReady)
	second := attach(twoPhotos, models.AttachmentStatusReady)
	newPost("no photos")
	uploading := newPost("photo still uploading")
	attach(uploading, models.AttachmentStatusPending)

	storage := storagesvc.New(&config.Config{
		AWSAccessKeyID:     "test-access",
		AWSSecretAccessKey: "test-secret",
		AWSRegion:          "us-east-1",
		S3BucketName:       "test-bucket",
		S3EndpointURL:      "https://example.com",
	})
	svc := services.NewPinwallService(pinRepo, groupRepo)
	svc.SetMedia(services.NewPinwallMediaService(pinRepo, groupRepo, attRepo, postAttachRepo, storage))
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	NewPinwallHandler(svc).RegisterRoutes(r)

	rec := execRequest(t, r, "GET", "/pinwall/posts?group_id="+group.ID.String(), nil, generateTestToken(user.ID))
	requireStatus(t, rec, 200)
	var posts []struct {
		Content string            `json:"content"`
		Media   *[]map[string]any `json:"media"`
	}
	parseJSONResponse(t, rec, &posts)
	byContent := map[string]*[]map[string]any{}
	for _, p := range posts {
		byContent[p.Content] = p.Media
	}

	media := byContent["two photos"]
	require.NotNil(t, media)
	require.Len(t, *media, 2)
	ids := []any{(*media)[0]["attachment_id"], (*media)[1]["attachment_id"]}
	require.ElementsMatch(t, []any{first.ID.String(), second.ID.String()}, ids)
	require.NotEmpty(t, (*media)[0]["url"])
	// Present and empty: the client knows there is nothing to ask for.
	require.NotNil(t, byContent["no photos"])
	require.Empty(t, *byContent["no photos"])
	require.NotNil(t, byContent["photo still uploading"])
	require.Empty(t, *byContent["photo still uploading"])
}
