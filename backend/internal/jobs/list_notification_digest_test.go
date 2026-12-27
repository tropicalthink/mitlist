package jobs

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

type fakeListDigestRepo struct {
	batches []listNotificationBatch
	deleted []uuid.UUID
	// deferred is when each released batch is next due.
	deferred map[uuid.UUID]time.Time
	// followers is who follows every list; sent is when each list's last
	// big-house digest went out.
	followers []uuid.UUID
	sent      map[uuid.UUID]time.Time
	// opened is when each person last opened the list.
	opened map[uuid.UUID]time.Time
	// heard are those who leave the list unopened and heard of it today.
	heard []uuid.UUID
}

func (r *fakeListDigestRepo) HeardToday(context.Context, uuid.UUID, uuid.UUID, time.Time) ([]uuid.UUID, error) {
	return r.heard, nil
}

func (r *fakeListDigestRepo) ListFollowers(_ context.Context, _ uuid.UUID, since time.Time) (out []uuid.UUID, _ error) {
	for _, id := range r.followers {
		if !r.opened[id].After(since) {
			out = append(out, id)
		}
	}
	return out, nil
}

func (r *fakeListDigestRepo) OpenedSince(_ context.Context, _ uuid.UUID, since time.Time) (out []uuid.UUID, _ error) {
	for id, at := range r.opened {
		if at.After(since) {
			out = append(out, id)
		}
	}
	return out, nil
}

func (r *fakeListDigestRepo) MarkListDigestSent(_ context.Context, listID uuid.UUID, at time.Time) error {
	if r.sent == nil {
		r.sent = map[uuid.UUID]time.Time{}
	}
	r.sent[listID] = at
	return nil
}

func (r *fakeListDigestRepo) DeferListNotificationBatch(_ context.Context, id uuid.UUID, _, until time.Time) error {
	if r.deferred == nil {
		r.deferred = map[uuid.UUID]time.Time{}
	}
	r.deferred[id] = until
	return nil
}

func (r *fakeListDigestRepo) ClaimDueListNotificationBatches(context.Context, time.Time, int) ([]listNotificationBatch, error) {
	return r.batches, nil
}

func (r *fakeListDigestRepo) DeleteClaimedListNotificationBatch(_ context.Context, id uuid.UUID, _ time.Time) error {
	r.deleted = append(r.deleted, id)
	return nil
}

type capturedDispatch struct {
	// calls is every DispatchToUsers: who, and what they were told.
	calls   []dispatchedTo
	users   []uuid.UUID
	title   string
	body    string
	nType   string
	payload models.NotificationPayload
	err     error
}

func (d *capturedDispatch) DispatchToGroup(_ context.Context, _, _ uuid.UUID, nType, title, body string, payload models.NotificationPayload) error {
	d.title, d.body, d.nType, d.payload = title, body, nType, payload
	return d.err
}

func (d *capturedDispatch) DispatchToUsers(_ context.Context, users []uuid.UUID, _ uuid.UUID, nType, title, body string, payload models.NotificationPayload) error {
	d.users = users
	d.calls = append(d.calls, dispatchedTo{users: users, body: body})
	d.title, d.body, d.nType, d.payload = title, body, nType, payload
	return d.err
}

type dispatchedTo struct {
	users []uuid.UUID
	body  string
}

