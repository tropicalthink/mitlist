package services

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/watch"
)

// Letters are the mails and pushes that must reach someone: the code of a
// sign-up, a password reset or a guest's upgrade, and the news in
// mustReachTypes. Each is a row before the person hears it is on its way,
// so neither an outage, a crash nor a restart loses it, and either server
// delivers it. It is tried again, with longer and longer waits, while it is
// still of use.
//
// A code is never stored, not even here: it is worked out from the letter
// and the server's own secret, so any server can write it again, and the
// database holds only its hash, as ever. A letter tried again carries the
// same code until that has run out, then a fresh one, so nobody is mailed a
// code that no longer works, and two mails of one letter carry one code.
//
// Everything else (tips, digests, reminders, a housemate's expense) is not a
// letter on purpose: it is in the app's inbox, and nobody wants it days late.
type Letters struct {
	repo        *repositories.LetterRepository
	users       repositories.UserRepo
	mail        MailService
	secret      []byte
	frontendURL string
	notices     notices
	// down reports that no email can go out now.
	down func() bool

	wake  chan struct{}
	lease time.Duration
	full  atomic.Bool
	// lastTry is when a mail was last tried while mail was down.
	lastTry time.Time
	tryMu   sync.Mutex
}

// notices delivers the letters about news (NotificationService and the
// services that word it).
type notices struct {
	push     func(ctx context.Context, notificationID uuid.UUID) (devices int, err error)
	email    func(ctx context.Context, notificationID uuid.UUID) (sent bool, err error)
	movedOut func(ctx context.Context, askedBy, groupID, userID uuid.UUID, leavesOn time.Time) error
	claim    func(ctx context.Context, groupID, claimer, guest uuid.UUID) error
}

const (
	codeValidFor = codeExpiryMinutes * time.Minute
	// How long a code is worth sending after it was asked for. Someone who
	// signed up in the evening is glad of it in the morning; a password
	// reset that turns up hours later only looks like an attack.
	signupUseful = 12 * time.Hour
	resetUseful  = 2 * time.Hour
	noticeUseful = 6 * 24 * time.Hour
	// lateAfter a letter says sorry for the wait.
	lateAfter = 10 * time.Minute

	letterBatch   = 8
	letterPoll    = 5 * time.Second
	letterTrial   = time.Minute
	letterFull    = 2000
	afterAnOutage = 5 // letters a second
)

// letterWaits is how long a letter waits after its nth failed try.
var letterWaits = []time.Duration{5 * time.Second, 20 * time.Second, time.Minute, 3 * time.Minute, 5 * time.Minute, 10 * time.Minute, 15 * time.Minute}

// NewLetters returns the letters of a database. secret is the server's
// SECRET_KEY, which every server beside it shares.
func NewLetters(repo *repositories.LetterRepository, users repositories.UserRepo, mail MailService, secret, frontendURL string) *Letters {
	return &Letters{
		repo: repo, users: users, mail: mail, secret: []byte(secret), frontendURL: frontendURL,
		down:  func() bool { return watch.Here().AllDown(watch.Mail...) },
		wake:  make(chan struct{}, 1),
		lease: time.Minute,
	}
}

// SetNotices connects the services that word and deliver news.
func (l *Letters) SetNotices(n *NotificationService, groups *GroupService, claims *MemberClaimService) {
	l.notices = notices{push: n.pushLetter, email: n.emailLetter, movedOut: groups.TellMovedOut, claim: claims.TellClaimAgain}
	n.letters = l
}

// SetDown replaces how the letters learn that no email can go out.
func (l *Letters) SetDown(down func() bool) { l.down = down }

// Ready reports whether a code asked for now would go out. When not, it is
// an api.EmailDownError, the same for every address: it is asked before
// anything about the address is.
func (l *Letters) Ready() error {
	if l.down() || l.full.Load() {
		return &api.EmailDownError{}
	}
	return nil
}

type signupLetter struct {
	Email     string `json:"email"`
	Hash      string `json:"hash"`
	FirstName string `json:"first_name"`
	LastName  string `json:"last_name"`
}

// SignUp writes down a sign-up and the code it is owed. An unwanted one (the
// address has an account, or has had codes enough) costs the caller the same
// and holds nothing of what was typed.
func (l *Letters) SignUp(ctx context.Context, claim *models.EmailClaim, wanted bool, language string) error {
	holds := signupLetter{claim.Email, claim.PasswordHash, claim.FirstName, claim.LastName}
	if !wanted {
		blank := func(s string) string { return strings.Repeat(" ", len(s)) }
		holds = signupLetter{blank(claim.Email), blank(claim.PasswordHash), blank(claim.FirstName), blank(claim.LastName)}
	}
	return l.add(ctx, repositories.LetterSignup, claim.ID, holds, wanted, language, signupUseful)
}

