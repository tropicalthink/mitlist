package people

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/repositories"
)

// Mount adds the people routes for Staffroom under /people, or nothing at all
// without STAFFROOM_PUBLIC_KEY: to a server that has not switched them on, a
// request for one is a request for any page that does not exist.
//
// It must sit outside the routes that take a session. Everything is a POST
// with a JSON body, so no address or id ends up in a request log.
func Mount(r chi.Router, cfg *config.Config, db repositories.DBTX, accounts Accounts, sessions Sessions, limits Limiter) error {
	keys, err := cfg.StaffroomKeys()
	if err != nil || len(keys) == 0 {
		return err
	}
	s := NewService(cfg, db, accounts, sessions, limits)
	d := &door{keys: keys, host: hostOf(cfg.PublicAPIURL), db: db, now: time.Now}
	r.Route("/people", func(r chi.Router) {
		r.Use(d.guard)
		r.Use(s.paced)
		r.Post("/overview", answer(func(r *http.Request, _ struct{}) (any, error) {
			return s.Overview(r.Context())
		}))
		r.Post("/list", answer(func(r *http.Request, a Ask) (any, error) {
			return s.List(r.Context(), a)
		}))
		r.Post("/person", answer(func(r *http.Request, a struct {
			ID  uuid.UUID `json:"id"`
			Why string    `json:"why"`
		}) (any, error) {
			return s.Person(r.Context(), a.ID, a.Why)
		}))
		r.Post("/label", answer(func(r *http.Request, a struct {
			ID   uuid.UUID `json:"id"`
			Is   Is        `json:"is"`
			Note string    `json:"note"`
		}) (any, error) {
			return map[string]bool{"done": true}, s.SetLabel(r.Context(), a.ID, a.Is, a.Note)
		}))
		r.Post("/act", answer(func(r *http.Request, o Order) (any, error) {
			return s.Do(r.Context(), o)
		}))
	})
	return nil
}

// NewService builds the service behind the routes.
func NewService(cfg *config.Config, db repositories.DBTX, accounts Accounts, sessions Sessions, limits Limiter) *Service {
	return &Service{
		db: db, accounts: accounts, sessions: sessions, limits: limits,
		secret: cfg.SecretKey, mail: cfg.EmailConfigured(), now: time.Now,
		boards: &boards{db: db, own: ownDomain(cfg.MailFromEmail), now: time.Now},
	}
}

// paced holds one person in Staffroom to a pace no page needs to exceed.
func (s *Service) paced(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if err := s.spend(r.Context(), askBudget, askerOf(r.Context())); err != nil {
			api.RespondError(w, err)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func answer[T any](do func(r *http.Request, in T) (any, error)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		var in T
		dec := json.NewDecoder(r.Body)
		dec.DisallowUnknownFields()
		if err := dec.Decode(&in); err != nil && !errors.Is(err, io.EOF) {
			api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
			return
		}
		out, err := do(r, in)
		if errors.Is(err, errCounting) {
			// Not a fault: a large server counting its people for the first
			// time. Asking again finds the count ready.
			w.Header().Set("Retry-After", "5")
			api.RespondJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "counting"})
			return
		}
		if err != nil {
			api.RespondError(w, err)
			return
		}
		api.RespondJSON(w, http.StatusOK, out)
	}
}
