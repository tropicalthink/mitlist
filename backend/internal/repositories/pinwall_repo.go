package repositories

import (
	"context"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

type PinwallRepository struct {
	db DBTX
}

func NewPinwallRepository(db DBTX) *PinwallRepository {
	return &PinwallRepository{db: db}
}

// pinwallLinkLive is the SQL test that a note's link names a chore, list or
// expense of the note's own household that still exists. A link to anything
// else (another household's entity, an unknown kind, a deleted entity) is
// never stored or shown.
func pinwallLinkLive(kind, id, group string) string {
	return fmt.Sprintf(`CASE %[1]s
		WHEN 'chore' THEN EXISTS (SELECT 1 FROM chores e WHERE e.id = %[2]s AND e.group_id = %[3]s)
		WHEN 'list' THEN EXISTS (SELECT 1 FROM lists e WHERE e.id = %[2]s AND e.group_id = %[3]s)
		WHEN 'expense' THEN EXISTS (SELECT 1 FROM expenses e WHERE e.id = %[2]s AND e.group_id = %[3]s)
		ELSE false END`, kind, id, group)
}

func pinwallPostColumns(linkLive string) string {
	return `p.id, p.group_id, p.user_id, p.content, p.created_at, p.remind_at, p.reminder_sent_at,
		CASE WHEN ` + linkLive + ` THEN p.linked_entity_type END, CASE WHEN ` + linkLive + ` THEN p.linked_entity_id END,
		p.pos_x, p.pos_y, p.color, p.size`
}

func pinwallPostFields(p *models.PinwallPost) []any {
	return []any{&p.ID, &p.GroupID, &p.UserID, &p.Content, &p.CreatedAt, &p.RemindAt, &p.ReminderSentAt,
		&p.LinkedEntityType, &p.LinkedEntityID, &p.PosX, &p.PosY, &p.Color, &p.Size}
}

// pinwallPostSelect reads posts as p, with the link left out once its entity
// is gone.
var pinwallPostSelect = `
	SELECT ` + pinwallPostColumns("link.live") + `
	FROM pinwall_posts p
	CROSS JOIN LATERAL (SELECT ` + pinwallLinkLive("p.linked_entity_type", "p.linked_entity_id", "p.group_id") + ` AS live) link
`

// CreatePost stores a post. Its link is kept only when it names a chore,
// list or expense of the post's household (see pinwallLinkLive).
func (r *PinwallRepository) CreatePost(ctx context.Context, p *models.PinwallPost) error {
	insert := insertingPost(p)
	if err := insert.Scan(r.db.QueryRow(ctx, insert.SQL, insert.Args...)); err != nil {
		return fmt.Errorf("create pinwall post: %w", err)
	}
	return nil
}

// CreatePostAhead is CreatePost together with the check that its writer lives
// there (see ahead).
func (r *PinwallRepository) CreatePostAhead(ctx context.Context, p *models.PinwallPost) error {
	return ahead(ctx, r.db, liveIn(p.GroupID, p.UserID), insertingPost(p))
}

func insertingPost(p *models.PinwallPost) trip.Statement {
	if p.ID == uuid.Nil {
		p.ID = uuid.New()
	}
	return trip.Statement{SQL: `
		INSERT INTO pinwall_posts (id, group_id, user_id, content, remind_at, linked_entity_type, linked_entity_id, color)
		SELECT $7, $1, $2, $3, $4, CASE WHEN link.live THEN $5::varchar END, CASE WHEN link.live THEN $6::uuid END, $8
		FROM (SELECT ` + pinwallLinkLive("$5::varchar", "$6::uuid", "$1::uuid") + ` AS live) link
		RETURNING id, created_at, remind_at, reminder_sent_at, linked_entity_type, linked_entity_id, pos_x, pos_y, color, size`,
		Args: []any{p.GroupID, p.UserID, p.Content, p.RemindAt, p.LinkedEntityType, p.LinkedEntityID, p.ID, p.Color},
		Scan: func(row pgx.Row) error {
			return row.Scan(&p.ID, &p.CreatedAt, &p.RemindAt, &p.ReminderSentAt, &p.LinkedEntityType, &p.LinkedEntityID, &p.PosX, &p.PosY, &p.Color, &p.Size)
		}}
}

// changePostAhead changes the note id of groupID for by, who lives there, and
// answers with it (see ahead). sets starts at $4.
func (r *PinwallRepository) changePostAhead(ctx context.Context, by, groupID, id uuid.UUID, sets string, args ...any) (*models.PinwallPost, error) {
	var p models.PinwallPost
	err := ahead(ctx, r.db, trip.Exactly(trip.ErrWaits, 1, oneRow(pinwallPostFields(&p)...), `
		UPDATE pinwall_posts p SET `+sets+`
		WHERE p.id = $1 AND p.group_id = $2 AND `+livesIn("$3", "p.group_id")+`
		RETURNING `+pinwallPostColumns("("+pinwallLinkLive("p.linked_entity_type", "p.linked_entity_id", "p.group_id")+")"),
		append([]any{id, groupID, by}, args...)...))
	return &p, err
}

// UpdatePostAhead makes edit as the service's UpdatePost and UpdatePost do.
func (r *PinwallRepository) UpdatePostAhead(ctx context.Context, by, groupID, id uuid.UUID, edit models.PinwallPostEdit) (*models.PinwallPost, error) {
	var at *time.Time
	if edit.Reminder != nil {
		at = edit.Reminder.At
	}
	const moves = `$7::boolean AND remind_at IS DISTINCT FROM $8::timestamptz`
	return r.changePostAhead(ctx, by, groupID, id, `
		content = COALESCE($4, content),
		color = CASE WHEN $5::text IS NULL THEN color ELSE NULLIF($5, '') END,
		size = CASE WHEN $6::text IS NULL THEN size ELSE NULLIF($6, '') END,
		remind_at = CASE WHEN `+moves+` THEN $8::timestamptz ELSE remind_at END,
		reminder_sent_at = CASE WHEN `+moves+` THEN NULL ELSE reminder_sent_at END,
		reminder_claimed_at = CASE WHEN `+moves+` THEN NULL ELSE reminder_claimed_at END`,
		edit.Content, edit.Color, edit.Size, edit.Reminder != nil, at)
}

func (r *PinwallRepository) UpdatePostPositionAhead(ctx context.Context, by, groupID, id uuid.UUID, x, y float64) (*models.PinwallPost, error) {
	return r.changePostAhead(ctx, by, groupID, id, `pos_x = $4, pos_y = $5`, x, y)
}

// DeletePostAhead is DeletePost of a note without photos.
func (r *PinwallRepository) DeletePostAhead(ctx context.Context, by, groupID, id uuid.UUID) error {
	return ahead(ctx, r.db, trip.Some(trip.ErrWaits, `
		DELETE FROM pinwall_posts p WHERE p.id = $1 AND p.group_id = $2 AND `+livesIn("$3", "p.group_id")+`
			AND NOT EXISTS (SELECT 1 FROM pinwall_post_attachments a WHERE a.pinwall_post_id = p.id)`, id, groupID, by))
}

func (r *PinwallRepository) ListPostsByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.PinwallPost, error) {
	q := pinwallPostSelect + `
		WHERE p.group_id = $1
		ORDER BY p.created_at DESC, p.id DESC
		LIMIT $2 OFFSET $3
	`
	rows, err := r.db.Query(ctx, q, groupID, limit, offset)
	if err != nil {
		return nil, fmt.Errorf("list pinwall posts: %w", err)
	}
	defer rows.Close()

	var out []models.PinwallPost
	for rows.Next() {
		var p models.PinwallPost
		if err := rows.Scan(pinwallPostFields(&p)...); err != nil {
			return nil, fmt.Errorf("scan pinwall post: %w", err)
		}
		out = append(out, p)
	}
	return out, rows.Err()
}

