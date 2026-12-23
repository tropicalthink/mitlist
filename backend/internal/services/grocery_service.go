package services

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// GroceryService manages the household grocery graph and correction memory.
type GroceryService struct {
	repo      *repositories.GroceryRepository
	groupRepo repositories.GroupRepo
	hub       *sse.Hub
}

// NewGroceryService creates a new GroceryService.
func NewGroceryService(repo *repositories.GroceryRepository, groupRepo repositories.GroupRepo) *GroceryService {
	return &GroceryService{repo: repo, groupRepo: groupRepo}
}

// SetHub injects the SSE hub for real-time graph-updated events.
func (s *GroceryService) SetHub(h *sse.Hub) { s.hub = h }

// GetGraphDelta returns the graph delta for a household since sinceVersion.
// Membership is verified before data is returned.
func (s *GroceryService) GetGraphDelta(ctx context.Context, userID, groupID uuid.UUID, sinceVersion int64) (*models.GroceryGraphDelta, error) {
	if err := s.requireMembership(ctx, userID, groupID); err != nil {
		return nil, err
	}

	delta, err := s.repo.GetDelta(ctx, groupID, sinceVersion)
	if err != nil {
		return nil, err
	}

	if !delta.HasMore {
		maxVersion, err := s.repo.CurrentVersion(ctx, groupID)
		if err != nil {
			return nil, err
		}
		delta.MaxVersion = maxVersion
	}

	// Ensure nil slices are empty arrays in JSON output.
	if delta.CanonicalItems == nil {
		delta.CanonicalItems = []models.CanonicalItem{}
	}
	if delta.ItemAliases == nil {
		delta.ItemAliases = []models.ItemAlias{}
	}
	if delta.Corrections == nil {
		delta.Corrections = []models.Correction{}
	}
	if delta.StoreAisles == nil {
		delta.StoreAisles = []models.StoreAisle{}
	}
	if delta.PurchaseHistory == nil {
		delta.PurchaseHistory = []models.PurchaseHistory{}
	}
	if delta.ItemCooccurrence == nil {
		delta.ItemCooccurrence = []models.ItemCooccurrence{}
	}

	return delta, nil
}

// RecordCorrectionRequest is the payload from the client for a confirmed correction.
type RecordCorrectionRequest struct {
	RawText             string             `json:"raw_text"`
	Kind                string             `json:"kind"`  // alias | reject
	Scope               string             `json:"scope"` // household | user
	ResolvedCanonicalID *uuid.UUID         `json:"canonical_item_id,omitempty"`
	CanonicalItem       *CanonicalItemStub `json:"canonical_item,omitempty"`
	Lang                string             `json:"lang"`
	// ID is the app's own, so it can take the correction back; a repeated one
	// is recorded once.
	ID *uuid.UUID `json:"id,omitempty"`
	// From is the item the word meant until now.
	From *uuid.UUID `json:"from,omitempty"`
	// Purchases were of the word all along, and follow it.
	Purchases []uuid.UUID `json:"purchases,omitempty"`
}

// correctionValue is what a correction keeps to be taken back: what it
// changed, and whether it no longer holds.
type correctionValue struct {
	AliasText string      `json:"alias_text"`
	From      *uuid.UUID  `json:"from,omitempty"`
	Purchases []uuid.UUID `json:"purchases,omitempty"`
	Withdrawn bool        `json:"withdrawn,omitempty"`
}

type CanonicalItemStub struct {
	ID          uuid.UUID `json:"id"`
	NameDe      string    `json:"name_de"`
	NameEn      string    `json:"name_en"`
	Category    string    `json:"category"`
	DefaultUnit string    `json:"default_unit"`
}

type PurchaseBatchRequest struct {
	Events []PurchaseEventRequest `json:"events"`
}

type PurchaseEventRequest struct {
	ID            uuid.UUID           `json:"id"`
	CanonicalItem CanonicalItemStub   `json:"canonical_item"`
	Quantity      float64             `json:"quantity"`
	Unit          string              `json:"unit"`
	PurchasedAt   time.Time           `json:"purchased_at"`
	Peers         []CanonicalItemStub `json:"peers"`
}

