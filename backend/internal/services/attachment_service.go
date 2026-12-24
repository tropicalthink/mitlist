package services

import (
	"context"
	"errors"
	"fmt"
	"mime"
	"net/http"
	"path"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	imagesvc "github.com/mitlist-app/mitlist/internal/services/image"
	storagesvc "github.com/mitlist-app/mitlist/internal/services/storage"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/watch"
)

var allowedContentTypes = map[string]bool{
	"application/octet-stream": true,
	"image/jpeg":               true,
	"image/png":                true,
	"image/gif":                true,
	"image/webp":               true,
	"image/heic":               true,
	"image/heif":               true,
	"application/pdf":          true,
	"text/plain":               true,
	"text/csv":                 true,
}

type AttachmentService struct {
	cfg       *config.Config
	repo      repositories.AttachmentRepo
	groupRepo repositories.GroupRepo
	storage   attachmentStorage
	imaging   *imagesvc.Service
	hub       *sse.Hub
}

// SetHub injects the household event hub for attachment lifecycle changes.
func (s *AttachmentService) SetHub(h *sse.Hub) { s.hub = h }

type attachmentStorage interface {
	GetUploadURL(key string, contentType string, contentLength int64, expires time.Duration) string
	GetURL(key string) string
	Delete(key string) error
	HeadObjectSize(ctx context.Context, key string) (int64, error)
	Download(ctx context.Context, key string) ([]byte, error)
	Upload(key string, data []byte, contentType string) error
}

func NewAttachmentService(cfg *config.Config, repo repositories.AttachmentRepo, groupRepo repositories.GroupRepo, storage *storagesvc.Service) *AttachmentService {
	return NewAttachmentServiceWithStorage(cfg, repo, groupRepo, storage)
}

func NewAttachmentServiceWithStorage(cfg *config.Config, repo repositories.AttachmentRepo, groupRepo repositories.GroupRepo, storage attachmentStorage) *AttachmentService {
	return &AttachmentService{
		cfg:       cfg,
		repo:      repo,
		groupRepo: groupRepo,
		storage:   storage,
		imaging:   imagesvc.New(),
	}
}

type CreateUploadIntentInput struct {
	GroupID     uuid.UUID `json:"group_id"`
	Purpose     string    `json:"purpose"`
	Filename    string    `json:"filename"`
	ContentType string    `json:"content_type"`
	ByteSize    int64     `json:"byte_size"`
}

type UploadIntent struct {
	Attachment *models.Attachment `json:"attachment"`
	ObjectKey  string             `json:"object_key"`
	UploadURL  string             `json:"upload_url"`
	ExpiresIn  int                `json:"expires_in"`
}

type StorageUsage struct {
	UsedBytes      int64 `json:"used_bytes"`
	ReservedBytes  int64 `json:"reserved_bytes"`
	LimitBytes     int64 `json:"limit_bytes"`
	AvailableBytes int64 `json:"available_bytes"`
	Unlimited      bool  `json:"unlimited"`
}

func (s *AttachmentService) requireMembership(ctx context.Context, userID, groupID uuid.UUID) error {
	return requireGroupMember(ctx, s.groupRepo, groupID, userID)
}

func (s *AttachmentService) GetStorageUsage(ctx context.Context, user *models.User, groupID uuid.UUID) (*StorageUsage, error) {
	if user == nil {
		return nil, api.ErrUnauthorized
	}
	if !user.IsActive || !user.IsVerified {
		return nil, &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	if groupID == uuid.Nil {
		return nil, &api.ValidationError{Field: "group_id", Message: "group_id is required"}
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}

	usage, err := s.repo.GetStorageUsage(ctx, groupID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "group", ID: groupID.String()}
		}
		return nil, err
	}
	limit := s.storageLimitBytes()
	available := int64(0)
	if limit > 0 {
		available = limit - usage.UsedBytes - usage.ReservedBytes
		if available < 0 {
			available = 0
		}
	}
	return &StorageUsage{
		UsedBytes:      usage.UsedBytes,
		ReservedBytes:  usage.ReservedBytes,
		LimitBytes:     limit,
		AvailableBytes: available,
		Unlimited:      limit <= 0,
	}, nil
}

