package repositories

import (
	"context"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
)

type PinwallAttachmentRepository struct {
	db DBTX
}

func NewPinwallAttachmentRepository(db DBTX) *PinwallAttachmentRepository {
	return &PinwallAttachmentRepository{db: db}
}

func (r *PinwallAttachmentRepository) Add(ctx context.Context, postID, attachmentID uuid.UUID) error {
	const q = `
		INSERT INTO pinwall_post_attachments (pinwall_post_id, attachment_id)
		VALUES ($1, $2)
		ON CONFLICT DO NOTHING
	`
	if _, err := r.db.Exec(ctx, q, postID, attachmentID); err != nil {
		return fmt.Errorf("add pinwall attachment: %w", err)
	}
	return nil
}

func (r *PinwallAttachmentRepository) Remove(ctx context.Context, postID, attachmentID uuid.UUID) error {
	const q = `DELETE FROM pinwall_post_attachments WHERE pinwall_post_id = $1 AND attachment_id = $2`
	ct, err := r.db.Exec(ctx, q, postID, attachmentID)
	if err != nil {
		return fmt.Errorf("remove pinwall attachment: %w", err)
	}
	if ct.RowsAffected() == 0 {
		return pgx.ErrNoRows
	}
	return nil
}

// ListReadyAttachmentsByPosts is ListReadyAttachmentsByPost for many posts
// in one query, keyed by post id. A post with no ready attachment is absent.
func (r *PinwallAttachmentRepository) ListReadyAttachmentsByPosts(ctx context.Context, postIDs []uuid.UUID) (map[uuid.UUID][]models.Attachment, error) {
	return r.readyAttachments(ctx, "$1::uuid[]", postIDs)
}

// ListReadyAttachmentsOfPage is ListReadyAttachmentsByPosts for the notes
// ListPostsByGroup answers for the same page.
func (r *PinwallAttachmentRepository) ListReadyAttachmentsOfPage(ctx context.Context, groupID uuid.UUID, limit, offset int) (map[uuid.UUID][]models.Attachment, error) {
	return r.readyAttachments(ctx, `ARRAY(SELECT id FROM pinwall_posts WHERE group_id = $1 ORDER BY created_at DESC, id DESC LIMIT $2 OFFSET $3)`,
		groupID, limit, offset)
}

// readyAttachments reads the photos of the notes that posts, an SQL array
// over args, names.
func (r *PinwallAttachmentRepository) readyAttachments(ctx context.Context, posts string, args ...any) (map[uuid.UUID][]models.Attachment, error) {
	q := `
		SELECT pa.pinwall_post_id, a.id, a.group_id, a.user_id, a.purpose, a.object_key, a.content_type,
		       a.byte_size, a.status, a.created_at, a.reservation_expires_at
		FROM pinwall_post_attachments pa
		JOIN attachments a ON a.id = pa.attachment_id
		WHERE pa.pinwall_post_id = ANY(` + posts + `) AND a.status = 'ready'
		ORDER BY pa.pinwall_post_id, pa.created_at DESC
	`
	rows, err := r.db.Query(ctx, q, args...)
	if err != nil {
		return nil, fmt.Errorf("list pinwall attachments for posts: %w", err)
	}
	defer rows.Close()

	out := make(map[uuid.UUID][]models.Attachment)
	for rows.Next() {
		var postID uuid.UUID
		var a models.Attachment
		if err := rows.Scan(&postID, &a.ID, &a.GroupID, &a.UserID, &a.Purpose, &a.ObjectKey, &a.ContentType,
			&a.ByteSize, &a.Status, &a.CreatedAt, &a.ReservationExpiresAt); err != nil {
			return nil, fmt.Errorf("scan pinwall attachment: %w", err)
		}
		out[postID] = append(out[postID], a)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("list pinwall attachments for posts: %w", err)
	}
	return out, nil
}

func (r *PinwallAttachmentRepository) ListReadyAttachmentsByPost(ctx context.Context, postID uuid.UUID) ([]models.Attachment, error) {
	const q = `
		SELECT a.id, a.group_id, a.user_id, a.purpose, a.object_key, a.content_type, a.byte_size, a.status, a.created_at,
		       a.reservation_expires_at
		FROM pinwall_post_attachments pa
		JOIN attachments a ON a.id = pa.attachment_id
		WHERE pa.pinwall_post_id = $1 AND a.status = 'ready'
		ORDER BY pa.created_at DESC
	`
	rows, err := r.db.Query(ctx, q, postID)
	if err != nil {
		return nil, fmt.Errorf("list pinwall attachments: %w", err)
	}
	defer rows.Close()

	return pgx.CollectRows(rows, pgx.RowToStructByName[models.Attachment])
}