// RecordPurchases persists replay-safe purchase events and derives bought-
// together counts only for newly inserted events.
func (s *GroceryService) RecordPurchases(ctx context.Context, userID, groupID uuid.UUID, req PurchaseBatchRequest) (int64, error) {
	if err := s.requireMembership(ctx, userID, groupID); err != nil {
		return 0, err
	}
	if len(req.Events) == 0 {
		return s.repo.CurrentVersion(ctx, groupID)
	}
	var version int64
	err := s.repo.WithTx(ctx, func(txRepo *repositories.GroceryRepository) error {
		var err error
		version, err = txRepo.NextVersion(ctx, groupID)
		if err != nil {
			return err
		}
		// Four statements whatever the upload's size: the items it names, the
		// purchases, then the pairs of the purchases not recorded before. A
		// week offline is a few uploads of a trip's ticks, each naming the
		// others (plans/064).
		if err := txRepo.UpsertCanonicalItems(ctx, groupID, namedItems(req.Events), version); err != nil {
			return err
		}
		purchases := make([]repositories.PurchaseRow, len(req.Events))
		now := time.Now().UTC()
		for i, event := range req.Events {
			// A phone whose clock runs ahead has not bought in the future.
			if event.PurchasedAt.After(now) {
				event.PurchasedAt = now
			}
			purchases[i] = repositories.PurchaseRow{
				ID: event.ID, CanonicalItemID: event.CanonicalItem.ID,
				Quantity: event.Quantity, Unit: event.Unit, PurchasedAt: event.PurchasedAt,
			}
		}
		inserted, err := txRepo.InsertPurchases(ctx, groupID, purchases, version)
		if err != nil {
			return err
		}
		return txRepo.IncrementCooccurrences(ctx, groupID, boughtTogether(req.Events, inserted), version)
	})
	if err != nil {
		return 0, err
	}
	s.publishGraphUpdated(groupID, version)
	return version, nil
}

// namedItems is every item an upload names, its purchases' and their peers',
// once each; a stub with a name wins over a blank one.
func namedItems(events []PurchaseEventRequest) []repositories.CanonicalItemRow {
	at := map[uuid.UUID]int{}
	var items []repositories.CanonicalItemRow
	add := func(s CanonicalItemStub) {
		if s.ID == uuid.Nil {
			return
		}
		row := repositories.CanonicalItemRow{ID: s.ID, NameDe: s.NameDe, NameEn: s.NameEn, Category: s.Category, DefaultUnit: s.DefaultUnit}
		if i, ok := at[s.ID]; ok {
			if items[i].NameDe == "" && items[i].NameEn == "" {
				items[i] = row
			}
			return
		}
		at[s.ID] = len(items)
		items = append(items, row)
	}
	for _, event := range events {
		add(event.CanonicalItem)
		for _, peer := range event.Peers {
			add(peer)
		}
	}
	return items
}

// boughtTogether counts the pairs the newly recorded purchases name: each
// purchase pairs its item once with each other item among its peers.
func boughtTogether(events []PurchaseEventRequest, inserted map[uuid.UUID]struct{}) []repositories.CooccurrencePair {
	counts := map[[2]uuid.UUID]int{}
	var order [][2]uuid.UUID
	for _, event := range events {
		if _, ok := inserted[event.ID]; !ok {
			continue
		}
		// The same id twice in one upload is recorded once.
		delete(inserted, event.ID)
		item := event.CanonicalItem.ID
		seen := map[uuid.UUID]struct{}{}
		for _, peer := range event.Peers {
			if peer.ID == uuid.Nil || peer.ID == item {
				continue
			}
			if _, dup := seen[peer.ID]; dup {
				continue
			}
			seen[peer.ID] = struct{}{}
			a, b := item, peer.ID
			if b.String() < a.String() {
				a, b = b, a
			}
			key := [2]uuid.UUID{a, b}
			if counts[key] == 0 {
				order = append(order, key)
			}
			counts[key]++
		}
	}
	pairs := make([]repositories.CooccurrencePair, len(order))
	for i, key := range order {
		pairs[i] = repositories.CooccurrencePair{A: key[0], B: key[1], Count: counts[key]}
	}
	return pairs
}

