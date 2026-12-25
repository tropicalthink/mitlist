package services

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// SectionsChangedEvent tells a household's apps to read its sections again.
const SectionsChangedEvent = "group:sections_changed"

// SectionService runs a household's sections (plans/064): any member makes,
// renames and deletes them and places people (D-82), each a feed line;
// anyone joins or leaves one themselves and puts a list in one.
type SectionService struct {
	repo   *repositories.SectionRepository
	groups GroupMembershipChecker
	hub    *sse.Hub
}

// edited is the feed's line about a section edit: what was done (detail:
// created, renamed, deleted, members) to the section named title.
func edited(groupID, userID uuid.UUID, title, detail string) *models.HouseholdChange {
	return &models.HouseholdChange{
		GroupID: groupID, Kind: models.HouseholdChangeSectionEdited, ActorID: userID, Title: title, Detail: detail,
	}
}

// NewSectionService creates a SectionService. hub may be nil.
func NewSectionService(repo *repositories.SectionRepository, groups GroupMembershipChecker, hub *sse.Hub) *SectionService {
	return &SectionService{repo: repo, groups: groups, hub: hub}
}

// List returns the household's sections to one of its members.
func (s *SectionService) List(ctx context.Context, userID, groupID uuid.UUID) ([]models.Section, error) {
	if err := requireGroupMember(ctx, s.groups, groupID, userID); err != nil {
		return nil, err
	}
	return s.repo.ListSections(ctx, groupID)
}

// Create makes a section.
func (s *SectionService) Create(ctx context.Context, userID, groupID uuid.UUID, name string) (*models.Section, error) {
	if err := requireGroupMember(ctx, s.groups, groupID, userID); err != nil {
		return nil, err
	}
	name, err := sectionName(name)
	if err != nil {
		return nil, err
	}
	section := &models.Section{ID: uuid.New(), GroupID: groupID, Name: name, MemberIDs: []uuid.UUID{}, ListIDs: []uuid.UUID{}}
	if err := sectionErr(s.repo.CreateSection(ctx, section, edited(groupID, userID, section.Name, "created"))); err != nil {
		return nil, err
	}
	s.changed(groupID)
	return section, nil
}

// Rename renames a section.
func (s *SectionService) Rename(ctx context.Context, userID, groupID, sectionID uuid.UUID, name string) (*models.Section, error) {
	section, err := s.section(ctx, groupID, sectionID)
	if err != nil {
		return nil, err
	}
	if err := requireGroupMember(ctx, s.groups, groupID, userID); err != nil {
		return nil, err
	}
	before := section.Name
	if section.Name, err = sectionName(name); err != nil {
		return nil, err
	}
	var news *models.HouseholdChange
	if section.Name != before {
		news = edited(groupID, userID, section.Name, "renamed")
	}
	if err := sectionErr(s.repo.RenameSection(ctx, sectionID, section.Name, news)); err != nil {
		return nil, err
	}
	s.changed(groupID)
	return section, nil
}

// Delete deletes a section; its lists become the household's.
func (s *SectionService) Delete(ctx context.Context, userID, groupID, sectionID uuid.UUID) error {
	section, err := s.section(ctx, groupID, sectionID)
	if err != nil {
		return err
	}
	if err := requireGroupMember(ctx, s.groups, groupID, userID); err != nil {
		return err
	}
	if err := s.repo.DeleteSection(ctx, sectionID, edited(groupID, userID, section.Name, "deleted")); err != nil {
		return err
	}
	s.changed(groupID)
	return nil
}

// SetMembers replaces who is in a section; each must live there.
func (s *SectionService) SetMembers(ctx context.Context, userID, groupID, sectionID uuid.UUID, userIDs []uuid.UUID) error {
	if userIDs == nil {
		userIDs = []uuid.UUID{}
	}
	var section *models.Section
	var active map[uuid.UUID]struct{}
	if err := trip.Together(ctx, func(ctx context.Context) (err error) {
		section, err = s.section(ctx, groupID, sectionID)
		return err
	}, func(ctx context.Context) error {
		return requireGroupMember(ctx, s.groups, groupID, userID)
	}, func(ctx context.Context) (err error) {
		active, err = s.repo.ActiveMembers(ctx, groupID, userIDs)
		return err
	}); err != nil {
		return err
	}
	for _, id := range userIDs {
		if _, ok := active[id]; !ok {
			return &api.ValidationError{Field: "user_ids", Message: "everyone in a section must live in the household"}
		}
	}
	if err := s.repo.SetMembers(ctx, sectionID, userIDs, edited(groupID, userID, section.Name, "members")); err != nil {
		return err
	}
	s.changed(groupID)
	return nil
}

