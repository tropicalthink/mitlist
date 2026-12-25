package services

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
)

// A guest starting cold (D-79) brings the name they typed, the app's
// language and the device's zone; the account keeps all three.
func TestGuestService_CreateGuestForIdentity_KeepsWhatThePersonBrought(t *testing.T) {
	ctx := context.Background()
	userRepo := new(mocks.MockUserRepo)
	authRepo := new(mocks.MockAuthRepo)
	jwtSvc := new(mocks.MockJWTService)
	svc := NewGuestServiceWithAuth(userRepo, jwtSvc, nil, authRepo, nil)

	authRepo.On("ReserveLoginAttempt", ctx, mock.Anything, mock.Anything, mock.Anything).Return(true, nil)
	userRepo.On("Create", ctx, mock.MatchedBy(func(u *models.User) bool { return u.FirstName == "Sam" && u.IsGuest })).Return(nil)
	userRepo.On("SetLanguage", ctx, mock.Anything, mock.MatchedBy(func(l *string) bool { return l != nil && *l == "de" })).Return(nil)
	userRepo.On("SetTimeZone", ctx, mock.Anything, "Europe/Berlin").Return(nil)
	jwtSvc.On("GenerateTokenPair", mock.Anything, []string{"guest"}).Return("access", "refresh", nil)

	user, _, _, err := svc.CreateGuestForIdentity(ctx, "203.0.113.5", "", "", GuestProfile{FirstName: "  Sam ", Language: "de", TimeZone: "Europe/Berlin"})
	require.NoError(t, err)
	assert.Equal(t, "Sam", user.FirstName)
	assert.True(t, user.HasOwnName())
	require.NotNil(t, user.Language)
	assert.Equal(t, "de", *user.Language)
	userRepo.AssertExpectations(t)
}

// Without a name a guest gets a placeholder every screen can show, and the
// app is told it is not the person's own (has_name false). A language or
// zone the server cannot read is dropped, not refused.
func TestGuestService_CreateGuestForIdentity_NamelessGuest(t *testing.T) {
	ctx := context.Background()
	userRepo := new(mocks.MockUserRepo)
	jwtSvc := new(mocks.MockJWTService)
	svc := NewGuestService(userRepo, jwtSvc, nil)

	userRepo.On("Create", ctx, mock.AnythingOfType("*models.User")).Return(nil)
	jwtSvc.On("GenerateTokenPair", mock.Anything, mock.Anything).Return("access", "refresh", nil)

	user, _, _, err := svc.CreateGuestForIdentity(ctx, "203.0.113.5", "", "", GuestProfile{Language: "klingon", TimeZone: "Mars/Olympus"})
	require.NoError(t, err)
	assert.True(t, models.IsPlaceholderGuestName(user.FirstName, user.LastName), "placeholder %q", user.FirstName)
	assert.False(t, user.HasOwnName())
	assert.Nil(t, user.Language)
	userRepo.AssertNotCalled(t, "SetLanguage", mock.Anything, mock.Anything, mock.Anything)
	userRepo.AssertNotCalled(t, "SetTimeZone", mock.Anything, mock.Anything, mock.Anything)

	raw, err := user.MarshalJSON()
	require.NoError(t, err)
	assert.Contains(t, string(raw), `"has_name":false`)
}

func TestGuestService_CreateGuestForIdentity_RefusesAnOverlongName(t *testing.T) {
	svc := NewGuestService(new(mocks.MockUserRepo), nil, nil)
	_, _, _, err := svc.CreateGuestForIdentity(context.Background(), "203.0.113.5", "", "",
		GuestProfile{FirstName: strings.Repeat("x", 500)})
	var ve *api.ValidationError
	require.ErrorAs(t, err, &ve)
	assert.Equal(t, "first_name", ve.Field)
}

// The hourly per-IP and daily per-install budgets come on top of the fixed
// ones; the install id header counts only when it is a UUID.
func TestGuestService_CreateGuestForIdentity_HourlyAndDeviceBudgets(t *testing.T) {
	ctx := context.Background()
	device := uuid.NewString()

	t.Run("a spent device budget refuses", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		svc := NewGuestServiceWithAuth(userRepo, nil, nil, authRepo, nil)
		svc.SetLimits(GuestLimits{PerIPHour: 10, PerDeviceDay: 5})
		authRepo.On("ReserveLoginAttempt", ctx, guestQuotaKey("device", device), 5, 24*time.Hour).Return(false, nil)

		_, _, _, err := svc.CreateGuestForIdentity(ctx, "203.0.113.5", "", device, GuestProfile{})
		require.ErrorIs(t, err, ErrGuestCreationLimit)
		userRepo.AssertNotCalled(t, "Create", mock.Anything, mock.Anything)
	})

	t.Run("a spent hourly IP budget refuses", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		svc := NewGuestServiceWithAuth(userRepo, nil, nil, authRepo, nil)
		svc.SetLimits(GuestLimits{PerIPHour: 10, PerDeviceDay: 5})
		// Not a UUID: no device budget is asked for at all.
		authRepo.On("ReserveLoginAttempt", ctx, guestQuotaKey("ip-hour", "203.0.113.5"), 10, time.Hour).Return(false, nil)

		_, _, _, err := svc.CreateGuestForIdentity(ctx, "203.0.113.5", "", "not-a-uuid", GuestProfile{})
		require.ErrorIs(t, err, ErrGuestCreationLimit)
		authRepo.AssertNumberOfCalls(t, "ReserveLoginAttempt", 1)
	})
}