// Resend writes down that the code of a claim is asked for again.
func (l *Letters) Resend(ctx context.Context, claimID uuid.UUID, email, language string) error {
	return l.add(ctx, repositories.LetterResend, claimID, signupLetter{Email: email}, true, language, signupUseful)
}

// Reset writes down that a password reset was asked for. Whether the address
// has an account is looked up afterwards, where it takes nobody's time.
func (l *Letters) Reset(ctx context.Context, email, language string) error {
	return l.add(ctx, repositories.LetterReset, uuid.Nil, signupLetter{Email: email}, true, language, resetUseful)
}

func (l *Letters) add(ctx context.Context, kind string, subject uuid.UUID, holds signupLetter, wanted bool, language string, useful time.Duration) error {
	data, err := json.Marshal(holds)
	if err != nil {
		return err
	}
	if err := l.repo.Add(ctx, repositories.Letter{
		ID: uuid.New(), Kind: kind, SubjectID: subject, Language: language, Data: data,
	}, wanted, useful); err != nil {
		return err
	}
	l.Wake()
	return nil
}

// Upgrade stores a guest's claim on an address together with its code's
// letter.
func (l *Letters) Upgrade(ctx context.Context, claim *models.EmailClaim, language string) error {
	letter := repositories.Letter{ID: uuid.New(), Kind: repositories.LetterUpgrade, SubjectID: claim.ID, UserID: *claim.GuestID, Language: language}
	if err := l.repo.AddUpgrade(ctx, claim, resetTokenHash(l.code(letter.ID, 0)), letter, signupUseful); err != nil {
		return err
	}
	l.Wake()
	return nil
}

// MustReach writes down a push and an email for each of these notifications,
// once however often it is called.
func (l *Letters) MustReach(ctx context.Context, rows []models.Notification) error {
	for _, n := range rows {
		for _, kind := range []string{repositories.LetterPush, repositories.LetterEmail} {
			if err := l.repo.Add(ctx, repositories.Letter{
				ID: uuid.NewSHA1(n.ID, []byte(kind)), Kind: kind, SubjectID: n.ID, UserID: n.UserID, GroupID: n.GroupID,
			}, true, noticeUseful); err != nil {
				return err
			}
		}
	}
	l.Wake()
	return nil
}

// Wake has the letters looked at now.
func (l *Letters) Wake() {
	select {
	case l.wake <- struct{}{}:
	default:
	}
}

// Recovered is called when a service that was down works again: what waited
// goes out now, a few a second.
func (l *Letters) Recovered(watch.Service) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if err := l.repo.Hurry(ctx, afterAnOutage); err != nil {
		log.Warn().Err(err).Msg("waiting letters go out at their own pace")
	}
	l.Wake()
}

// code is the letter's code of a generation: 8 letters and digits nobody
// without the server's secret can work out.
func (l *Letters) code(id uuid.UUID, generation int) string {
	const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789" // 32, so a byte maps evenly
	mac := hmac.New(sha256.New, l.secret)
	fmt.Fprintf(mac, "mitlist letter code v1|%s|%d", id, generation)
	sum := mac.Sum(nil)
	out := make([]byte, 8)
	for i := range out {
		out[i] = alphabet[int(sum[i])%len(alphabet)]
	}
	return string(out)
}

// Run delivers letters until ctx ends. What is being delivered then is
// finished; the rest waits for the other server or the next start.
func (l *Letters) Run(ctx context.Context) {
	poll := time.NewTicker(letterPoll)
	defer poll.Stop()
	sweep := time.NewTicker(time.Minute)
	defer sweep.Stop()
	l.sweep(ctx)
	for {
		_ = safego.Run("deliver letters", func() { l.Deliver(ctx) })
		select {
		case <-ctx.Done():
			return
		case <-l.wake:
		case <-poll.C:
		case <-sweep.C:
			l.sweep(ctx)
		}
	}
}

