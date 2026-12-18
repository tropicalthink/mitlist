package handlers

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/jackc/pgerrcode"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

func execSQL(t *testing.T, sql string, args ...any) {
	t.Helper()
	_, err := testDB.Exec(context.Background(), sql, args...)
	require.NoError(t, err)
}

// guestStartHousehold is a household its owner runs, with a list made long
// ago, the newest open one and a newer archived one.
func guestStartHousehold(t *testing.T) (owner *models.User, groupID, groceries uuid.UUID) {
	t.Helper()
	owner = createTestUser(t, "guest-start-owner-"+uuid.NewString()[:8]+"@example.com", "Password123!")
	groupID = uuid.New()
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), &models.Group{
		ID: groupID, Name: "Flat 3B", Currency: "EUR", CreatedBy: owner.ID,
		CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC(),
	}))
	addTestMembership(t, groupID, owner.ID, "admin")
	groceries = uuid.New()
	execSQL(t, `INSERT INTO lists (id, group_id, name, type, created_at) VALUES ($1, $2, 'Hardware', 'todo', now() - INTERVAL '3 days')`, uuid.New(), groupID)
	execSQL(t, `INSERT INTO lists (id, group_id, name, type, created_at) VALUES ($1, $2, 'Groceries', 'shopping', now() - INTERVAL '1 day')`, groceries, groupID)
	execSQL(t, `INSERT INTO lists (id, group_id, name, type, created_at, archived_at) VALUES ($1, $2, 'Party', 'shopping', now(), now())`, uuid.New(), groupID)
	return owner, groupID, groceries
}

func mintInvite(t *testing.T, groups chi.Router, groupID uuid.UUID, token string) models.GroupInvite {
	t.Helper()
	rec := execRequest(t, groups, "POST", "/api/v1/groups/"+groupID.String()+"/members", map[string]any{"role": "member"}, token)
	requireStatus(t, rec, http.StatusCreated)
	var invite models.GroupInvite
	parseJSONResponse(t, rec, &invite)
	return invite
}

// D-79: an invite answers a spoken code too; someone with only that code,
// on a server that lets new people in only by invite, becomes a guest with
// the name they typed, joins, and is told which list to open.
func TestGuestStart_NamedGuestJoinsBySpokenCode(t *testing.T) {
	clearTables(t)
	owner, groupID, groceries := guestStartHousehold(t)
	groups, gh := newGroupRouter(t)
	public := chi.NewRouter()
	public.Route("/api/v1", gh.RegisterPublicRoutes)
	middleware.ResetLimit("ratelimit:invite-preview:ip:192.0.2.1")

	invite := mintInvite(t, groups, groupID, generateTestToken(owner.ID))
	require.NotNil(t, invite.SpokenCode)
	spoken := *invite.SpokenCode
	assert.Len(t, spoken, 4)
	assert.True(t, services.IsSpokenInviteCode(spoken), spoken)
	require.NotNil(t, invite.SpokenExpiresAt)
	assert.WithinDuration(t, time.Now().Add(48*time.Hour), *invite.SpokenExpiresAt, time.Minute)
	assert.Greater(t, len(invite.Code), 10, "the long code is still there")

	lower := strings.ToLower(spoken)
	rec := execRequest(t, public, "GET", "/api/v1/invites/"+lower+"/preview", nil, "")
	requireStatus(t, rec, http.StatusOK)
	var preview map[string]any
	parseJSONResponse(t, rec, &preview)
	assert.Equal(t, "Flat 3B", preview["household_name"])
	assert.Equal(t, "valid", preview["status"])

	cfg := *testCfg
	cfg.SignupMode = services.SignupInvite
	auth, _, _ := newAuthRouterWithConfig(t, &cfg)
	rec = execRequest(t, auth, "POST", "/api/v1/auth/guest", nil, "")
	requireStatus(t, rec, http.StatusForbidden)

	rec = execRequest(t, auth, "POST", "/api/v1/auth/guest?invite_code="+lower,
		map[string]any{"first_name": "Sam", "language": "fr", "time_zone": "Europe/Paris"}, "")
	requireStatus(t, rec, http.StatusCreated)
	var session map[string]any
	parseJSONResponse(t, rec, &session)
	user := session["user"].(map[string]any)
	assert.Equal(t, "Sam", user["first_name"])
	assert.Equal(t, true, user["has_name"])
	assert.Equal(t, true, user["is_guest"])
	assert.Equal(t, false, user["has_password"])
	assert.Equal(t, "fr", user["language"])
	guestID := uuid.MustParse(user["id"].(string))
	var zone string
	require.NoError(t, testDB.QueryRow(context.Background(), `SELECT time_zone FROM users WHERE id = $1`, guestID).Scan(&zone))
	assert.Equal(t, "Europe/Paris", zone)

	rec = execRequest(t, groups, "POST", "/api/v1/groups/join", map[string]any{"code": lower}, session["access_token"].(string))
	requireStatus(t, rec, http.StatusOK)
	var joined map[string]any
	parseJSONResponse(t, rec, &joined)
	assert.Equal(t, groupID.String(), joined["id"])
	assert.Equal(t, "Flat 3B", joined["name"])
	assert.Equal(t, groceries.String(), joined["open_list_id"], "the newest list that is not archived")

	var memberName string
	require.NoError(t, testDB.QueryRow(context.Background(), `
		SELECT u.first_name FROM group_memberships m JOIN users u ON u.id = m.user_id
		WHERE m.group_id = $1 AND m.user_id = $2 AND m.left_at IS NULL`, groupID, guestID).Scan(&memberName))
	assert.Equal(t, "Sam", memberName)
}

