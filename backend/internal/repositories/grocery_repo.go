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

// CanonicalItemRow is one canonical item a write names, for
// UpsertCanonicalItems.
type CanonicalItemRow struct {
	ID          uuid.UUID
	NameDe      string
	NameEn      string
	Category    string
	DefaultUnit string
}

// UpsertCanonicalItems is UpsertCanonicalItem for many items in one
// statement. Each id must appear once.
func (r *GroceryRepository) UpsertCanonicalItems(ctx context.Context, groupID uuid.UUID, items []CanonicalItemRow, version int64) error {
	if len(items) == 0 {
		return nil
	}
	ids := make([]uuid.UUID, len(items))
	de := make([]string, len(items))
	en := make([]string, len(items))
	category := make([]string, len(items))
	unit := make([]string, len(items))
	for i, item := range items {
		ids[i], de[i], en[i], category[i], unit[i] = item.ID, item.NameDe, item.NameEn, item.Category, item.DefaultUnit
	}
	_, err := r.pool.Exec(ctx, `
		INSERT INTO canonical_items
			(id, group_id, name_de, name_en, category, default_unit, is_global, version, created_at, updated_at)
		SELECT u.id, $1, u.name_de, u.name_en, u.category, u.default_unit, false, $7, $8, $8
		FROM unnest($2::uuid[], $3::text[], $4::text[], $5::text[], $6::text[])
			AS u(id, name_de, name_en, category, default_unit)
		ON CONFLICT (group_id, id) DO UPDATE
			SET name_de      = EXCLUDED.name_de,
			    name_en      = EXCLUDED.name_en,
			    category     = EXCLUDED.category,
			    default_unit = EXCLUDED.default_unit,
			    version      = EXCLUDED.version,
			    updated_at   = EXCLUDED.updated_at
			WHERE canonical_items.name_de = '' AND canonical_items.name_en = ''
			  AND (EXCLUDED.name_de <> '' OR EXCLUDED.name_en <> '')`,
		groupID, ids, de, en, category, unit, version, time.Now().UTC())
	return err
}

// PurchaseRow is one purchase event for InsertPurchases.
type PurchaseRow struct {
	ID              uuid.UUID
	CanonicalItemID uuid.UUID
	Quantity        float64
	Unit            string
	PurchasedAt     time.Time
}

// InsertPurchases appends purchase events in one statement and returns the
// ids it inserted: an id already recorded (a replay) is left out.
func (r *GroceryRepository) InsertPurchases(ctx context.Context, groupID uuid.UUID, purchases []PurchaseRow, version int64) (map[uuid.UUID]struct{}, error) {
	inserted := make(map[uuid.UUID]struct{}, len(purchases))
	if len(purchases) == 0 {
		return inserted, nil
	}
	now := time.Now().UTC()
	ids := make([]uuid.UUID, len(purchases))
	items := make([]uuid.UUID, len(purchases))
	quantities := make([]float64, len(purchases))
	units := make([]string, len(purchases))
	at := make([]time.Time, len(purchases))
	for i, p := range purchases {
		ids[i], items[i], quantities[i], units[i], at[i] = p.ID, p.CanonicalItemID, p.Quantity, p.Unit, p.PurchasedAt
		if at[i].IsZero() {
			at[i] = now
		}
	}
	rows, err := r.pool.Query(ctx, `
		INSERT INTO purchase_history
			(id, group_id, canonical_item_id, quantity, unit, version, purchased_at)
		SELECT u.id, $1, u.item, u.quantity, u.unit, $7, u.at
		FROM unnest($2::uuid[], $3::uuid[], $4::float8[], $5::text[], $6::timestamptz[])
			AS u(id, item, quantity, unit, at)
		ON CONFLICT (id) DO NOTHING
		RETURNING id`,
		groupID, ids, items, quantities, units, at, version)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		inserted[id] = struct{}{}
	}
	return inserted, rows.Err()
}

// CooccurrencePair is two items bought together, a before b by their text
// form, and how many purchases named them together.
type CooccurrencePair struct {
	A, B  uuid.UUID
	Count int
}

