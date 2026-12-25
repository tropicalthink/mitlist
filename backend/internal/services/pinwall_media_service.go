package services

import (
	"context"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"errors"
	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	storagesvc "github.com/mitlist-app/mitlist/internal/services/storage"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
)

type PinwallMediaService struct {
	pinwallRepo    repositories.PinwallRepo
	groupRepo      repositories.GroupRepo
	attachRepo     repositories.AttachmentRepo
	postAttachRepo *repositories.PinwallAttachmentRepository
	storage        *storagesvc.Service
	hub            *sse.Hub // optional; nil leaves housemates' boards until their next refresh
}

func NewPinwallMediaService(
	pinwallRepo repositories.PinwallRepo,
	groupRepo repositories.GroupRepo,
	attachRepo repositories.AttachmentRepo,
	postAttachRepo *repositories.PinwallAttachmentRepository,
	storage *storagesvc.Service,
) *PinwallMediaService {
	return &PinwallMediaService{
		pinwallRepo:    pinwallRepo,
		groupRepo:      groupRepo,
		attachRepo:     attachRepo,
		postAttachRepo: postAttachRepo,
		storage:        storage,
	}
}

// SetHub lets a photo added to or taken off a note reach housemates with
// the board open: their apps refetch the notes on pinwall:post_updated.
func (s *PinwallMediaService) SetHub(h *sse.Hub) { s.hub = h }

func (s *PinwallMediaService) publishPostUpdated(groupID, postID uuid.UUID) {
	publishDomainEvent(s.hub, "pinwall:post_updated", groupID, map[string]string{"post_id": postID.String()})
}

type PinwallMediaItem = models.PinwallPostMedia

// fillPostMedia sets every post's Media from one query. The caller has
// already checked the reader belongs to the posts' household. A post whose
// photo cannot be signed keeps Media nil, so a client asks for it alone.
func (s *PinwallMediaService) fillPostMedia(ctx context.Context, posts []models.PinwallPost) error {
	if len(posts) == 0 {
		return nil
	}
	ids := make([]uuid.UUID, len(posts))
	for i, p := range posts {
		ids[i] = p.ID
	}
	byPost, err := s.postAttachRepo.ListReadyAttachmentsByPosts(ctx, ids)
	if err != nil {
		return err
	}
	s.setPostMedia(posts, byPost)
	return nil
}

// photosOfPage reads the photos of a page of notes beside the page itself.
func (s *PinwallMediaService) photosOfPage(ctx context.Context, groupID uuid.UUID, limit, offset int) (map[uuid.UUID][]models.Attachment, error) {
	return s.postAttachRepo.ListReadyAttachmentsOfPage(ctx, groupID, limit, offset)
}

func (s *PinwallMediaService) setPostMedia(posts []models.PinwallPost, byPost map[uuid.UUID][]models.Attachment) {
	for i := range posts {
		atts := byPost[posts[i].ID]
		media := make([]models.PinwallPostMedia, 0, len(atts))
		for _, a := range atts {
			url := s.storage.GetURL(a.ObjectKey)
			if url == "" {
				media = nil
				break
			}
			media = append(media, models.PinwallPostMedia{
				AttachmentID: a.ID.String(),
				ContentType:  a.ContentType,
				ByteSize:     a.ByteSize,
				CreatedAt:    a.CreatedAt,
				URL:          url,
			})
		}
		if media != nil {
			posts[i].Media = &media
		}
	}
}

func (s *PinwallMediaService) requireMembership(ctx context.Context, userID, groupID uuid.UUID) error {
	return requireGroupMember(ctx, s.groupRepo, groupID, userID)
}

func (s *PinwallMediaService) Attach(ctx context.Context, userID, groupID, postID, attachmentID uuid.UUID) error {
	if groupID == uuid.Nil {
		return &api.ValidationError{Field: "group_id", Message: "group_id is required"}
	}
	if err := s.requireMembership(ctx, userID, groupID); err != nil {
		return err
	}

	post, err := s.pinwallRepo.GetPostByID(ctx, postID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return &api.NotFoundError{Resource: "pinwall post", ID: postID.String()}
		}
		return err
	}
	if post.GroupID != groupID {
		return &api.PermissionDeniedError{Message: "post does not belong to this group"}
	}

	att, err := s.attachRepo.GetByID(ctx, attachmentID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return &api.NotFoundError{Resource: "attachment", ID: attachmentID.String()}
		}
		return err
	}
	if att.GroupID != groupID {
		return &api.PermissionDeniedError{Message: "attachment does not belong to this group"}
	}
	if att.Status != models.AttachmentStatusReady {
		return &api.ValidationError{Message: "attachment not ready"}
	}

	if err := s.postAttachRepo.Add(ctx, postID, attachmentID); err != nil {
		return err
	}
	s.publishPostUpdated(groupID, postID)
	return nil
}

func (s *PinwallMediaService) List(ctx context.Context, userID, groupID, postID uuid.UUID) ([]PinwallMediaItem, error) {
	if groupID == uuid.Nil {
		return nil, &api.ValidationError{Field: "group_id", Message: "group_id is required"}
	}
	var atts []models.Attachment
	err := trip.Together(ctx, func(ctx context.Context) error {
		return s.requireMembership(ctx, userID, groupID)
	}, func(ctx context.Context) error {
		post, err := s.pinwallRepo.GetPostByID(ctx, postID)
		if err != nil {
			if errors.Is(err, pgx.ErrNoRows) {
				return &api.NotFoundError{Resource: "pinwall post", ID: postID.String()}
			}
			return err
		}
		if post.GroupID != groupID {
			return &api.PermissionDeniedError{Message: "post does not belong to this group"}
		}
		return nil
	}, func(ctx context.Context) (err error) {
		atts, err = s.postAttachRepo.ListReadyAttachmentsByPost(ctx, postID)
		return err
	})
	if err != nil {
		return nil, err
	}

	out := make([]PinwallMediaItem, 0, len(atts))
	for _, a := range atts {
		url := s.storage.GetURL(a.ObjectKey)
		if url == "" {
			return nil, fmt.Errorf("failed to presign media url")
		}
		out = append(out, PinwallMediaItem{
			AttachmentID: a.ID.String(),
			ContentType:  a.ContentType,
			ByteSize:     a.ByteSize,
			CreatedAt:    a.CreatedAt,
			URL:          url,
		})
	}
	return out, nil
}

func (s *PinwallMediaService) Detach(ctx context.Context, userID, groupID, postID, attachmentID uuid.UUID) error {
	if groupID == uuid.Nil {
		return &api.ValidationError{Field: "group_id", Message: "group_id is required"}
	}
	if err := s.requireMembership(ctx, userID, groupID); err != nil {
		return err
	}

	post, err := s.pinwallRepo.GetPostByID(ctx, postID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return &api.NotFoundError{Resource: "pinwall post", ID: postID.String()}
		}
		return err
	}
	if post.GroupID != groupID {
		return &api.PermissionDeniedError{Message: "post does not belong to this group"}
	}

	if err := s.postAttachRepo.Remove(ctx, postID, attachmentID); err != nil {
		if err == pgx.ErrNoRows {
			return &api.NotFoundError{Resource: "pinwall attachment", ID: attachmentID.String()}
		}
		return err
	}
	s.publishPostUpdated(groupID, postID)
	return nil
}
