package repositories

import (
	"context"
	"encoding/json"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
)

// GroceryRepository provides data access for the grocery graph tables.
type GroceryRepository struct {
	pool DBTX
}

const deltaPageLimit = 500

// NewGroceryRepository creates a new GroceryRepository.
func NewGroceryRepository(pool DBTX) *GroceryRepository {
	return &GroceryRepository{pool: pool}
}

// WithTx runs fn with a repository bound to a single transaction.
func (r *GroceryRepository) WithTx(ctx context.Context, fn func(txRepo *GroceryRepository) error) error {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx) //nolint:errcheck // rollback after commit is a no-op
	if err := fn(&GroceryRepository{pool: tx}); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// ---------------------------------------------------------------------------
// Version tracking
// ---------------------------------------------------------------------------

// NextVersion increments and returns the per-household monotonic version counter.
func (r *GroceryRepository) NextVersion(ctx context.Context, groupID uuid.UUID) (int64, error) {
	query := `
		INSERT INTO grocery_versions (group_id, current_version)
		VALUES ($1, 1)
		ON CONFLICT (group_id) DO UPDATE
			SET current_version = grocery_versions.current_version + 1,
			    updated_at = now()
		RETURNING current_version`
	var v int64
	err := r.pool.QueryRow(ctx, query, groupID).Scan(&v)
	return v, err
}

// CurrentVersion returns the current version for a group (0 if none yet).
func (r *GroceryRepository) CurrentVersion(ctx context.Context, groupID uuid.UUID) (int64, error) {
	query := `SELECT current_version FROM grocery_versions WHERE group_id = $1`
	var v int64
	err := r.pool.QueryRow(ctx, query, groupID).Scan(&v)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	if err != nil {
		return 0, err
	}
	return v, nil
}

// ---------------------------------------------------------------------------
// Delta fetch — returns all rows with version > sinceVersion
// ---------------------------------------------------------------------------