// IncrementCooccurrences adds each pair's count in one statement. Each pair
// must appear once.
func (r *GroceryRepository) IncrementCooccurrences(ctx context.Context, groupID uuid.UUID, pairs []CooccurrencePair, version int64) error {
	if len(pairs) == 0 {
		return nil
	}
	a := make([]uuid.UUID, len(pairs))
	b := make([]uuid.UUID, len(pairs))
	n := make([]int32, len(pairs))
	for i, p := range pairs {
		a[i], b[i], n[i] = p.A, p.B, int32(p.Count)
	}
	_, err := r.pool.Exec(ctx, `
		INSERT INTO item_cooccurrence
			(group_id, item_a_id, item_b_id, count, last_seen_at, version)
		SELECT $1, u.a, u.b, u.n, now(), $5
		FROM unnest($2::uuid[], $3::uuid[], $4::int4[]) AS u(a, b, n)
		ON CONFLICT (group_id, item_a_id, item_b_id) DO UPDATE
		SET count = item_cooccurrence.count + EXCLUDED.count,
		    last_seen_at = now(), version = EXCLUDED.version`,
		groupID, a, b, n, version)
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

const correctionColumns = `id, group_id, user_id, scope, kind, raw_text,
	resolved_canonical_item_id, corrected_value, source, version, created_at`

func scanCorrection(row pgx.Row) (*models.Correction, error) {
	var c models.Correction
	err := row.Scan(&c.ID, &c.GroupID, &c.UserID, &c.Scope, &c.Kind, &c.RawText,
		&c.ResolvedCanonicalItemID, &c.CorrectedValue, &c.Source, &c.Version, &c.CreatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &c, nil
}

// GetCorrection reads one of the household's corrections, nil when it has no
// such one.
func (r *GroceryRepository) GetCorrection(ctx context.Context, groupID, id uuid.UUID) (*models.Correction, error) {
	return scanCorrection(r.pool.QueryRow(ctx,
		`SELECT `+correctionColumns+` FROM corrections WHERE group_id = $1 AND id = $2`, groupID, id))
}

// NewestWordCorrection is what the household last said about word and has not
// taken back, nil when nothing.
func (r *GroceryRepository) NewestWordCorrection(ctx context.Context, groupID uuid.UUID, word string) (*models.Correction, error) {
	return scanCorrection(r.pool.QueryRow(ctx, `
		SELECT `+correctionColumns+`
		FROM corrections
		WHERE group_id = $1
		  AND kind IN ('alias', 'reject')
		  AND regexp_replace(lower(btrim(raw_text)), '\s+', ' ', 'g') = $2
		  AND NOT coalesce(corrected_value @> '{"withdrawn": true}', false)
		ORDER BY version DESC, created_at DESC
		LIMIT 1`, groupID, word))
}

// SetCorrectionValue rewrites what a correction keeps, as a new version so
// every device reads it again.
func (r *GroceryRepository) SetCorrectionValue(ctx context.Context, groupID, id uuid.UUID, value []byte, version int64) error {
	_, err := r.pool.Exec(ctx,
		`UPDATE corrections SET corrected_value = $3, version = $4 WHERE group_id = $1 AND id = $2`,
		groupID, id, value, version)
	return err
}

// RetireAlias ends the household's alias for word; with item, only when it
// names that.
func (r *GroceryRepository) RetireAlias(ctx context.Context, groupID uuid.UUID, word string, item *uuid.UUID, version int64) error {
	_, err := r.pool.Exec(ctx, `
		UPDATE item_aliases SET deleted_at = now(), updated_at = now(), version = $4
		WHERE group_id = $1 AND alias_text = $2 AND deleted_at IS NULL
		  AND ($3::uuid IS NULL OR canonical_item_id = $3)`,
		groupID, word, item, version)
	return err
}

// RelinkListItems makes the household's shopping lines that say word mean
// to; with from, only those that meant that. updated_at stays: nothing a
// person wrote changed, and an edit on its way must not meet a conflict.
func (r *GroceryRepository) RelinkListItems(ctx context.Context, groupID uuid.UUID, word string, from, to *uuid.UUID) error {
	_, err := r.pool.Exec(ctx, `
		UPDATE list_items li SET canonical_item_id = $4
		FROM lists l
		WHERE l.id = li.list_id AND l.group_id = $1 AND l.type = 'shopping'
		  AND regexp_replace(lower(btrim(li.name)), '\s+', ' ', 'g') = $2
		  AND ($3::uuid IS NULL OR li.canonical_item_id = $3)
		  AND li.canonical_item_id IS DISTINCT FROM $4`,
		groupID, word, from, to)
	return err
}

// RelinkPurchases makes the household's purchases ids ones of item, as a new
// version so every device reads them again.
func (r *GroceryRepository) RelinkPurchases(ctx context.Context, groupID uuid.UUID, ids []uuid.UUID, item *uuid.UUID, version int64) error {
	if len(ids) == 0 {
		return nil
	}
	_, err := r.pool.Exec(ctx, `
		UPDATE purchase_history SET canonical_item_id = $3, version = $4
		WHERE group_id = $1 AND id = ANY($2)`,
		groupID, ids, item, version)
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
			    updated_at = EXCLUDED.updated_at,
			    deleted_at = NULL`
	_, err := r.pool.Exec(ctx, query,
		uuid.New(), groupID, canonicalItemID, aliasText, lang, source, version, now,
	)
	return err
}