// countingLimits counts in memory, as auth_login_limits does in Postgres.
type countingLimits struct {
	*mocks.MockAuthRepo
	counts map[string]int
}

func (c *countingLimits) ReserveLoginAttempt(_ context.Context, id string, limit int, _ time.Duration) (bool, error) {
	c.counts[id]++
	return c.counts[id] <= limit, nil
}

func (c *countingLimits) ReserveLoginAttempts(ctx context.Context, limits ...repositories.LoginLimit) (bool, error) {
	for _, l := range limits {
		if allowed, _ := c.ReserveLoginAttempt(ctx, l.Identifier, l.Limit, l.Window); !allowed {
			return false, nil
		}
	}
	return true, nil
}

// Phones behind one carrier address (carrier-grade NAT) each start a guest:
// the per-install budget holds them, so the address's hourly limit for them
// is looser than for requests without an install id, which still stop at
// the strict one. Install ids are made by the client, so rotating them still
// meets a ceiling.
func TestGuestService_CreateGuestForIdentity_SharedAddress(t *testing.T) {
	ctx := context.Background()
	userRepo := new(mocks.MockUserRepo)
	jwtSvc := new(mocks.MockJWTService)
	limits := &countingLimits{MockAuthRepo: new(mocks.MockAuthRepo), counts: map[string]int{}}
	svc := NewGuestServiceWithAuth(userRepo, jwtSvc, nil, limits, nil)
	svc.SetLimits(GuestLimits{PerIPHour: 10, PerDeviceDay: 5, PerIPHourWithInstall: 50})
	userRepo.On("Create", ctx, mock.AnythingOfType("*models.User")).Return(nil)
	jwtSvc.On("GenerateTokenPair", mock.Anything, mock.Anything).Return("access", "refresh", nil)
	const carrier = "198.51.100.7"

	for i := range 30 {
		_, _, _, err := svc.CreateGuestForIdentity(ctx, carrier, "", uuid.NewString(), GuestProfile{})
		require.NoError(t, err, "phone %d", i+1)
	}
	_, _, _, err := svc.CreateGuestForIdentity(ctx, carrier, "", "", GuestProfile{})
	require.ErrorIs(t, err, ErrGuestCreationLimit, "without an install id the strict limit holds")

	for range 19 {
		_, _, _, err := svc.CreateGuestForIdentity(ctx, carrier, "", uuid.NewString(), GuestProfile{})
		require.NoError(t, err)
	}
	_, _, _, err = svc.CreateGuestForIdentity(ctx, carrier, "", uuid.NewString(), GuestProfile{})
	require.ErrorIs(t, err, ErrGuestCreationLimit, "fresh install ids still meet the address's ceiling")

	// Another address is not touched, and the strict limits still apply
	// to it without an install id.
	for range 10 {
		_, _, _, err := svc.CreateGuestForIdentity(ctx, "203.0.113.9", "", "", GuestProfile{})
		require.NoError(t, err)
	}
	_, _, _, err = svc.CreateGuestForIdentity(ctx, "203.0.113.9", "", "", GuestProfile{})
	require.ErrorIs(t, err, ErrGuestCreationLimit)
}

// The day's ceiling of an address holds requests with an install id too,
// with the hourly one turned off.
func TestGuestService_CreateGuestForIdentity_SharedAddressDailyCeiling(t *testing.T) {
	ctx := context.Background()
	userRepo := new(mocks.MockUserRepo)
	jwtSvc := new(mocks.MockJWTService)
	limits := &countingLimits{MockAuthRepo: new(mocks.MockAuthRepo), counts: map[string]int{}}
	svc := NewGuestServiceWithAuth(userRepo, jwtSvc, nil, limits, nil)
	svc.SetLimits(GuestLimits{PerIPHour: 10, PerDeviceDay: 5})
	userRepo.On("Create", ctx, mock.AnythingOfType("*models.User")).Return(nil)
	jwtSvc.On("GenerateTokenPair", mock.Anything, mock.Anything).Return("access", "refresh", nil)

	for range guestIPDayLimitWithInstall {
		_, _, _, err := svc.CreateGuestForIdentity(ctx, "198.51.100.7", "", uuid.NewString(), GuestProfile{})
		require.NoError(t, err)
	}
	_, _, _, err := svc.CreateGuestForIdentity(ctx, "198.51.100.7", "", uuid.NewString(), GuestProfile{})
	require.ErrorIs(t, err, ErrGuestCreationLimit)
}