// GetDelta returns the graph delta for a household since a client cursor.
func (r *GroceryRepository) GetDelta(ctx context.Context, groupID uuid.UUID, sinceVersion int64) (*models.GroceryGraphDelta, error) {
	delta := &models.GroceryGraphDelta{}
	// Each table is capped independently, so the next cursor must not pass the
	// end of any truncated page: later rows of that table were not sent. A
	// page whose last version continues past the cap only vouches for the
	// versions below it. Rows above the cursor are held back from every table
	// so a page never repeats or skips a row.
	var blockMax, overflow int64
	var blockTruncated bool
	var cursor int64 = -1
	noteVersion := func(version int64) {
		if version > blockMax {
			blockMax = version
		}
	}
	noteOverflow := func(version int64) {
		overflow = version
		blockTruncated = true
	}
	markTruncated := func() {
		defer func() { blockMax, overflow, blockTruncated = 0, 0, false }()
		if !blockTruncated {
			return
		}
		delta.HasMore = true
		safe := blockMax
		if overflow == blockMax && blockMax-1 > sinceVersion {
			safe = blockMax - 1
		}
		// If one version fills the whole page, advancing past it is the only
		// way to make progress; the rest of that version is lost.
		if cursor < 0 || safe < cursor {
			cursor = safe
		}
	}

	// Canonical items (include global seed rows for all households). Each
	// half is read in version order from its own index (the household's
	// (group_id, version), the globals' partial index): one OR over both made
	// the planner scan the whole table on every page.
	{
		q := `
			SELECT id, group_id, name_de, name_en, category, default_unit,
			       product_id, is_global, version, created_at, updated_at, deleted_at
			FROM (
				(SELECT id, group_id, name_de, name_en, category, default_unit,
				        product_id, is_global, version, created_at, updated_at, deleted_at
				FROM canonical_items
				WHERE group_id = $1 AND NOT is_global AND version > $2
				ORDER BY version
				LIMIT $3)
				UNION ALL
				(SELECT id, group_id, name_de, name_en, category, default_unit,
				        product_id, is_global, version, created_at, updated_at, deleted_at
				FROM canonical_items
				WHERE is_global AND version > $2
				ORDER BY version
				LIMIT $3)
			) page
			ORDER BY version
			LIMIT $3`
		rows, err := r.pool.Query(ctx, q, groupID, sinceVersion, deltaPageLimit+1)
		if err != nil {
			return nil, err
		}
		defer rows.Close()
		count := 0
		for rows.Next() {
			var it models.CanonicalItem
			if err := rows.Scan(&it.ID, &it.GroupID, &it.NameDe, &it.NameEn,
				&it.Category, &it.DefaultUnit, &it.ProductID, &it.IsGlobal,
				&it.Version, &it.CreatedAt, &it.UpdatedAt, &it.DeletedAt); err != nil {
				return nil, err
			}
			count++
			if count > deltaPageLimit {
				noteOverflow(it.Version)
				break
			}
			noteVersion(it.Version)
			delta.CanonicalItems = append(delta.CanonicalItems, it)
		}
		if err := rows.Err(); err != nil {
			return nil, err
		}
		markTruncated()
	}

	// Item aliases.
	{
		q := `
			SELECT id, group_id, canonical_item_id, alias_text, lang, source, weight,
			       version, created_at, updated_at, deleted_at
			FROM item_aliases
			WHERE (group_id = $1 OR group_id = '00000000-0000-0000-0000-000000000000') AND version > $2
			ORDER BY version
			LIMIT $3`
		rows, err := r.pool.Query(ctx, q, groupID, sinceVersion, deltaPageLimit+1)
		if err != nil {
			return nil, err
		}
		defer rows.Close()
		count := 0
		for rows.Next() {
			var a models.ItemAlias
			if err := rows.Scan(&a.ID, &a.GroupID, &a.CanonicalItemID, &a.AliasText,
				&a.Lang, &a.Source, &a.Weight, &a.Version,
				&a.CreatedAt, &a.UpdatedAt, &a.DeletedAt); err != nil {
				return nil, err
			}
			count++
			if count > deltaPageLimit {
				noteOverflow(a.Version)
				break
			}
			noteVersion(a.Version)
			delta.ItemAliases = append(delta.ItemAliases, a)
		}
		if err := rows.Err(); err != nil {
			return nil, err
		}
		markTruncated()
	}

	// Corrections.
	{
		q := `
			SELECT id, group_id, user_id, scope, kind, raw_text,
			       resolved_canonical_item_id, corrected_value, source,
			       version, created_at, applied_at
			FROM corrections
			WHERE group_id = $1 AND version > $2
			ORDER BY version
			LIMIT $3`
		rows, err := r.pool.Query(ctx, q, groupID, sinceVersion, deltaPageLimit+1)
		if err != nil {
			return nil, err
		}
		defer rows.Close()
		count := 0
		for rows.Next() {
			var c models.Correction
			var correctedValueBytes []byte
			if err := rows.Scan(&c.ID, &c.GroupID, &c.UserID, &c.Scope, &c.Kind,
				&c.RawText, &c.ResolvedCanonicalItemID, &correctedValueBytes,
				&c.Source, &c.Version, &c.CreatedAt, &c.AppliedAt); err != nil {
				return nil, err
			}
			if correctedValueBytes != nil {
				c.CorrectedValue = json.RawMessage(correctedValueBytes)
			}
			count++
			if count > deltaPageLimit {
				noteOverflow(c.Version)
				break
			}
			noteVersion(c.Version)
			delta.Corrections = append(delta.Corrections, c)
		}
		if err := rows.Err(); err != nil {
			return nil, err
		}
		markTruncated()
	}

	// Store aisles.
	{
		q := `
			SELECT id, group_id, store_id, store_key, canonical_item_id, aisle, sort_order,
			       confidence, version, created_at, updated_at, deleted_at
			FROM store_aisles
			WHERE group_id = $1 AND version > $2
			ORDER BY version
			LIMIT $3`
		rows, err := r.pool.Query(ctx, q, groupID, sinceVersion, deltaPageLimit+1)
		if err != nil {
			return nil, err
		}
		defer rows.Close()
		count := 0
		for rows.Next() {
			var a models.StoreAisle
			if err := rows.Scan(&a.ID, &a.GroupID, &a.StoreID, &a.StoreKey, &a.CanonicalItemID,
				&a.Aisle, &a.SortOrder, &a.Confidence, &a.Version,
				&a.CreatedAt, &a.UpdatedAt, &a.DeletedAt); err != nil {
				return nil, err
			}
			count++
			if count > deltaPageLimit {
				noteOverflow(a.Version)
				break
			}
			noteVersion(a.Version)
			delta.StoreAisles = append(delta.StoreAisles, a)
		}
		if err := rows.Err(); err != nil {
			return nil, err
		}
		markTruncated()
	}

	// Purchase history.
	{
		q := `
			SELECT id, group_id, canonical_item_id, list_item_id, quantity, unit,
			       version, purchased_at
			FROM purchase_history
			WHERE group_id = $1 AND version > $2
			ORDER BY version
			LIMIT $3`
		rows, err := r.pool.Query(ctx, q, groupID, sinceVersion, deltaPageLimit+1)
		if err != nil {
			return nil, err
		}
		defer rows.Close()
		count := 0
		for rows.Next() {
			var p models.PurchaseHistory
			if err := rows.Scan(&p.ID, &p.GroupID, &p.CanonicalItemID, &p.ListItemID,
				&p.Quantity, &p.Unit, &p.Version, &p.PurchasedAt); err != nil {
				return nil, err
			}
			count++
			if count > deltaPageLimit {
				noteOverflow(p.Version)
				break
			}
			noteVersion(p.Version)
			delta.PurchaseHistory = append(delta.PurchaseHistory, p)
		}
		if err := rows.Err(); err != nil {
			return nil, err
		}
		markTruncated()
	}

	// Item co-occurrence.
	{
		q := `
			SELECT group_id, item_a_id, item_b_id, count, last_seen_at, version
			FROM item_cooccurrence
			WHERE group_id = $1 AND version > $2
			ORDER BY version
			LIMIT $3`
		rows, err := r.pool.Query(ctx, q, groupID, sinceVersion, deltaPageLimit+1)
		if err != nil {
			return nil, err
		}
		defer rows.Close()
		count := 0
		for rows.Next() {
			var co models.ItemCooccurrence
			if err := rows.Scan(&co.GroupID, &co.ItemAID, &co.ItemBID,
				&co.Count, &co.LastSeenAt, &co.Version); err != nil {
				return nil, err
			}
			count++
			if count > deltaPageLimit {
				noteOverflow(co.Version)
				break
			}
			noteVersion(co.Version)
			delta.ItemCooccurrence = append(delta.ItemCooccurrence, co)
		}
		if err := rows.Err(); err != nil {
			return nil, err
		}
		markTruncated()
	}

	if delta.HasMore {
		delta.MaxVersion = cursor
		delta.CanonicalItems = keepUpTo(delta.CanonicalItems, cursor, func(v models.CanonicalItem) int64 { return v.Version })
		delta.ItemAliases = keepUpTo(delta.ItemAliases, cursor, func(v models.ItemAlias) int64 { return v.Version })
		delta.Corrections = keepUpTo(delta.Corrections, cursor, func(v models.Correction) int64 { return v.Version })
		delta.StoreAisles = keepUpTo(delta.StoreAisles, cursor, func(v models.StoreAisle) int64 { return v.Version })
		delta.PurchaseHistory = keepUpTo(delta.PurchaseHistory, cursor, func(v models.PurchaseHistory) int64 { return v.Version })
		delta.ItemCooccurrence = keepUpTo(delta.ItemCooccurrence, cursor, func(v models.ItemCooccurrence) int64 { return v.Version })
	}
	return delta, nil
}