// A spoken code works 48 hours; after that it says so, while the invite's
// long code goes on working for its week.
func TestGuestStart_SpokenCodeEndsAfter48Hours(t *testing.T) {
	clearTables(t)
	owner, groupID, _ := guestStartHousehold(t)
	groups, _ := newGroupRouter(t)
	invite := mintInvite(t, groups, groupID, generateTestToken(owner.ID))
	execSQL(t, `UPDATE group_invites SET spoken_expires_at = now() - INTERVAL '1 minute' WHERE id = $1`, invite.ID)

	joiner := createTestUser(t, "spoken-late@example.com", "Password123!")
	token := generateTestToken(joiner.ID)
	rec := execRequest(t, groups, "GET", "/api/v1/groups/invites/"+*invite.SpokenCode, nil, token)
	requireStatus(t, rec, http.StatusOK)
	var preview map[string]any
	parseJSONResponse(t, rec, &preview)
	assert.Equal(t, "expired", preview["status"])

	rec = execRequest(t, groups, "POST", "/api/v1/groups/join", map[string]any{"code": *invite.SpokenCode}, token)
	requireStatus(t, rec, http.StatusBadRequest)

	rec = execRequest(t, groups, "POST", "/api/v1/groups/join", map[string]any{"code": invite.Code}, token)
	requireStatus(t, rec, http.StatusOK)
}

// Four characters are few: spoken codes that match nothing spend the
// sender's budget, and past it even the right code is refused (so a hit
// cannot be told from a miss). Long codes are never held back.
func TestGuestStart_SpokenCodeGuessingIsHeldBack(t *testing.T) {
	clearTables(t)
	owner, groupID, _ := guestStartHousehold(t)
	groups, gh := newGroupRouter(t)
	gh.service.SetInviteGuessGuard(services.NewInviteGuessGuard(newTestAuthRepo(), 3, 0))
	public := chi.NewRouter()
	public.Route("/api/v1", gh.RegisterPublicRoutes)
	middleware.ResetLimit("ratelimit:invite-preview:ip:192.0.2.1")
	t.Cleanup(func() { middleware.ResetLimit("ratelimit:invite-preview:ip:192.0.2.1") })

	invite := mintInvite(t, groups, groupID, generateTestToken(owner.ID))
	misses := 0
	for _, guess := range []string{"AAAA", "BBBB", "CCCC", "DDDD"} {
		if guess == *invite.SpokenCode || misses == 3 {
			continue
		}
		rec := execRequest(t, public, "GET", "/api/v1/invites/"+guess+"/preview", nil, "")
		requireStatus(t, rec, http.StatusNotFound)
		misses++
	}
	require.Equal(t, 3, misses)

	rec := execRequest(t, public, "GET", "/api/v1/invites/"+*invite.SpokenCode+"/preview", nil, "")
	requireStatus(t, rec, http.StatusTooManyRequests)
	assert.Equal(t, "rate_limited", parseErrorResponse(t, rec)["error"])

	joiner := createTestUser(t, "guesser@example.com", "Password123!")
	rec = execRequest(t, groups, "POST", "/api/v1/groups/join", map[string]any{"code": *invite.SpokenCode}, generateTestToken(joiner.ID))
	requireStatus(t, rec, http.StatusTooManyRequests)

	rec = execRequest(t, public, "GET", "/api/v1/invites/"+invite.Code+"/preview", nil, "")
	requireStatus(t, rec, http.StatusOK)
}

