package repositories

import (
	"context"
	"errors"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// ItemChange is one change to a list's items that needs no look at the list
// first. One of New, TopUp, Patch and Delete is set.
type ItemChange struct {
	ListID uuid.UUID
	ItemID uuid.UUID // for Patch and Delete
	// New is an item to add; a negative position appends it.
	New *models.ListItem
	// TopUp is an amount for the open line of its name and unit, as
	// AddAmountByName puts it there, or the line itself. Max is the most the
	// line may then have.
	TopUp  *models.ListItem
	Max    float64
	Patch  *models.ItemPatch
	Delete bool
	// Item is the item as saved, or as it was when it was deleted. Made says
	// that a TopUp found no line and made it.
	Item models.ListItem
	Made bool
}

// Sayable is false for an edit of what a line is for or was ticked by: those
// are rare, and checked elsewhere.
func (c *ItemChange) Sayable() bool {
	p := c.Patch
	return p == nil || p.ForMealPlanID == nil && p.ForChoreID == nil && p.TickedByExpenseID == nil
}

// ChangeItemsAhead makes changes, in their order and all or none, in one
// round trip with the checks they depend on (trip.DB.Ahead): that by lives
// with every list, that every item is on its list, is not deleted and has not
// changed since an edit of it was begun. It answers with the lists.
// trip.ErrWaits says that nothing was saved: a check refused, and the
// ordinary way is to say which. first goes before everything else.
func (r *ListRepository) ChangeItemsAhead(ctx context.Context, by uuid.UUID, changes []*ItemChange, first ...trip.Statement) (map[uuid.UUID]models.List, error) {
	var listIDs []uuid.UUID
	for _, c := range changes {
		if !slices.Contains(listIDs, c.ListID) {
			listIDs = append(listIDs, c.ListID)
		}
	}
	lists := map[uuid.UUID]models.List{}
	all := append(first, trip.Exactly(trip.ErrWaits, len(listIDs), func(rows pgx.Rows) error {
		for rows.Next() {
			var l models.List
			if err := scanList(rows, &l); err != nil {
				return err
			}
			lists[l.ID] = l
		}
		return rows.Err()
	}, `
		SELECT l.id, l.group_id, l.name, l.type, l.archived_at, l.remind_at, l.reminder_sent_at, l.created_at, l.updated_at
		FROM lists l
		WHERE l.id = ANY($1) AND `+livesIn("$2", "l.group_id"), listIDs, by))
	all = append(all, holdingLines(changes, listIDs)...)
	for len(changes) > 0 {
		alike := changes[:alikeItemChanges(changes)]
		changes = changes[len(alike):]
		switch c := alike[0]; {
		case c.New != nil:
			all = append(all, addingItems(alike))
		case c.TopUp != nil:
			all = append(all, toppingUp(c)...)
		case c.Patch != nil:
			all = append(all, patchingItems(by, alike))
		default:
			all = append(all, deletingItems(alike))
		}
	}
	return lists, ahead(ctx, r.pool, all...)
}

// holdingLines holds every line several changes are about before the first of
// them, in one order for everybody: two phones at the same lines, each in an
// order of its own, would wait for each other until Postgres stops one.
func holdingLines(changes []*ItemChange, listIDs []uuid.UUID) []trip.Statement {
	var ids []uuid.UUID
	var topUps []models.ListItem
	for _, c := range changes {
		if c.TopUp != nil {
			topUps = append(topUps, *c.TopUp)
		} else if c.New == nil {
			ids = append(ids, c.ItemID)
		}
	}
	if len(ids)+len(topUps) < 2 {
		return nil
	}
	slices.SortStableFunc(topUps, func(a, b models.ListItem) int { return strings.Compare(nameKey(a), nameKey(b)) })
	topUps = slices.CompactFunc(topUps, func(a, b models.ListItem) bool { return a.ListID == b.ListID && nameKey(a) == nameKey(b) })
	hold := make([]trip.Statement, 0, len(topUps)+1)
	lists, names, units := make([]uuid.UUID, len(topUps)), make([]string, len(topUps)), make([]string, len(topUps))
	for i, line := range topUps {
		lists[i], names[i], units[i] = line.ListID, line.Name, line.Unit
		hold = append(hold, lockingItemName(line.ListID, line.Name, line.Unit))
	}
	return append(hold, trip.Statement{SQL: `
		SELECT 1 FROM list_items WHERE list_id = ANY($1) AND deleted_at IS NULL AND (id = ANY($2)
			OR NOT checked AND EXISTS (SELECT 1 FROM unnest($3::uuid[], $4::text[], $5::text[]) AS t(a_list, a_name, a_unit)
				WHERE list_id = t.a_list AND ` + sameWords("name", "t.a_name") + ` AND ` + sameWords("coalesce(unit, '')", "t.a_unit") + `))
		ORDER BY id FOR UPDATE`, Args: []any{listIDs, ids, lists, names, units}})
}

// alikeItemChanges counts the changes changes starts with that one statement
// can make: of one kind, and none of an item another of them changes.
func alikeItemChanges(changes []*ItemChange) int {
	kind := func(c *ItemChange) [3]bool { return [3]bool{c.New != nil, c.TopUp != nil, c.Patch != nil} }
	seen := map[uuid.UUID]bool{}
	for i, c := range changes {
		if i > 0 && (kind(c) != kind(changes[0]) || c.TopUp != nil || seen[c.ItemID]) {
			return i
		}
		seen[c.ItemID] = c.New == nil
	}
	return len(changes)
}

func addingItems(changes []*ItemChange) trip.Statement {
	items := make([]models.ListItem, len(changes))
	for i, c := range changes {
		items[i] = *c.New
	}
	insert := insertingItems(items)
	read := insert.Rows
	insert.Rows = func(rows pgx.Rows) error {
		if err := read(rows); err != nil {
			return err
		}
		for i, c := range changes {
			c.Item = items[i]
		}
		return nil
	}
	return insert
}

func toppingUp(c *ItemChange) []trip.Statement {
	line := *c.TopUp
	open := `SELECT id FROM list_items WHERE ` + openItemOfName + ` ORDER BY position ASC LIMIT 1`
	name := []any{line.ListID, line.Name, line.Unit}
	insert := insertingItemsIf(`NOT EXISTS (SELECT 1 FROM list_items li WHERE `+sameLine("t.list_id", "t.name", "t.unit")+` AND checked = false)`, []models.ListItem{line})
	insert.Rows = func(rows pgx.Rows) error {
		for rows.Next() {
			c.Made = true
			if err := rows.Scan(&line.ID, &line.Position, &line.ForMealPlanID, &line.ForChoreID); err != nil {
				return err
			}
			line.CreatedAt = insert.Args[0].(time.Time)
			line.UpdatedAt = line.CreatedAt
			c.Item = line
		}
		return rows.Err()
	}
	return []trip.Statement{
		lockingItemName(line.ListID, line.Name, line.Unit),
		trip.Check(trip.ErrWaits, `NOT EXISTS (SELECT 1 FROM list_items WHERE `+openItemOfName+` AND quantity + $4 > $5)`, append(name, line.Quantity, c.Max)...),
		// The line once more beside its id: another phone may just be ticking
		// or deleting it, which this waits for.
		{SQL: `UPDATE list_items SET ` + topUpSets("$4", "$5", "$6", "$7", "$8") + ` WHERE id = (` + open + `) AND ` + openItemOfName + ` RETURNING ` + listItemColumns,
			Args: append(name, line.Quantity, line.Note, line.CanonicalItemID, line.ForMealPlanID, line.ForChoreID),
			Rows: readItems([]*ItemChange{c})},
		insert,
		// The open line went and another came between the two: neither took it.
		trip.Check(trip.ErrWaits, `EXISTS (SELECT 1 FROM list_items WHERE `+openItemOfName+` AND xmin = pg_current_xact_id()::xid)`, name...),
		{SQL: `
			INSERT INTO request_idempotency (user_id, idempotency_key, request_hash, state, completed_at)
			SELECT $4, $5, line.id::text, 'completed', NOW() FROM (` + open + `) AS line WHERE line.id <> $6`,
			Args: append(name, *line.AddedBy, amountAdded(&line), line.ID)},
	}
}

// patchingItems says models.ItemPatch's Outdated and Apply in SQL, for the
// patches that are Sayable.
func patchingItems(by uuid.UUID, changes []*ItemChange) trip.Statement {
	n := len(changes)
	ids, lists := make([]uuid.UUID, n), make([]uuid.UUID, n)
	names, units, notes := make([]*string, n), make([]*string, n), make([]*string, n)
	quantities := make([]*float64, n)
	prices, positions := make([]*int, n), make([]*int, n)
	products, stores, canonicals := make([]*uuid.UUID, n), make([]*uuid.UUID, n), make([]*uuid.UUID, n)
	checked := make([]*bool, n)
	bases := make([]*time.Time, n)
	for i, c := range changes {
		p := c.Patch
		ids[i], lists[i] = c.ItemID, c.ListID
		names[i], units[i], notes[i], quantities[i] = p.Name, p.Unit, p.Note, p.Quantity
		prices[i], positions[i], checked[i], bases[i] = p.PriceCents, p.Position, p.Checked, p.ExpectedUpdatedAt
		products[i], stores[i], canonicals[i] = p.ProductID, p.StoreID, p.CanonicalItemID
	}
	return trip.Exactly(trip.ErrWaits, n, readItems(changes), `
		UPDATE list_items SET
			name = COALESCE(p.a_name, name), quantity = COALESCE(p.a_quantity, quantity), unit = COALESCE(p.a_unit, unit),
			note = COALESCE(p.a_note, note), price_cents = COALESCE(p.a_price, price_cents),
			product_id = COALESCE(p.a_product, product_id), store_id = COALESCE(p.a_store, store_id),
			canonical_item_id = COALESCE(p.a_canonical, CASE WHEN p.a_name IS NULL OR `+sameWords("p.a_name", "name")+` THEN canonical_item_id END),
			position = COALESCE(p.a_position, position),
			checked = COALESCE(p.a_checked, checked),
			checked_at = CASE WHEN COALESCE(p.a_checked, checked) = checked THEN checked_at WHEN p.a_checked THEN NOW() END,
			checked_by = CASE WHEN COALESCE(p.a_checked, checked) = checked THEN checked_by WHEN p.a_checked THEN $1::uuid END,
			ticked_by_expense_id = CASE WHEN COALESCE(p.a_checked, checked) = checked THEN ticked_by_expense_id END,
			`+touched("list_items")+`
		FROM unnest($2::uuid[], $3::uuid[], $4::text[], $5::float8[], $6::text[], $7::text[], $8::int[], $9::uuid[], $10::uuid[], $11::uuid[], $12::int[], $13::bool[], $14::timestamptz[])
			AS p(a_id, a_list, a_name, a_quantity, a_unit, a_note, a_price, a_product, a_store, a_canonical, a_position, a_checked, a_base)
		WHERE id = p.a_id AND list_id = p.a_list AND deleted_at IS NULL
			AND (p.a_base IS NULL OR date_trunc('second', updated_at) <= date_trunc('second', p.a_base))
		RETURNING `+listItemColumns,
		by, ids, lists, names, quantities, units, notes, prices, products, stores, canonicals, positions, checked, bases)
}

func deletingItems(changes []*ItemChange) trip.Statement {
	ids, lists := make([]uuid.UUID, len(changes)), make([]uuid.UUID, len(changes))
	for i, c := range changes {
		ids[i], lists[i] = c.ItemID, c.ListID
	}
	return trip.Exactly(trip.ErrWaits, len(changes), readItems(changes), `
		UPDATE list_items SET deleted_at = NOW(), `+touched("list_items")+`
		FROM unnest($1::uuid[], $2::uuid[]) AS d(a_id, a_list)
		WHERE id = d.a_id AND list_id = d.a_list AND deleted_at IS NULL
		RETURNING `+listItemColumns, ids, lists)
}

// readItems reads each change's item from the answer to the statement that
// made it.
func readItems(changes []*ItemChange) func(pgx.Rows) error {
	return func(rows pgx.Rows) error {
		for rows.Next() {
			var item models.ListItem
			if err := rows.Scan(listItemFields(&item)...); err != nil {
				return err
			}
			i := slices.IndexFunc(changes, func(c *ItemChange) bool { return c.TopUp != nil || c.ItemID == item.ID })
			if i < 0 {
				return errors.New("an item nobody changed")
			}
			changes[i].Item = item
		}
		return rows.Err()
	}
}