func (s *AttachmentService) CreateUploadIntent(ctx context.Context, user *models.User, in CreateUploadIntentInput) (*UploadIntent, error) {
	if user == nil {
		return nil, api.ErrUnauthorized
	}
	if !user.IsActive || !user.IsVerified {
		return nil, &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	if in.GroupID == uuid.Nil {
		return nil, &api.ValidationError{Field: "group_id", Message: "group_id is required"}
	}
	if err := s.requireMembership(ctx, user.ID, in.GroupID); err != nil {
		return nil, err
	}

	in.Purpose = strings.TrimSpace(in.Purpose)
	if in.Purpose == "" {
		return nil, &api.ValidationError{Field: "purpose", Message: "purpose is required"}
	}
	in.Filename = sanitizeFilename(in.Filename)
	if in.Filename == "" {
		in.Filename = "upload"
	}
	if in.ByteSize <= 0 {
		return nil, &api.ValidationError{Field: "byte_size", Message: "byte_size must be positive"}
	}
	if s.cfg != nil && s.cfg.MaxFileSizeBytes > 0 && in.ByteSize > int64(s.cfg.MaxFileSizeBytes) {
		return nil, &api.ValidationError{Field: "byte_size", Message: "file too large"}
	}
	if in.ContentType == "" {
		in.ContentType = "application/octet-stream"
	}
	in.ContentType = strings.TrimSpace(in.ContentType)
	if !allowedContentTypes[in.ContentType] {
		mt, _, _ := mime.ParseMediaType(in.ContentType)
		if mt == "" || !allowedContentTypes[mt] {
			in.ContentType = "application/octet-stream"
		}
	}

	reservationExpiresAt := time.Now().Add(20 * time.Minute)
	a := &models.Attachment{
		GroupID:              in.GroupID,
		UserID:               user.ID,
		Purpose:              in.Purpose,
		ContentType:          in.ContentType,
		ByteSize:             in.ByteSize,
		Status:               models.AttachmentStatusPending,
		ReservationExpiresAt: &reservationExpiresAt,
	}

	// Create a placeholder object key using a generated attachment id in DB.
	// We will fill ObjectKey once we have the ID.
	a.ObjectKey = "pending"
	if err := s.repo.Reserve(ctx, a, s.storageLimitBytes()); err != nil {
		if errors.Is(err, repositories.ErrStorageQuotaExceeded) {
			return nil, &api.ValidationError{Message: "household storage limit exceeded"}
		}
		return nil, err
	}

	objectKey := buildObjectKey(in.GroupID, a.ID, in.Filename)
	a.ObjectKey = objectKey

	if err := s.repo.UpdateObjectKey(ctx, a.ID, objectKey); err != nil {
		_ = s.repo.MarkFailed(ctx, a.ID)
		_ = s.repo.Delete(ctx, a.ID)
		return nil, err
	}

	expires := 5 * time.Minute
	uploadURL := s.storage.GetUploadURL(objectKey, in.ContentType, in.ByteSize, expires)
	if uploadURL == "" {
		_ = s.repo.MarkFailed(ctx, a.ID)
		_ = s.repo.Delete(ctx, a.ID)
		return nil, fmt.Errorf("failed to generate upload URL")
	}

	return &UploadIntent{
		Attachment: a,
		ObjectKey:  objectKey,
		UploadURL:  uploadURL,
		ExpiresIn:  int(expires.Seconds()),
	}, nil
}

func (s *AttachmentService) FinalizeUpload(ctx context.Context, user *models.User, groupID, attachmentID uuid.UUID) (*models.Attachment, error) {
	if user == nil {
		return nil, api.ErrUnauthorized
	}
	if !user.IsActive || !user.IsVerified {
		return nil, &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	if groupID == uuid.Nil {
		return nil, &api.ValidationError{Field: "group_id", Message: "group_id is required"}
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}

	a, err := s.repo.GetByID(ctx, attachmentID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "attachment", ID: attachmentID.String()}
		}
		return nil, err
	}
	if a.GroupID != groupID {
		return nil, &api.PermissionDeniedError{Message: "attachment does not belong to this group"}
	}
	if a.Status == models.AttachmentStatusReady {
		// A retry after the answer to a finalize was lost: it is done.
		return a, nil
	}
	if a.Status != models.AttachmentStatusPending {
		return nil, &api.ValidationError{Message: "upload is no longer pending"}
	}

	realSize, err := s.storage.HeadObjectSize(ctx, a.ObjectKey)
	if err != nil {
		watch.Tried(watch.GateUpload, user.ID.String(), false)
		return nil, err
	}
	if s.cfg != nil && s.cfg.MaxFileSizeBytes > 0 && realSize > int64(s.cfg.MaxFileSizeBytes) {
		if failErr := s.failPendingUpload(ctx, a); failErr != nil {
			return nil, failErr
		}
		return nil, &api.ValidationError{Message: "uploaded file exceeds size limit"}
	}

	// Photos are recompressed server-side before the quota is charged, so the
	// household pays for the compressed bytes, not the camera original. Best
	// effort by design: an image that cannot be recompressed (HEIC, animated
	// GIF, corrupt bytes) is stored as uploaded rather than rejected.
	if newSize, newType, ok := s.recompressImage(ctx, a); ok {
		realSize = newSize
		a.ContentType = newType
	}

	if err := s.repo.FinalizeReservation(ctx, attachmentID, realSize, s.storageLimitBytes()); err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "attachment", ID: attachmentID.String()}
		}
		if errors.Is(err, repositories.ErrStorageQuotaExceeded) {
			if failErr := s.failPendingUpload(ctx, a); failErr != nil {
				return nil, failErr
			}
			return nil, &api.ValidationError{Message: "household storage limit exceeded"}
		}
		if errors.Is(err, repositories.ErrAttachmentNotPending) {
			// A concurrent finalize of the same upload may have won.
			if current, getErr := s.repo.GetByID(ctx, attachmentID); getErr == nil && current.Status == models.AttachmentStatusReady {
				return current, nil
			}
			return nil, &api.ValidationError{Message: "upload is no longer pending"}
		}
		return nil, err
	}
	a.Status = models.AttachmentStatusReady
	a.ByteSize = realSize
	watch.Tried(watch.GateUpload, user.ID.String(), true)
	publishDomainEvent(s.hub, "attachment:ready", groupID, map[string]string{"attachment_id": attachmentID.String()})
	return a, nil
}