func TestListNotificationDigest_Run(t *testing.T) {
	t.Run("summarizes a burst with actor list and household", func(t *testing.T) {
		batchID := uuid.New()
		repo := &fakeListDigestRepo{batches: []listNotificationBatch{{
			ID: batchID, GroupID: uuid.New(), ActorID: uuid.New(), ListID: uuid.New(),
			ActorName: "Mina", ListName: "Groceries", LastItemName: "Milk",
			GroupName: "Flatmates", ItemCount: 4, UpdatedAt: time.Now(),
		}}}
		dispatcher := &capturedDispatch{}
		job := &ListNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}

		job.RunAt(middayUTC)

		assert.Equal(t, "Groceries updated", dispatcher.title)
		assert.Equal(t, "Mina added 4 items to Groceries in Flatmates.", dispatcher.body)
		assert.Equal(t, models.NotificationTypeListItemsAddedDigest, dispatcher.nType)
		assert.Equal(t, models.ScreenListDetail, dispatcher.payload.Screen)
		require.NotNil(t, dispatcher.payload.Copy)
		assert.Equal(t, models.NotificationTemplateListItemsAdded, dispatcher.payload.Copy.Template)
		assert.Equal(t, "4", dispatcher.payload.Copy.Params["item_count"])
		assert.Equal(t, []uuid.UUID{batchID}, repo.deleted)
	})

	t.Run("lists the remembered item names with a truncation marker", func(t *testing.T) {
		repo := &fakeListDigestRepo{batches: []listNotificationBatch{{
			ID: uuid.New(), GroupID: uuid.New(), ActorID: uuid.New(), ListID: uuid.New(),
			ActorName: "Mina", ListName: "Groceries", LastItemName: "Bread",
			GroupName: "Flatmates", ItemCount: 4,
			ItemNames: []string{"Milk", "Eggs", "Bread"}, UpdatedAt: time.Now(),
		}}}
		dispatcher := &capturedDispatch{}
		job := &ListNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}

		job.RunAt(middayUTC)

		assert.Equal(t, "Mina added 4 items to Groceries in Flatmates: Milk, Eggs, Bread, …", dispatcher.body)
		require.NotNil(t, dispatcher.payload.Copy)
		assert.Equal(t, "Milk, Eggs, Bread, …", dispatcher.payload.Copy.Params["item_names"])
	})

	t.Run("keeps a claimed batch when dispatch fails", func(t *testing.T) {
		repo := &fakeListDigestRepo{batches: []listNotificationBatch{{
			ID: uuid.New(), GroupID: uuid.New(), ActorID: uuid.New(), ListID: uuid.New(),
			ActorName: "Mina", ListName: "Groceries", LastItemName: "Milk",
			GroupName: "Flatmates", ItemCount: 1, UpdatedAt: time.Now(),
		}}}
		dispatcher := &capturedDispatch{err: errors.New("delivery failed")}
		job := &ListNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}

		job.RunAt(middayUTC)

		require.Empty(t, repo.deleted)
		assert.Equal(t, "Mina added Milk to Groceries in Flatmates.", dispatcher.body)
	})
}

var middayUTC = time.Date(2027, time.March, 3, 12, 0, 0, 0, time.UTC)

// Sam's late-evening shop reaches the household at 07:00, as one digest.
func TestListNotificationDigest_WaitsOutTheNight(t *testing.T) {
	batchID := uuid.New()
	repo := &fakeListDigestRepo{batches: []listNotificationBatch{{
		ID: batchID, GroupID: uuid.New(), ActorID: uuid.New(), ListID: uuid.New(),
		ActorName: "Sam", ListName: "Groceries", LastItemName: "Milk",
		GroupName: "Flat", ItemCount: 3, UpdatedAt: time.Now(), TimeZone: "Europe/Berlin",
	}}}
	dispatcher := &capturedDispatch{}
	job := &ListNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}
	berlin, _ := time.LoadLocation("Europe/Berlin")

	job.RunAt(time.Date(2027, time.March, 3, 23, 15, 0, 0, berlin))

	assert.Empty(t, dispatcher.nType, "nothing pushed at 23:15")
	assert.Empty(t, repo.deleted)
	assert.True(t, repo.deferred[batchID].Equal(time.Date(2027, time.March, 4, 7, 0, 0, 0, berlin)))
}

// In a house of 40, Sam's and Lea's sittings on Groceries in the same few
// minutes reach the people who follow the list as one digest, and nobody
// else (plans/067, D-59).
func TestListNotificationDigest_BigHouseTellsFollowersOnce(t *testing.T) {
	group, list := uuid.New(), uuid.New()
	sam, lea, ana, ben := uuid.New(), uuid.New(), uuid.New(), uuid.New()
	batch := func(actor uuid.UUID, name string, items ...string) listNotificationBatch {
		return listNotificationBatch{ID: uuid.New(), GroupID: group, ActorID: actor, ListID: list,
			ActorName: name, ListName: "Groceries", GroupName: "Hall", LastItemName: items[len(items)-1],
			ItemCount: len(items), ItemNames: items, MemberCount: 40, UpdatedAt: time.Now()}
	}
	first, second := batch(sam, "Sam", "Milk", "Eggs"), batch(lea, "Lea", "Rice")
	repo := &fakeListDigestRepo{batches: []listNotificationBatch{first, second}, followers: []uuid.UUID{sam, lea, ana, ben}}
	dispatcher := &capturedDispatch{}
	job := &ListNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}

	job.RunAt(middayUTC)

	require.Len(t, dispatcher.calls, 3)
	assert.Equal(t, dispatchedTo{[]uuid.UUID{ana, ben}, "Sam and 1 other added 3 items to Groceries in Hall: Milk, Eggs, Rice"}, dispatcher.calls[0],
		"the followers who did not add hear of both, once")
	// Sam and Lea each hear of the other's additions only.
	assert.ElementsMatch(t, []dispatchedTo{
		{[]uuid.UUID{sam}, "Lea added Rice to Groceries in Hall."},
		{[]uuid.UUID{lea}, "Sam added 2 items to Groceries in Hall: Milk, Eggs"},
	}, dispatcher.calls[1:])
	assert.ElementsMatch(t, []uuid.UUID{first.ID, second.ID}, repo.deleted)
	assert.True(t, repo.sent[list].Equal(middayUTC))
}

