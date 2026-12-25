package services

import (
	"context"
	"encoding/json"
	"errors"
	"math"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/replay"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// maxNoteLength is the most characters a note's text holds, as the app's
// composer and note editor count them (not bytes: "ä" is one).
const maxNoteLength = 2000

type PinwallService struct {
	repo        repositories.PinwallRepo
	groupRepo   repositories.GroupRepo
	hub         *sse.Hub             // optional; nil disables SSE broadcasts
	media       *PinwallMediaService // optional; nil leaves the lists without photos
	attachments attachmentDeleter    // optional; nil leaves a deleted note's photos stored
}

func NewPinwallService(repo repositories.PinwallRepo, groupRepo repositories.GroupRepo) *PinwallService {
	return &PinwallService{repo: repo, groupRepo: groupRepo}
}

// SetHub injects the SSE hub so pinwall changes broadcast to the household in
// real time. Without a hub, the board only updates on manual refresh.
func (s *PinwallService) SetHub(h *sse.Hub) { s.hub = h }

// SetMedia lets the post lists carry each note's photos (see
// models.PinwallPost.Media).
func (s *PinwallService) SetMedia(m *PinwallMediaService) { s.media = m }

// listWithMedia lists a household's posts with their photos. The photos are
// best effort: without them a client asks per note, which beats no board.
func (s *PinwallService) listWithMedia(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.PinwallPost, error) {
	var posts []models.PinwallPost
	var photos map[uuid.UUID][]models.Attachment
	var noPhotos error
	err := trip.Together(ctx,
		func(ctx context.Context) (err error) {
			posts, err = s.repo.ListPostsByGroup(ctx, groupID, limit, offset)
			return err
		},
		func(ctx context.Context) error {
			if s.media != nil {
				photos, noPhotos = s.media.photosOfPage(ctx, groupID, limit, offset)
			}
			return nil
		})
	if err != nil || s.media == nil {
		return posts, err
	}
	if noPhotos == nil && photos != nil {
		s.media.setPostMedia(posts, photos)
		return posts, nil
	}
	if err := s.media.fillPostMedia(ctx, posts); err != nil {
		log.Warn().Err(err).Str("group_id", groupID.String()).Msg("pinwall list without photos")
	}
	return posts, nil
}

// SetAttachments injects the attachment service that deletes the photos a
// deleted note leaves behind.
func (s *PinwallService) SetAttachments(a attachmentDeleter) { s.attachments = a }

// publishPost emits an SSE event for a pinwall post change. The payload carries
// just the post id; clients reconcile against their cache (refetch on create,
// remove on delete) so they never trust unauthenticated event bodies.
// publishPost tells the household's open boards about a note. user_id names
// who did it, so a board can say "Sam pinned this." or "Sam moved this." as
// the change lands (plan 072); older apps read only post_id.
func (s *PinwallService) publishPost(eventType string, groupID, postID, userID uuid.UUID) {
	if s.hub == nil {
		return
	}
	data, _ := json.Marshal(map[string]string{"post_id": postID.String(), "user_id": userID.String()})
	s.hub.Publish(groupID.String(), sse.Event{
		Type:    eventType,
		GroupID: groupID.String(),
		Payload: data,
	})
}

func (s *PinwallService) requireMembership(ctx context.Context, userID, groupID uuid.UUID) error {
	return requireGroupMember(ctx, s.groupRepo, groupID, userID)
}

func (s *PinwallService) CreatePost(
	ctx context.Context,
	user *models.User,
	groupID uuid.UUID,
	content, color string,
	remindAt *time.Time,
	link *models.PinwallLink,
) (*models.PinwallPost, error) {
	if !user.IsActive || !user.IsVerified {
		return nil, &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	// No text is fine: a note can be just a photo, attached once it exists.
	content = strings.TrimSpace(content)
	var wrong error
	if utf8.RuneCountInString(content) > maxNoteLength {
		wrong = &api.ValidationError{Field: "content", Message: "content is too long"}
	}

	// A reminder time already past is kept: a note pinned offline reaches
	// the server after its reminder time (or comes from a phone whose clock
	// runs behind), and then its reminder goes out at once. Refusing it lost
	// the whole note in the app's outbox.
	if remindAt != nil {
		t := remindAt.UTC()
		remindAt = &t
	}

	p := &models.PinwallPost{
		GroupID:  groupID,
		UserID:   user.ID,
		Content:  content,
		RemindAt: remindAt,
	}
	if models.ValidPinwallNoteColors[color] {
		p.Color = &color
	}
	if link != nil {
		p.LinkedEntityType = &link.Type
		p.LinkedEntityID = &link.ID
	}
	created := func(p *models.PinwallPost) (*models.PinwallPost, error) {
		s.publishPost("pinwall:post_created", groupID, p.ID, user.ID)
		// A new note has no photos: said here, the app does not ask for them.
		p.Media = &[]models.PinwallPostMedia{}
		return p, nil
	}
	if id := replay.Next(ctx, "note"); id != uuid.Nil && wrong == nil {
		note := *p
		note.ID = id
		if err := s.repo.CreatePostAhead(ctx, &note); err == nil {
			return created(&note)
		} else if !errors.Is(err, trip.ErrWaits) {
			return nil, err
		}
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	if wrong != nil {
		return nil, wrong
	}
	if done, err := createOnce(ctx, "note", &p.ID, func(id uuid.UUID) error {
		made, err := s.repo.GetPostByID(ctx, id)
		if err == nil {
			p = made
			s.publishPost("pinwall:post_created", groupID, p.ID, user.ID)
		}
		return err
	}); done || err != nil {
		return p, err
	}
	if err := s.repo.CreatePost(ctx, p); err != nil {
		return nil, err
	}
	return created(p)
}

func (s *PinwallService) ListPosts(ctx context.Context, user *models.User, groupID uuid.UUID, limit, offset int) ([]models.PinwallPost, error) {
	if !user.IsActive || !user.IsVerified {
		return nil, &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	return s.listWithMedia(ctx, groupID, limit, offset)
}

// listPostsForMember is for composite services that have already proved
// membership. User status is still checked because it is part of pinwall read
// authorization independently of household membership.
func (s *PinwallService) listPostsForMember(ctx context.Context, user *models.User, groupID uuid.UUID, limit, offset int) ([]models.PinwallPost, error) {
	if !user.IsActive || !user.IsVerified {
		return nil, &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	return s.listWithMedia(ctx, groupID, limit, offset)
}

// DeletePost deletes a post; any group member may delete.
func (s *PinwallService) DeletePost(ctx context.Context, user *models.User, groupID, postID uuid.UUID) error {
	if !user.IsActive || !user.IsVerified {
		return &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	if err := s.repo.DeletePostAhead(ctx, user.ID, groupID, postID); err == nil {
		s.publishPost("pinwall:post_deleted", groupID, postID, user.ID)
		return nil
	} else if !errors.Is(err, trip.ErrWaits) {
		return err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return err
	}

	existing, err := s.repo.GetPostByID(ctx, postID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return &api.NotFoundError{Resource: "pinwall post", ID: postID.String()}
		}
		return err
	}
	if existing.GroupID != groupID {
		return &api.PermissionDeniedError{Message: "post does not belong to this group"}
	}

	photos, err := s.repo.DeletePost(ctx, postID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return &api.NotFoundError{Resource: "pinwall post", ID: postID.String()}
		}
		return err
	}
	s.publishPost("pinwall:post_deleted", groupID, postID, user.ID)
	if s.attachments != nil && len(photos) > 0 {
		if err := s.attachments.DeleteOrphaned(ctx, groupID, photos); err != nil {
			// The note is gone; failing the request would only make the app
			// retry a delete that 404s.
			log.Warn().Err(err).Str("post_id", postID.String()).Msg("delete photos of a deleted pinwall note")
		}
	}
	return nil
}

// UpdatePost edits a note's content, presentation (color, size) and
// reminder. Any group member may edit, matching delete's household-owned
// semantics. A nil field is left unchanged; an empty-string color/size clears
// the choice back to the client default. A reminder moved to another time is
// sent again even when the old one already went out; one given back at the
// same time keeps its delivery, so saving a note does not repeat it. As on
// create, a time already past is kept and goes out at once (an edit queued
// offline arrives late). Broadcasts pinwall:post_updated so open boards and
// hubs reconcile.
func (s *PinwallService) UpdatePost(
	ctx context.Context,
	user *models.User,
	groupID, postID uuid.UUID,
	content, color, size *string,
	reminder *models.PinwallReminderEdit,
) (*models.PinwallPost, error) {
	if !user.IsActive || !user.IsVerified {
		return nil, &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	edit, wrong := noteEdit(content, color, size, reminder)
	if wrong == nil {
		saved, err := s.repo.UpdatePostAhead(ctx, user.ID, groupID, postID, edit)
		if err == nil {
			s.publishPost("pinwall:post_updated", groupID, postID, user.ID)
			return saved, nil
		}
		if !errors.Is(err, trip.ErrWaits) {
			return nil, err
		}
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}

	existing, err := s.repo.GetPostByID(ctx, postID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "pinwall post", ID: postID.String()}
		}
		return nil, err
	}
	if existing.GroupID != groupID {
		return nil, &api.PermissionDeniedError{Message: "post does not belong to this group"}
	}

	if wrong != nil {
		return nil, wrong
	}
	if edit.Content != nil {
		existing.Content = *edit.Content
	}
	if edit.Color != nil {
		existing.Color = orNil(*edit.Color)
	}
	if edit.Size != nil {
		existing.Size = orNil(*edit.Size)
	}
	if reminder = edit.Reminder; reminder != nil && sameReminderTime(existing.RemindAt, reminder.At) {
		reminder = nil
	}

	if err := s.repo.UpdatePost(ctx, postID, existing.Content, existing.Color, existing.Size, reminder); err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "pinwall post", ID: postID.String()}
		}
		return nil, err
	}
	if reminder != nil {
		existing.RemindAt = reminder.At
		existing.ReminderSentAt = nil
	}
	s.publishPost("pinwall:post_updated", groupID, postID, user.ID)
	return existing, nil
}

