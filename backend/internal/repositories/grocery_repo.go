package repositories

import (
	"context"
	"encoding/json"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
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

// ---------------------------------------------------------------------------
// Version tracking
// ---------------------------------------------------------------------------

// GroceryEdit is a change to a household's graph, saved as its next version,
// all or nothing.
type GroceryEdit struct {
	repo    *GroceryRepository
	groupID uuid.UUID
	changes []trip.Statement
}

// Edit starts a change to groupID's graph.
func (r *GroceryRepository) Edit(groupID uuid.UUID) *GroceryEdit {
	return &GroceryEdit{repo: r, groupID: groupID}
}

// add adds a statement; the household is its $1.
func (e *GroceryEdit) add(sql string, args ...any) {
	e.changes = append(e.changes, trip.Statement{SQL: sql, Args: append([]any{e.groupID}, args...)})
}

// thisVersion is the version an edit's rows are saved as, in its statements.
// Taking it holds the household's row to the commit, so versions are committed
// in their order.
const thisVersion = `(SELECT current_version FROM grocery_versions WHERE group_id = $1)`

// Save makes the change and answers its version.
func (e *GroceryEdit) Save(ctx context.Context) (version int64, err error) {
	next := trip.Statement{SQL: `
		INSERT INTO grocery_versions (group_id, current_version)
		VALUES ($1, 1)
		ON CONFLICT (group_id) DO UPDATE
			SET current_version = grocery_versions.current_version + 1,
			    updated_at = now()
		RETURNING current_version`,
		Args: []any{e.groupID},
		Scan: func(row pgx.Row) error { return row.Scan(&version) }}
	return version, trip.Save(ctx, e.repo.pool, append([]trip.Statement{next}, e.changes...)...)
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

// GetDelta returns the graph delta for a household since a client cursor. Its
// MaxVersion is the next cursor.
func (r *GroceryRepository) GetDelta(ctx context.Context, groupID uuid.UUID, sinceVersion int64) (*models.GroceryGraphDelta, error) {
	delta := &models.GroceryGraphDelta{}
	// Each table is capped independently, so the next cursor must not pass the
	// end of any truncated page: later rows of that table were not sent. A
	// page whose last version continues past the cap only vouches for the
	// versions below it. Rows above the cursor are held back from every table
	// so a page never repeats or skips a row.
	var pages [6]deltaPage
	page := func(n int, sql string, read func(row pgx.CollectableRow) (int64, error)) func(context.Context) error {
		return func(ctx context.Context) error {
			rows, err := r.pool.Query(ctx, sql, groupID, sinceVersion, deltaPageLimit+1)
			if err != nil {
				return err
			}
			return pages[n].read(rows, read)
		}
	}
	err := trip.Together(ctx,
		// First: what is saved while the pages are read is newer than this
		// cursor, and comes with the next one.
		func(ctx context.Context) (err error) {
			delta.MaxVersion, err = r.CurrentVersion(trip.First(ctx), groupID)
			return err
		},
		// Canonical items (include global seed rows for all households). Each
		// half is read in version order from its own index (the household's
		// (group_id, version), the globals' partial index): one OR over both made
		// the planner scan the whole table on every page.
		page(0, `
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
			LIMIT $3`, func(row pgx.CollectableRow) (int64, error) {
			var it models.CanonicalItem
			err := row.Scan(&it.ID, &it.GroupID, &it.NameDe, &it.NameEn,
				&it.Category, &it.DefaultUnit, &it.ProductID, &it.IsGlobal,
				&it.Version, &it.CreatedAt, &it.UpdatedAt, &it.DeletedAt)
			delta.CanonicalItems = append(delta.CanonicalItems, it)
			return it.Version, err
		}),
		page(1, `
			SELECT id, group_id, canonical_item_id, alias_text, lang, source, weight,
			       version, created_at, updated_at, deleted_at
			FROM item_aliases
			WHERE (group_id = $1 OR group_id = '00000000-0000-0000-0000-000000000000') AND version > $2
			ORDER BY version
			LIMIT $3`, func(row pgx.CollectableRow) (int64, error) {
			var a models.ItemAlias
			err := row.Scan(&a.ID, &a.GroupID, &a.CanonicalItemID, &a.AliasText,
				&a.Lang, &a.Source, &a.Weight, &a.Version,
				&a.CreatedAt, &a.UpdatedAt, &a.DeletedAt)
			delta.ItemAliases = append(delta.ItemAliases, a)
			return a.Version, err
		}),
		page(2, `
			SELECT id, group_id, user_id, scope, kind, raw_text,
			       resolved_canonical_item_id, corrected_value, source,
			       version, created_at, applied_at
			FROM corrections
			WHERE group_id = $1 AND version > $2
			ORDER BY version
			LIMIT $3`, func(row pgx.CollectableRow) (int64, error) {
			var c models.Correction
			var correctedValueBytes []byte
			err := row.Scan(&c.ID, &c.GroupID, &c.UserID, &c.Scope, &c.Kind,
				&c.RawText, &c.ResolvedCanonicalItemID, &correctedValueBytes,
				&c.Source, &c.Version, &c.CreatedAt, &c.AppliedAt)
			if correctedValueBytes != nil {
				c.CorrectedValue = json.RawMessage(correctedValueBytes)
			}
			delta.Corrections = append(delta.Corrections, c)
			return c.Version, err
		}),
		page(3, `
			SELECT id, group_id, store_id, store_key, canonical_item_id, aisle, sort_order,
			       confidence, version, created_at, updated_at, deleted_at
			FROM store_aisles
			WHERE group_id = $1 AND version > $2
			ORDER BY version
			LIMIT $3`, func(row pgx.CollectableRow) (int64, error) {
			var a models.StoreAisle
			err := row.Scan(&a.ID, &a.GroupID, &a.StoreID, &a.StoreKey, &a.CanonicalItemID,
				&a.Aisle, &a.SortOrder, &a.Confidence, &a.Version,
				&a.CreatedAt, &a.UpdatedAt, &a.DeletedAt)
			delta.StoreAisles = append(delta.StoreAisles, a)
			return a.Version, err
		}),
		page(4, `
			SELECT id, group_id, canonical_item_id, list_item_id, quantity, unit,
			       version, purchased_at
			FROM purchase_history
			WHERE group_id = $1 AND version > $2
			ORDER BY version
			LIMIT $3`, func(row pgx.CollectableRow) (int64, error) {
			var p models.PurchaseHistory
			err := row.Scan(&p.ID, &p.GroupID, &p.CanonicalItemID, &p.ListItemID,
				&p.Quantity, &p.Unit, &p.Version, &p.PurchasedAt)
			delta.PurchaseHistory = append(delta.PurchaseHistory, p)
			return p.Version, err
		}),
		page(5, `
			SELECT group_id, item_a_id, item_b_id, count, last_seen_at, version
			FROM item_cooccurrence
			WHERE group_id = $1 AND version > $2
			ORDER BY version
			LIMIT $3`, func(row pgx.CollectableRow) (int64, error) {
			var co models.ItemCooccurrence
			err := row.Scan(&co.GroupID, &co.ItemAID, &co.ItemBID,
				&co.Count, &co.LastSeenAt, &co.Version)
			delta.ItemCooccurrence = append(delta.ItemCooccurrence, co)
			return co.Version, err
		}))
	if err != nil {
		return nil, err
	}
	for _, p := range pages {
		if !p.truncated {
			continue
		}
		if safe := p.vouchesFor(sinceVersion); !delta.HasMore || safe < delta.MaxVersion {
			delta.MaxVersion = safe
		}
		delta.HasMore = true
	}
	if delta.HasMore {
		cursor := delta.MaxVersion
		delta.CanonicalItems = keepUpTo(delta.CanonicalItems, cursor, func(v models.CanonicalItem) int64 { return v.Version })
		delta.ItemAliases = keepUpTo(delta.ItemAliases, cursor, func(v models.ItemAlias) int64 { return v.Version })
		delta.Corrections = keepUpTo(delta.Corrections, cursor, func(v models.Correction) int64 { return v.Version })
		delta.StoreAisles = keepUpTo(delta.StoreAisles, cursor, func(v models.StoreAisle) int64 { return v.Version })
		delta.PurchaseHistory = keepUpTo(delta.PurchaseHistory, cursor, func(v models.PurchaseHistory) int64 { return v.Version })
		delta.ItemCooccurrence = keepUpTo(delta.ItemCooccurrence, cursor, func(v models.ItemCooccurrence) int64 { return v.Version })
	}
	return delta, nil
}

// deltaPage is how far one table's page got: its last row's version, and the
// first one's that did not fit.
type deltaPage struct {
	last, overflow int64
	truncated      bool
}

func (p *deltaPage) read(rows pgx.Rows, read func(row pgx.CollectableRow) (version int64, err error)) error {
	defer rows.Close()
	for n := 0; rows.Next(); n++ {
		version, err := read(rows)
		if err != nil {
			return err
		}
		if n == deltaPageLimit {
			p.overflow, p.truncated = version, true
			break
		}
		p.last = version
	}
	rows.Close()
	return rows.Err()
}

// vouchesFor is the version up to which a truncated page has every row. If one
// version fills the whole page, advancing past it is the only way to make
// progress; the rest of that version is lost.
func (p deltaPage) vouchesFor(sinceVersion int64) int64 {
	if p.overflow == p.last && p.last-1 > sinceVersion {
		return p.last - 1
	}
	return p.last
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

// CanonicalItemRow is one canonical item a write names.
type CanonicalItemRow struct {
	ID          uuid.UUID
	NameDe      string
	NameEn      string
	Category    string
	DefaultUnit string
}

// UpsertCanonicalItems gives the household its own rows for canonical ids.
// Catalog ids are the same in every household, so a row is keyed by household
// and id. A row created bare by aisle feedback takes the names the first stub
// brings. Each id must appear once.
func (e *GroceryEdit) UpsertCanonicalItems(items ...CanonicalItemRow) {
	if len(items) == 0 {
		return
	}
	ids := make([]uuid.UUID, len(items))
	de := make([]string, len(items))
	en := make([]string, len(items))
	category := make([]string, len(items))
	unit := make([]string, len(items))
	for i, item := range items {
		ids[i], de[i], en[i], category[i], unit[i] = item.ID, item.NameDe, item.NameEn, item.Category, item.DefaultUnit
	}
	e.add(`
		INSERT INTO canonical_items
			(id, group_id, name_de, name_en, category, default_unit, is_global, version, created_at, updated_at)
		SELECT u.id, $1, u.name_de, u.name_en, u.category, u.default_unit, false, `+thisVersion+`, $7, $7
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
		ids, de, en, category, unit, time.Now().UTC())
}

// PurchaseRow is one purchase event for AddPurchases.
type PurchaseRow struct {
	ID              uuid.UUID
	CanonicalItemID uuid.UUID
	Quantity        float64
	Unit            string
	PurchasedAt     time.Time
}

// BoughtTogether is a pair of items, a before b by their text form, that a
// purchase names.
type BoughtTogether struct {
	Purchase uuid.UUID
	A, B     uuid.UUID
}

// AddPurchases appends purchase events, and counts the pairs of those that
// were not recorded before (a replay is).
func (e *GroceryEdit) AddPurchases(purchases []PurchaseRow, pairs []BoughtTogether) {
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
	e.add(`
		INSERT INTO purchase_history
			(id, group_id, canonical_item_id, quantity, unit, version, purchased_at)
		SELECT u.id, $1, u.item, u.quantity, u.unit, `+thisVersion+`, u.at
		FROM unnest($2::uuid[], $3::uuid[], $4::float8[], $5::text[], $6::timestamptz[])
			AS u(id, item, quantity, unit, at)
		ON CONFLICT (id) DO NOTHING`,
		ids, items, quantities, units, at)
	if len(pairs) == 0 {
		return
	}
	of := make([]uuid.UUID, len(pairs))
	a := make([]uuid.UUID, len(pairs))
	b := make([]uuid.UUID, len(pairs))
	for i, p := range pairs {
		of[i], a[i], b[i] = p.Purchase, p.A, p.B
	}
	// The purchases of this version are the ones just recorded.
	e.add(`
		INSERT INTO item_cooccurrence
			(group_id, item_a_id, item_b_id, count, last_seen_at, version)
		SELECT $1, u.a, u.b, count(*), now(), `+thisVersion+`
		FROM unnest($2::uuid[], $3::uuid[], $4::uuid[]) AS u(purchase, a, b)
		JOIN purchase_history p ON p.id = u.purchase AND p.group_id = $1 AND p.version = `+thisVersion+`
		GROUP BY u.a, u.b
		ON CONFLICT (group_id, item_a_id, item_b_id) DO UPDATE
		SET count = item_cooccurrence.count + EXCLUDED.count,
		    last_seen_at = now(), version = EXCLUDED.version`,
		of, a, b)
}

// UnlessCorrected ends the edit with known when the household has recorded the
// correction id.
func (e *GroceryEdit) UnlessCorrected(id uuid.UUID, known error) {
	e.changes = append(e.changes, trip.Check(known,
		`NOT EXISTS (SELECT 1 FROM corrections WHERE group_id = $1 AND id = $2)`, e.groupID, id))
}

// AddCorrection appends a correction event.
func (e *GroceryEdit) AddCorrection(c *models.Correction) error {
	if c.ID == uuid.Nil {
		c.ID = uuid.New()
	}
	c.CreatedAt = time.Now().UTC()
	c.Source = correctionSourceForDB(c.Source)
	value, err := json.Marshal(c.CorrectedValue)
	if err != nil {
		return err
	}
	e.add(`
		INSERT INTO corrections
			(id, group_id, user_id, scope, kind, raw_text,
			 resolved_canonical_item_id, corrected_value, source, version, created_at)
		VALUES ($2, $1, $3, $4, $5, $6, $7, $8, $9, `+thisVersion+`, $10)`,
		c.ID, c.UserID, c.Scope, c.Kind, c.RawText, c.ResolvedCanonicalItemID, value, c.Source, c.CreatedAt)
	return nil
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

// newestWordCorrection reads what the household $1 last said about word, an SQL
// expression, and has not taken back; except leaves one correction out.
func newestWordCorrection(word, except string) string {
	return `
		SELECT ` + correctionColumns + `
		FROM corrections
		WHERE group_id = $1
		  AND kind IN ('alias', 'reject')
		  AND regexp_replace(lower(btrim(raw_text)), '\s+', ' ', 'g') = ` + word + `
		  AND id <> ` + except + `
		  AND NOT coalesce(corrected_value @> '{"withdrawn": true}', false)
		ORDER BY version DESC, created_at DESC
		LIMIT 1`
}

// GetCorrection reads one of the household's corrections, nil when it has no
// such one, and what the household last said about the same word besides it and
// has not taken back, nil when nothing.
func (r *GroceryRepository) GetCorrection(ctx context.Context, groupID, id uuid.UUID) (c, standing *models.Correction, err error) {
	err = trip.Together(ctx, func(ctx context.Context) (err error) {
		c, err = scanCorrection(r.pool.QueryRow(ctx,
			`SELECT `+correctionColumns+` FROM corrections WHERE group_id = $1 AND id = $2`, groupID, id))
		return err
	}, func(ctx context.Context) (err error) {
		standing, err = scanCorrection(r.pool.QueryRow(ctx, newestWordCorrection(`(
			SELECT regexp_replace(lower(btrim(raw_text)), '\s+', ' ', 'g') FROM corrections WHERE group_id = $1 AND id = $2)`, "$2"),
			groupID, id))
		return err
	})
	return c, standing, err
}

// WhileCorrected ends the edit with moved unless GetCorrection would still read
// c and standing as they are.
func (e *GroceryEdit) WhileCorrected(c, standing *models.Correction, moved error) {
	var stands *uuid.UUID
	if standing != nil {
		stands = &standing.ID
	}
	e.changes = append(e.changes, trip.Check(moved, `
		EXISTS (SELECT 1 FROM corrections WHERE group_id = $1 AND id = $2 AND version = $3)
		AND (SELECT id FROM (`+newestWordCorrection(`regexp_replace(lower(btrim($4::text)), '\s+', ' ', 'g')`, "$2")+`) newest)
			IS NOT DISTINCT FROM $5::uuid`, e.groupID, c.ID, c.Version, c.RawText, stands))
}

// SetCorrectionValue rewrites what a correction keeps, as a new version so
// every device reads it again.
func (e *GroceryEdit) SetCorrectionValue(id uuid.UUID, value []byte) {
	e.add(`UPDATE corrections SET corrected_value = $3, version = `+thisVersion+` WHERE group_id = $1 AND id = $2`, id, value)
}

// RetireAlias ends the household's alias for word; with item, only when it
// names that.
func (e *GroceryEdit) RetireAlias(word string, item *uuid.UUID) {
	e.add(`
		UPDATE item_aliases SET deleted_at = now(), updated_at = now(), version = `+thisVersion+`
		WHERE group_id = $1 AND alias_text = $2 AND deleted_at IS NULL
		  AND ($3::uuid IS NULL OR canonical_item_id = $3)`, word, item)
}

// RelinkListItems makes the household's shopping lines that say word mean
// to; with from, only those that meant that. updated_at stays: nothing a
// person wrote changed, and an edit on its way must not meet a conflict.
func (e *GroceryEdit) RelinkListItems(word string, from, to *uuid.UUID) {
	e.add(`
		UPDATE list_items li SET canonical_item_id = $4
		FROM lists l
		WHERE l.id = li.list_id AND l.group_id = $1 AND l.type = 'shopping'
		  AND regexp_replace(lower(btrim(li.name)), '\s+', ' ', 'g') = $2
		  AND ($3::uuid IS NULL OR li.canonical_item_id = $3)
		  AND li.canonical_item_id IS DISTINCT FROM $4`, word, from, to)
}

// RelinkPurchases makes the household's purchases ids ones of item, as a new
// version so every device reads them again.
func (e *GroceryEdit) RelinkPurchases(ids []uuid.UUID, item *uuid.UUID) {
	if len(ids) == 0 {
		return
	}
	e.add(`
		UPDATE purchase_history SET canonical_item_id = $3, version = `+thisVersion+`
		WHERE group_id = $1 AND id = ANY($2)`, ids, item)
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

// UpsertAisles saves aisle feedback from the client.
func (e *GroceryEdit) UpsertAisles(items []AisleFeedbackItem) {
	if len(items) == 0 {
		return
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
	e.add(`
		INSERT INTO canonical_items (id, group_id, version, created_at, updated_at)
		SELECT DISTINCT id, $1::uuid, `+thisVersion+`, $2::timestamptz, $2::timestamptz FROM unnest($3::uuid[]) AS t(id)
		ON CONFLICT (group_id, id) DO NOTHING`, now, canonicalIDs)
	e.add(`
		INSERT INTO store_aisles
			(id, group_id, store_id, store_key, canonical_item_id, aisle, sort_order, confidence, version, created_at, updated_at)
		SELECT id, $1, store_id, store_key, canonical_item_id, aisle, sort_order, 1.0, `+thisVersion+`, $2, $2
		FROM unnest($3::uuid[], $4::uuid[], $5::text[], $6::uuid[], $7::text[], $8::int[]) AS t(id, store_id, store_key, canonical_item_id, aisle, sort_order)
		ON CONFLICT (group_id, (COALESCE(store_id::text, store_key, '')), canonical_item_id) DO UPDATE
			SET aisle      = EXCLUDED.aisle,
			    sort_order = EXCLUDED.sort_order,
			    confidence = 1.0,
			    version    = EXCLUDED.version,
			    updated_at = EXCLUDED.updated_at`,
		now, ids, storeIDs, storeKeys, canonicalIDs, aisles, sortOrders)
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
func (e *GroceryEdit) UpsertAlias(canonicalItemID uuid.UUID, aliasText, lang, source string) {
	if aliasText == "" {
		return
	}
	e.add(`
		INSERT INTO item_aliases
			(id, group_id, canonical_item_id, alias_text, lang, source, weight, version, created_at, updated_at)
		VALUES ($2, $1, $3, $4, $5, $6, 1, `+thisVersion+`, $7, $7)
		ON CONFLICT (group_id, alias_text) DO UPDATE
			SET canonical_item_id = EXCLUDED.canonical_item_id,
			    lang      = EXCLUDED.lang,
			    source    = EXCLUDED.source,
			    weight    = item_aliases.weight + 1,
			    version   = EXCLUDED.version,
			    updated_at = EXCLUDED.updated_at,
			    deleted_at = NULL`,
		uuid.New(), canonicalItemID, aliasText, lang, source, time.Now().UTC())
}