// keepUpTo drops rows above the page cursor; the next page sends them.
func keepUpTo[T any](rows []T, cursor int64, version func(T) int64) []T {
	kept := rows[:0]
	for _, row := range rows {
		if version(row) <= cursor {
			kept = append(kept, row)
		}
	}
	return kept
}

// ---------------------------------------------------------------------------
// Corrections — append-only write + alias materialisation
// ---------------------------------------------------------------------------

// UpsertCanonicalItem gives the household its own row for a canonical id. Catalog
// ids are the same in every household, so the row is keyed by household and id.
// A row created bare by aisle feedback takes the names the first stub brings.
func (r *GroceryRepository) UpsertCanonicalItem(
	ctx context.Context,
	id uuid.UUID,
	groupID uuid.UUID,
	nameDe string,
	nameEn string,
	category string,
	defaultUnit string,
	version int64,
) error {
	now := time.Now().UTC()
	query := `
		INSERT INTO canonical_items
			(id, group_id, name_de, name_en, category, default_unit, is_global, version, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, false, $7, $8, $8)
		ON CONFLICT (group_id, id) DO UPDATE
			SET name_de      = EXCLUDED.name_de,
			    name_en      = EXCLUDED.name_en,
			    category     = EXCLUDED.category,
			    default_unit = EXCLUDED.default_unit,
			    version      = EXCLUDED.version,
			    updated_at   = EXCLUDED.updated_at
			WHERE canonical_items.name_de = '' AND canonical_items.name_en = ''
			  AND (EXCLUDED.name_de <> '' OR EXCLUDED.name_en <> '')`
	_, err := r.pool.Exec(ctx, query, id, groupID, nameDe, nameEn, category, defaultUnit, version, now)
	return err
}

