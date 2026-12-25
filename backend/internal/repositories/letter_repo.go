package repositories

import (
	"context"
	"encoding/json"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// Kinds of letters.
const (
	LetterSignup    = "signup"
	LetterResend    = "resend"
	LetterUpgrade   = "upgrade"
	LetterReset     = "reset"
	LetterMovedOut  = "moved_out"
	LetterClaimTold = "claim_told"
	LetterPush      = "push"
	LetterEmail     = "email"
)

// mailLetters are the kinds that only a mail provider can deliver.
var mailLetters = []string{LetterSignup, LetterResend, LetterUpgrade, LetterReset, LetterEmail}

// Letter is one mail or push that must reach someone. Every time in it was
// set, and is compared, by the database's clock: two servers and a clock
// that jumps agree on what is due.
type Letter struct {
	ID         uuid.UUID
	Kind       string
	SubjectID  uuid.UUID
	UserID     uuid.UUID
	GroupID    uuid.UUID
	Language   string
	Data       json.RawMessage
	Attempts   int
	Generation int
	// Age is how long ago it was asked for, CodeAge how long its present
	// code has been out (negative for none yet).
	Age, CodeAge time.Duration
	Lease        uuid.UUID
}

// LetterRepository stores letters.
type LetterRepository struct{ db DBTX }

// NewLetterRepository returns the letters of a database.
func NewLetterRepository(db DBTX) *LetterRepository { return &LetterRepository{db: db} }

// Add writes a letter down. An unwanted one is written just the same and is
// already dropped, so asking for one costs every address alike.
func (r *LetterRepository) Add(ctx context.Context, l Letter, wanted bool, useful time.Duration) error {
	return addLetter(ctx, r.db, l, wanted, useful)
}

func addLetter(ctx context.Context, db DBTX, l Letter, wanted bool, useful time.Duration) error {
	if l.Data == nil {
		l.Data = json.RawMessage("{}")
	}
	_, err := db.Exec(ctx, `
		INSERT INTO letters (id, kind, subject_id, user_id, group_id, language, data, useful_until, state, done_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, now() + make_interval(secs => $8),
			CASE WHEN $9 THEN 'waiting' ELSE 'dropped' END, CASE WHEN $9 THEN NULL ELSE now() END)
		ON CONFLICT (id) DO NOTHING`,
		l.ID, l.Kind, nilIfZero(l.SubjectID), nilIfZero(l.UserID), nilIfZero(l.GroupID), l.Language, l.Data, useful.Seconds(), wanted)
	return err
}

// AddUpgrade stores a guest's claim on an address and the letter with its
// code, both or neither.
func (r *LetterRepository) AddUpgrade(ctx context.Context, claim *models.EmailClaim, tokenHash string, l Letter, useful time.Duration) error {
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if err := storeClaim(ctx, tx, claim, tokenHash); err != nil {
		return err
	}
	if err := addLetter(ctx, tx, l, true, useful); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// noticeLetter tells userID what by did even if this server dies before it
// does: whoever saves the change tells them at once, and this letter says it
// again a minute later.
func noticeLetter(kind string, groupID, userID, by uuid.UUID, useful string) trip.Statement {
	return trip.Statement{SQL: `
		INSERT INTO letters (id, kind, group_id, user_id, subject_id, due_at, useful_until)
		VALUES (gen_random_uuid(), $1, $2, $3, $4, now() + interval '1 minute', now() + $5::interval)`,
		Args: []any{kind, groupID, userID, by, useful}}
}

func storeClaim(ctx context.Context, tx pgx.Tx, claim *models.EmailClaim, tokenHash string) error {
	if claim.GuestID != nil {
		if _, err := tx.Exec(ctx, "DELETE FROM email_verification_tokens WHERE user_id = $1 AND used_at IS NULL", *claim.GuestID); err != nil {
			return err
		}
	}
	_, err := tx.Exec(ctx, `
		INSERT INTO email_verification_tokens (id, user_id, email, password_hash, first_name, last_name, token_hash, expires_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, now())
		ON CONFLICT (id) DO NOTHING`,
		claim.ID, claim.GuestID, claim.Email, claim.PasswordHash, claim.FirstName, claim.LastName, tokenHash)
	return err
}

// Take leases up to limit letters that are due: with mail false only those
// no mail provider is needed for. Two servers never take the same one.
func (r *LetterRepository) Take(ctx context.Context, limit int, mail bool, lease time.Duration) ([]Letter, error) {
	rows, err := r.db.Query(ctx, `
		UPDATE letters SET lease = $1, leased_until = now() + make_interval(secs => $2), attempts = attempts + 1
		WHERE id IN (SELECT id FROM letters
			WHERE state = 'waiting' AND due_at <= now() AND useful_until > now() AND (leased_until IS NULL OR leased_until < now())
			AND ($3 OR NOT kind = ANY($4))
			ORDER BY due_at LIMIT $5 FOR UPDATE SKIP LOCKED)
		RETURNING id, kind, COALESCE(subject_id, $6), COALESCE(user_id, $6), COALESCE(group_id, $6), language, data,
			attempts, generation, extract(epoch FROM now() - created_at)::float8,
			COALESCE(extract(epoch FROM now() - code_at)::float8, -1), lease`,
		uuid.New(), lease.Seconds(), mail, mailLetters, limit, uuid.Nil)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (Letter, error) {
		var l Letter
		var age, codeAge float64
		err := row.Scan(&l.ID, &l.Kind, &l.SubjectID, &l.UserID, &l.GroupID, &l.Language, &l.Data,
			&l.Attempts, &l.Generation, &age, &codeAge, &l.Lease)
		l.Age, l.CodeAge = time.Duration(age*float64(time.Second)), time.Duration(codeAge*float64(time.Second))
		return l, err
	})
}

// Hold keeps the lease on letters still being worked on.
func (r *LetterRepository) Hold(ctx context.Context, lease uuid.UUID, forTime time.Duration) error {
	_, err := r.db.Exec(ctx, "UPDATE letters SET leased_until = now() + make_interval(secs => $2) WHERE lease = $1 AND state = 'waiting' AND leased_until IS NOT NULL",
		lease, forTime.Seconds())
	return err
}

// Done ends a letter: sent, or dropped for the reason given. What it held
// is wiped.
func (r *LetterRepository) Done(ctx context.Context, l Letter, sent bool, why string) error {
	_, err := r.db.Exec(ctx, `
		UPDATE letters SET state = CASE WHEN $3 THEN 'sent' ELSE 'dropped' END, trouble = $4,
			data = '{}', done_at = now(), leased_until = NULL
		WHERE id = $1 AND lease = $2 AND state = 'waiting'`, l.ID, l.Lease, sent, why)
	return err
}

// Later puts a letter back until wait has passed, or drops it when it would
// no longer be of use by then. It reports whether it was dropped.
func (r *LetterRepository) Later(ctx context.Context, l Letter, wait time.Duration, why string) (tooLate bool, err error) {
	err = r.db.QueryRow(ctx, `
		UPDATE letters SET due_at = now() + make_interval(secs => $3), leased_until = NULL, trouble = $4,
			state = CASE WHEN now() + make_interval(secs => $3) > useful_until THEN 'dropped' ELSE state END,
			data = CASE WHEN now() + make_interval(secs => $3) > useful_until THEN '{}' ELSE data END,
			done_at = CASE WHEN now() + make_interval(secs => $3) > useful_until THEN now() END
		WHERE id = $1 AND lease = $2 AND state = 'waiting'
		RETURNING state = 'dropped'`, l.ID, l.Lease, wait.Seconds(), why).Scan(&tooLate)
	if err == pgx.ErrNoRows {
		return false, nil
	}
	return tooLate, err
}

// Expire drops the letters past their use, those nobody could try included,
// and reports the kind of each.
func (r *LetterRepository) Expire(ctx context.Context) ([]string, error) {
	rows, err := r.db.Query(ctx, `
		UPDATE letters SET state = 'dropped', trouble = 'too_late', data = '{}', done_at = now()
		WHERE state = 'waiting' AND useful_until < now() AND (leased_until IS NULL OR leased_until < now())
		RETURNING kind`)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[string])
}