// Recompression targets: what the household actually stores for photos.
const (
	recompressedContentType = "image/webp"
	recompressMaxDimension  = 2048
	recompressQuality       = 75
)

// recompressImage rewrites an uploaded image in place as downscaled lossy
// WebP and reports the new size and content type. Returns ok=false — leaving
// the original object untouched — whenever the upload is not a decodable
// image or recompression would not make it smaller.
func (s *AttachmentService) recompressImage(ctx context.Context, a *models.Attachment) (int64, string, bool) {
	switch a.ContentType {
	// application/octet-stream is included because shipped clients upload
	// images under wildcard types the intent normalizes to octet-stream; the
	// sniff below sorts real images out of that bucket.
	case "image/jpeg", "image/png", "image/webp", "application/octet-stream":
	default:
		return 0, "", false
	}

	data, err := s.storage.Download(ctx, a.ObjectKey)
	if err != nil {
		log.Warn().Err(err).Str("attachment_id", a.ID.String()).Msg("recompress: download failed; keeping original")
		return 0, "", false
	}
	if a.ContentType == "application/octet-stream" {
		switch http.DetectContentType(data) {
		case "image/jpeg", "image/png", "image/webp":
		default:
			return 0, "", false
		}
	}

	out, err := s.imaging.CompressToWebP(data, recompressMaxDimension, recompressQuality)
	if err != nil || len(out) >= len(data) {
		return 0, "", false
	}
	if err := s.storage.Upload(a.ObjectKey, out, recompressedContentType); err != nil {
		log.Warn().Err(err).Str("attachment_id", a.ID.String()).Msg("recompress: rewrite failed; keeping original")
		return 0, "", false
	}
	if err := s.repo.UpdateContentType(ctx, a.ID, recompressedContentType); err != nil {
		// The object is already WebP; a stale content_type row only mislabels
		// the download header, which clients decode by sniffing anyway.
		log.Warn().Err(err).Str("attachment_id", a.ID.String()).Msg("recompress: content_type update failed")
	}
	return int64(len(out)), recompressedContentType, true
}

func (s *AttachmentService) storageLimitBytes() int64 {
	if s.cfg == nil || s.cfg.MaxStoragePerGroupGB <= 0 {
		return 0
	}
	return int64(s.cfg.MaxStoragePerGroupGB) * 1_000_000_000
}