// GUEST_START_ENABLED off: a guest still comes in through a working invite,
// but not on their own, and a made-up code does not count.
func TestGuestStart_OffNeedsAWorkingInvite(t *testing.T) {
	clearTables(t)
	owner, groupID, _ := guestStartHousehold(t)
	groups, _ := newGroupRouter(t)
	invite := mintInvite(t, groups, groupID, generateTestToken(owner.ID))

	cfg := *testCfg
	cfg.GuestStartEnabled = false
	cfg.SignupMode = services.SignupOpen // as the server sets it: a policy that reads invites
	auth, _, _ := newAuthRouterWithConfig(t, &cfg)

	rec := execRequest(t, auth, "POST", "/api/v1/auth/guest", nil, "")
	requireStatus(t, rec, http.StatusForbidden)
	rec = execRequest(t, auth, "POST", "/api/v1/auth/guest?invite_code=NOT-A-REAL-CODE", nil, "")
	requireStatus(t, rec, http.StatusForbidden)
	rec = execRequest(t, auth, "POST", "/api/v1/auth/guest?invite_code="+strings.ToLower(invite.Code), nil, "")
	requireStatus(t, rec, http.StatusCreated)
}

// An app that sends no body (older apps, or a person who gave no name) gets a
// guest with a placeholder name every screen can show, and has_name false so
// the app asks before housemates see it. Naming themselves later fixes it.
func TestGuestStart_NamelessGuest(t *testing.T) {
	clearTables(t)
	auth, _ := newAuthRouter(t)

	req := buildRequest(t, "POST", "/api/v1/auth/guest", nil, "")
	req.Header.Set("Accept-Language", "de-DE,de;q=0.9,en;q=0.5")
	rec := httptest.NewRecorder()
	auth.ServeHTTP(rec, req)
	requireStatus(t, rec, http.StatusCreated)
	var session map[string]any
	parseJSONResponse(t, rec, &session)
	user := session["user"].(map[string]any)
	assert.Equal(t, false, user["has_name"])
	assert.True(t, models.IsPlaceholderGuestName(user["first_name"].(string), user["last_name"].(string)))
	assert.Equal(t, "de", user["language"], "the request's language stands in for a body")
	token := session["access_token"].(string)

	rec = execRequest(t, auth, "PATCH", "/api/v1/auth/me", map[string]any{"first_name": "Robin"}, token)
	requireStatus(t, rec, http.StatusOK)
	rec = execRequest(t, auth, "GET", "/api/v1/auth/me", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var me map[string]any
	parseJSONResponse(t, rec, &me)
	assert.Equal(t, true, me["has_name"])
	assert.Equal(t, true, me["is_guest"])

	rec = execRequest(t, auth, "POST", "/api/v1/auth/guest", map[string]any{"first_name": strings.Repeat("x", 300)}, "")
	requireStatus(t, rec, http.StatusBadRequest)
}

// A spoken code is unique among the codes that still work; one dead for a
// week is handed out again.
func TestGroupRepository_SpokenCodesAreUniqueAmongLiveCodes(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	owner, groupID, _ := guestStartHousehold(t)
	repo := newTestGroupRepo()
	mk := func(expires time.Time) *models.GroupInvite {
		code := "Q" + strings.ToUpper(strings.ReplaceAll(uuid.NewString(), "-", ""))
		spoken := "QQQQ"
		inviter := owner.ID
		spokenEnd := expires
		return &models.GroupInvite{GroupID: groupID, Code: code, ExpiresAt: expires, CreatedBy: &inviter, SpokenCode: &spoken, SpokenExpiresAt: &spokenEnd}
	}
	first := mk(time.Now().Add(48 * time.Hour))
	require.NoError(t, repo.CreateInvite(ctx, first))

	err := repo.CreateInvite(ctx, mk(time.Now().Add(48*time.Hour)))
	var pgErr *pgconn.PgError
	require.True(t, errors.As(err, &pgErr) && pgErr.Code == pgerrcode.UniqueViolation, "a live code is not handed out twice: %v", err)

	found, err := repo.GetInviteByCode(ctx, "QQQQ")
	require.NoError(t, err)
	assert.Equal(t, first.ID, found.ID)

	// Dead two days: still answers (as expired), still not reused.
	execSQL(t, `UPDATE group_invites SET spoken_expires_at = now() - INTERVAL '2 days' WHERE id = $1`, first.ID)
	require.Error(t, repo.CreateInvite(ctx, mk(time.Now().Add(48*time.Hour))))
	found, err = repo.GetInviteByCode(ctx, "QQQQ")
	require.NoError(t, err)
	assert.True(t, found.ExpiresAt.Before(time.Now()), "found by its spoken code, the invite ends with it")

	// Dead eight days: let go.
	execSQL(t, `UPDATE group_invites SET spoken_expires_at = now() - INTERVAL '8 days' WHERE id = $1`, first.ID)
	second := mk(time.Now().Add(48 * time.Hour))
	require.NoError(t, repo.CreateInvite(ctx, second))
	found, err = repo.GetInviteByCode(ctx, "QQQQ")
	require.NoError(t, err)
	assert.Equal(t, second.ID, found.ID)
	found, err = repo.GetInviteByCode(ctx, first.Code)
	require.NoError(t, err, "the old invite's long code still resolves")
	assert.Nil(t, found.SpokenCode)
}

// Guests who never save their account: the cleanup locks one after 30 days
// away and retires it 180 days later, and neither step takes anything from
// a household. Where the locked guest was the only admin of a household
// others use, its longest-standing active member runs it from then on.
func TestGuestCleanup_KeepsHouseholdsAndWhatIsInThem(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	guest := uuid.New()
	solo := uuid.New()
	for _, id := range []uuid.UUID{guest, solo} {
		execSQL(t, `INSERT INTO users (id, email, password_hash, first_name, last_name, is_active, is_verified, is_guest, guest_last_seen_at, created_at, updated_at)
			VALUES ($1, $2, '', 'Happy Otter', '', true, true, true, now() - INTERVAL '40 days', now() - INTERVAL '60 days', now())`, id, "guest_"+id.String()+"@mitlist.local")
	}
	housemate := createTestUser(t, "housemate@example.com", "Password123!")
	shared, alone := uuid.New(), uuid.New()
	for _, g := range []struct{ id, by uuid.UUID }{{shared, guest}, {alone, solo}} {
		execSQL(t, `INSERT INTO groups (id, name, currency, created_by) VALUES ($1, 'Home', 'EUR', $2)`, g.id, g.by)
	}
	execSQL(t, `INSERT INTO group_memberships (id, group_id, user_id, role, joined_at) VALUES ($1, $2, $3, 'admin', now() - INTERVAL '50 days')`, uuid.New(), shared, guest)
	execSQL(t, `INSERT INTO group_memberships (id, group_id, user_id, role, joined_at) VALUES ($1, $2, $3, 'member', now() - INTERVAL '45 days')`, uuid.New(), shared, housemate.ID)
	execSQL(t, `INSERT INTO group_memberships (id, group_id, user_id, role, joined_at) VALUES ($1, $2, $3, 'admin', now() - INTERVAL '50 days')`, uuid.New(), alone, solo)
	sharedList, aloneList := uuid.New(), uuid.New()
	execSQL(t, `INSERT INTO lists (id, group_id, name, type) VALUES ($1, $2, 'Groceries', 'shopping')`, sharedList, shared)
	execSQL(t, `INSERT INTO lists (id, group_id, name, type) VALUES ($1, $2, 'Groceries', 'shopping')`, aloneList, alone)
	execSQL(t, `INSERT INTO list_items (list_id, name, added_by) VALUES ($1, 'Milk', $2), ($1, 'Bread', $3)`, sharedList, guest, housemate.ID)
	execSQL(t, `INSERT INTO list_items (list_id, name, added_by) VALUES ($1, 'Eggs', $2)`, aloneList, solo)

	count := func(sql string, args ...any) int {
		t.Helper()
		var n int
		require.NoError(t, testDB.QueryRow(ctx, sql, args...).Scan(&n))
		return n
	}
	role := func(group, user uuid.UUID) string {
		t.Helper()
		var r string
		require.NoError(t, testDB.QueryRow(ctx, `SELECT role FROM group_memberships WHERE group_id = $1 AND user_id = $2`, group, user).Scan(&r))
		return r
	}
	job := jobs.NewGuestCleanup(testDB, logger.New("test"))

	job.Run()
	assert.Equal(t, 2, count(`SELECT count(*) FROM users WHERE id = ANY($1) AND NOT is_active AND guest_locked_at IS NOT NULL`, []uuid.UUID{guest, solo}))
	assert.Equal(t, "admin", role(shared, housemate.ID), "the household others use keeps an active admin")
	assert.Equal(t, "admin", role(shared, guest), "the guest keeps their role while they may come back")
	assert.Equal(t, 3, count(`SELECT count(*) FROM list_items`))

	execSQL(t, `UPDATE users SET guest_locked_at = now() - INTERVAL '181 days' WHERE id = ANY($1)`, []uuid.UUID{guest, solo})
	job.Run()
	assert.Equal(t, 2, count(`SELECT count(*) FROM users WHERE id = ANY($1) AND deleted_at IS NOT NULL`, []uuid.UUID{guest, solo}))
	assert.Equal(t, 2, count(`SELECT count(*) FROM groups WHERE id = ANY($1)`, []uuid.UUID{shared, alone}), "no household is deleted")
	assert.Equal(t, 2, count(`SELECT count(*) FROM lists WHERE id = ANY($1)`, []uuid.UUID{sharedList, aloneList}))
	assert.Equal(t, 3, count(`SELECT count(*) FROM list_items`), "what the guest added stays")
	assert.Equal(t, 1, count(`SELECT count(*) FROM group_memberships WHERE group_id = $1 AND left_at IS NULL`, shared))
	assert.Equal(t, "admin", role(shared, housemate.ID))
}

// The household a cold start makes, "Home", is set up as any other: the
// currency and zone the app sends, and, when it sends no zone, the one the
// guest's device reported at the start.
func TestGuestStart_HomeFollowsTheDevice(t *testing.T) {
	clearTables(t)
	auth, _ := newAuthRouter(t)
	groups, _ := newGroupRouter(t)

	rec := execRequest(t, auth, "POST", "/api/v1/auth/guest", map[string]any{"language": "nl", "time_zone": "Europe/Amsterdam"}, "")
	requireStatus(t, rec, http.StatusCreated)
	var session map[string]any
	parseJSONResponse(t, rec, &session)
	token := session["access_token"].(string)

	rec = execRequest(t, groups, "POST", "/api/v1/groups", map[string]any{"name": "Home", "currency": "EUR"}, token)
	requireStatus(t, rec, http.StatusCreated)
	var home map[string]any
	parseJSONResponse(t, rec, &home)
	rec = execRequest(t, groups, "GET", "/api/v1/groups/"+home["id"].(string), nil, token)
	requireStatus(t, rec, http.StatusOK)
	parseJSONResponse(t, rec, &home)
	assert.Equal(t, "EUR", home["currency"])
	assert.Equal(t, "Europe/Amsterdam", home["time_zone"])

	rec = execRequest(t, groups, "POST", "/api/v1/groups", map[string]any{"name": "Home", "currency": "GBP", "time_zone": "Europe/London"}, token)
	requireStatus(t, rec, http.StatusCreated)
	parseJSONResponse(t, rec, &home)
	assert.Equal(t, "Europe/London", home["time_zone"])
	assert.Equal(t, "GBP", home["currency"])
}