func (r *PinwallRepository) GetPostByID(ctx context.Context, id uuid.UUID) (*models.PinwallPost, error) {
	q := pinwallPostSelect + `WHERE p.id = $1`
	var p models.PinwallPost
	if err := r.db.QueryRow(ctx, q, id).Scan(pinwallPostFields(&p)...); err != nil {
		if err == pgx.ErrNoRows {
			return nil, err
		}
		return nil, fmt.Errorf("get pinwall post: %w", err)
	}
	return &p, nil
}

// UpdatePost rewrites a note's content and presentation (color/size). The
// service passes the fully merged values; nil color/size clears the choice
// back to the client default. A non-nil reminder sets (or, with a nil time,
// clears) the note's reminder and forgets any earlier delivery, so a new
// time is sent again and a claim on the old one no longer counts.
func (r *PinwallRepository) UpdatePost(ctx context.Context, id uuid.UUID, content string, color, size *string, reminder *models.PinwallReminderEdit) error {
	const q = `
		UPDATE pinwall_posts SET content = $2, color = $3, size = $4,
			remind_at = CASE WHEN $5::boolean THEN $6::timestamptz ELSE remind_at END,
			reminder_sent_at = CASE WHEN $5::boolean THEN NULL ELSE reminder_sent_at END,
			reminder_claimed_at = CASE WHEN $5::boolean THEN NULL ELSE reminder_claimed_at END
		WHERE id = $1`
	var remindAt *time.Time
	if reminder != nil {
		remindAt = reminder.At
	}
	ct, err := r.db.Exec(ctx, q, id, content, color, size, reminder != nil, remindAt)
	if err != nil {
		return fmt.Errorf("update pinwall post: %w", err)
	}
	if ct.RowsAffected() == 0 {
		return pgx.ErrNoRows
	}
	return nil
}