// sweep drops what came too late, counts what waits, and says whether the
// codes that went out were used.
func (l *Letters) sweep(ctx context.Context) {
	ctx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	if kinds, err := l.repo.Expire(ctx); err == nil && len(kinds) > 0 {
		for _, kind := range kinds {
			countLetter(kind, "failed")
		}
		log.Warn().Int("letters", len(kinds)).Msg("letters dropped: they could not be delivered while they were of use")
	}
	if n, err := l.repo.Waiting(ctx); err == nil {
		l.full.Store(n >= letterFull)
	}
	if judged, err := l.repo.JudgeSignups(ctx); err == nil {
		for claim, used := range judged {
			watch.Tried(watch.GateEmailProven, claim.String(), used)
		}
	}
}

// Deliver works through the letters that are due and returns once none is.
func (l *Letters) Deliver(ctx context.Context) {
	for ctx.Err() == nil {
		limit, mail := letterBatch, true
		if l.down() {
			// Mail is down: one letter now and then to see, the rest keep
			// their tries. News still goes out by push.
			if mail = l.trialDue(); mail {
				limit = 1
			}
		}
		batch, err := l.repo.Take(ctx, limit, mail, l.lease)
		if err != nil {
			if ctx.Err() == nil {
				log.Warn().Err(err).Msg("letters cannot be read; they wait")
			}
			return
		}
		if len(batch) == 0 {
			return
		}
		l.deliverBatch(context.WithoutCancel(ctx), batch)
		if limit == 1 {
			return
		}
	}
}

func (l *Letters) trialDue() bool {
	l.tryMu.Lock()
	defer l.tryMu.Unlock()
	if time.Since(l.lastTry) < letterTrial {
		return false
	}
	l.lastTry = time.Now()
	return true
}

func (l *Letters) deliverBatch(ctx context.Context, batch []repositories.Letter) {
	done := make(chan struct{})
	// A provider that hangs must not let the lease run out: the other server
	// would send the same letter.
	safego.Go("hold letters", func() {
		tick := time.NewTicker(l.lease / 3)
		defer tick.Stop()
		for {
			select {
			case <-done:
				return
			case <-tick.C:
				_ = l.repo.Hold(ctx, batch[0].Lease, l.lease)
			}
		}
	})
	var wg sync.WaitGroup
	for _, letter := range batch {
		wg.Go(func() {
			_ = safego.Run("deliver a letter", func() { l.deliver(ctx, letter) })
		})
	}
	wg.Wait()
	close(done)
}

// countLetter counts a letter that is a mail in the day's numbers; pushes
// are counted where they are sent.
func countLetter(kind, outcome string) {
	switch kind {
	case repositories.LetterSignup, repositories.LetterResend:
		watch.Count("email_signup_code", outcome)
	case repositories.LetterReset:
		watch.Count("email_reset_code", outcome)
	case repositories.LetterUpgrade:
		watch.Count("email_upgrade_code", outcome)
	case repositories.LetterEmail:
		watch.Count("email_notice", outcome)
	}
}

var (
	// errNobodyWaits ends a letter nobody needs any more.
	errNobodyWaits = errors.New("nobody waits for it any more")
	// errNotYet puts a letter back until one before it is through.
	errNotYet = errors.New("another letter goes first")
)

func (l *Letters) deliver(ctx context.Context, letter repositories.Letter) {
	err := l.try(ctx, letter)
	kind := watch.KindOf(err)
	var end error
	switch {
	case err == nil:
		end = l.repo.Done(ctx, letter, true, "")
		countLetter(letter.Kind, "sent")
	case errors.Is(err, errNobodyWaits):
		end = l.repo.Done(ctx, letter, false, "not_needed")
	case errors.Is(err, errNotYet):
		_, end = l.repo.Later(ctx, letter, time.Second, "")
	case kind == watch.Recipient:
		end = l.repo.Done(ctx, letter, false, string(watch.Recipient))
		countLetter(letter.Kind, "failed")
	default:
		wait := letterWaits[min(letter.Attempts-1, len(letterWaits)-1)]
		var tooLate bool
		tooLate, end = l.repo.Later(ctx, letter, wait, string(kind))
		event := log.Warn()
		if tooLate {
			event = log.Error()
			countLetter(letter.Kind, "failed")
		} else {
			countLetter(letter.Kind, "retried")
		}
		event.Err(err).Str("letter", letter.Kind).Int("attempts", letter.Attempts).Bool("given_up", tooLate).
			Msg("a letter that must arrive has not been delivered")
	}
	if end != nil {
		// Its lease runs out and it is tried again: at worst it arrives twice,
		// with the same code.
		log.Warn().Err(end).Str("letter", letter.Kind).Msg("what became of a letter could not be noted")
	}
}

