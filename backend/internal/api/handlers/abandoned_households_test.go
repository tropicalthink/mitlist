package handlers

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// A household only guests ever lived in, all of them retired by the guest
// cleanup a month ago or more, is deleted with everything in it, its files
// queued for the attachment sweeper. A household anyone else lives or lived
// in, one with a guest who can still come back or was retired only lately,
// and one a subscription is pinned to are kept. A dry run deletes nothing.
func TestAbandonedHouseholds_DeletesOnlyHouseholdsOfRetiredGuests(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	guest := func() uuid.UUID {
		t.Helper()
		id := uuid.New()
		execSQL(t, `INSERT INTO users (id, email, password_hash, first_name, last_name, is_active, is_verified, is_guest, guest_last_seen_at, guest_locked_at, created_at, updated_at)
			VALUES ($1, $2, '', 'Happy Otter', '', false, true, true, now() - INTERVAL '220 days', now() - INTERVAL '181 days', now() - INTERVAL '230 days', now())`,
			id, "guest_"+id.String()+"@mitlist.local")
		return id
	}
	household := func(members ...uuid.UUID) uuid.UUID {
		t.Helper()
		g := uuid.New()
		execSQL(t, `INSERT INTO groups (id, name, currency, created_by) VALUES ($1, 'Home', 'EUR', $2)`, g, members[0])
		for _, m := range members {
			execSQL(t, `INSERT INTO group_memberships (id, group_id, user_id, role, joined_at) VALUES ($1, $2, $3, 'member', now() - INTERVAL '225 days')`, uuid.New(), g, m)
		}
		list := uuid.New()
		execSQL(t, `INSERT INTO lists (id, group_id, name, type) VALUES ($1, $2, 'Groceries', 'shopping')`, list, g)
		execSQL(t, `INSERT INTO list_items (list_id, name, added_by) VALUES ($1, 'Milk', $2)`, list, members[0])
		return g
	}
	count := func(sql string, args ...any) int {
		t.Helper()
		var n int
		require.NoError(t, testDB.QueryRow(ctx, sql, args...).Scan(&n))
		return n
	}

	// Two guests, one of whom left; they shared an expense and a photo.
	g1, g2 := guest(), guest()
	gone := household(g1, g2)
	execSQL(t, `UPDATE group_memberships SET left_at = now() - INTERVAL '200 days' WHERE user_id = $1`, g2)
	expense := uuid.New()
	execSQL(t, `INSERT INTO expenses (id, group_id, payer_id, amount, description, category) VALUES ($1, $2, $3, 1000, 'Groceries', 'food')`, expense, gone, g1)
	execSQL(t, `INSERT INTO splits (expense_id, user_id, amount, group_id) VALUES ($1, $2, 500, $4), ($1, $3, 500, $4)`, expense, g1, g2, gone)
	execSQL(t, `INSERT INTO attachments (group_id, user_id, purpose, object_key, status) VALUES ($1, $2, 'list_item_photo', 'abandoned/photo.jpg', 'ready')`, gone, g1)

	housemate := createTestUser(t, "housemate@example.com", "Password123!")
	shared := household(guest(), housemate.ID)
	former := createTestUser(t, "former@example.com", "Password123!")
	leftBehind := household(guest(), former.ID)
	execSQL(t, `UPDATE group_memberships SET left_at = now() - INTERVAL '200 days' WHERE user_id = $1`, former.ID)
	// Paid for by someone who never lived there (an older row, a payer since
	// removed): their money keeps it.
	paidFor := household(guest())
	execSQL(t, `INSERT INTO expenses (id, group_id, payer_id, amount, description, category) VALUES ($1, $2, $3, 1000, 'Rent', 'housing')`, uuid.New(), paidFor, former.ID)
	recentGuest := guest()
	recent := household(recentGuest)
	lockedGuest := guest()
	execSQL(t, `UPDATE users SET guest_locked_at = now() - INTERVAL '100 days' WHERE id = $1`, lockedGuest)
	locked := household(lockedGuest)
	pinned := household(guest())
	execSQL(t, `INSERT INTO billing_subscriptions (id, user_id, provider_subscription_id, provider_customer_id, product_id, status, primary_group_id) VALUES ($1, $2, 'ab-sub', 'ab-cus', 'prod', 'canceled', $3)`, uuid.New(), housemate.ID, pinned)
	t.Cleanup(func() {
		_, _ = testDB.Exec(ctx, `DELETE FROM billing_subscriptions WHERE provider_subscription_id = 'ab-sub'`)
	})

	// The guest cleanup retires the guests locked 180 days and marks them.
	jobs.NewGuestCleanup(testDB, logger.New("test")).Run()
	assert.Equal(t, 0, count(`SELECT count(*) FROM users WHERE id = $1 AND guest_retired_at IS NOT NULL`, lockedGuest), "a locked guest can still come back")
	assert.Equal(t, 7, count(`SELECT count(*) FROM users WHERE guest_retired_at IS NOT NULL AND deleted_at IS NOT NULL`))
	assert.Equal(t, 0, count(`SELECT count(*) FROM users WHERE guest_retired_at IS NOT NULL AND id IN ($1, $2)`, housemate.ID, former.ID))

	all := []uuid.UUID{gone, shared, leftBehind, paidFor, recent, locked, pinned}
	dryRun := jobs.NewAbandonedHouseholds(testDB, jobs.AbandonedHouseholdsDryRun, logger.New("test"))
	found, err := dryRun.Candidates(ctx)
	require.NoError(t, err)
	assert.Empty(t, found, "retired today: not yet")

	execSQL(t, `UPDATE users SET guest_retired_at = now() - INTERVAL '40 days' WHERE guest_retired_at IS NOT NULL AND id <> $1`, recentGuest)
	execSQL(t, `UPDATE users SET guest_retired_at = now() - INTERVAL '10 days' WHERE id = $1`, recentGuest)
	found, err = dryRun.Candidates(ctx)
	require.NoError(t, err)
	assert.Equal(t, []uuid.UUID{gone}, found)

	dryRun.Run()
	assert.Equal(t, len(all), count(`SELECT count(*) FROM groups WHERE id = ANY($1)`, all), "a dry run deletes nothing")

	jobs.NewAbandonedHouseholds(testDB, jobs.AbandonedHouseholdsOff, logger.New("test")).Run()
	assert.Equal(t, len(all), count(`SELECT count(*) FROM groups WHERE id = ANY($1)`, all), "off does nothing")

	jobs.NewAbandonedHouseholds(testDB, jobs.AbandonedHouseholdsDelete, logger.New("test")).Run()
	assert.Equal(t, 0, count(`SELECT count(*) FROM groups WHERE id = $1`, gone))
	assert.Equal(t, 0, count(`SELECT count(*) FROM lists WHERE group_id = $1`, gone))
	assert.Equal(t, 0, count(`SELECT count(*) FROM expenses WHERE id = $1`, expense))
	assert.Equal(t, 0, count(`SELECT count(*) FROM attachments WHERE group_id = $1`, gone))
	assert.Equal(t, 1, count(`SELECT count(*) FROM stored_file_deletions WHERE object_key = 'abandoned/photo.jpg' AND delete_after <= now()`),
		"its files go to the attachment sweeper")
	kept := all[1:]
	assert.Equal(t, len(kept), count(`SELECT count(*) FROM groups WHERE id = ANY($1)`, kept))
	assert.Equal(t, len(kept), count(`SELECT count(*) FROM lists WHERE group_id = ANY($1)`, kept))
	assert.Equal(t, 2, count(`SELECT count(*) FROM users WHERE id IN ($1, $2)`, g1, g2), "the retired accounts' tombstones stay")
}