// RecordCorrection records a confirmed correction and materialises the alias.
// Returns the next max version so the client can update its cursor.
func (s *GroceryService) RecordCorrection(ctx context.Context, userID, groupID uuid.UUID, req RecordCorrectionRequest) (int64, error) {
	if err := s.requireMembership(ctx, userID, groupID); err != nil {
		return 0, err
	}

	word := correctionWord(req.RawText)
	item := req.ResolvedCanonicalID
	if req.CanonicalItem != nil {
		item = &req.CanonicalItem.ID
	}
	var version int64
	err := s.repo.WithTx(ctx, func(txRepo *repositories.GroceryRepository) error {
		var err error
		version, err = txRepo.NextVersion(ctx, groupID)
		if err != nil {
			return err
		}
		if req.ID != nil {
			known, err := txRepo.GetCorrection(ctx, groupID, *req.ID)
			if err != nil || known != nil {
				return err
			}
		}

		if req.CanonicalItem != nil {
			if err := txRepo.UpsertCanonicalItem(
				ctx,
				req.CanonicalItem.ID,
				groupID,
				req.CanonicalItem.NameDe,
				req.CanonicalItem.NameEn,
				req.CanonicalItem.Category,
				req.CanonicalItem.DefaultUnit,
				version,
			); err != nil {
				return err
			}
		}

		value, err := json.Marshal(correctionValue{
			AliasText: word, From: req.From, Purchases: req.Purchases,
		})
		if err != nil {
			return err
		}
		c := &models.Correction{
			GroupID:                 groupID,
			UserID:                  &userID,
			Scope:                   req.Scope,
			Kind:                    req.Kind,
			RawText:                 req.RawText,
			ResolvedCanonicalItemID: item,
			CorrectedValue:          value,
			Source:                  "client",
		}
		if req.ID != nil {
			c.ID = *req.ID
		}
		if err := txRepo.InsertCorrection(ctx, c, version); err != nil {
			return err
		}

		// Materialise: the alias row, and the lines and purchases of the word,
		// say what it means now.
		switch {
		case req.Kind == "alias" && item != nil:
			lang := req.Lang
			if lang == "" {
				lang = "de"
			}
			if err := txRepo.UpsertAlias(ctx, groupID, *item, word, lang, "correction", version); err != nil {
				return err
			}
			if req.ID == nil {
				return nil
			}
			if err := txRepo.RelinkListItems(ctx, groupID, word, nil, item); err != nil {
				return err
			}
			return txRepo.RelinkPurchases(ctx, groupID, req.Purchases, item, version)
		case req.Kind == "reject" && req.ID != nil:
			if err := txRepo.RetireAlias(ctx, groupID, word, item, version); err != nil {
				return err
			}
			if item == nil {
				return nil
			}
			if err := txRepo.RelinkListItems(ctx, groupID, word, item, nil); err != nil {
				return err
			}
			return txRepo.RelinkPurchases(ctx, groupID, req.Purchases, nil, version)
		}
		return nil
	})
	if err != nil {
		return 0, err
	}

	// Notify other devices immediately.
	s.publishGraphUpdated(groupID, version)

	return version, nil
}

// correctionWord is a correction's text as aliases are kept and looked up.
func correctionWord(raw string) string {
	return strings.Join(strings.Fields(strings.ToLower(raw)), " ")
}