func (l *Letters) try(ctx context.Context, letter repositories.Letter) error {
	switch letter.Kind {
	case repositories.LetterSignup, repositories.LetterResend, repositories.LetterUpgrade, repositories.LetterReset:
		return l.sendCode(ctx, letter)
	case repositories.LetterPush, repositories.LetterEmail:
		stands, err := l.repo.StillStands(ctx, letter.SubjectID)
		if err != nil {
			return err
		}
		if !stands || l.notices.push == nil {
			return errNobodyWaits
		}
		if letter.Kind == repositories.LetterPush {
			devices, err := l.notices.push(ctx, letter.SubjectID)
			if err == nil && devices == 0 {
				return errNobodyWaits // no phone to push to
			}
			return err
		}
		sent, err := l.notices.email(ctx, letter.SubjectID)
		if err == nil && !sent {
			return errNobodyWaits // no address they have proven
		}
		return err
	case repositories.LetterMovedOut:
		if l.notices.movedOut == nil {
			return errNobodyWaits
		}
		leavesOn, stands, err := l.repo.MovedOutStands(ctx, letter.GroupID, letter.UserID, letter.SubjectID)
		if err != nil {
			return err
		}
		if !stands {
			return errNobodyWaits
		}
		return l.notices.movedOut(ctx, letter.SubjectID, letter.GroupID, letter.UserID, leavesOn)
	case repositories.LetterClaimTold:
		if l.notices.claim == nil {
			return errNobodyWaits
		}
		return l.notices.claim(ctx, letter.GroupID, letter.SubjectID, letter.UserID)
	}
	return errNobodyWaits
}

// sendCode finds out who the letter is for, makes its code work and mails it.
func (l *Letters) sendCode(ctx context.Context, letter repositories.Letter) error {
	var holds signupLetter
	if err := json.Unmarshal(letter.Data, &holds); err != nil {
		return err
	}
	if holds.Email != "" {
		if err := l.open(ctx, &letter, holds); err != nil {
			return err
		}
	}
	if newer, err := l.repo.Superseded(ctx, letter); err != nil {
		return err
	} else if newer {
		return errNobodyWaits
	}
	generation := letter.Generation
	if generation == 0 || letter.CodeAge < 0 || letter.CodeAge >= codeValidFor {
		generation++
	}
	code := l.code(letter.ID, generation)
	arm := l.repo.ArmClaim
	if letter.Kind == repositories.LetterReset {
		arm = l.repo.ArmReset
	}
	email, err := arm(ctx, letter, generation, resetTokenHash(code), codeValidFor)
	if errors.Is(err, pgx.ErrNoRows) {
		return errNobodyWaits
	}
	if err != nil {
		return err
	}
	late := letter.Age > lateAfter
	var msg authEmail
	if letter.Kind == repositories.LetterReset {
		msg = passwordResetEmail(code, l.frontendURL, letter.Language, late)
	} else {
		msg = verificationEmail(code, l.frontendURL, letter.Language, late)
	}
	return l.mail.SendHTML(email, msg.Subject, msg.HTML, msg.Text)
}

// open turns the address a letter was asked for with into whom it is about,
// and wipes the address.
func (l *Letters) open(ctx context.Context, letter *repositories.Letter, holds signupLetter) error {
	switch letter.Kind {
	case repositories.LetterSignup:
		return l.repo.OpenSignup(ctx, *letter, &models.EmailClaim{
			ID: letter.SubjectID, Email: holds.Email, PasswordHash: holds.Hash, FirstName: holds.FirstName, LastName: holds.LastName,
		}, resetTokenHash(l.code(letter.ID, 0)))
	case repositories.LetterResend:
		claim, err := l.repo.ClaimToRenew(ctx, letter.SubjectID, holds.Email)
		if err != nil {
			return err
		}
		if claim == uuid.Nil {
			// Asked again before the sign-up itself was worked on.
			if first, err := l.repo.SignupFirst(ctx, letter.SubjectID); err != nil {
				return err
			} else if first {
				return errNotYet
			}
			return errNobodyWaits
		}
		letter.SubjectID = claim
	case repositories.LetterReset:
		user, err := l.users.GetByEmail(ctx, holds.Email)
		if err != nil && !isNotFound(err) {
			return err
		}
		if err != nil || !user.IsActive || !user.IsVerified {
			return errNobodyWaits
		}
		letter.UserID, letter.Language = user.ID, emailLanguage(user.Language, letter.Language)
	}
	return l.repo.PointAt(ctx, *letter, letter.SubjectID, letter.UserID, letter.Language)
}
