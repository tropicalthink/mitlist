package people

import (
	"context"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
)

// Action is something the back office may do to an account. There are no
// others: nothing here reads or changes what a household wrote.
type Action string

const (
	ResendCode Action = "resend_code"
	SignOut    Action = "sign_out"
	SwitchOff  Action = "switch_off"
	SwitchOn   Action = "switch_on"
	Delete     Action = "delete"
)

var actionBudgets = map[Action]budget{
	ResendCode: {"resend_code", 10, time.Hour},
	SignOut:    {"sign_out", 20, time.Hour},
	SwitchOff:  {"switch_off", 20, time.Hour},
	SwitchOn:   {"switch_on", 20, time.Hour},
	Delete:     {"delete", 10, day},
}

// can lists what may be done to somebody as they are now.
func (s *Service) can(p *Person) []Action {
	out := []Action{}
	if p.Waiting != nil && s.mail && p.State != "off" {
		out = append(out, ResendCode)
	}
	if p.Kind == KindWaiting {
		return out
	}
	// A guest signed out has no way back in: the session is all they have.
	if p.Kind == KindAccount && p.State == "on" {
		out = append(out, SignOut)
	}
	if p.State == "off" {
		out = append(out, SwitchOn)
	} else {
		out = append(out, SwitchOff)
	}
	return append(out, Delete)
}

// says is what will happen, in the words shown before it does.
func says(action Action, p *Person) []string {
	guest := p.Kind == KindGuest
	switch action {
	case ResendCode:
		return []string{"A new code goes to " + p.Waiting.Email + "; the one before stops working."}
	case SignOut:
		return []string{
			"They are signed out on every phone and browser, and have to sign in again.",
			"Nothing they made is lost.",
		}
	case SwitchOff:
		out := []string{"They cannot use mitlist, and get no mail or notifications, until you switch the account on again."}
		if guest {
			out = append(out, "They are a guest: their app keeps its way back in and works again once you switch them on.")
		} else {
			out = append(out, "They are signed out everywhere. Signing in says that the account is no longer active.")
		}
		if p.Home > 1 {
			out = append(out, "They stay in their households, and the people they live with notice nothing else.")
		}
		return out
	case SwitchOn:
		out := []string{"They can use mitlist again. Everything is as it was."}
		if !guest {
			out = append(out, "They have to sign in again; nobody tells them that they can.")
		}
		return out
	case Delete:
		out := []string{"This cannot be undone. It is what happens when they delete their account in the app."}
		var shared, alone int
		for _, n := range p.Homes {
			if n > 1 {
				shared++
			} else {
				alone++
			}
		}
		if shared > 0 {
			out = append(out, fmt.Sprintf("They leave %s. What they added there stays for the others, without their name.", households(shared, "shared household")))
		}
		if alone > 0 {
			out = append(out, fmt.Sprintf("Nobody is left in %s.", households(alone, "household")))
		}
		if p.Paying {
			out = append(out, "They pay for mitlist. A subscription bought on the web is cancelled; one from an app store goes on until they cancel it there.")
		}
		return out
	}
	return nil
}

func households(n int, what string) string {
	if n == 1 {
		return "one " + what
	}
	return fmt.Sprintf("%d %ss", n, what)
}

// Order asks for an action. Without Confirm it only answers what would
// happen, and the word that confirms it.
type Order struct {
	ID       uuid.UUID `json:"id"`
	Action   Action    `json:"action"`
	Why      string    `json:"why"`
	Confirm  string    `json:"confirm"`
	Language string    `json:"language"` // the mail's, for resend_code
}

// Answer is what would happen (Confirm set) or that it did (Done).
type Answer struct {
	Done    bool     `json:"done"`
	Confirm string   `json:"confirm,omitempty"`
	Says    []string `json:"says,omitempty"`
}

