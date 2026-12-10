package repositories

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
)

// TemplateRepository handles list and chore template persistence.
type TemplateRepository struct {
	pool DBTX
}

// NewTemplateRepository creates a new TemplateRepository.
func NewTemplateRepository(pool DBTX) *TemplateRepository {
	return &TemplateRepository{pool: pool}
}

// CreateChoreTemplate inserts a new chore template.
func (r *TemplateRepository) CreateChoreTemplate(ctx context.Context, ct *models.ChoreTemplate) error {
	ct.ID = uuid.New()
	periodConfig := ct.PeriodConfig
	if periodConfig == nil {
		periodConfig = []string{}
	}
	query := `
		INSERT INTO chore_templates (
			id, group_id, name, description, rotation_type, frequency,
			period_interval, period_config, track_date_only, rollover, assignment_type, category,
			created_at, updated_at
		)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, NOW(), NOW())
		RETURNING created_at, updated_at
	`
	return r.pool.QueryRow(ctx, query,
		ct.ID, ct.GroupID, ct.Name, ct.Description, ct.RotationType, ct.Frequency,
		ct.PeriodInterval, periodConfig, ct.TrackDateOnly, ct.Rollover, ct.AssignmentType, ct.Category,
	).Scan(&ct.CreatedAt, &ct.UpdatedAt)
}

// GetChoreTemplateByID retrieves a chore template by ID.
func (r *TemplateRepository) GetChoreTemplateByID(ctx context.Context, id uuid.UUID) (*models.ChoreTemplate, error) {
	query := `
		SELECT id, group_id, name, description, rotation_type, frequency,
			period_interval, period_config, track_date_only, rollover, assignment_type, category,
			created_at, updated_at
		FROM chore_templates
		WHERE id = $1
	`
	var ct models.ChoreTemplate
	err := r.pool.QueryRow(ctx, query, id).Scan(
		&ct.ID, &ct.GroupID, &ct.Name, &ct.Description, &ct.RotationType, &ct.Frequency,
		&ct.PeriodInterval, &ct.PeriodConfig, &ct.TrackDateOnly, &ct.Rollover, &ct.AssignmentType, &ct.Category,
		&ct.CreatedAt, &ct.UpdatedAt,
	)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, fmt.Errorf("chore template not found: %w", err)
		}
		return nil, fmt.Errorf("failed to get chore template: %w", err)
	}
	return &ct, nil
}

// ListChoreTemplates retrieves chore templates for a group with pagination.
func (r *TemplateRepository) ListChoreTemplates(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.ChoreTemplate, error) {
	query := `
		SELECT id, group_id, name, description, rotation_type, frequency,
			period_interval, period_config, track_date_only, rollover, assignment_type, category,
			created_at, updated_at
		FROM chore_templates
		WHERE group_id = $1
		ORDER BY created_at DESC, id DESC
		LIMIT $2 OFFSET $3
	`
	limit = clampLimit(limit)
	rows, err := r.pool.Query(ctx, query, groupID, limit, offset)
	if err != nil {
		return nil, fmt.Errorf("failed to list chore templates: %w", err)
	}
	defer rows.Close()

	var templates []models.ChoreTemplate
	for rows.Next() {
		var ct models.ChoreTemplate
		if err := rows.Scan(
			&ct.ID, &ct.GroupID, &ct.Name, &ct.Description, &ct.RotationType, &ct.Frequency,
			&ct.PeriodInterval, &ct.PeriodConfig, &ct.TrackDateOnly, &ct.Rollover, &ct.AssignmentType, &ct.Category,
			&ct.CreatedAt, &ct.UpdatedAt,
		); err != nil {
			return nil, fmt.Errorf("failed to scan chore template: %w", err)
		}
		templates = append(templates, ct)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("chore template rows error: %w", err)
	}
	return templates, nil
}

// UpdateChoreTemplate updates a chore template.
func (r *TemplateRepository) UpdateChoreTemplate(ctx context.Context, ct *models.ChoreTemplate) error {
	query := `
		UPDATE chore_templates
		SET name = $1, description = $2, rotation_type = $3, frequency = $4,
			period_interval = $5, period_config = $6, track_date_only = $7, rollover = $8,
			assignment_type = $9, category = $10, updated_at = NOW()
		WHERE id = $11
		RETURNING updated_at
	`
	err := r.pool.QueryRow(ctx, query,
		ct.Name, ct.Description, ct.RotationType, ct.Frequency,
		ct.PeriodInterval, ct.PeriodConfig, ct.TrackDateOnly, ct.Rollover,
		ct.AssignmentType, ct.Category, ct.ID,
	).Scan(&ct.UpdatedAt)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return fmt.Errorf("chore template not found: %w", err)
		}
		return fmt.Errorf("failed to update chore template: %w", err)
	}
	return nil
}

// DeleteChoreTemplate deletes a chore template by ID.
func (r *TemplateRepository) DeleteChoreTemplate(ctx context.Context, id uuid.UUID) error {
	query := `DELETE FROM chore_templates WHERE id = $1`
	tag, err := r.pool.Exec(ctx, query, id)
	if err != nil {
		return fmt.Errorf("failed to delete chore template: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return fmt.Errorf("chore template not found")
	}
	return nil
}