// noteEdit is an edit as it may be saved.
func noteEdit(content, color, size *string, reminder *models.PinwallReminderEdit) (edit models.PinwallPostEdit, wrong error) {
	trimmed := func(s *string) *string {
		if s == nil {
			return nil
		}
		t := strings.TrimSpace(*s)
		return &t
	}
	edit = models.PinwallPostEdit{Content: trimmed(content), Color: trimmed(color), Size: trimmed(size)}
	if edit.Content != nil && utf8.RuneCountInString(*edit.Content) > maxNoteLength {
		return edit, &api.ValidationError{Field: "content", Message: "content is too long"}
	}
	if edit.Color != nil && *edit.Color != "" && !models.ValidPinwallNoteColors[*edit.Color] {
		return edit, &api.ValidationError{Field: "color", Message: "unknown note color"}
	}
	if edit.Size != nil && *edit.Size != "" && !models.ValidPinwallNoteSizes[*edit.Size] {
		return edit, &api.ValidationError{Field: "size", Message: "unknown note size"}
	}
	if reminder != nil {
		edit.Reminder = &models.PinwallReminderEdit{}
		if reminder.At != nil {
			t := reminder.At.UTC()
			edit.Reminder.At = &t
		}
	}
	return edit, nil
}

func orNil(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

// UpdatePostPosition moves a note on the shared cork board. Any group member may
// rearrange the board. Broadcasts pinwall:post_moved so open boards reconcile.
func (s *PinwallService) UpdatePostPosition(
	ctx context.Context,
	user *models.User,
	groupID, postID uuid.UUID,
	x, y float64,
) (*models.PinwallPost, error) {
	if !user.IsActive || !user.IsVerified {
		return nil, &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	// Guard against NaN/Inf and absurd coordinates. The board is a bounded
	// logical space on the client; a generous cap here keeps the data sane
	// without hard-coupling to the exact client dimensions.
	const maxCoord = 1_000_000
	placed := !(math.IsNaN(x) || math.IsNaN(y) || math.IsInf(x, 0) || math.IsInf(y, 0) ||
		x < 0 || y < 0 || x > maxCoord || y > maxCoord)
	if placed {
		saved, err := s.repo.UpdatePostPositionAhead(ctx, user.ID, groupID, postID, x, y)
		if err == nil {
			s.publishPost("pinwall:post_moved", groupID, postID, user.ID)
			return saved, nil
		}
		if !errors.Is(err, trip.ErrWaits) {
			return nil, err
		}
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	if !placed {
		return nil, &api.ValidationError{Field: "position", Message: "x and y must be finite, non-negative coordinates"}
	}

	existing, err := s.repo.GetPostByID(ctx, postID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "pinwall post", ID: postID.String()}
		}
		return nil, err
	}
	if existing.GroupID != groupID {
		return nil, &api.PermissionDeniedError{Message: "post does not belong to this group"}
	}

	if err := s.repo.UpdatePostPosition(ctx, postID, x, y); err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "pinwall post", ID: postID.String()}
		}
		return nil, err
	}
	existing.PosX = &x
	existing.PosY = &y
	s.publishPost("pinwall:post_moved", groupID, postID, user.ID)
	return existing, nil
}

// sameReminderTime reports whether two reminder times are the same moment, to
// the microsecond PostgreSQL keeps.
func sameReminderTime(a, b *time.Time) bool {
	if a == nil || b == nil {
		return a == nil && b == nil
	}
	return a.Truncate(time.Microsecond).Equal(b.Truncate(time.Microsecond))
}