// WithdrawCorrection takes back a correction whose change was undone: the
// word means again what the newest correction still standing says, else what
// it meant before. One already taken back, or never recorded, is no error.
func (s *GroceryService) WithdrawCorrection(ctx context.Context, userID, groupID, correctionID uuid.UUID) (int64, error) {
	if err := s.requireMembership(ctx, userID, groupID); err != nil {
		return 0, err
	}
	var version int64
	err := s.repo.WithTx(ctx, func(txRepo *repositories.GroceryRepository) error {
		var err error
		version, err = txRepo.NextVersion(ctx, groupID)
		if err != nil {
			return err
		}
		c, err := txRepo.GetCorrection(ctx, groupID, correctionID)
		if err != nil || c == nil {
			return err
		}
		var value correctionValue
		if len(c.CorrectedValue) > 0 {
			if err := json.Unmarshal(c.CorrectedValue, &value); err != nil {
				return fmt.Errorf("correction %s: %w", c.ID, err)
			}
		}
		if value.Withdrawn {
			return nil
		}
		value.Withdrawn = true
		marked, err := json.Marshal(value)
		if err != nil {
			return err
		}
		if err := txRepo.SetCorrectionValue(ctx, groupID, c.ID, marked, version); err != nil {
			return err
		}
		if c.Kind != "alias" && c.Kind != "reject" {
			return nil
		}
		word := correctionWord(c.RawText)
		standing, err := txRepo.NewestWordCorrection(ctx, groupID, word)
		if err != nil {
			return err
		}
		if standing != nil && standing.Kind == "alias" && standing.ResolvedCanonicalItemID != nil {
			err = txRepo.UpsertAlias(ctx, groupID, *standing.ResolvedCanonicalItemID, word, "und", "correction", version)
		} else if c.Kind == "alias" {
			err = txRepo.RetireAlias(ctx, groupID, word, c.ResolvedCanonicalItemID, version)
		}
		if err != nil {
			return err
		}
		if c.Kind == "reject" {
			return txRepo.RelinkPurchases(ctx, groupID, value.Purchases, c.ResolvedCanonicalItemID, version)
		}
		if err := txRepo.RelinkListItems(ctx, groupID, word, c.ResolvedCanonicalItemID, value.From); err != nil {
			return err
		}
		return txRepo.RelinkPurchases(ctx, groupID, value.Purchases, value.From, version)
	})
	if err != nil {
		return 0, err
	}
	s.publishGraphUpdated(groupID, version)
	return version, nil
}

// AisleFeedbackRequest is the body for the aisle feedback endpoint.
type AisleFeedbackRequest struct {
	Aisles []repositories.AisleFeedbackItem `json:"aisles"`
}

// UpdateAisles persists drag-to-reorder aisle feedback from the client.
// Returns the new max version so the client can update its cursor.
func (s *GroceryService) UpdateAisles(ctx context.Context, userID, groupID uuid.UUID, req AisleFeedbackRequest) (int64, error) {
	if err := s.requireMembership(ctx, userID, groupID); err != nil {
		return 0, err
	}
	if len(req.Aisles) == 0 {
		cur, err := s.repo.CurrentVersion(ctx, groupID)
		return cur, err
	}
	var version int64
	err := s.repo.WithTx(ctx, func(txRepo *repositories.GroceryRepository) error {
		var err error
		version, err = txRepo.NextVersion(ctx, groupID)
		if err != nil {
			return err
		}
		return txRepo.UpsertAislesBatch(ctx, groupID, req.Aisles, version)
	})
	if err != nil {
		return 0, err
	}
	s.publishGraphUpdated(groupID, version)
	return version, nil
}

// ResolveIngredientName performs an exact alias lookup for the given ingredient
// name against the household's grocery catalog (household-scoped aliases first,
// then global seed aliases). Returns the canonical item ID when matched, nil
// when not found. Resolution is best-effort: callers must not fail the request
// when this returns nil.
func (s *GroceryService) ResolveIngredientName(ctx context.Context, groupID uuid.UUID, name string) (*uuid.UUID, error) {
	// Normalise: lowercase, trim, collapse internal whitespace.
	normalised := strings.Join(strings.Fields(strings.ToLower(strings.TrimSpace(name))), " ")
	if normalised == "" {
		return nil, nil
	}
	id, found, err := s.repo.ResolveAlias(ctx, groupID, normalised)
	if err != nil {
		return nil, fmt.Errorf("resolve ingredient alias: %w", err)
	}
	if !found {
		return nil, nil
	}
	return &id, nil
}

func (s *GroceryService) requireMembership(ctx context.Context, userID, groupID uuid.UUID) error {
	return requireGroupMember(ctx, s.groupRepo, groupID, userID)
}

func (s *GroceryService) publishGraphUpdated(groupID uuid.UUID, version int64) {
	if s.hub == nil {
		return
	}
	data, _ := json.Marshal(map[string]any{"group_id": groupID.String(), "version": version})
	s.hub.Publish(groupID.String(), sse.Event{
		Type:    "grocery:graph_updated",
		GroupID: groupID.String(),
		Payload: data,
	})
}