// With the per-install budget off, an install id is no reason to loosen
// the address's limits.
func TestGuestService_CreateGuestForIdentity_NoDeviceBudgetNoLooserAddress(t *testing.T) {
	ctx := context.Background()
	userRepo := new(mocks.MockUserRepo)
	jwtSvc := new(mocks.MockJWTService)
	limits := &countingLimits{MockAuthRepo: new(mocks.MockAuthRepo), counts: map[string]int{}}
	svc := NewGuestServiceWithAuth(userRepo, jwtSvc, nil, limits, nil)
	svc.SetLimits(GuestLimits{PerIPHour: 10, PerIPHourWithInstall: 50})
	userRepo.On("Create", ctx, mock.AnythingOfType("*models.User")).Return(nil)
	jwtSvc.On("GenerateTokenPair", mock.Anything, mock.Anything).Return("access", "refresh", nil)

	for range 10 {
		_, _, _, err := svc.CreateGuestForIdentity(ctx, "198.51.100.7", "", uuid.NewString(), GuestProfile{})
		require.NoError(t, err)
	}
	_, _, _, err := svc.CreateGuestForIdentity(ctx, "198.51.100.7", "", uuid.NewString(), GuestProfile{})
	require.ErrorIs(t, err, ErrGuestCreationLimit)
}

func TestSpokenInviteCode_Shape(t *testing.T) {
	seen := map[string]bool{}
	for range 2000 {
		code, err := generateSpokenInviteCode()
		require.NoError(t, err)
		require.True(t, IsSpokenInviteCode(code), code)
		require.False(t, spokenCodeBlocklist[code], code)
		require.False(t, strings.ContainsAny(code, "IO01L"), code)
		seen[code] = true
	}
	assert.Greater(t, len(seen), 1900, "codes repeat far too often")

	assert.True(t, IsSpokenInviteCode(NormalizeInviteCode(" k7mq ")))
	assert.False(t, IsSpokenInviteCode("K7M"))
	assert.False(t, IsSpokenInviteCode("K7MO"), "O is not in the alphabet")
	assert.False(t, IsSpokenInviteCode("BRAVE-OTTER-ABCDEFGHJKMNP"))
}

// fakeGuessLimits counts in memory, as auth_login_limits does in Postgres.
type fakeGuessLimits struct{ counts map[string]int }

func (f *fakeGuessLimits) ReserveLoginAttempt(_ context.Context, id string, limit int, _ time.Duration) (bool, error) {
	f.counts[id]++
	return f.counts[id] <= limit, nil
}

func (f *fakeGuessLimits) AttemptsSpent(_ context.Context, id string, limit int, _ time.Duration) (bool, error) {
	return f.counts[id] >= limit, nil
}

type fakeInviteReader struct {
	byCode map[string]*models.GroupInvite
}

func (f fakeInviteReader) GetInviteByCode(_ context.Context, code string) (*models.GroupInvite, error) {
	if i, ok := f.byCode[code]; ok {
		return i, nil
	}
	return nil, pgx.ErrNoRows
}

// Misses of spoken codes spend the sender's budget; once it is spent even
// the right code is refused, so a hit cannot be told from a miss. Another
// address is untouched, long codes are never counted, and the server-wide
// budget stops everyone.
func TestInviteGuessGuard(t *testing.T) {
	invite := &models.GroupInvite{ID: uuid.New(), Code: "BRAVE-OTTER-ABCDEFGHJKMNP", ExpiresAt: time.Now().Add(time.Hour)}
	reader := fakeInviteReader{byCode: map[string]*models.GroupInvite{"K7MQ": invite, invite.Code: invite}}
	limits := &fakeGuessLimits{counts: map[string]int{}}
	guard := NewInviteGuessGuard(limits, 3, 5)
	attacker := WithClientIP(context.Background(), "198.51.100.7")
	other := WithClientIP(context.Background(), "198.51.100.8")

	for _, guess := range []string{"AAAA", "BBBB", "CCCC"} {
		_, err := lookupInvite(attacker, reader, guard, guess)
		require.ErrorIs(t, err, errNoSuchInvite)
	}
	_, err := lookupInvite(attacker, reader, guard, "k7mq")
	require.ErrorIs(t, err, api.ErrTooManyRequests)
	assert.Equal(t, 429, api.HTTPStatusForError(err))
	// Long codes and links are never held back.
	found, err := lookupInvite(attacker, reader, guard, strings.ToLower(invite.Code))
	require.NoError(t, err)
	assert.Equal(t, invite.ID, found.ID)

	found, err = lookupInvite(other, reader, guard, "k7mq")
	require.NoError(t, err, "another address still reads its code")
	assert.Equal(t, invite.ID, found.ID)

	// Two more misses from elsewhere spend the server's budget of 5.
	for _, guess := range []string{"DDDD", "EEEE"} {
		_, err := lookupInvite(other, reader, guard, guess)
		require.ErrorIs(t, err, errNoSuchInvite)
	}
	_, err = lookupInvite(WithClientIP(context.Background(), "203.0.113.9"), reader, guard, "K7MQ")
	require.ErrorIs(t, err, api.ErrTooManyRequests)

	// A nil guard holds nothing back.
	_, err = lookupInvite(attacker, reader, nil, "K7MQ")
	require.NoError(t, err)
}
