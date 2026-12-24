package handlers

import (
	"context"
	"errors"
	"net/http"
	"sync"
	"time"

	"github.com/go-chi/chi/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/selfhost"
)

// ServerStatusHandler shows the person who runs a self-hosted server how it
// is doing, and nobody else: to everyone but the owner, housemates and
// guests included, these routes do not exist (404). Mounted only with
// SERVER_STATUS on.
type ServerStatusHandler struct {
	server  *selfhost.Server
	updates *selfhost.Updates
	db      repositories.DBTX

	mu     sync.Mutex
	checks []selfhost.Check
	at     time.Time
}

// NewServerStatusHandler creates a ServerStatusHandler.
func NewServerStatusHandler(server *selfhost.Server, db repositories.DBTX) *ServerStatusHandler {
	return &ServerStatusHandler{server: server, updates: server.NewUpdates(), db: db}
}

// RegisterRoutes mounts the owner's routes on the signed-in router.
func (h *ServerStatusHandler) RegisterRoutes(r chi.Router) {
	r.Get("/server/status", h.ownerOnly(h.status))
	r.Post("/server/backups", h.ownerOnly(h.backup))
}

func (h *ServerStatusHandler) ownerOnly(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		id, err := getUserID(r)
		if err != nil {
			api.RespondError(w, api.ErrUnauthorized)
			return
		}
		owner, found, err := h.server.Owner(r.Context(), h.db)
		if err != nil {
			api.RespondError(w, err)
			return
		}
		if !found || owner != id || middleware.IsIntegrationCredential(r.Context()) {
			api.RespondError(w, api.ErrNotFound)
			return
		}
		next(w, r)
	}
}

type serverStatusResponse struct {
	CheckedAt time.Time        `json:"checked_at"`
	Checks    []selfhost.Check `json:"checks"`
}

// status answers how the server is. Looking takes a few seconds and asks the
// mail server and the registry, so an answer is kept for five minutes;
// ?fresh=1 looks again.
func (h *ServerStatusHandler) status(w http.ResponseWriter, r *http.Request) {
	h.mu.Lock()
	defer h.mu.Unlock()
	keep := 5 * time.Minute
	if r.URL.Query().Get("fresh") == "1" {
		keep = 2 * time.Second
	}
	if time.Since(h.at) > keep {
		ctx, cancel := context.WithTimeout(r.Context(), 25*time.Second)
		defer cancel()
		h.checks, h.at = h.server.Status(ctx, h.updates), time.Now()
	}
	api.RespondJSON(w, http.StatusOK, serverStatusResponse{CheckedAt: h.at.UTC(), Checks: h.checks})
}

// backup starts one; the status says "running" until it is done.
func (h *ServerStatusHandler) backup(w http.ResponseWriter, r *http.Request) {
	if err := h.server.StartBackup(); err != nil {
		var p *selfhost.Problem
		if errors.As(err, &p) {
			api.RespondJSON(w, http.StatusConflict, map[string]string{"error": "backup_not_possible", "message": p.What})
			return
		}
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusAccepted)
}