// Hurry makes the waiting letters due now, oldest first and a few a second,
// so a provider that is just back is not hit by all of them at once.
func (r *LetterRepository) Hurry(ctx context.Context, perSecond int) error {
	_, err := r.db.Exec(ctx, `
		UPDATE letters l SET due_at = least(l.due_at, now() + make_interval(secs => q.n / $1::float8))
		FROM (SELECT id, row_number() OVER (ORDER BY created_at) AS n FROM letters WHERE state = 'waiting') q
		WHERE l.id = q.id AND l.due_at > now()`, perSecond)
	return err
}

// Waiting is how many letters are waiting.
func (r *LetterRepository) Waiting(ctx context.Context) (n int, err error) {
	err = r.db.QueryRow(ctx, "SELECT count(*) FROM letters WHERE state = 'waiting'").Scan(&n)
	return n, err
}

// OpenSignup turns a sign-up's letter into its claim and wipes what the
// letter held. Run twice, it does it once.
func (r *LetterRepository) OpenSignup(ctx context.Context, l Letter, claim *models.EmailClaim, tokenHash string) error {
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if err := storeClaim(ctx, tx, claim, tokenHash); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, "UPDATE letters SET data = '{}' WHERE id = $1", l.ID); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// PointAt names what a letter is about once it is known, and wipes the
// address it was found by.
func (r *LetterRepository) PointAt(ctx context.Context, l Letter, subject, user uuid.UUID, language string) error {
	_, err := r.db.Exec(ctx, "UPDATE letters SET subject_id = $2, user_id = $3, language = $4, data = '{}' WHERE id = $1",
		l.ID, nilIfZero(subject), nilIfZero(user), language)
	return err
}

