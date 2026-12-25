package repositories

import (
	"context"
	"errors"
	"fmt"
	"sort"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// ListRepository provides data access for lists and list items.
type ListRepository struct {
	pool DBTX
}

var _ ListRepo = &ListRepository{}

// NewListRepository creates a new ListRepository.
func NewListRepository(pool DBTX) *ListRepository {
	return &ListRepository{pool: pool}
}

// CreateList inserts a new list.
func (r *ListRepository) CreateList(ctx context.Context, list *models.List) error {
	if list.ID == uuid.Nil {
		list.ID = uuid.New()
	}
	now := time.Now().UTC()
	list.CreatedAt = now
	list.UpdatedAt = now

	_, err := r.pool.Exec(ctx, insertList, list.ID, list.GroupID, list.Name, list.Type, list.CreatedAt, list.UpdatedAt)
	return err
}

const insertList = `INSERT INTO lists (id, group_id, name, type, created_at, updated_at) VALUES ($1, $2, $3, $4, $5, $6)`

// CreateListWithItems saves a new list and what is on it, all or nothing.
func (r *ListRepository) CreateListWithItems(ctx context.Context, list *models.List, items []models.ListItem) error {
	list.ID = newIfNil(list.ID)
	list.CreatedAt = time.Now().UTC()
	list.UpdatedAt = list.CreatedAt
	save := []trip.Statement{{SQL: insertList, Args: []any{list.ID, list.GroupID, list.Name, list.Type, list.CreatedAt, list.UpdatedAt}}}
	if len(items) > 0 {
		for i := range items {
			items[i].ListID = list.ID
		}
		save = append(save, insertingItems(items))
	}
	return trip.Save(ctx, r.pool, save...)
}

// scanList reads a lists row selected as id, group_id, name, type,
// archived_at, remind_at, reminder_sent_at, created_at, updated_at.
func scanList(row pgx.Row, l *models.List) error {
	return row.Scan(&l.ID, &l.GroupID, &l.Name, &l.Type, &l.ArchivedAt, &l.RemindAt, &l.ReminderSentAt, &l.CreatedAt, &l.UpdatedAt)
}

// GetListByID retrieves a list by ID.
func (r *ListRepository) GetListByID(ctx context.Context, id uuid.UUID) (*models.List, error) {
	query := `SELECT id, group_id, name, type, archived_at, remind_at, reminder_sent_at, created_at, updated_at FROM lists WHERE id = $1`
	row := r.pool.QueryRow(ctx, query, id)

	var l models.List
	if err := scanList(row, &l); err != nil {
		return nil, err
	}
	return &l, nil
}

// GetListsByIDs returns lists for the given IDs.
func (r *ListRepository) GetListsByIDs(ctx context.Context, ids []uuid.UUID) ([]models.List, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	rows, err := r.pool.Query(ctx, `
		SELECT id, group_id, name, type, archived_at, remind_at, reminder_sent_at, created_at, updated_at
		FROM lists
		WHERE id = ANY($1)
	`, ids)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var lists []models.List
	for rows.Next() {
		var l models.List
		if err := scanList(rows, &l); err != nil {
			return nil, err
		}
		lists = append(lists, l)
	}
	return lists, rows.Err()
}

// ListListsByGroup returns all lists belonging to a group.
func (r *ListRepository) ListListsByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.List, error) {
	if limit <= 0 {
		limit = 50
	}
	query := `SELECT id, group_id, name, type, archived_at, remind_at, reminder_sent_at, created_at, updated_at FROM lists WHERE group_id = $1 AND archived_at IS NULL ORDER BY created_at DESC, id DESC LIMIT $2 OFFSET $3`
	rows, err := r.pool.Query(ctx, query, groupID, limit, offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var lists []models.List
	for rows.Next() {
		var l models.List
		if err := scanList(rows, &l); err != nil {
			return nil, err
		}
		lists = append(lists, l)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return lists, nil
}

// ListCardsByListIDs returns, per list_id, how many items the list has and the
// first perList open item names in list order; the ticked ones only when a list
// has nothing open.
func (r *ListRepository) ListCardsByListIDs(ctx context.Context, listIDs []uuid.UUID, perList int) (map[uuid.UUID]models.ListCard, error) {
	out := make(map[uuid.UUID]models.ListCard)
	if len(listIDs) == 0 {
		return out, nil
	}
	return r.listCards(ctx, "$2::uuid[]", perList, listIDs)
}

// ListCardsOfPage is ListCardsByListIDs for the lists ListListsByGroup
// answers for the same page.
func (r *ListRepository) ListCardsOfPage(ctx context.Context, groupID uuid.UUID, limit, offset, perList int) (map[uuid.UUID]models.ListCard, error) {
	if limit <= 0 {
		limit = 50
	}
	return r.listCards(ctx, `ARRAY(`+pageOfLists("$2", "$3", "$4")+`)`,
		perList, groupID, limit, offset)
}

// pageOfLists is, in SQL, the ids of the lists ListListsByGroup answers with.
func pageOfLists(group, limit, offset string) string {
	return `SELECT id FROM lists WHERE group_id = ` + group + ` AND archived_at IS NULL ORDER BY created_at DESC, id DESC LIMIT ` + limit + ` OFFSET ` + offset
}

// listCards reads the cards of the lists that listIDs, an SQL array over the
// args behind perList, names.
func (r *ListRepository) listCards(ctx context.Context, listIDs string, perList int, args ...any) (map[uuid.UUID]models.ListCard, error) {
	out := make(map[uuid.UUID]models.ListCard)
	query := `
		WITH ranked AS (
			SELECT list_id, name, checked,
			       ROW_NUMBER() OVER (PARTITION BY list_id ORDER BY checked ASC, position ASC, id ASC) AS rn,
			       BOOL_AND(checked) OVER (PARTITION BY list_id) AS all_checked,
			       COUNT(*) OVER (PARTITION BY list_id) AS item_count
			FROM list_items
			WHERE list_id = ANY(` + listIDs + `) AND deleted_at IS NULL
		)
		SELECT list_id, name, item_count FROM ranked WHERE rn <= $1 AND (all_checked OR NOT checked)
		ORDER BY list_id, rn
	`
	rows, err := r.pool.Query(ctx, query, append([]any{perList}, args...)...)
	if err != nil {
		return nil, fmt.Errorf("preview lines: %w", err)
	}
	defer rows.Close()

	for rows.Next() {
		var listID uuid.UUID
		var name string
		var count int
		if err := rows.Scan(&listID, &name, &count); err != nil {
			return nil, fmt.Errorf("scan preview: %w", err)
		}
		card := out[listID]
		card.Items = count
		card.Preview = append(card.Preview, name)
		out[listID] = card
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("preview rows: %w", err)
	}
	return out, nil
}

// UpdateList updates a list.
func (r *ListRepository) UpdateList(ctx context.Context, list *models.List) error {
	query := `UPDATE lists SET name = $1, type = $2, ` + touched("lists") + ` WHERE id = $3 RETURNING updated_at`
	err := r.pool.QueryRow(ctx, query, list.Name, list.Type, list.ID).Scan(&list.UpdatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	return err
}

// SetListReminder sets or clears (nil) the one-time reminder on a list. Any
// pending delivery state is reset so a rescheduled reminder fires again and a
// claimed-but-undelivered reminder is released.
func (r *ListRepository) SetListReminder(ctx context.Context, id uuid.UUID, remindAt *time.Time) error {
	query := `UPDATE lists SET remind_at = $1, reminder_sent_at = NULL, reminder_claimed_at = NULL, ` + touched("lists") + ` WHERE id = $2`
	_, err := r.pool.Exec(ctx, query, remindAt, id)
	return err
}

// ListListsByGroupAndRemindAtRange returns the group's unarchived lists whose
// reminder falls in [from, to), ordered by remind_at. Delivered reminders are
// included so the calendar can show them as past events.
func (r *ListRepository) ListListsByGroupAndRemindAtRange(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.List, error) {
	query := `
		SELECT id, group_id, name, type, archived_at, remind_at, reminder_sent_at, created_at, updated_at
		FROM lists
		WHERE group_id = $1
		  AND archived_at IS NULL
		  AND remind_at IS NOT NULL
		  AND remind_at >= $2
		  AND remind_at < $3
		ORDER BY remind_at ASC, id ASC`
	rows, err := r.pool.Query(ctx, query, groupID, from, to)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var lists []models.List
	for rows.Next() {
		var l models.List
		if err := scanList(rows, &l); err != nil {
			return nil, err
		}
		lists = append(lists, l)
	}
	return lists, rows.Err()
}

// HardDeleteList permanently deletes a list by ID with its items. It returns
// the photos of those items, deleted ones included, that nothing else shows,
// which the caller deletes with their files.
func (r *ListRepository) HardDeleteList(ctx context.Context, id uuid.UUID) (orphans []uuid.UUID, err error) {
	return orphans, trip.Save(ctx, r.pool,
		keeping("photos", `
			SELECT array_agg(DISTINCT lia.attachment_id)
			FROM list_item_attachments lia
			JOIN list_items li ON li.id = lia.list_item_id
			WHERE li.list_id = $1`, id),
		trip.Statement{SQL: `DELETE FROM lists WHERE id = $1`, Args: []any{id}},
		trip.Statement{SQL: unlinkedAmong(kept("photos", "uuid[]")), Rows: func(rows pgx.Rows) (err error) {
			orphans, err = pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
			return err
		}})
}

// SetListArchived sets or clears the archived_at timestamp for a list.
func (r *ListRepository) SetListArchived(ctx context.Context, id, actorID uuid.UUID, archived bool) error {
	var query string
	if archived {
		query = `UPDATE lists l SET archived_at = NOW(), ` + touched("l") + ` WHERE l.id = $1 AND EXISTS (SELECT 1 FROM group_memberships gm WHERE gm.group_id = l.group_id AND gm.user_id = $2 AND gm.left_at IS NULL AND ($3::uuid[] IS NULL OR gm.group_id = ANY($3)))`
	} else {
		// A reminder whose time passed while the list was archived counts as
		// gone: restoring the list must not send it for a time long past.
		query = `UPDATE lists l SET archived_at = NULL, ` + touched("l") + `,
			reminder_sent_at = CASE WHEN l.remind_at <= NOW() AND l.reminder_sent_at IS NULL THEN NOW() ELSE l.reminder_sent_at END,
			reminder_claimed_at = CASE WHEN l.remind_at <= NOW() AND l.reminder_sent_at IS NULL THEN NULL ELSE l.reminder_claimed_at END
			WHERE l.id = $1 AND EXISTS (SELECT 1 FROM group_memberships gm WHERE gm.group_id = l.group_id AND gm.user_id = $2 AND gm.left_at IS NULL AND ($3::uuid[] IS NULL OR gm.group_id = ANY($3)))`
	}
	res, err := r.pool.Exec(ctx, query, id, actorID, groupScopeArg(ctx))
	if err == nil && res.RowsAffected() == 0 {
		return notFound("list")
	}
	return err
}

// CreateItem inserts a new list item.
func (r *ListRepository) CreateItem(ctx context.Context, item *models.ListItem) error {
	return insertingItem(item).Run(ctx, r.pool)
}

// insertingItem is item as a new line; its place and links come back into it.
func insertingItem(item *models.ListItem) trip.Statement {
	if item.ID == uuid.Nil {
		item.ID = uuid.New()
	}
	now := time.Now().UTC()
	item.CreatedAt = now
	item.UpdatedAt = now

	// A negative position is the "append" sentinel: the item lands one past the
	// current max for the list (or 0 when empty), computed atomically in-statement
	// so concurrent appends don't all collapse onto the same position. A
	// non-negative position is honoured as-is (shares place explicitly).
	// The links (a meal, a chore) are kept only when they name one of the
	// list's own household that still exists, read in the same statement: a
	// link to another household's thing, or one deleted while the line waited
	// in a phone's outbox, is dropped and the line is saved without it.
	query := `INSERT INTO list_items (id, list_id, name, quantity, unit, note, price_cents, product_id, store_id, canonical_item_id, added_by, checked, position, created_at, updated_at, for_meal_plan_id, for_chore_id)
		VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,
			CASE WHEN $13 < 0
				THEN (SELECT COALESCE(MAX(position), -1) + 1 FROM list_items WHERE list_id = $2 AND deleted_at IS NULL)
				ELSE $13 END,
			$14,$15,` + ownMealPlan("$16::uuid", "$2") + `, ` + ownChore("$17::uuid", "$2") + `)
		RETURNING position, for_meal_plan_id, for_chore_id`
	// Scan the resolved position back so an "append" sentinel ($13 < 0) is
	// reflected in the response — the client writes this onto its optimistic row.
	return trip.Statement{
		SQL:  query,
		Args: []any{item.ID, item.ListID, item.Name, item.Quantity, item.Unit, item.Note, item.PriceCents, item.ProductID, item.StoreID, item.CanonicalItemID, item.AddedBy, item.Checked, item.Position, item.CreatedAt, item.UpdatedAt, item.ForMealPlanID, item.ForChoreID},
		Scan: func(row pgx.Row) error {
			return row.Scan(&item.Position, &item.ForMealPlanID, &item.ForChoreID)
		},
	}
}

// ownMealPlan is SQL for the planned meal id (a uuid expression) when it is
// a meal of the household of the list listID names, else NULL.
func ownMealPlan(id, listID string) string {
	return `(SELECT mp.id FROM meal_plans mp JOIN lists ol ON ol.group_id = mp.group_id WHERE mp.id = ` + id + ` AND ol.id = ` + listID + `)`
}

// ownExpense is SQL for the expense id (a uuid expression) when it is an
// expense of the household of the list listID names, else NULL.
func ownExpense(id, listID string) string {
	return `(SELECT oe.id FROM expenses oe JOIN lists ol ON ol.group_id = oe.group_id WHERE oe.id = ` + id + ` AND ol.id = ` + listID + `)`
}

// ownChore is SQL for the chore id (a uuid expression) when it is a chore of
// the household of the list listID names, else NULL.
func ownChore(id, listID string) string {
	return `(SELECT oc.id FROM chores oc JOIN lists ol ON ol.group_id = oc.group_id WHERE oc.id = ` + id + ` AND ol.id = ` + listID + `)`
}

// CreateItems inserts multiple list items in one statement.
func (r *ListRepository) CreateItems(ctx context.Context, items []models.ListItem) error {
	if len(items) == 0 {
		return nil
	}
	return insertingItems(items).Run(ctx, r.pool)
}

func insertingItems(items []models.ListItem) trip.Statement { return insertingItemsIf("true", items) }

// insertingItemsIf leaves out the items, t, that wanted is not true of.
func insertingItemsIf(wanted string, items []models.ListItem) trip.Statement {
	now := time.Now().UTC()
	ids := make([]uuid.UUID, len(items))
	listIDs := make([]uuid.UUID, len(items))
	names := make([]string, len(items))
	quantities := make([]float64, len(items))
	units := make([]string, len(items))
	notes := make([]string, len(items))
	priceCents := make([]*int, len(items))
	productIDs := make([]*uuid.UUID, len(items))
	storeIDs := make([]*uuid.UUID, len(items))
	canonicalItemIDs := make([]*uuid.UUID, len(items))
	addedBy := make([]*uuid.UUID, len(items))
	forMealPlanIDs := make([]*uuid.UUID, len(items))
	forChoreIDs := make([]*uuid.UUID, len(items))
	checked := make([]bool, len(items))
	positions := make([]int32, len(items))
	for i := range items {
		if items[i].ID == uuid.Nil {
			items[i].ID = uuid.New()
		}
		items[i].CreatedAt = now
		items[i].UpdatedAt = now
		ids[i] = items[i].ID
		listIDs[i] = items[i].ListID
		names[i] = items[i].Name
		quantities[i] = items[i].Quantity
		units[i] = items[i].Unit
		notes[i] = items[i].Note
		priceCents[i] = items[i].PriceCents
		productIDs[i] = items[i].ProductID
		storeIDs[i] = items[i].StoreID
		canonicalItemIDs[i] = items[i].CanonicalItemID
		addedBy[i] = items[i].AddedBy
		forMealPlanIDs[i] = items[i].ForMealPlanID
		forChoreIDs[i] = items[i].ForChoreID
		checked[i] = items[i].Checked
		positions[i] = int32(items[i].Position)
	}
	// A negative position appends, as in CreateItem: those rows follow the
	// list's last row in the order given.
	return trip.Statement{SQL: `
		INSERT INTO list_items (id, list_id, name, quantity, unit, note, price_cents, product_id, store_id, canonical_item_id, added_by, checked, position, created_at, updated_at, for_meal_plan_id, for_chore_id)
		SELECT t.id, t.list_id, t.name, t.quantity, t.unit, t.note, t.price_cents, t.product_id, t.store_id, t.canonical_item_id, t.added_by, t.checked,
			CASE WHEN t.position >= 0 THEN t.position
			ELSE COALESCE(last.position, -1) + ROW_NUMBER() OVER (PARTITION BY t.list_id, t.position >= 0 ORDER BY t.ord)::int END,
			$1, $1, ` + ownMealPlan("t.for_meal_plan_id", "t.list_id") + `, ` + ownChore("t.for_chore_id", "t.list_id") + `
		FROM unnest($2::uuid[], $3::uuid[], $4::text[], $5::float8[], $6::text[], $7::text[], $8::int[], $9::uuid[], $10::uuid[], $11::uuid[], $12::bool[], $13::int[], $14::uuid[], $15::uuid[], $16::uuid[]) WITH ORDINALITY AS t(
			id, list_id, name, quantity, unit, note, price_cents, product_id, store_id, added_by, checked, position, canonical_item_id, for_meal_plan_id, for_chore_id, ord
		)
		LEFT JOIN (SELECT li.list_id, MAX(li.position) AS position FROM list_items li
			WHERE li.list_id = ANY($3) AND li.deleted_at IS NULL GROUP BY li.list_id) AS last ON last.list_id = t.list_id
		WHERE ` + wanted + `
		RETURNING id, position, for_meal_plan_id, for_chore_id
	`, Args: []any{now, ids, listIDs, names, quantities, units, notes, priceCents, productIDs, storeIDs, addedBy, checked, positions, canonicalItemIDs, forMealPlanIDs, forChoreIDs},
		Rows: func(rows pgx.Rows) error { return itemsPlaced(rows, items) }}
}

// itemsPlaced reads what insertingItems settled for items.
func itemsPlaced(rows pgx.Rows, items []models.ListItem) error {
	type saved struct {
		position      int
		forMealPlanID *uuid.UUID
		forChoreID    *uuid.UUID
	}
	savedByID := make(map[uuid.UUID]saved, len(items))
	for rows.Next() {
		var id uuid.UUID
		var s saved
		if err := rows.Scan(&id, &s.position, &s.forMealPlanID, &s.forChoreID); err != nil {
			return err
		}
		savedByID[id] = s
	}
	if err := rows.Err(); err != nil {
		return err
	}
	for i := range items {
		s, ok := savedByID[items[i].ID]
		if !ok {
			continue
		}
		items[i].Position = s.position
		items[i].ForMealPlanID, items[i].ForChoreID = s.forMealPlanID, s.forChoreID
	}
	return nil
}

// BulkMarkItemsChecked marks items checked when the user is a member of the
// list's group, and returns the rows it changed with their household so the
// caller can tell each household what moved.
func (r *ListRepository) BulkMarkItemsChecked(ctx context.Context, userID uuid.UUID, itemIDs []uuid.UUID) ([]CheckedItemRef, error) {
	if len(itemIDs) == 0 {
		return nil, nil
	}
	rows, err := r.pool.Query(ctx, `
		UPDATE list_items li
		SET checked = true, `+touched("li")+`,
		    checked_at = CASE WHEN li.checked THEN li.checked_at ELSE NOW() END,
		    checked_by = CASE WHEN li.checked THEN li.checked_by ELSE $1 END
		FROM lists l
		JOIN group_memberships gm ON gm.group_id = l.group_id AND gm.user_id = $1 AND gm.left_at IS NULL
		     AND ($3::uuid[] IS NULL OR gm.group_id = ANY($3))
		WHERE li.id = ANY($2) AND li.list_id = l.id AND li.deleted_at IS NULL
		RETURNING li.id, li.list_id, l.group_id
	`, userID, itemIDs, groupScopeArg(ctx))
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var refs []CheckedItemRef
	for rows.Next() {
		var ref CheckedItemRef
		if err := rows.Scan(&ref.ItemID, &ref.ListID, &ref.GroupID); err != nil {
			return nil, err
		}
		refs = append(refs, ref)
	}
	return refs, rows.Err()
}

// listItemColumns are the list_items columns listItemFields scans, in order.
// itemTag stands for the whole row as it is stored: whatever writes to a line,
// a foreign key's ON DELETE too, changes it. An app sums the tags of the lines
// it holds of a list to say which state of it that is (ListStates). It
// fits the numbers of a browser.
const itemTag = "(hash_record_extended(list_items, 0) & 4503599627370495)"

// touched is updated_at of a line, li or list_items, that is written to: now,
// but always later than it was, also when the change that came first was
// saved by a transaction that began last. An app that hears of two changes of
// a line keeps the later one by it.
func touched(line string) string {
	return "updated_at = GREATEST(NOW(), " + line + ".updated_at + interval '1 microsecond')"
}

const listItemColumns = `id, list_id, name, quantity, unit, COALESCE(note,''), price_cents, product_id, store_id, added_by, claimed_by, checked, position, created_at, updated_at, canonical_item_id, for_meal_plan_id, for_chore_id, checked_by, ticked_by_expense_id, generated_expense_id, ` + itemTag

// listItemFields are the scan destinations of listItemColumns in i.
func listItemFields(i *models.ListItem) []any {
	return []any{&i.ID, &i.ListID, &i.Name, &i.Quantity, &i.Unit, &i.Note, &i.PriceCents, &i.ProductID, &i.StoreID, &i.AddedBy, &i.ClaimedBy, &i.Checked, &i.Position, &i.CreatedAt, &i.UpdatedAt, &i.CanonicalItemID, &i.ForMealPlanID, &i.ForChoreID, &i.CheckedBy, &i.TickedByExpenseID, &i.GeneratedExpenseID, &i.Tag}
}

// GetItemByID retrieves a list item by its ID.
func (r *ListRepository) GetItemByID(ctx context.Context, id uuid.UUID) (*models.ListItem, error) {
	query := `SELECT ` + listItemColumns + ` FROM list_items WHERE id = $1 AND deleted_at IS NULL`
	row := r.pool.QueryRow(ctx, query, id)

	var i models.ListItem
	err := row.Scan(listItemFields(&i)...)
	if err != nil {
		return nil, err
	}
	return &i, nil
}

// GetItemEvenDeleted retrieves a list item by ID, a deleted one too: what a
// request made whose answer was lost (services.createOnce).
func (r *ListRepository) GetItemEvenDeleted(ctx context.Context, id uuid.UUID) (*models.ListItem, error) {
	var i models.ListItem
	err := r.pool.QueryRow(ctx, `SELECT `+listItemColumns+` FROM list_items WHERE id = $1`, id).Scan(listItemFields(&i)...)
	if err != nil {
		return nil, err
	}
	return &i, nil
}

// GetOpenItemByListNameUnit retrieves the first unchecked item with this name
// and unit, ignoring case and spacing as AddItemsBatch does ("eggs" is the
// "Eggs" on the list). A checked item was bought last time: an amount added
// to it or taken from it would land out of sight.
func (r *ListRepository) GetOpenItemByListNameUnit(ctx context.Context, listID uuid.UUID, name, unit string) (*models.ListItem, error) {
	query := `SELECT ` + listItemColumns + ` FROM list_items WHERE list_id = $1
		AND lower(regexp_replace(btrim(name), '\s+', ' ', 'g')) = lower(regexp_replace(btrim($2), '\s+', ' ', 'g'))
		AND lower(regexp_replace(btrim(coalesce(unit, '')), '\s+', ' ', 'g')) = lower(regexp_replace(btrim($3), '\s+', ' ', 'g'))
		AND checked = false AND deleted_at IS NULL ORDER BY position ASC LIMIT 1`
	row := r.pool.QueryRow(ctx, query, listID, name, unit)

	var i models.ListItem
	err := row.Scan(listItemFields(&i)...)
	if err != nil {
		return nil, err
	}
	return &i, nil
}

// ListItemsByList returns items belonging to a list, a page of them when
// limit is positive and all of them otherwise: callers that match against
// what a list holds (adding ingredients, recipe lines) must see every row.
func (r *ListRepository) ListItemsByList(ctx context.Context, listID uuid.UUID, limit, offset int) ([]models.ListItem, error) {
	var pageSize *int
	if limit > 0 {
		pageSize = &limit
	}
	query := `SELECT ` + listItemColumns + ` FROM list_items WHERE list_id = $1 AND deleted_at IS NULL ORDER BY position ASC, id ASC LIMIT $2 OFFSET $3`
	rows, err := r.pool.Query(ctx, query, listID, pageSize, offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var items []models.ListItem
	var i models.ListItem
	fields := listItemFields(&i) // each row is read into i and copied out
	for rows.Next() {
		if err := rows.Scan(fields...); err != nil {
			return nil, err
		}
		items = append(items, i)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return items, nil
}

// OpenItemsOfNewestLists returns, for each of the household's newest lists
// (the first page of ListListsByGroup), its first show open (unchecked) items
// in list order (position, then id) and how many open items are among its
// first window live items: what a list preview shows, without reading the
// items it would skip.
func (r *ListRepository) OpenItemsOfNewestLists(ctx context.Context, groupID uuid.UUID, newest, window, show int) (map[uuid.UUID]models.OpenListItems, error) {
	out := make(map[uuid.UUID]models.OpenListItems, newest)
	rows, err := r.pool.Query(ctx, `
		SELECT id, list_id, name, quantity, unit, note, price_cents, product_id, store_id, added_by, claimed_by, checked, position, created_at, updated_at, canonical_item_id, for_meal_plan_id, for_chore_id,
			NULL::uuid AS checked_by, NULL::uuid AS ticked_by_expense_id, generated_expense_id, 0::bigint AS tag, open_count
		FROM (
			SELECT live.*,
			       ROW_NUMBER() OVER (PARTITION BY list_id ORDER BY rn) AS open_rn,
			       COUNT(*) OVER (PARTITION BY list_id) AS open_count
			FROM (
				SELECT li.id, li.list_id, li.name, li.quantity, li.unit, COALESCE(li.note, '') AS note, li.price_cents, li.product_id, li.store_id,
				       li.added_by, li.claimed_by, li.checked, li.position, li.created_at, li.updated_at, li.canonical_item_id,
				       li.for_meal_plan_id, li.for_chore_id, li.generated_expense_id,
				       ROW_NUMBER() OVER (PARTITION BY li.list_id ORDER BY li.position ASC, li.id ASC) AS rn
				FROM list_items li
				WHERE li.list_id = ANY(ARRAY(`+pageOfLists("$2", "$1", "0")+`)) AND li.deleted_at IS NULL
			) live
			WHERE live.rn <= $3 AND NOT live.checked
		) open
		WHERE open_rn <= $4
		ORDER BY list_id, open_rn
	`, newest, groupID, window, show)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var i models.ListItem
		var openCount int
		if err := rows.Scan(append(listItemFields(&i), &openCount)...); err != nil {
			return nil, err
		}
		open := out[i.ListID]
		if open.Items == nil {
			open.Items = make([]models.ListItem, 0, min(openCount, show))
		}
		open.Items = append(open.Items, i)
		open.OpenCount = openCount
		out[i.ListID] = open
	}
	return out, rows.Err()
}

// ListItemsByListIDs returns items grouped by list_id.
func (r *ListRepository) ListItemsByListIDs(ctx context.Context, listIDs []uuid.UUID) (map[uuid.UUID][]models.ListItem, error) {
	out := make(map[uuid.UUID][]models.ListItem)
	if len(listIDs) == 0 {
		return out, nil
	}
	rows, err := r.pool.Query(ctx, `
		SELECT `+listItemColumns+`
		FROM list_items
		WHERE list_id = ANY($1) AND deleted_at IS NULL
		ORDER BY list_id ASC, position ASC, id ASC
	`, listIDs)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var i models.ListItem
	fields := listItemFields(&i) // each row is read into i and copied out
	for rows.Next() {
		if err := rows.Scan(fields...); err != nil {
			return nil, err
		}
		out[i.ListID] = append(out[i.ListID], i)
	}
	return out, rows.Err()
}

// UpdateItem updates a list item.
func (r *ListRepository) UpdateItem(ctx context.Context, item *models.ListItem) error {
	// The new updated_at comes back into item: the app bases its next edit of
	// the item on the answer, and an old stamp there reads as someone else's
	// change.
	// A tick records who ticked and when, for the household feed; an untick
	// clears both.
	query := `UPDATE list_items SET name = $1, quantity = $2, unit = $3, note = $4, price_cents = $5, checked = $6, position = $7, product_id = $8, store_id = $9, canonical_item_id = $10, ` + touched("list_items") + `,
		checked_at = CASE WHEN NOT $6 THEN NULL WHEN checked THEN checked_at ELSE NOW() END,
		checked_by = CASE WHEN NOT $6 THEN NULL WHEN checked THEN checked_by ELSE $12::uuid END,
		ticked_by_expense_id = CASE WHEN $6 AND checked THEN ticked_by_expense_id END,
		generated_expense_id = CASE WHEN $6 OR NOT checked THEN generated_expense_id END
		WHERE id = $11 AND deleted_at IS NULL RETURNING updated_at`
	err := r.pool.QueryRow(ctx, query, item.Name, item.Quantity, item.Unit, item.Note, item.PriceCents, item.Checked, item.Position, item.ProductID, item.StoreID, item.CanonicalItemID, item.ID, item.CheckedBy).Scan(&item.UpdatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	return err
}

// UpdateItemFields saves what changed from before to after, and only that:
// a housemate's change to another field since before was read stays. The
// item as it now reads comes back into after. pgx.ErrNoRows when it has been
// deleted since.
func (r *ListRepository) UpdateItemFields(ctx context.Context, before, after *models.ListItem) error {
	return updatingItem(before, after).Run(ctx, r.pool)
}

func updatingItem(before, after *models.ListItem) trip.Statement {
	sets := []string{}
	args := []any{after.ID}
	set := func(column string, value any) {
		args = append(args, value)
		sets = append(sets, fmt.Sprintf("%s = $%d", column, len(args)))
	}
	if after.Name != before.Name {
		set("name", after.Name)
	}
	if after.Quantity != before.Quantity {
		set("quantity", after.Quantity)
	}
	if after.Unit != before.Unit {
		set("unit", after.Unit)
	}
	if after.Note != before.Note {
		set("note", after.Note)
	}
	if !sameIntPtr(after.PriceCents, before.PriceCents) {
		set("price_cents", after.PriceCents)
	}
	if after.Checked != before.Checked {
		set("checked", after.Checked)
		// Who ticked it and when, for the household feed; unticking clears both.
		if after.Checked {
			sets = append(sets, "checked_at = NOW()")
			set("checked_by", after.CheckedBy)
		} else {
			sets = append(sets, "checked_at = NULL", "checked_by = NULL")
		}
	}
	if after.Position != before.Position {
		set("position", after.Position)
	}
	if !sameUUIDPtr(after.ProductID, before.ProductID) {
		set("product_id", after.ProductID)
	}
	if !sameUUIDPtr(after.StoreID, before.StoreID) {
		set("store_id", after.StoreID)
	}
	if !sameUUIDPtr(after.CanonicalItemID, before.CanonicalItemID) {
		set("canonical_item_id", after.CanonicalItemID)
	}
	// A link is kept only to the household's own meal or chore (see
	// insertingItem).
	if !sameUUIDPtr(after.ForMealPlanID, before.ForMealPlanID) {
		args = append(args, after.ForMealPlanID)
		sets = append(sets, "for_meal_plan_id = "+ownMealPlan(fmt.Sprintf("$%d::uuid", len(args)), "list_items.list_id"))
	}
	if !sameUUIDPtr(after.ForChoreID, before.ForChoreID) {
		args = append(args, after.ForChoreID)
		sets = append(sets, "for_chore_id = "+ownChore(fmt.Sprintf("$%d::uuid", len(args)), "list_items.list_id"))
	}
	// The receipt that ticked it: only an expense of the list's household. A
	// tick or untick says anew whose it is, and a receipt named alone is kept
	// only on a line still ticked: a housemate may have unticked it, or named
	// the receipt, since before was read.
	if after.Checked != before.Checked {
		args = append(args, after.TickedByExpenseID)
		sets = append(sets, "ticked_by_expense_id = "+ownExpense(fmt.Sprintf("$%d::uuid", len(args)), "list_items.list_id"))
	} else if !sameUUIDPtr(after.TickedByExpenseID, before.TickedByExpenseID) {
		args = append(args, after.TickedByExpenseID)
		sets = append(sets, "ticked_by_expense_id = CASE WHEN checked THEN "+ownExpense(fmt.Sprintf("$%d::uuid", len(args)), "list_items.list_id")+" END")
	}
	if after.GeneratedExpenseID == nil && before.GeneratedExpenseID != nil {
		sets = append(sets, "generated_expense_id = NULL")
	}
	sets = append(sets, touched("list_items"))
	query := `UPDATE list_items SET ` + strings.Join(sets, ", ") + ` WHERE id = $1 AND deleted_at IS NULL RETURNING ` + listItemColumns
	return trip.Statement{SQL: query, Args: args, Scan: func(row pgx.Row) error {
		return row.Scan(listItemFields(after)...)
	}}
}

func sameIntPtr(a, b *int) bool {
	return (a == nil) == (b == nil) && (a == nil || *a == *b)
}

func sameUUIDPtr(a, b *uuid.UUID) bool {
	return (a == nil) == (b == nil) && (a == nil || *a == *b)
}

// openItemOfName matches GetOpenItemByListNameUnit's line: $1 list, $2 name,
// $3 unit.
var openItemOfName = itemOfName + ` AND checked = false`

var itemOfName = sameLine("$1", "$2", "$3")

// sameLine is whether a line of list_items has a name and unit, however they are spaced and written.
func sameLine(list, name, unit string) string {
	return `list_id = ` + list + ` AND ` + sameWords("name", name) + ` AND ` + sameWords("coalesce(unit, '')", unit) + ` AND deleted_at IS NULL`
}

// sameWords compares two texts however they are spaced and written.
func sameWords(a, b string) string {
	words := func(text string) string { return `lower(regexp_replace(btrim(` + text + `), '\s+', ' ', 'g'))` }
	return words(a) + ` = ` + words(b)
}

// lockedOpenItemOfName takes, for the rest of tx, the open line of name and
// unit on listID (or the right to make it), and reads it: pgx.ErrNoRows when
// there is none. Adds and removals by name wait for each other here, so two
// of them never both make a line or both read the same amount.
func lockedOpenItemOfName(ctx context.Context, tx pgx.Tx, listID uuid.UUID, name, unit string) (*models.ListItem, error) {
	if err := lockItemName(ctx, tx, listID, name, unit); err != nil {
		return nil, err
	}
	var i models.ListItem
	if err := openItemForUpdate(ctx, tx, listID, name, unit, &i); err != nil {
		return nil, err
	}
	return &i, nil
}

func openItemForUpdate(ctx context.Context, tx pgx.Tx, listID uuid.UUID, name, unit string, item *models.ListItem) error {
	return tx.QueryRow(ctx, `SELECT `+listItemColumns+` FROM list_items WHERE `+openItemOfName+` ORDER BY position ASC LIMIT 1 FOR UPDATE`, listID, name, unit).Scan(listItemFields(item)...)
}

func lockItemName(ctx context.Context, tx pgx.Tx, listID uuid.UUID, name, unit string) error {
	// Its own statement, which goes out with the next one: that one sees what
	// whoever held the lock before has saved.
	return trip.Owe(ctx, tx, lockingItemName(listID, name, unit))
}

func lockingItemName(listID uuid.UUID, name, unit string) trip.Statement {
	return trip.Statement{SQL: `SELECT pg_advisory_xact_lock(hashtextextended($1::text || '|' || lower(regexp_replace(btrim($2), '\s+', ' ', 'g')) || '|' || lower(regexp_replace(btrim($3), '\s+', ' ', 'g')), 0))`,
		Args: []any{listID.String(), name, unit}}
}

// nameKey is what lockingItemName holds of an item, in the order several are
// to be held in.
func nameKey(i models.ListItem) string {
	return strings.ToLower(strings.Join(strings.Fields(i.Name), " ") + "|" + strings.Join(strings.Fields(i.Unit), " "))
}

// AddAmountByName adds add.Quantity to the open line of add's name and unit
// on add.ListID, or makes that line from add when there is none (created).
// A line without a note takes add's note, one without a grocery link takes
// add's link, and one for no meal or chore takes add's. check sees the line as it would be saved; an error from it
// saves nothing.
//
// add.ID, when set, is the request's own (replay.ID), and the amount goes on
// once for it: a request sent again because its answer was lost gets the line
// it went onto, as that line is now (even ticked off or deleted since).
func (r *ListRepository) AddAmountByName(ctx context.Context, add *models.ListItem, check func(*models.ListItem) error) (*models.ListItem, bool, error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return nil, false, err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var existing, already *models.ListItem
	err = atOnce(ctx, tx, func(ctx context.Context) (err error) {
		existing, err = lockedOpenItemOfName(ctx, tx, add.ListID, add.Name, add.Unit)
		if errors.Is(err, pgx.ErrNoRows) {
			return nil
		}
		return err
	}, func(ctx context.Context) (err error) {
		already, err = amountAlreadyAdded(ctx, tx, add)
		return err
	})
	if err != nil || already != nil {
		return already, false, err
	}
	if existing == nil {
		item := *add
		if err := check(&item); err != nil {
			return nil, false, err
		}
		if err := trip.Finish(ctx, tx, insertingItem(&item)); err != nil {
			return nil, false, err
		}
		return &item, true, nil
	}
	if err := checkTopUp(existing, add, check); err != nil {
		return nil, false, err
	}
	if err := trip.Finish(ctx, tx, append([]trip.Statement{topUp(existing, add)}, noteAmountAdded(add, existing.ID)...)...); err != nil {
		return nil, false, err
	}
	return existing, false, nil
}

// checkTopUp has check look at line as topUp would leave it.
func checkTopUp(line, add *models.ListItem, check func(*models.ListItem) error) error {
	projected := *line
	projected.Quantity += add.Quantity
	return check(&projected)
}

// topUp puts add's amount onto the open line line, which the transaction
// holds; the line as it then is comes back into it.
func topUp(line, add *models.ListItem) trip.Statement {
	// A line already for a meal or a chore stays for it; one for nothing
	// takes the add's link, as it does the grocery link.
	return trip.Statement{SQL: `UPDATE list_items SET ` + topUpSets("$2", "$3", "$4", "$5", "$6") + `
		WHERE id = $1 RETURNING ` + listItemColumns,
		Args: []any{line.ID, add.Quantity, add.Note, add.CanonicalItemID, add.ForMealPlanID, add.ForChoreID},
		Scan: func(row pgx.Row) error { return row.Scan(listItemFields(line)...) }}
}

func topUpSets(amount, note, canonical, mealPlan, chore string) string {
	return `quantity = quantity + ` + amount + `,
		note = CASE WHEN btrim(coalesce(note, '')) = '' AND ` + note + ` <> '' THEN ` + note + ` ELSE note END,
		canonical_item_id = coalesce(canonical_item_id, ` + canonical + `),
		for_meal_plan_id = coalesce(for_meal_plan_id, ` + ownMealPlan(mealPlan+"::uuid", "list_items.list_id") + `),
		for_chore_id = coalesce(for_chore_id, ` + ownChore(chore+"::uuid", "list_items.list_id") + `),
		` + touched("list_items")
}

// AddedAmount is the line one add of AddAmounts went onto, or made (Created).
type AddedAmount struct {
	Item    models.ListItem
	Created bool
}

// GroceryWords are the words adds are linked to groceries by, one per add
// ("" links nothing), as the household GroupID knows them.
type GroceryWords struct {
	GroupID uuid.UUID
	Words   []string
}

// AddAmounts adds several amounts to listID by name, all of them or none: each
// goes onto the open line of its name and unit as in AddAmountByName, else onto
// the one ticked off last time, which opens again with this amount alone, else
// it makes a line. An add without a grocery link takes that of its word in
// words. check sees each line as it would be saved.
//
// batch, when set, is the request's own (replay.ID) and is recorded with the
// amounts: sent again because its answer was lost, the request gets the lines
// they went onto as those are now, even ticked off or deleted since (again).
func (r *ListRepository) AddAmounts(ctx context.Context, batch, userID, listID uuid.UUID, adds []models.ListItem, words GroceryWords, check func(*models.ListItem) error) (added []AddedAmount, again bool, err error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return nil, false, err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	// Every name first and in one order, so two batches never hold what the
	// other waits for.
	inOrder := append([]models.ListItem(nil), adds...)
	key := nameKey
	sort.SliceStable(inOrder, func(a, b int) bool { return key(inOrder[a]) < key(inOrder[b]) })
	for _, add := range inOrder {
		if err := lockItemName(ctx, tx, listID, add.Name, add.Unit); err != nil {
			return nil, false, err
		}
	}

	// Of adds with the same name each needs the line the one before it left,
	// so they take turns; else everything is read in one round trip and
	// written in the next.
	added = make([]AddedAmount, len(adds))
	record := "amounts-added:" + batch.String()
	for turn, now := range turnsOfNames(adds, key) {
		var before string // the lines an earlier try of the request added to
		reads := make([]func(context.Context) error, 0, 2*len(now)+1)
		if batch != uuid.Nil && turn == 0 {
			reads = append(reads, func(ctx context.Context) error {
				err := tx.QueryRow(ctx, `SELECT request_hash FROM request_idempotency WHERE user_id = $1 AND idempotency_key = $2`, userID, record).Scan(&before)
				if errors.Is(err, pgx.ErrNoRows) {
					return nil
				}
				return err
			})
		}
		lines := make([]*models.ListItem, len(now))
		links := make([]*uuid.UUID, len(now))
		for i, nth := range now {
			reads = append(reads, func(ctx context.Context) (err error) {
				lines[i], err = lineOfName(ctx, tx, listID, adds[nth].Name, adds[nth].Unit)
				return err
			})
			if adds[nth].CanonicalItemID == nil && nth < len(words.Words) && words.Words[nth] != "" {
				reads = append(reads, func(ctx context.Context) error {
					id, found, err := NewGroceryRepository(tx).ResolveAlias(ctx, words.GroupID, words.Words[nth])
					if found {
						links[i] = &id
					}
					return err
				})
			}
		}
		if err := atOnce(ctx, tx, reads...); err != nil {
			return nil, false, err
		}
		if before != "" {
			added, err := linesAddedBefore(ctx, tx, before)
			return added, true, err
		}
		for i, nth := range now {
			add := adds[nth]
			add.ListID = listID
			if add.CanonicalItemID == nil {
				add.CanonicalItemID = links[i]
			}
			item, created, put, err := addAmount(lines[i], add, check)
			if err != nil {
				return nil, false, err
			}
			added[nth] = AddedAmount{Item: item, Created: created}
			if err := trip.Owe(ctx, tx, put(&added[nth].Item)); err != nil {
				return nil, false, err
			}
		}
	}
	if batch != uuid.Nil && len(added) > 0 {
		lines := make([]string, len(added))
		for i := range added {
			lines[i] = added[i].Item.ID.String()
		}
		if err := trip.Later(ctx, tx, `
			INSERT INTO request_idempotency (user_id, idempotency_key, request_hash, state, completed_at)
			VALUES ($1, $2, $3, 'completed', NOW())`, userID, record, strings.Join(lines, ",")); err != nil {
			return nil, false, err
		}
	}
	return added, false, tx.Commit(ctx)
}

// turnsOfNames sorts adds, by index, into rounds with no name twice in one:
// the second add of a name is in the second round.
func turnsOfNames(adds []models.ListItem, key func(models.ListItem) string) [][]int {
	var turns [][]int
	seen := map[string]int{}
	for i, add := range adds {
		turn := seen[key(add)]
		seen[key(add)]++
		if turn == len(turns) {
			turns = append(turns, nil)
		}
		turns[turn] = append(turns[turn], i)
	}
	return turns
}

// linesAddedBefore reads the lines of a record of AddAmounts as they are now.
func linesAddedBefore(ctx context.Context, tx pgx.Tx, lines string) ([]AddedAmount, error) {
	rows, err := tx.Query(ctx, `SELECT `+listItemColumns+` FROM unnest(string_to_array($1, ',')::uuid[]) WITH ORDINALITY AS went(line, nth)
		JOIN list_items ON list_items.id = went.line ORDER BY went.nth`, lines)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (AddedAmount, error) {
		var a AddedAmount
		return a, row.Scan(listItemFields(&a.Item)...)
	})
}

// lineOfName takes the line an add of name and unit goes onto, the open one or
// else the one ticked off last; nil when there is none. The caller holds the
// name's lock.
func lineOfName(ctx context.Context, tx pgx.Tx, listID uuid.UUID, name, unit string) (*models.ListItem, error) {
	var line models.ListItem
	err := tx.QueryRow(ctx, `SELECT `+listItemColumns+` FROM list_items WHERE `+itemOfName+`
		ORDER BY checked, CASE WHEN checked THEN -position ELSE position END LIMIT 1 FOR UPDATE`,
		listID, name, unit).Scan(listItemFields(&line)...)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	return &line, err
}

// addAmount puts one add of AddAmounts onto line, its name's (nil makes one).
func addAmount(line *models.ListItem, add models.ListItem, check func(*models.ListItem) error) (item models.ListItem, created bool, put func(*models.ListItem) trip.Statement, err error) {
	if line == nil {
		return add, true, insertingItem, check(&add)
	}
	if !line.Checked {
		return *line, false, func(item *models.ListItem) trip.Statement { return topUp(item, &add) }, checkTopUp(line, &add, check)
	}
	// Bought last time: this is a fresh need, not more of the old one.
	item = *line
	item.Quantity = add.Quantity
	item.Checked = false
	item.TickedByExpenseID, item.GeneratedExpenseID = nil, nil
	if strings.TrimSpace(item.Note) == "" && add.Note != "" {
		item.Note = add.Note
	}
	if item.CanonicalItemID == nil {
		item.CanonicalItemID = add.CanonicalItemID
	}
	return item, false, func(item *models.ListItem) trip.Statement { return updatingItem(line, item) }, check(&item)
}

// amountAdded keys the record that add's request put its amount onto a line.
// It lives beside the request's own idempotency record and as long, but is
// written with the amount, so neither is there without the other.
func amountAdded(add *models.ListItem) string { return "amount-added:" + add.ID.String() }

// noteAmountAdded records that add's request put its amount onto line.
func noteAmountAdded(add *models.ListItem, line uuid.UUID) []trip.Statement {
	if add.ID == uuid.Nil || add.AddedBy == nil {
		return nil
	}
	return []trip.Statement{{SQL: `
		INSERT INTO request_idempotency (user_id, idempotency_key, request_hash, state, completed_at)
		VALUES ($1, $2, $3, 'completed', NOW())`, Args: []any{*add.AddedBy, amountAdded(add), line.String()}}}
}

// amountAlreadyAdded reads the line add's request put its amount onto before,
// nil when it did not. The caller holds the lock of add's name.
func amountAlreadyAdded(ctx context.Context, tx pgx.Tx, add *models.ListItem) (*models.ListItem, error) {
	if add.ID == uuid.Nil || add.AddedBy == nil {
		return nil, nil
	}
	var i models.ListItem
	err := tx.QueryRow(ctx, `SELECT `+listItemColumns+` FROM list_items WHERE id = (
		SELECT request_hash::uuid FROM request_idempotency WHERE user_id = $1 AND idempotency_key = $2)`,
		*add.AddedBy, amountAdded(add)).Scan(listItemFields(&i)...)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &i, nil
}

// RemoveAmountByName takes amount off the open line of name and unit on
// listID, deleting the line when that leaves nothing (deleted). may is asked
// first, with the list; its error answers instead. pgx.ErrNoRows when there is
// no such list (may was not asked) or no such line.
func (r *ListRepository) RemoveAmountByName(ctx context.Context, listID uuid.UUID, name, unit string, amount float64, may func(*models.List) error) (*models.ListItem, bool, error) {
	var list *models.List
	existing := new(models.ListItem)
	var none error
	tx, err := hold(ctx, r.pool, []trip.Statement{lockingItemName(listID, name, unit)}, func(tx pgx.Tx) []func(context.Context) error {
		return []func(context.Context) error{func(ctx context.Context) (err error) {
			list, err = NewListRepository(tx).GetListByID(ctx, listID)
			return err
		}, func(ctx context.Context) error {
			none = openItemForUpdate(ctx, tx, listID, name, unit, existing)
			if errors.Is(none, pgx.ErrNoRows) {
				return nil
			}
			return none
		}}
	})
	if err != nil {
		return nil, false, err
	}
	defer tx.Rollback(context.WithoutCancel(ctx)) //nolint:errcheck // rollback after commit is a no-op
	if err := may(list); err != nil {
		return nil, false, err
	}
	if none != nil {
		return nil, false, none
	}
	if existing.Quantity <= amount {
		return existing, true, trip.Finish(ctx, tx, trip.Statement{
			SQL: `UPDATE list_items SET deleted_at = NOW(), ` + touched("list_items") + ` WHERE id = $1`, Args: []any{existing.ID}})
	}
	return existing, false, trip.Finish(ctx, tx, trip.Statement{
		SQL:  `UPDATE list_items SET quantity = quantity - $2, ` + touched("list_items") + ` WHERE id = $1 RETURNING ` + listItemColumns,
		Args: []any{existing.ID, amount},
		Scan: func(row pgx.Row) error { return row.Scan(listItemFields(existing)...) }})
}

// HardDeleteItem permanently removes a list item.
func (r *ListRepository) HardDeleteItem(ctx context.Context, id uuid.UUID) error {
	_, err := r.pool.Exec(ctx, `DELETE FROM list_items WHERE id = $1`, id)
	return err
}

// SoftDeleteItem marks a list item as deleted.
func (r *ListRepository) SoftDeleteItem(ctx context.Context, id uuid.UUID) error {
	return r.SoftDeleteItemsByID(ctx, []uuid.UUID{id})
}

func (r *ListRepository) SoftDeleteItemsByID(ctx context.Context, ids []uuid.UUID) error {
	if len(ids) == 0 {
		return nil
	}
	_, err := r.pool.Exec(ctx, `UPDATE list_items SET deleted_at = NOW(), `+touched("list_items")+` WHERE id = ANY($1) AND deleted_at IS NULL`, ids)
	return err
}

// RestoreItem clears deleted_at on an item of listID, putting the row back
// exactly as it was (position, checked state, photos all stay attached to the
// same id). Idempotent: an item that is not deleted is returned unchanged with
// restored=false. pgx.ErrNoRows when the list has no such item at all.
func (r *ListRepository) RestoreItem(ctx context.Context, listID, id uuid.UUID) (*models.ListItem, bool, error) {
	var i models.ListItem
	scan := func(row pgx.Row) error {
		return row.Scan(listItemFields(&i)...)
	}
	err := scan(r.pool.QueryRow(ctx, `UPDATE list_items SET deleted_at = NULL, `+touched("list_items")+` WHERE id = $1 AND list_id = $2 AND deleted_at IS NOT NULL RETURNING `+listItemColumns, id, listID))
	if err == nil {
		return &i, true, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return nil, false, err
	}
	if err := scan(r.pool.QueryRow(ctx, `SELECT `+listItemColumns+` FROM list_items WHERE id = $1 AND list_id = $2 AND deleted_at IS NULL`, id, listID)); err != nil {
		return nil, false, err
	}
	return &i, false, nil
}

// SoftDeleteItemsByList marks all or checked items in a list as deleted and
// returns their ids.
func (r *ListRepository) SoftDeleteItemsByList(ctx context.Context, listID uuid.UUID, onlyChecked bool) ([]uuid.UUID, error) {
	rows, err := r.pool.Query(ctx, `UPDATE list_items SET deleted_at = NOW(), `+touched("list_items")+`
		WHERE list_id = $1 AND deleted_at IS NULL AND ($2 = false OR checked = true) RETURNING id`, listID, onlyChecked)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

// BatchUpdateItemPositions moves items. A move is not an edit of an item, so
// updated_at, the base an edit's conflict check compares, stays: an edit
// queued behind a reorder, or made by a housemate while someone reorders,
// still applies.
func (r *ListRepository) BatchUpdateItemPositions(ctx context.Context, items []models.ListItem) error {
	if len(items) == 0 {
		return nil
	}
	ids := make([]uuid.UUID, len(items))
	positions := make([]int32, len(items))
	for i, item := range items {
		ids[i] = item.ID
		positions[i] = int32(item.Position)
	}
	_, err := r.pool.Exec(ctx, `
		UPDATE list_items AS li
		SET position = v.pos
		FROM (
			SELECT unnest($1::uuid[]) AS id, unnest($2::int[]) AS pos
		) AS v
		WHERE li.id = v.id
	`, ids, positions)
	return err
}

// ClaimItem sets the claimed_by user on an unchecked list item.
func (r *ListRepository) ClaimItem(ctx context.Context, listID, id, userID uuid.UUID) error {
	res, err := r.pool.Exec(ctx, `
		UPDATE list_items li SET claimed_by = $1, claimed_at = NOW(), `+touched("li")+`
		WHERE li.id = $2 AND li.list_id = $3 AND li.deleted_at IS NULL AND li.checked = false
		AND EXISTS (
			SELECT 1 FROM lists l JOIN group_memberships gm ON gm.group_id = l.group_id
			WHERE l.id = li.list_id AND gm.user_id = $1 AND gm.left_at IS NULL
			  AND ($4::uuid[] IS NULL OR gm.group_id = ANY($4))
			-- Held against leaving, which lets go of what the person claimed.
			FOR SHARE OF gm
		)
	`, userID, id, listID, groupScopeArg(ctx))
	if err != nil {
		return err
	}
	if res.RowsAffected() == 0 {
		return notFound("open list item") // deleted or ticked a moment ago
	}
	return nil
}

// UnclaimItem clears the claimed_by on a list item.
func (r *ListRepository) UnclaimItem(ctx context.Context, listID, id, actorID uuid.UUID) error {
	res, err := r.pool.Exec(ctx, `
		UPDATE list_items li SET claimed_by = NULL, claimed_at = NULL, `+touched("li")+`
		WHERE li.id = $1 AND li.list_id = $2 AND li.deleted_at IS NULL
		AND EXISTS (
			SELECT 1 FROM lists l JOIN group_memberships gm ON gm.group_id = l.group_id
			WHERE l.id = li.list_id AND gm.user_id = $3 AND gm.left_at IS NULL
			  AND ($4::uuid[] IS NULL OR gm.group_id = ANY($4))
		)
	`, id, listID, actorID, groupScopeArg(ctx))
	if err == nil && res.RowsAffected() == 0 {
		return notFound("list item")
	}
	return err
}

// CreateShoppingLocation inserts a shopping location, or reads back the
// household's one of the same name: a create sent twice gets the one there.
func (r *ListRepository) CreateShoppingLocation(ctx context.Context, location *models.ShoppingLocation) error {
	if location.ID == uuid.Nil {
		location.ID = uuid.New()
	}
	now := time.Now().UTC()
	query := `INSERT INTO shopping_locations (id, group_id, name, sort_order, created_at, updated_at) VALUES ($1, $2, $3, $4, $5, $5)
		ON CONFLICT (group_id, name) DO UPDATE SET name = EXCLUDED.name
		RETURNING id, sort_order, created_at, updated_at`
	return r.pool.QueryRow(ctx, query, location.ID, location.GroupID, location.Name, location.SortOrder, now).
		Scan(&location.ID, &location.SortOrder, &location.CreatedAt, &location.UpdatedAt)
}

// ListShoppingLocationsByGroup returns all shopping locations for a group.
func (r *ListRepository) ListShoppingLocationsByGroup(ctx context.Context, groupID uuid.UUID) ([]models.ShoppingLocation, error) {
	rows, err := r.pool.Query(ctx, `SELECT id, group_id, name, sort_order, created_at FROM shopping_locations WHERE group_id = $1 ORDER BY sort_order ASC`, groupID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var locations []models.ShoppingLocation
	for rows.Next() {
		var l models.ShoppingLocation
		if err := rows.Scan(&l.ID, &l.GroupID, &l.Name, &l.SortOrder, &l.CreatedAt); err != nil {
			return nil, err
		}
		locations = append(locations, l)
	}
	return locations, rows.Err()
}

// CreateProduct inserts a product, or reads back the household's one of the
// same name: a create sent twice gets the one there. A store must be one of
// the household's own.
func (r *ListRepository) CreateProduct(ctx context.Context, product *models.Product) error {
	if product.StoreID != nil {
		var ours bool
		err := r.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM shopping_locations WHERE id = $1 AND group_id = $2)`,
			*product.StoreID, product.GroupID).Scan(&ours)
		if err != nil {
			return err
		}
		if !ours {
			return notFound("store")
		}
	}
	if product.ID == uuid.Nil {
		product.ID = uuid.New()
	}
	now := time.Now().UTC()
	query := `INSERT INTO products (id, group_id, name, barcode, unit, store_id, min_stock, in_stock, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $9)
		ON CONFLICT (group_id, name) DO UPDATE SET name = EXCLUDED.name
		RETURNING id, barcode, unit, store_id, min_stock, in_stock, created_at, updated_at`
	return r.pool.QueryRow(ctx, query, product.ID, product.GroupID, product.Name, product.Barcode, product.Unit,
		product.StoreID, product.MinStock, product.InStock, now).
		Scan(&product.ID, &product.Barcode, &product.Unit, &product.StoreID, &product.MinStock, &product.InStock,
			&product.CreatedAt, &product.UpdatedAt)
}

// ListProductsByGroup returns all products for a group.
func (r *ListRepository) ListProductsByGroup(ctx context.Context, groupID uuid.UUID) ([]models.Product, error) {
	rows, err := r.pool.Query(ctx, `SELECT id, group_id, name, barcode, unit, store_id, min_stock, in_stock, created_at, updated_at FROM products WHERE group_id = $1 ORDER BY name ASC`, groupID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var products []models.Product
	for rows.Next() {
		var p models.Product
		if err := rows.Scan(&p.ID, &p.GroupID, &p.Name, &p.Barcode, &p.Unit, &p.StoreID, &p.MinStock, &p.InStock, &p.CreatedAt, &p.UpdatedAt); err != nil {
			return nil, err
		}
		products = append(products, p)
	}
	return products, rows.Err()
}

// SearchProducts searches for products by name within a group.
func (r *ListRepository) SearchProducts(ctx context.Context, groupID uuid.UUID, query string, limit int) ([]models.Product, error) {
	if limit <= 0 {
		limit = 10
	}
	rows, err := r.pool.Query(ctx, `SELECT id, group_id, name, barcode, unit, store_id, min_stock, in_stock, created_at, updated_at FROM products WHERE group_id = $1 AND name ILIKE $2 ORDER BY name ASC LIMIT $3`, groupID, "%"+query+"%", limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var products []models.Product
	for rows.Next() {
		var p models.Product
		if err := rows.Scan(&p.ID, &p.GroupID, &p.Name, &p.Barcode, &p.Unit, &p.StoreID, &p.MinStock, &p.InStock, &p.CreatedAt, &p.UpdatedAt); err != nil {
			return nil, err
		}
		products = append(products, p)
	}
	return products, rows.Err()
}

// CostSummary returns cost breakdown for a list.
func (r *ListRepository) CostSummary(ctx context.Context, listID uuid.UUID) (totalCents int, equalShareCents int, userContributions map[uuid.UUID]int, err error) {
	rows, err := r.pool.Query(ctx, `SELECT added_by, SUM(price_cents) FROM list_items WHERE list_id = $1 AND deleted_at IS NULL AND price_cents IS NOT NULL GROUP BY added_by`, listID)
	if err != nil {
		return 0, 0, nil, err
	}
	defer rows.Close()
	userContributions = make(map[uuid.UUID]int)
	adders := 0
	for rows.Next() {
		var userID *uuid.UUID
		var total int
		if err := rows.Scan(&userID, &total); err != nil {
			return 0, 0, nil, err
		}
		totalCents += total
		// Items whose adders' accounts are gone (added_by is set to NULL)
		// still count in the total; the share is over the adders still known.
		if userID == nil {
			userContributions[uuid.Nil] = total
			continue
		}
		userContributions[*userID] = total
		adders++
	}
	if err := rows.Err(); err != nil {
		return 0, 0, nil, err
	}
	if totalCents == 0 {
		return 0, 0, make(map[uuid.UUID]int), nil
	}
	if adders > 0 {
		equalShareCents = totalCents / adders
	}
	return totalCents, equalShareCents, userContributions, nil
}

// ListCharge is what a list's next expense is made from, as it is while the
// list, its uncharged priced items and its household are held.
type ListCharge struct {
	List       models.List
	TotalCents int64      // of the priced items that no expense covers yet
	Last       *uuid.UUID // the list's last generated expense, still recorded
	Group      *models.Group
	Members    []models.GroupMembership
}

// GenerateExpenseOnce charges listID's priced items that no expense covers
// yet in the expense decide makes of them, which is saved with the items
// marked, or neither is. decide also says whether the caller may, and answers
// no expense when there is nothing to save. pgx.ErrNoRows when the list is
// gone. A second generate from another phone waits for the first and finds its
// expense, and an item added meanwhile is left for the next generate. Deleting
// an expense frees its items (ON DELETE SET NULL).
func (r *ListRepository) GenerateExpenseOnce(ctx context.Context, listID uuid.UUID, decide func(ListCharge) (*models.Expense, []models.Split, error)) error {
	var charge ListCharge
	var items []uuid.UUID
	// The household before its list, as leaving takes them; held, its people
	// and its currency stay as they are read here.
	const its = `(SELECT group_id FROM lists WHERE id = $1)`
	tx, err := hold(ctx, r.pool, []trip.Statement{{SQL: `SELECT 1 FROM groups WHERE id = ` + its + ` FOR SHARE`, Args: []any{listID}}},
		func(tx pgx.Tx) []func(context.Context) error {
			return []func(context.Context) error{func(ctx context.Context) error {
				return tx.QueryRow(ctx, `SELECT generated_expense_id FROM lists WHERE id = $1 FOR NO KEY UPDATE`, listID).Scan(&charge.Last)
			}, func(ctx context.Context) error {
				list, err := NewListRepository(tx).GetListByID(ctx, listID)
				if err == nil {
					charge.List = *list
				}
				return err
			}, func(ctx context.Context) error {
				rows, err := tx.Query(ctx, `
					SELECT id, price_cents FROM list_items
					WHERE list_id = $1 AND deleted_at IS NULL AND price_cents IS NOT NULL
					  AND generated_expense_id IS NULL
					FOR UPDATE
				`, listID)
				if err != nil {
					return err
				}
				var id uuid.UUID
				var price int64
				_, err = pgx.ForEachRow(rows, []any{&id, &price}, func() error {
					items = append(items, id)
					charge.TotalCents += price
					return nil
				})
				return err
			}, func(ctx context.Context) error {
				charge.Group = new(models.Group)
				return scanGroup(tx.QueryRow(ctx, groupRow+` WHERE id = `+its, listID), charge.Group)
			}, func(ctx context.Context) (err error) {
				charge.Members, err = listMemberships(ctx, tx, its, listID)
				return err
			}}
		})
	if err != nil {
		return err
	}
	defer tx.Rollback(context.WithoutCancel(ctx)) //nolint:errcheck // rollback after commit is a no-op
	expense, splits, err := decide(charge)
	if err != nil || expense == nil {
		return err
	}
	return trip.Finish(ctx, tx, append(insertingExpense(expense, splits),
		trip.Statement{SQL: `UPDATE list_items SET generated_expense_id = $2 WHERE id = ANY($1)`, Args: []any{items, expense.ID}},
		trip.Statement{SQL: `UPDATE lists SET generated_expense_id = $2 WHERE id = $1`, Args: []any{listID, expense.ID}})...)
}
