package services

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
)

// TemplateService provides business logic for chore templates.
type TemplateService struct {
	templateRepo repositories.TemplateRepo
	groupRepo    repositories.GroupRepo
}

// NewTemplateService creates a new TemplateService.
func NewTemplateService(templateRepo repositories.TemplateRepo, groupRepo repositories.GroupRepo) *TemplateService {
	return &TemplateService{
		templateRepo: templateRepo,
		groupRepo:    groupRepo,
	}
}

func (s *TemplateService) requireMembership(ctx context.Context, userID, groupID uuid.UUID) error {
	return requireGroupMember(ctx, s.groupRepo, groupID, userID)
}

func (s *TemplateService) requireActiveVerifiedUser(u *models.User) error {
	if u == nil {
		return api.ErrUnauthorized
	}
	if !u.IsActive || !u.IsVerified {
		return &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	return nil
}

// CreateChoreTemplate creates a new chore template.
func (s *TemplateService) CreateChoreTemplate(ctx context.Context, user *models.User, ct *models.ChoreTemplate) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	if err := s.requireMembership(ctx, user.ID, ct.GroupID); err != nil {
		return err
	}
	if ct.Name == "" {
		return &api.ValidationError{Field: "name", Message: "chore template name is required"}
	}
	return s.templateRepo.CreateChoreTemplate(ctx, ct)
}

// GetChoreTemplate retrieves a chore template by ID.
func (s *TemplateService) GetChoreTemplate(ctx context.Context, user *models.User, templateID uuid.UUID) (*models.ChoreTemplate, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	ct, err := s.templateRepo.GetChoreTemplateByID(ctx, templateID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, &api.NotFoundError{Resource: "chore template", ID: templateID.String()}
		}
		return nil, fmt.Errorf("failed to get chore template: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, ct.GroupID); err != nil {
		return nil, err
	}
	return ct, nil
}

// ListChoreTemplates returns all chore templates for a group.
func (s *TemplateService) ListChoreTemplates(ctx context.Context, user *models.User, groupID uuid.UUID, limit, offset int) ([]models.ChoreTemplate, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	return s.templateRepo.ListChoreTemplates(ctx, groupID, limit, offset)
}

// ChoreTemplatePatch is an edit of a chore template: a nil field keeps the
// template's value.
type ChoreTemplatePatch struct {
	Name           *string   `json:"name"`
	Description    *string   `json:"description"`
	RotationType   *string   `json:"rotation_type"`
	Frequency      *string   `json:"frequency"`
	PeriodInterval *int      `json:"period_interval"`
	PeriodConfig   *[]string `json:"period_config"`
	TrackDateOnly  *bool     `json:"track_date_only"`
	Rollover       *bool     `json:"rollover"`
	AssignmentType *string   `json:"assignment_type"`
	Category       *string   `json:"category"`
}

func (p ChoreTemplatePatch) applyTo(ct *models.ChoreTemplate) {
	if p.Name != nil {
		ct.Name = *p.Name
	}
	if p.Description != nil {
		ct.Description = p.Description
	}
	if p.RotationType != nil {
		ct.RotationType = *p.RotationType
	}
	if p.Frequency != nil {
		ct.Frequency = *p.Frequency
	}
	if p.PeriodInterval != nil {
		ct.PeriodInterval = *p.PeriodInterval
	}
	if p.PeriodConfig != nil {
		ct.PeriodConfig = *p.PeriodConfig
	}
	if p.TrackDateOnly != nil {
		ct.TrackDateOnly = *p.TrackDateOnly
	}
	if p.Rollover != nil {
		ct.Rollover = *p.Rollover
	}
	if p.AssignmentType != nil {
		ct.AssignmentType = *p.AssignmentType
	}
	if p.Category != nil {
		ct.Category = p.Category
	}
}

// UpdateChoreTemplate applies patch to a chore template.
func (s *TemplateService) UpdateChoreTemplate(ctx context.Context, user *models.User, templateID uuid.UUID, patch ChoreTemplatePatch) (*models.ChoreTemplate, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	ct, err := s.templateRepo.GetChoreTemplateByID(ctx, templateID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, &api.NotFoundError{Resource: "chore template", ID: templateID.String()}
		}
		return nil, fmt.Errorf("failed to get chore template: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, ct.GroupID); err != nil {
		return nil, err
	}
	patch.applyTo(ct)
	if ct.Name == "" {
		return nil, &api.ValidationError{Field: "name", Message: "chore template name is required"}
	}
	if err := s.templateRepo.UpdateChoreTemplate(ctx, ct); err != nil {
		return nil, fmt.Errorf("failed to update chore template: %w", err)
	}
	return ct, nil
}

// DeleteChoreTemplate deletes a chore template.
func (s *TemplateService) DeleteChoreTemplate(ctx context.Context, user *models.User, templateID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	ct, err := s.templateRepo.GetChoreTemplateByID(ctx, templateID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "chore template", ID: templateID.String()}
		}
		return fmt.Errorf("failed to get chore template: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, ct.GroupID); err != nil {
		return err
	}
	return s.templateRepo.DeleteChoreTemplate(ctx, templateID)
}