func (s *AttachmentService) failPendingUpload(ctx context.Context, a *models.Attachment) error {
	if err := s.repo.MarkFailed(ctx, a.ID); err != nil {
		return err
	}
	if a.ObjectKey == "" || a.ObjectKey == "pending" {
		return s.repo.Delete(ctx, a.ID)
	}
	if err := s.storage.Delete(a.ObjectKey); err != nil {
		// Keep the failed row so the cleanup job can retry the object deletion.
		return nil
	}
	return s.repo.Delete(ctx, a.ID)
}

// unattachedGrace is how long a finished upload may stay unattached before
// it is deleted. An attach can wait in the app's outbox while it is offline,
// so this is generous.
const unattachedGrace = 7 * 24 * time.Hour

// CleanupExpiredUploads releases abandoned reservations, deletes failed
// objects and uploads never attached to anything, and deletes the files
// queued for a later delete. Failed rows are retained when object deletion
// fails so a later run can retry safely.
func (s *AttachmentService) CleanupExpiredUploads(ctx context.Context) (int, error) {
	now := time.Now()
	candidates, err := s.repo.ListCleanupCandidates(ctx, now, now.Add(-unattachedGrace), 200)
	if err != nil {
		return 0, err
	}
	cleaned, stuck, err := s.deleteDueFiles(ctx, now)
	if err != nil {
		return cleaned, err
	}
	for i := range candidates {
		a := &candidates[i]
		if a.Status == models.AttachmentStatusPending {
			if err := s.repo.MarkFailed(ctx, a.ID); err != nil {
				if errors.Is(err, repositories.ErrAttachmentNotPending) || err == pgx.ErrNoRows {
					continue
				}
				return cleaned, err
			}
			// Begun and never finished: the file went nowhere, or the person
			// did. The phone uploads past this server, so this is all it sees.
			watch.Tried(watch.GateUpload, a.UserID.String(), false)
		}
		if a.Status == models.AttachmentStatusReady {
			// Attached since it was listed: its file is in use.
			if gone, err := s.repo.RetireUnattached(ctx, a.ID); err != nil {
				return cleaned, err
			} else if !gone {
				continue
			}
		}
		if a.ObjectKey != "" && a.ObjectKey != "pending" {
			if err := s.storage.Delete(a.ObjectKey); err != nil {
				stuck = append(stuck, err)
				continue
			}
		}
		if err := s.repo.Delete(ctx, a.ID); err != nil {
			if err == pgx.ErrNoRows {
				continue
			}
			return cleaned, err
		}
		cleaned++
	}
	if len(stuck) > 0 {
		log.Warn().Int("files", len(stuck)).Str("kind", string(watch.KindOf(stuck[0]))).
			Msg("stored files could not be deleted; they are tried again")
		// Files people deleted that never go are a failure, not a detail.
		if cleaned == 0 {
			return 0, fmt.Errorf("none of %d stored files could be deleted: %w", len(stuck), stuck[0])
		}
	}
	return cleaned, nil
}

// deleteDueFiles deletes the files queued for a later delete (those of
// deleted households) and answers how many went and why others did not.
func (s *AttachmentService) deleteDueFiles(ctx context.Context, now time.Time) (int, []error, error) {
	keys, err := s.repo.DueFileDeletions(ctx, now, 200)
	if err != nil {
		return 0, nil, err
	}
	deleted := 0
	var stuck []error
	for _, key := range keys {
		if err := s.storage.Delete(key); err != nil {
			stuck = append(stuck, err)
			continue
		}
		if err := s.repo.ForgetFileDeletion(ctx, key); err != nil {
			return deleted, stuck, err
		}
		deleted++
	}
	return deleted, stuck, nil
}

func (s *AttachmentService) GetDownloadURL(ctx context.Context, user *models.User, groupID, attachmentID uuid.UUID) (string, error) {
	if user == nil {
		return "", api.ErrUnauthorized
	}
	if !user.IsActive || !user.IsVerified {
		return "", &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	if groupID == uuid.Nil {
		return "", &api.ValidationError{Field: "group_id", Message: "group_id is required"}
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return "", err
	}

	a, err := s.repo.GetByID(ctx, attachmentID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return "", &api.NotFoundError{Resource: "attachment", ID: attachmentID.String()}
		}
		return "", err
	}
	if a.GroupID != groupID {
		return "", &api.PermissionDeniedError{Message: "attachment does not belong to this group"}
	}
	if a.Status != models.AttachmentStatusReady {
		return "", &api.ValidationError{Message: "attachment not ready"}
	}

	url := s.storage.GetURL(a.ObjectKey)
	if url == "" {
		return "", fmt.Errorf("failed to generate download URL")
	}
	return url, nil
}

