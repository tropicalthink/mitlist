package repositories

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// ItemsNow answers the lines ids as they are now, and which of them are gone
// from their list.
func (r *ListRepository) ItemsNow(ctx context.Context, ids []uuid.UUID) (live map[uuid.UUID]models.ListItem, gone map[uuid.UUID]models.GoneItem, err error) {
	rows, err := r.pool.Query(ctx, `SELECT `+listItemColumns+`, deleted_at IS NOT NULL FROM list_items WHERE id = ANY($1)`, ids)
	if err != nil {
		return nil, nil, err
	}
	live, gone = make(map[uuid.UUID]models.ListItem, len(ids)), map[uuid.UUID]models.GoneItem{}
	var i models.ListItem
	var deleted bool
	_, err = pgx.ForEachRow(rows, append(listItemFields(&i), &deleted), func() error {
		if deleted {
			gone[i.ID] = models.GoneItem{ID: i.ID, UpdatedAt: i.UpdatedAt}
		} else {
			live[i.ID] = i
		}
		return nil
	})
	return live, gone, err
}

// ListsNow answers the lists ids as they are now, archived ones too, with
// what their cards show.
func (r *ListRepository) ListsNow(ctx context.Context, ids []uuid.UUID, perList int) (map[uuid.UUID]models.List, error) {
	out := make(map[uuid.UUID]models.List, len(ids))
	var cards map[uuid.UUID]models.ListCard
	err := trip.Together(ctx, func(ctx context.Context) error {
		rows, err := r.pool.Query(ctx, `SELECT id, group_id, name, type, archived_at, remind_at, reminder_sent_at, created_at, updated_at FROM lists WHERE id = ANY($1)`, ids)
		if err != nil {
			return err
		}
		defer rows.Close()
		for rows.Next() {
			var l models.List
			if err := scanList(rows, &l); err != nil {
				return err
			}
			out[l.ID] = l
		}
		return rows.Err()
	}, func(ctx context.Context) (err error) {
		cards, err = r.ListCardsByListIDs(ctx, ids, perList)
		return err
	})
	if err != nil {
		return nil, err
	}
	for id, l := range out {
		card := cards[id]
		l.ItemPreview, l.ItemCount = card.Preview, &card.Items
		out[id] = l
	}
	return out, nil
}

// ListState says which state a list's items are in: how many there are, and
// the sum of their tags, modulo tagSpan.
type ListState struct {
	Items int
	Tags  int64
}

// ListStates answers the states of the household's newest lists, those
// ListListsByGroup answers for the same page; a list without items has none.
func (r *ListRepository) ListStates(ctx context.Context, groupID uuid.UUID, limit int) (map[uuid.UUID]ListState, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT list_id, count(*), (sum(`+itemTag+`) % `+tagSpan+`)::bigint FROM list_items
		WHERE list_id = ANY(ARRAY(`+pageOfLists("$1", "$2", "0")+`)) AND deleted_at IS NULL
		GROUP BY list_id`, groupID, limit)
	if err != nil {
		return nil, err
	}
	out := map[uuid.UUID]ListState{}
	var id uuid.UUID
	var state ListState
	_, err = pgx.ForEachRow(rows, []any{&id, &state.Items, &state.Tags}, func() error {
		out[id] = state
		return nil
	})
	return out, err
}

// tagSpan is what sums of tags are counted modulo of: a browser adds two such
// numbers exactly.
const tagSpan = "4503599627370496"