// InsertPurchase appends one purchase event. The boolean is false on replay.
func (r *GroceryRepository) InsertPurchase(ctx context.Context, purchase *models.PurchaseHistory, version int64) (bool, error) {
	when := purchase.PurchasedAt
	if when.IsZero() {
		when = time.Now().UTC()
	}
	result, err := r.pool.Exec(ctx, `
		INSERT INTO purchase_history
			(id, group_id, canonical_item_id, list_item_id, quantity, unit, version, purchased_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
		ON CONFLICT (id) DO NOTHING`,
		purchase.ID, purchase.GroupID, purchase.CanonicalItemID, purchase.ListItemID,
		purchase.Quantity, purchase.Unit, version, when)
	if err != nil {
		return false, err
	}
	return result.RowsAffected() == 1, nil
}

func (r *GroceryRepository) IncrementCooccurrence(ctx context.Context, groupID, itemAID, itemBID uuid.UUID, version int64) error {
	if itemBID.String() < itemAID.String() {
		itemAID, itemBID = itemBID, itemAID
	}
	_, err := r.pool.Exec(ctx, `
		INSERT INTO item_cooccurrence
			(group_id, item_a_id, item_b_id, count, last_seen_at, version)
		VALUES ($1, $2, $3, 1, now(), $4)
		ON CONFLICT (group_id, item_a_id, item_b_id) DO UPDATE
		SET count = item_cooccurrence.count + 1,
		    last_seen_at = now(), version = EXCLUDED.version`,
		groupID, itemAID, itemBID, version)
	return err
}

// InsertCorrection appends a correction event and bumps the household version.
// It also upserts the corresponding item_aliases row so the correction takes
// effect immediately on the next alias lookup.
func (r *GroceryRepository) InsertCorrection(ctx context.Context, c *models.Correction, version int64) error {
	if c.ID == uuid.Nil {
		c.ID = uuid.New()
	}
	c.CreatedAt = time.Now().UTC()
	c.Version = version
	c.Source = correctionSourceForDB(c.Source)

	correctedValueBytes, err := json.Marshal(c.CorrectedValue)
	if err != nil {
		correctedValueBytes = []byte("null")
	}

	query := `
		INSERT INTO corrections
			(id, group_id, user_id, scope, kind, raw_text,
			 resolved_canonical_item_id, corrected_value, source, version, created_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`
	_, err = r.pool.Exec(ctx, query,
		c.ID, c.GroupID, c.UserID, c.Scope, c.Kind, c.RawText,
		c.ResolvedCanonicalItemID, correctedValueBytes, c.Source, c.Version, c.CreatedAt,
	)
	return err
}

func correctionSourceForDB(source string) string {
	switch source {
	case "manual_review", "auto_accept", "import":
		return source
	default:
		return "manual_review"
	}
}

// AisleFeedbackItem is a single drag-to-reorder event from the client.
type AisleFeedbackItem struct {
	CanonicalItemID uuid.UUID  `json:"canonical_item_id"`
	StoreID         *uuid.UUID `json:"store_id,omitempty"`
	// StoreKey names a shipped store layout ("rewe") that has no
	// shopping_locations row. Ignored when StoreID is set.
	StoreKey  *string `json:"store_key,omitempty"`
	Aisle     string  `json:"aisle"`
	SortOrder int     `json:"sort_order"`
}

// UpsertAislesBatch persists a batch of aisle feedback rows from the client.
func (r *GroceryRepository) UpsertAislesBatch(ctx context.Context, groupID uuid.UUID, items []AisleFeedbackItem, version int64) error {
	if len(items) == 0 {
		return nil
	}
	items = lastPerStoreItem(items)
	now := time.Now().UTC()
	ids := make([]uuid.UUID, len(items))
	storeIDs := make([]*uuid.UUID, len(items))
	storeKeys := make([]*string, len(items))
	canonicalIDs := make([]uuid.UUID, len(items))
	aisles := make([]string, len(items))
	sortOrders := make([]int32, len(items))
	for i, item := range items {
		ids[i] = uuid.New()
		storeIDs[i] = item.StoreID
		if item.StoreID == nil {
			storeKeys[i] = item.StoreKey
		}
		canonicalIDs[i] = item.CanonicalItemID
		aisles[i] = item.Aisle
		sortOrders[i] = int32(item.SortOrder)
	}
	// Feedback carries only the canonical id; the household still needs its own
	// row for it, which a later correction or purchase names.
	if _, err := r.pool.Exec(ctx, `
		INSERT INTO canonical_items (id, group_id, version, created_at, updated_at)
		SELECT DISTINCT id, $1::uuid, $2::bigint, $3::timestamptz, $3::timestamptz FROM unnest($4::uuid[]) AS t(id)
		ON CONFLICT (group_id, id) DO NOTHING`, groupID, version, now, canonicalIDs); err != nil {
		return err
	}
	_, err := r.pool.Exec(ctx, `
		INSERT INTO store_aisles
			(id, group_id, store_id, store_key, canonical_item_id, aisle, sort_order, confidence, version, created_at, updated_at)
		SELECT id, $1, store_id, store_key, canonical_item_id, aisle, sort_order, 1.0, $2, $3, $3
		FROM unnest($4::uuid[], $5::uuid[], $6::text[], $7::uuid[], $8::text[], $9::int[]) AS t(id, store_id, store_key, canonical_item_id, aisle, sort_order)
		ON CONFLICT (group_id, (COALESCE(store_id::text, store_key, '')), canonical_item_id) DO UPDATE
			SET aisle      = EXCLUDED.aisle,
			    sort_order = EXCLUDED.sort_order,
			    confidence = 1.0,
			    version    = EXCLUDED.version,
			    updated_at = EXCLUDED.updated_at
	`, groupID, version, now, ids, storeIDs, storeKeys, canonicalIDs, aisles, sortOrders)
	return err
}