// UpdatePostPosition sets a note's placement on the shared cork board.
func (r *PinwallRepository) UpdatePostPosition(ctx context.Context, id uuid.UUID, x, y float64) error {
	const q = `UPDATE pinwall_posts SET pos_x = $2, pos_y = $3 WHERE id = $1`
	ct, err := r.db.Exec(ctx, q, id, x, y)
	if err != nil {
		return fmt.Errorf("update pinwall post position: %w", err)
	}
	if ct.RowsAffected() == 0 {
		return pgx.ErrNoRows
	}
	return nil
}

// DeletePost deletes a post. It returns the post's attachments that nothing
// else shows, which the caller deletes with their files.
func (r *PinwallRepository) DeletePost(ctx context.Context, id uuid.UUID) ([]uuid.UUID, error) {
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return nil, fmt.Errorf("begin pinwall post delete: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	rows, err := tx.Query(ctx, `SELECT attachment_id FROM pinwall_post_attachments WHERE pinwall_post_id = $1`, id)
	if err != nil {
		return nil, fmt.Errorf("list pinwall post attachments: %w", err)
	}
	linked, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return nil, fmt.Errorf("list pinwall post attachments: %w", err)
	}
	ct, err := tx.Exec(ctx, `DELETE FROM pinwall_posts WHERE id = $1`, id)
	if err != nil {
		return nil, fmt.Errorf("delete pinwall post: %w", err)
	}
	if ct.RowsAffected() == 0 {
		return nil, pgx.ErrNoRows
	}
	orphans, err := unlinkedAttachments(ctx, tx, linked)
	if err != nil {
		return nil, err
	}
	return orphans, tx.Commit(ctx)
}

func (r *PinwallRepository) ListPostsByGroupAndRemindAtRange(
	ctx context.Context, groupID uuid.UUID, from, to time.Time,
) ([]models.PinwallPost, error) {
	const q = `
		SELECT id, group_id, user_id, content, created_at, remind_at, reminder_sent_at, linked_entity_type, linked_entity_id
		FROM pinwall_posts
		WHERE group_id = $1
		  AND remind_at IS NOT NULL
		  AND remind_at >= $2
		  AND remind_at < $3
		ORDER BY remind_at ASC
	`
	rows, err := r.db.Query(ctx, q, groupID, from, to)
	if err != nil {
		return nil, fmt.Errorf("list pinwall posts by remind_at range: %w", err)
	}
	defer rows.Close()

	var out []models.PinwallPost
	for rows.Next() {
		var p models.PinwallPost
		if err := rows.Scan(
			&p.ID, &p.GroupID, &p.UserID, &p.Content, &p.CreatedAt, &p.RemindAt, &p.ReminderSentAt,
			&p.LinkedEntityType, &p.LinkedEntityID,
		); err != nil {
			return nil, fmt.Errorf("scan pinwall post: %w", err)
		}
		out = append(out, p)
	}
	return out, rows.Err()
}