// Join puts the caller in a section.
func (s *SectionService) Join(ctx context.Context, userID, groupID, sectionID uuid.UUID) error {
	if err := s.self(ctx, userID, groupID, sectionID); err != nil {
		return err
	}
	if err := s.repo.AddMember(ctx, sectionID, userID); err != nil {
		return err
	}
	s.changed(groupID)
	return nil
}

// Leave takes the caller out of a section.
func (s *SectionService) Leave(ctx context.Context, userID, groupID, sectionID uuid.UUID) error {
	if err := s.self(ctx, userID, groupID, sectionID); err != nil {
		return err
	}
	if err := s.repo.RemoveMember(ctx, sectionID, userID); err != nil {
		return err
	}
	s.changed(groupID)
	return nil
}

// PlaceList puts a list in one of its household's sections, or the whole
// household's for nil. Any member may, as anyone may rename a list.
func (s *SectionService) PlaceList(ctx context.Context, userID, listID uuid.UUID, sectionID *uuid.UUID) error {
	var groupID uuid.UUID
	var section *models.Section // nil for one that is not there, too
	if err := trip.Together(ctx, func(ctx context.Context) (err error) {
		groupID, err = s.repo.ListGroup(ctx, listID)
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "list"}
		}
		if err != nil {
			return err
		}
		return requireGroupMember(ctx, s.groups, groupID, userID)
	}, func(ctx context.Context) (err error) {
		if sectionID == nil {
			return nil
		}
		if section, err = s.repo.GetSection(ctx, *sectionID); errors.Is(err, pgx.ErrNoRows) {
			return nil
		}
		return err
	}); err != nil {
		return err
	}
	if sectionID != nil && (section == nil || section.GroupID != groupID) {
		return &api.ValidationError{Field: "section_id", Message: "the section is not in this list's household"}
	}
	if err := s.repo.SetListSection(ctx, listID, sectionID); err != nil {
		return err
	}
	s.changed(groupID)
	return nil
}

func (s *SectionService) self(ctx context.Context, userID, groupID, sectionID uuid.UUID) error {
	if _, err := s.section(ctx, groupID, sectionID); err != nil {
		return err
	}
	return requireGroupMember(ctx, s.groups, groupID, userID)
}

// section reads a section of groupID; one of another household is not found.
func (s *SectionService) section(ctx context.Context, groupID, sectionID uuid.UUID) (*models.Section, error) {
	section, err := s.repo.GetSection(ctx, sectionID)
	if errors.Is(err, pgx.ErrNoRows) || err == nil && section.GroupID != groupID {
		return nil, &api.NotFoundError{Resource: "section"}
	}
	return section, err
}

func (s *SectionService) changed(groupID uuid.UUID) {
	if s.hub == nil {
		return
	}
	payload, _ := json.Marshal(map[string]string{"group_id": groupID.String()})
	s.hub.Publish(groupID.String(), sse.Event{Version: sse.EventSchemaVersion, Type: SectionsChangedEvent, GroupID: groupID.String(), Payload: payload})
}

func sectionName(name string) (string, error) {
	name = strings.TrimSpace(name)
	if name == "" || utf8.RuneCountInString(name) > 60 {
		return "", &api.ValidationError{Field: "name", Message: "a section needs a name of up to 60 characters"}
	}
	return name, nil
}

func sectionErr(err error) error {
	if errors.Is(err, repositories.ErrSectionNameTaken) {
		return &api.ConflictError{Resource: "section", Message: "the household already has a section with that name"}
	}
	return err
}