func (s *AttachmentService) DeleteAttachment(ctx context.Context, user *models.User, groupID, attachmentID uuid.UUID) error {
	if user == nil {
		return api.ErrUnauthorized
	}
	if !user.IsActive || !user.IsVerified {
		return &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	if groupID == uuid.Nil {
		return &api.ValidationError{Field: "group_id", Message: "group_id is required"}
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return err
	}

	a, err := s.repo.GetByID(ctx, attachmentID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return &api.NotFoundError{Resource: "attachment", ID: attachmentID.String()}
		}
		return err
	}
	if a.GroupID != groupID {
		return &api.PermissionDeniedError{Message: "attachment does not belong to this group"}
	}

	if err := s.deleteStored(ctx, a); err != nil {
		if err == pgx.ErrNoRows {
			return &api.NotFoundError{Resource: "attachment", ID: attachmentID.String()}
		}
		return err
	}
	return nil
}

// DeleteOrphaned deletes attachments of groupID that nothing links to any
// more, such as the receipts of a deleted expense. Ones already gone are
// skipped.
func (s *AttachmentService) DeleteOrphaned(ctx context.Context, groupID uuid.UUID, ids []uuid.UUID) error {
	for _, id := range ids {
		a, err := s.repo.GetByID(ctx, id)
		if err == pgx.ErrNoRows {
			continue
		}
		if err != nil {
			return err
		}
		if a.GroupID != groupID {
			continue
		}
		if err := s.deleteStored(ctx, a); err != nil && err != pgx.ErrNoRows {
			return err
		}
	}
	return nil
}

// DeleteFiles deletes stored files whose attachment rows are already gone,
// such as those of a deleted household. They are queued as well, so one that
// cannot be deleted now is the sweeper's.
func (s *AttachmentService) DeleteFiles(keys []string) {
	for _, key := range keys {
		if key == "" || key == "pending" {
			continue
		}
		if err := s.storage.Delete(key); err != nil {
			// Not its key, which holds the file's name.
			log.Warn().Str("kind", string(watch.KindOf(err))).Msg("a stored file of a deleted household is left for the sweeper")
			return
		}
	}
}

// deleteStored deletes an attachment's file, then its row, which gives its
// bytes back to the household's storage quota.
func (s *AttachmentService) deleteStored(ctx context.Context, a *models.Attachment) error {
	if a.ObjectKey != "" && a.ObjectKey != "pending" {
		if err := s.storage.Delete(a.ObjectKey); err != nil {
			return err
		}
	}
	if err := s.repo.Delete(ctx, a.ID); err != nil {
		return err
	}
	publishDomainEvent(s.hub, "attachment:deleted", a.GroupID, map[string]string{"attachment_id": a.ID.String()})
	return nil
}

func sanitizeFilename(name string) string {
	name = strings.TrimSpace(name)
	name = strings.ReplaceAll(name, "\\", "/")
	name = path.Base(name)
	name = strings.TrimSpace(name)
	name = strings.Trim(name, ".")
	name = strings.ReplaceAll(name, "..", ".")
	name = strings.ReplaceAll(name, "/", "_")
	name = strings.ReplaceAll(name, "\x00", "")
	// Object keys are stored as text, which must be valid UTF-8: drop bad
	// bytes and cut a long name between letters, not inside one.
	name = strings.ToValidUTF8(name, "")
	if len(name) > 120 {
		cut := 120
		for !utf8.RuneStart(name[cut]) {
			cut--
		}
		name = name[:cut]
	}
	return name
}

func buildObjectKey(groupID, attachmentID uuid.UUID, filename string) string {
	filename = sanitizeFilename(filename)
	if filename == "" {
		filename = "upload"
	}
	return fmt.Sprintf("groups/%s/attachments/%s/%s", groupID.String(), attachmentID.String(), filename)
}
