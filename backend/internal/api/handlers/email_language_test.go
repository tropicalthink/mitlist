package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// lockedMailbox records mail sent from background goroutines, as
// notification emails are.
type lockedMailbox struct {
	mu       sync.Mutex
	messages []capturedMail
}

func (m *lockedMailbox) SendHTML(to, subject, html, text string) error {
	return m.Send(to, subject, text, false)
}

func (m *lockedMailbox) Send(to, subject, body string, isHTML bool) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.messages = append(m.messages, capturedMail{to: to, subject: subject, body: body})
	return nil
}

func (m *lockedMailbox) sent() []capturedMail {
	m.mu.Lock()
	defer m.mu.Unlock()
	return append([]capturedMail(nil), m.messages...)
}

func setUserLanguage(t *testing.T, userID uuid.UUID, language string) {
	t.Helper()
	_, err := testDB.Exec(context.Background(), `UPDATE users SET language = $1 WHERE id = $2`, language, userID)
	require.NoError(t, err)
}

// A housemate whose app is in German gets the chore reminder email in
// German, as their phone shows it; before, every notification email was the
// English text the server wrote.
func TestNotificationEmail_WrittenInRecipientsLanguage(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	router, _ := newGroupRouter(t)
	owner := createTestUser(t, "email-lang-owner@example.com", "Password123!")
	member := createTestUser(t, "email-lang-member@example.com", "Password123!")
	gid := createGroupViaAPI(t, router, generateTestToken(owner.ID), "Sprach WG")
	addTestMembership(t, gid, member.ID, "member")
	setUserLanguage(t, member.ID, "de")
	pref := models.DefaultNotificationPreference(member.ID, gid)
	pref.EmailEnabled = true
	require.NoError(t, newTestNotificationRepo().UpsertPreference(ctx, pref))

	mail := &lockedMailbox{}
	notif := services.NewNotificationServiceWithMail(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), nil, mail)
	require.NoError(t, notif.DispatchToUsers(ctx, []uuid.UUID{member.ID}, gid, models.NotificationTypeChoreDue,
		"Chore due soon", "Dishes is due soon", models.NotificationPayload{
			Copy: models.NewNotificationCopy(models.NotificationTemplateChoreDueSoon, map[string]string{"chore_name": "Abwasch"}),
		}))

	require.Eventually(t, func() bool { return len(mail.sent()) == 1 }, 5*time.Second, 20*time.Millisecond)
	got := mail.sent()[0]
	assert.Equal(t, member.Email, got.to)
	assert.Equal(t, "Aufgabe bald fällig", got.subject)
	assert.Equal(t, "Abwasch ist bald fällig", got.body)
}

// A password reset for an account whose app is in French arrives in French.
func TestAuth_PasswordResetEmailInAccountLanguage(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)
	user := createTestUser(t, "reset-fr@example.com", "OldPassword123!")
	setUserLanguage(t, user.ID, "fr")

	rec := execRequest(t, router, "POST", "/api/v1/auth/password-reset",
		map[string]any{"email": "reset-fr@example.com"}, "")
	requireStatus(t, rec, http.StatusAccepted)

	require.NotEmpty(t, ms.messages)
	assert.Equal(t, "Réinitialise ton mot de passe mitlist", ms.messages[len(ms.messages)-1].subject)
}

// Someone signing up from an app in German gets the verification email in
// German: the account has no stored language yet, so the request's
// Accept-Language decides.
func TestAuth_RegisterEmailInRequestLanguage(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)

	req := buildRequest(t, "POST", "/api/v1/auth/register",
		map[string]any{"email": "neu@example.com", "password": "Password123!", "first_name": "Neu"}, "")
	req.Header.Set("Accept-Language", "de-DE,de;q=0.9,en;q=0.8")
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	requireStatus(t, rec, http.StatusAccepted)

	require.NotEmpty(t, ms.messages)
	assert.Equal(t, "Bestätige dein mitlist-Konto", ms.messages[len(ms.messages)-1].subject)
}