// lastPerStoreItem keeps one entry per store and item, the last one given: a
// batch can name an item twice (two scanned lines of the same thing), and one
// statement cannot update a row twice. The store is the one the unique index
// keys on: the store id, else the store key, else none.
func lastPerStoreItem(items []AisleFeedbackItem) []AisleFeedbackItem {
	type storeItem struct {
		store string
		item  uuid.UUID
	}
	keyOf := func(it AisleFeedbackItem) storeItem {
		switch {
		case it.StoreID != nil:
			return storeItem{it.StoreID.String(), it.CanonicalItemID}
		case it.StoreKey != nil:
			return storeItem{*it.StoreKey, it.CanonicalItemID}
		}
		return storeItem{"", it.CanonicalItemID}
	}
	last := make(map[storeItem]int, len(items))
	for i, it := range items {
		last[keyOf(it)] = i
	}
	kept := make([]AisleFeedbackItem, 0, len(last))
	for i, it := range items {
		if last[keyOf(it)] == i {
			kept = append(kept, it)
		}
	}
	return kept
}

// ResolveAlias looks up a canonical_item_id for an alias string.
// It checks the household-scoped aliases first, then the global seed aliases
// (group_id = '00000000-0000-0000-0000-000000000000'), preferring higher weight.
// aliasText must already be normalised (lowercase, trimmed, single-spaced) by the caller.
func (r *GroceryRepository) ResolveAlias(ctx context.Context, groupID uuid.UUID, aliasText string) (canonicalItemID uuid.UUID, found bool, err error) {
	const globalGroupID = "00000000-0000-0000-0000-000000000000"
	query := `
		SELECT canonical_item_id
		FROM item_aliases
		WHERE (group_id = $1 OR group_id = $3)
		  AND alias_text = $2
		  AND deleted_at IS NULL
		ORDER BY
		  CASE WHEN group_id = $1 THEN 0 ELSE 1 END,
		  weight DESC
		LIMIT 1`
	var id uuid.UUID
	if err := r.pool.QueryRow(ctx, query, groupID, aliasText, globalGroupID).Scan(&id); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return uuid.Nil, false, nil
		}
		// A broken query must surface: swallowing it is how the grocery sync
		// once failed silently in production.
		return uuid.Nil, false, err
	}
	return id, true, nil
}

// UpsertAlias writes or increments an item_aliases row for a confirmed alias correction.
func (r *GroceryRepository) UpsertAlias(ctx context.Context, groupID, canonicalItemID uuid.UUID, aliasText, lang, source string, version int64) error {
	if aliasText == "" {
		return nil
	}
	now := time.Now().UTC()
	query := `
		INSERT INTO item_aliases
			(id, group_id, canonical_item_id, alias_text, lang, source, weight, version, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, 1, $7, $8, $8)
		ON CONFLICT (group_id, alias_text) DO UPDATE
			SET canonical_item_id = EXCLUDED.canonical_item_id,
			    lang      = EXCLUDED.lang,
			    source    = EXCLUDED.source,
			    weight    = item_aliases.weight + 1,
			    version   = EXCLUDED.version,
			    updated_at = EXCLUDED.updated_at`
	_, err := r.pool.Exec(ctx, query,
		uuid.New(), groupID, canonicalItemID, aliasText, lang, source, version, now,
	)
	return err
}
