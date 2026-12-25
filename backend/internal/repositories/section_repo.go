package repositories

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// ErrSectionNameTaken is a second section of a household with the same name.
var ErrSectionNameTaken = errors.New("section name taken")

// SectionRepository stores a household's sections (plans/064).
type SectionRepository struct {
	pool DBTX
}

// NewSectionRepository creates a SectionRepository.
func NewSectionRepository(pool DBTX) *SectionRepository {
	return &SectionRepository{pool: pool}
}

// ListSections returns a household's sections by name, each with its members
// who still live there and its lists that are not archived.
func (r *SectionRepository) ListSections(ctx context.Context, groupID uuid.UUID) ([]models.Section, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT s.id, s.group_id, s.name,
			COALESCE((SELECT array_agg(m.user_id ORDER BY m.user_id)
				FROM household_section_members m
				JOIN group_memberships gm ON gm.group_id = s.group_id AND gm.user_id = m.user_id AND gm.left_at IS NULL
				WHERE m.section_id = s.id), '{}'),
			COALESCE((SELECT array_agg(l.id ORDER BY l.created_at, l.id)
				FROM lists l WHERE l.section_id = s.id AND l.archived_at IS NULL), '{}')
		FROM household_sections s
		WHERE s.group_id = $1
		ORDER BY lower(s.name), s.id`, groupID)
	if err != nil {
		return nil, fmt.Errorf("list sections: %w", err)
	}
	defer rows.Close()
	sections := []models.Section{}
	for rows.Next() {
		var s models.Section
		if err := rows.Scan(&s.ID, &s.GroupID, &s.Name, &s.MemberIDs, &s.ListIDs); err != nil {
			return nil, fmt.Errorf("scan section: %w", err)
		}
		sections = append(sections, s)
	}
	return sections, rows.Err()
}

// GetSection returns one section, or pgx.ErrNoRows.
func (r *SectionRepository) GetSection(ctx context.Context, id uuid.UUID) (*models.Section, error) {
	var s models.Section
	err := r.pool.QueryRow(ctx, `SELECT id, group_id, name FROM household_sections WHERE id = $1`, id).
		Scan(&s.ID, &s.GroupID, &s.Name)
	if err != nil {
		return nil, err
	}
	s.MemberIDs, s.ListIDs = []uuid.UUID{}, []uuid.UUID{}
	return &s, nil
}

// change makes a change to the sections with the feed's line about it, nil for
// none.
func (r *SectionRepository) change(ctx context.Context, news *models.HouseholdChange, sql string, args ...any) error {
	statements := []trip.Statement{{SQL: sql, Args: args}}
	if news != nil {
		statements = append(statements, householdChanged(*news))
	}
	return trip.Save(ctx, r.pool, statements...)
}

// CreateSection adds a section; ErrSectionNameTaken when the household has
// one by that name in any case.
func (r *SectionRepository) CreateSection(ctx context.Context, s *models.Section, news *models.HouseholdChange) error {
	return nameTaken(r.change(ctx, news, `INSERT INTO household_sections (id, group_id, name) VALUES ($1, $2, $3)`, s.ID, s.GroupID, s.Name))
}

// RenameSection renames a section.
func (r *SectionRepository) RenameSection(ctx context.Context, id uuid.UUID, name string, news *models.HouseholdChange) error {
	return nameTaken(r.change(ctx, news, `UPDATE household_sections SET name = $2 WHERE id = $1`, id, name))
}

// DeleteSection deletes a section; its lists and chores become the whole
// household's (ON DELETE SET NULL).
func (r *SectionRepository) DeleteSection(ctx context.Context, id uuid.UUID, news *models.HouseholdChange) error {
	return r.change(ctx, news, `DELETE FROM household_sections WHERE id = $1`, id)
}

// SetMembers replaces a section's members.
func (r *SectionRepository) SetMembers(ctx context.Context, id uuid.UUID, userIDs []uuid.UUID, news *models.HouseholdChange) error {
	return r.change(ctx, news, `
		WITH gone AS (DELETE FROM household_section_members WHERE section_id = $1 AND NOT (user_id = ANY($2::uuid[])))
		INSERT INTO household_section_members (section_id, user_id)
		SELECT $1, u FROM unnest($2::uuid[]) AS u
		ON CONFLICT DO NOTHING`, id, userIDs)
}

// AddMember puts one person in a section; nothing when they are in it.
func (r *SectionRepository) AddMember(ctx context.Context, id, userID uuid.UUID) error {
	_, err := r.pool.Exec(ctx, `INSERT INTO household_section_members (section_id, user_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, id, userID)
	return err
}

// RemoveMember takes one person out of a section.
func (r *SectionRepository) RemoveMember(ctx context.Context, id, userID uuid.UUID) error {
	_, err := r.pool.Exec(ctx, `DELETE FROM household_section_members WHERE section_id = $1 AND user_id = $2`, id, userID)
	return err
}

// ListGroup returns the household of a list, or pgx.ErrNoRows.
func (r *SectionRepository) ListGroup(ctx context.Context, listID uuid.UUID) (uuid.UUID, error) {
	var groupID uuid.UUID
	err := r.pool.QueryRow(ctx, `SELECT group_id FROM lists WHERE id = $1`, listID).Scan(&groupID)
	return groupID, err
}

// SetListSection puts a list in a section, or the whole household's for nil.
// What is on the list did not change, so neither does its place among the lists,
// which show the last changed first.
func (r *SectionRepository) SetListSection(ctx context.Context, listID uuid.UUID, sectionID *uuid.UUID) error {
	_, err := r.pool.Exec(ctx, `UPDATE lists SET section_id = $2 WHERE id = $1`, listID, sectionID)
	return err
}

// ActiveMembers returns which of userIDs live in the household now.
func (r *SectionRepository) ActiveMembers(ctx context.Context, groupID uuid.UUID, userIDs []uuid.UUID) (map[uuid.UUID]struct{}, error) {
	rows, err := r.pool.Query(ctx, `SELECT user_id FROM group_memberships WHERE group_id = $1 AND left_at IS NULL AND user_id = ANY($2::uuid[])`, groupID, userIDs)
	if err != nil {
		return nil, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return nil, err
	}
	active := make(map[uuid.UUID]struct{}, len(ids))
	for _, id := range ids {
		active[id] = struct{}{}
	}
	return active, nil
}

func nameTaken(err error) error {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23505" {
		return ErrSectionNameTaken
	}
	return err
}