// ClaimToRenew finds the claim a resend is about: the one named, or for an
// app that names none the address's only one. uuid.Nil when there is none.
func (r *LetterRepository) ClaimToRenew(ctx context.Context, claimID uuid.UUID, email string) (uuid.UUID, error) {
	rows, err := r.db.Query(ctx, `
		SELECT id FROM email_verification_tokens
		WHERE email = $2 AND used_at IS NULL AND ($1::uuid IS NULL OR id = $1) LIMIT 2`, nilIfZero(claimID), email)
	if err != nil {
		return uuid.Nil, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil || len(ids) != 1 {
		return uuid.Nil, err
	}
	return ids[0], nil
}

// sameWish is that two letters, o and me, are owed the same person for the
// same thing. One not opened yet knows only the address it was asked for.
const sameWish = `CASE WHEN me.kind = 'reset'
	THEN o.kind = 'reset' AND (o.user_id = me.user_id OR o.data->>'email' = (SELECT email FROM users WHERE id = me.user_id))
	ELSE o.kind IN ('signup', 'resend', 'upgrade') AND o.subject_id = me.subject_id END`

// SignupFirst makes the sign-up a resend is about due now, and reports
// whether there is one that has not been worked on yet.
func (r *LetterRepository) SignupFirst(ctx context.Context, claimID uuid.UUID) (bool, error) {
	tag, err := r.db.Exec(ctx, "UPDATE letters SET due_at = least(due_at, now()) WHERE subject_id = $1 AND kind = 'signup' AND state = 'waiting' AND data->>'email' IS NOT NULL", claimID)
	return tag.RowsAffected() > 0, err
}

// Superseded reports whether a newer letter for the same claim or person
// asks for the same thing, and drops the older ones still waiting.
func (r *LetterRepository) Superseded(ctx context.Context, l Letter) (bool, error) {
	var newer bool
	if err := r.db.QueryRow(ctx, `
		SELECT EXISTS (SELECT 1 FROM letters o, letters me WHERE me.id = $1 AND o.id <> me.id AND o.state <> 'dropped'
			AND (o.created_at, o.id) > (me.created_at, me.id)
			AND `+sameWish+`)`, l.ID).Scan(&newer); err != nil || newer {
		return newer, err
	}
	_, err := r.db.Exec(ctx, `
		UPDATE letters o SET state = 'dropped', trouble = 'asked_again', data = '{}', done_at = now()
		FROM letters me WHERE me.id = $1 AND o.id <> me.id AND o.state = 'waiting'
			AND (o.created_at, o.id) < (me.created_at, me.id)
			AND `+sameWish+``, l.ID)
	return false, err
}

// ArmClaim makes a code the one that proves a claim, for validFor from now,
// and returns the address to send it to. pgx.ErrNoRows when nobody waits for
// it any more: the claim was proven, or its address by someone else.
func (r *LetterRepository) ArmClaim(ctx context.Context, l Letter, generation int, tokenHash string, validFor time.Duration) (email string, err error) {
	err = r.db.QueryRow(ctx, `
		WITH armed AS (
			UPDATE email_verification_tokens t SET token_hash = $2, expires_at = now() + make_interval(secs => $3)
			WHERE t.id = $1 AND t.used_at IS NULL
			AND NOT EXISTS (SELECT 1 FROM users u WHERE u.email = t.email AND u.is_verified AND u.deleted_at IS NULL)
			RETURNING t.email
		), noted AS (
			UPDATE letters SET generation = $5, code_at = CASE WHEN generation = $5 THEN code_at ELSE now() END
			WHERE id = $4 AND EXISTS (SELECT 1 FROM armed)
		)
		SELECT email FROM armed`, l.SubjectID, tokenHash, validFor.Seconds(), l.ID, generation).Scan(&email)
	return email, err
}

// ArmReset makes a code one that resets a person's password, for validFor
// from now, and returns their address. pgx.ErrNoRows when the account is
// gone or closed.
func (r *LetterRepository) ArmReset(ctx context.Context, l Letter, generation int, tokenHash string, validFor time.Duration) (email string, err error) {
	err = r.db.QueryRow(ctx, `
		WITH who AS (
			SELECT id, email FROM users WHERE id = $1 AND is_active AND is_verified AND deleted_at IS NULL
		), armed AS (
			INSERT INTO password_reset_tokens (id, user_id, token_hash, expires_at)
			SELECT gen_random_uuid(), id, $2, now() + make_interval(secs => $3) FROM who
			ON CONFLICT (token_hash) DO UPDATE SET expires_at = EXCLUDED.expires_at
			WHERE password_reset_tokens.used_at IS NULL
			RETURNING user_id
		), noted AS (
			UPDATE letters SET generation = $5, code_at = CASE WHEN generation = $5 THEN code_at ELSE now() END
			WHERE id = $4 AND EXISTS (SELECT 1 FROM armed)
		)
		SELECT who.email FROM who JOIN armed ON armed.user_id = who.id`, l.UserID, tokenHash, validFor.Seconds(), l.ID, generation).Scan(&email)
	return email, err
}

// StillStands reports whether what a must-reach notification says is still
// so and still unread: a "Moved out" nobody took back, a claim still open.
func (r *LetterRepository) StillStands(ctx context.Context, notificationID uuid.UUID) (bool, error) {
	var stands bool
	err := r.db.QueryRow(ctx, `
		SELECT CASE n.type
			WHEN 'moved_out' THEN EXISTS (SELECT 1 FROM group_memberships m WHERE m.group_id = n.group_id
				AND m.user_id = n.user_id AND m.left_at IS NULL AND m.leave_requested_by IS NOT NULL)
			WHEN 'member_claim_you' THEN EXISTS (SELECT 1 FROM member_claims c WHERE c.group_id = n.group_id
				AND c.guest_id = n.user_id AND c.ended_at IS NULL)
			ELSE TRUE END AND NOT n.is_read
		FROM notifications n WHERE n.id = $1`, notificationID).Scan(&stands)
	if err == pgx.ErrNoRows {
		return false, nil
	}
	return stands, err
}

// MovedOutStands reports whether a "Moved out" is still the one asked.
func (r *LetterRepository) MovedOutStands(ctx context.Context, groupID, userID, askedBy uuid.UUID) (leavesOn time.Time, ok bool, err error) {
	err = r.db.QueryRow(ctx, `
		SELECT leaves_on::timestamp FROM group_memberships
		WHERE group_id = $1 AND user_id = $2 AND leave_requested_by = $3 AND left_at IS NULL AND leaves_on IS NOT NULL`,
		groupID, userID, askedBy).Scan(&leavesOn)
	if err == pgx.ErrNoRows {
		return leavesOn, false, nil
	}
	return leavesOn, err == nil, err
}

// JudgeSignups reads, once each, whether the codes sent two hours ago and
// more were used.
func (r *LetterRepository) JudgeSignups(ctx context.Context) (map[uuid.UUID]bool, error) {
	rows, err := r.db.Query(ctx, `
		UPDATE letters SET judged = TRUE
		WHERE NOT judged AND state = 'sent' AND kind IN ('signup', 'upgrade') AND done_at < now() - interval '2 hours'
		RETURNING subject_id, EXISTS (SELECT 1 FROM email_verification_tokens t WHERE t.id = subject_id AND t.used_at IS NOT NULL)`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := map[uuid.UUID]bool{}
	for rows.Next() {
		var id uuid.UUID
		var used bool
		if err := rows.Scan(&id, &used); err != nil {
			return nil, err
		}
		out[id] = used
	}
	return out, rows.Err()
}