// Do carries out an action, the second time it is asked for.
func (s *Service) Do(ctx context.Context, o Order) (*Answer, error) {
	if _, ok := actionBudgets[o.Action]; !ok {
		return nil, &api.ValidationError{Field: "action", Message: "unknown action"}
	}
	if o.Language == "" {
		o.Language = "en"
	}
	if err := oneOf("language", o.Language, "en", "de", "fr", "es", "nl"); err != nil {
		return nil, err
	}
	p, err := s.person(ctx, o.ID)
	if err != nil {
		return nil, err
	}
	if !slices.Contains(p.Can, o.Action) {
		return nil, &api.ConflictError{Message: "that cannot be done to this person now", Reason: "not_now"}
	}
	asker := askerOf(ctx)
	if o.Confirm == "" {
		return &Answer{Confirm: s.confirmation(asker, o.Action, o.ID, s.now().Add(confirmFor).Unix()), Says: says(o.Action, p)}, nil
	}
	if !s.confirmed(asker, o.Action, o.ID, o.Confirm) {
		return nil, &api.ConflictError{Message: "the confirmation is too old or for something else; ask again", Reason: "confirm_again"}
	}
	why, err := cleanWhy(o.Why)
	if err != nil {
		return nil, err
	}
	if err := s.spend(ctx, actionBudgets[o.Action], asker); err != nil {
		return nil, err
	}

	// Written down before it is done: what cannot be written is not done.
	line, err := s.note(ctx, string(o.Action), &o.ID, why, "started")
	if err != nil {
		return nil, err
	}
	done := s.do(ctx, o, p)
	outcome := "done"
	if done != nil {
		outcome = "failed"
	}
	// The answer may have nobody waiting for it any more; the log still says
	// how it went.
	after, cancel := context.WithTimeout(context.WithoutCancel(ctx), 5*time.Second)
	defer cancel()
	if _, err := s.db.Exec(after, `UPDATE people_log SET outcome = $2 WHERE id = $1`, line, outcome); err != nil && done == nil {
		return nil, err
	}
	if done != nil {
		return nil, done
	}
	return &Answer{Done: true}, nil
}

func (s *Service) do(ctx context.Context, o Order, p *Person) error {
	switch o.Action {
	case ResendCode:
		language := o.Language
		if p.Language != "" {
			language = p.Language
		}
		return s.accounts.ResendEmailVerification(ctx, p.Waiting.Email, p.Waiting.claim.String(), "", language)
	case SignOut:
		return s.sessions.RevokeUserSessions(o.ID)
	case SwitchOff:
		return s.switchOff(ctx, o.ID, p.Kind == KindGuest)
	case SwitchOn:
		tag, err := s.db.Exec(ctx, `
			UPDATE users SET is_active = TRUE, updated_at = now()
			WHERE id = $1 AND NOT is_active AND guest_locked_at IS NULL AND deleted_at IS NULL`, o.ID)
		if err == nil && tag.RowsAffected() == 0 {
			return errNoPerson
		}
		return err
	case Delete:
		return s.accounts.DeleteAccount(ctx, o.ID)
	}
	return fmt.Errorf("no such action: %s", o.Action)
}

// switchOff keeps somebody out until switched on. guest_locked_at stays
// empty, which is what tells this from a guest asleep, whom the next visit
// wakes. Their phones are forgotten so that no notification reaches them;
// the app registers again when it is next used.
func (s *Service) switchOff(ctx context.Context, id uuid.UUID, guest bool) error {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx) //nolint:errcheck // rollback after commit is a no-op
	tag, err := tx.Exec(ctx, `
		UPDATE users SET is_active = FALSE, guest_locked_at = NULL, updated_at = now()
		WHERE id = $1 AND deleted_at IS NULL`, id)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return errNoPerson
	}
	for _, sql := range []string{
		`DELETE FROM device_tokens WHERE user_id = $1`,
		`DELETE FROM push_subscriptions WHERE user_id = $1`,
	} {
		if _, err := tx.Exec(ctx, sql, id); err != nil {
			return err
		}
	}
	if err := tx.Commit(ctx); err != nil {
		return err
	}
	if guest {
		return nil // their session is their only way back
	}
	return s.sessions.RevokeUserSessions(id)
}