// A big house's list waits an hour between digests: what comes in meanwhile
// goes out together when the hour is up.
func TestListNotificationDigest_BigHouseWaitsAnHourPerList(t *testing.T) {
	sentAt := middayUTC.Add(-20 * time.Minute)
	b := listNotificationBatch{ID: uuid.New(), GroupID: uuid.New(), ActorID: uuid.New(), ListID: uuid.New(),
		ActorName: "Sam", ListName: "Groceries", LastItemName: "Milk", ItemCount: 1,
		MemberCount: 40, DigestSentAt: &sentAt, UpdatedAt: time.Now()}
	repo := &fakeListDigestRepo{batches: []listNotificationBatch{b}, followers: []uuid.UUID{uuid.New()}}
	dispatcher := &capturedDispatch{}
	job := &ListNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}

	job.RunAt(middayUTC)

	assert.Empty(t, dispatcher.nType)
	assert.Empty(t, repo.deleted)
	assert.True(t, repo.deferred[b.ID].Equal(sentAt.Add(time.Hour)))
}

// A house of eight keeps telling everyone, as before.
func TestListNotificationDigest_SmallHouseTellsEveryone(t *testing.T) {
	repo := &fakeListDigestRepo{batches: []listNotificationBatch{{
		ID: uuid.New(), GroupID: uuid.New(), ActorID: uuid.New(), ListID: uuid.New(),
		ActorName: "Mina", ListName: "Groceries", LastItemName: "Milk", GroupName: "Flat",
		ItemCount: 1, MemberCount: 8, UpdatedAt: time.Now(),
	}}}
	dispatcher := &capturedDispatch{}
	job := &ListNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}

	job.RunAt(middayUTC)

	assert.Nil(t, dispatcher.users, "the whole household, through DispatchToGroup")
	assert.Equal(t, "Mina added Milk to Groceries in Flat.", dispatcher.body)
}

// Someone who opened the list after the last thing was added has read it
// there: the digest is for the others.
func TestListNotificationDigest_LeavesOutWhoSawTheList(t *testing.T) {
	added := middayUTC.Add(-10 * time.Minute)
	saw, before, never := uuid.New(), uuid.New(), uuid.New()
	opened := map[uuid.UUID]time.Time{saw: added.Add(time.Minute), before: added.Add(-time.Hour)}
	batch := func(members int) listNotificationBatch {
		return listNotificationBatch{
			ID: uuid.New(), GroupID: uuid.New(), ActorID: uuid.New(), ListID: uuid.New(), ActorName: "Mina",
			ListName: "Groceries", LastItemName: "Milk", ItemCount: 1, UpdatedAt: added, MemberCount: members, TimeZone: "UTC",
		}
	}

	heard := []uuid.UUID{never}

	small := &capturedDispatch{}
	(&ListNotificationDigest{repo: &fakeListDigestRepo{batches: []listNotificationBatch{batch(4)}, opened: opened, heard: heard}, dispatcher: small, log: logger.New("test")}).RunAt(middayUTC)
	assert.Equal(t, []uuid.UUID{saw}, small.payload.Except)
	assert.Equal(t, heard, small.payload.Quiet)

	big := &capturedDispatch{}
	(&ListNotificationDigest{repo: &fakeListDigestRepo{batches: []listNotificationBatch{batch(20)}, opened: opened, heard: heard, followers: []uuid.UUID{saw, before, never}}, dispatcher: big, log: logger.New("test")}).RunAt(middayUTC)
	assert.Equal(t, []uuid.UUID{before, never}, big.users)
	assert.Equal(t, heard, big.payload.Quiet)
}
