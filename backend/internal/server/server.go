package server

import (
	"context"
	"net/http"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"

	sentryhttp "github.com/getsentry/sentry-go/http"
	"github.com/go-chi/chi/v5"
	chimw "github.com/go-chi/chi/v5/middleware"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/container"
	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// Server wraps the chi router and HTTP server with graceful shutdown.
type Server struct {
	cfg    *config.Config
	router *chi.Mux
	log    *logger.Logger
	http   *http.Server
	runner *jobs.Runner
	hub    *sse.Hub
	// drains wait for work that outlives its request (a code being mailed),
	// bounded by the shutdown deadline.
	drains []func(context.Context) bool
}

// New creates a configured Server with all global middleware applied.
func New(cfg *config.Config, cnt *container.Container, runner *jobs.Runner) *Server {
	r := chi.NewRouter()

	if cfg.TrustedProxies != "" {
		middleware.SetTrustedProxies(strings.Split(cfg.TrustedProxies, ","))
	}
	r.Use(middleware.RealIPFromTrusted)

	// The request id first, so the request logger below carries it.
	r.Use(middleware.RequestID)
	// Inject logger into context — must be early so downstream middleware/handlers can use it
	r.Use(logger.Middleware(cnt.Logger()))

	// Custom middleware stack
	r.Use(middleware.Recovery)
	r.Use(middleware.MetricsMiddleware(cnt.Pool()))
	r.Use(middleware.SecurityHeaders)
	r.Use(middleware.RejectNULQuery)
	r.Use(middleware.CorsMiddleware(cfg.FrontendURL, cfg.Environment))
	r.Use(middleware.RateLimit(cfg.APIPrefix))
	r.Use(middleware.LoggingMiddleware())
	r.Use(sentryhttp.New(sentryhttp.Options{Repanic: true}).Handle)
	r.Use(middleware.ErrorReportingScope)
	// Compress JSON for clients that accept it (self-hosts have no proxy doing
	// it). Event streams are not JSON, so they pass through unbuffered, and a
	// response that already carries a Content-Encoding is left alone.
	r.Use(chimw.Compress(5, "application/json"))

	port := cfg.Port
	srv := &http.Server{
		Addr:              ":" + port,
		Handler:           r,
		ReadHeaderTimeout: 15 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      30 * time.Second,
		IdleTimeout:       60 * time.Second,
		MaxHeaderBytes:    1 << 20, // 1MB
	}

	// Shutdown waits for in-flight requests, and an event stream never ends
	// on its own: end them as soon as the listeners close.
	hub := cnt.SSEHub()
	srv.RegisterOnShutdown(hub.Close)

	return &Server{
		cfg:    cfg,
		router: r,
		log:    cnt.Logger(),
		http:   srv,
		runner: runner,
		hub:    hub,
		drains: []func(context.Context) bool{cnt.UserService().DrainContext},
	}
}

// Router exposes the chi mux so handlers can be mounted.
func (s *Server) Router() chi.Router {
	return s.router
}

// AtDrain has stop called once the last request is answered and before
// shutdown waits for work outside requests: what runs until it is told to
// stop is told here.
func (s *Server) AtDrain(stop func()) {
	s.drains = append(s.drains, func(context.Context) bool { stop(); return true })
}

// Run starts the HTTP server and blocks until a shutdown signal is received.
func (s *Server) Run() error {
	s.log.Info().Str("addr", s.http.Addr).Msg("starting http server")

	go func() {
		if err := s.http.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			s.log.Fatal().Err(err).Msg("http server error")
		}
	}()

	quit := make(chan os.Signal, 1)
	signal.Notify(quit, syscall.SIGINT, syscall.SIGTERM)
	<-quit

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	return s.Shutdown(ctx)
}

// Shutdown stops the job runner and the HTTP server, waiting for in-flight
// requests until ctx ends. It returns once the event hub has released its
// database connection, so the caller can close the pool.
func (s *Server) Shutdown(ctx context.Context) error {
	s.log.Info().Msg("shutting down http server")
	// At the same time: a job that takes its time must not use up the
	// seconds the requests under way need to finish.
	jobsDone := make(chan struct{})
	go func() {
		defer close(jobsDone)
		if s.runner != nil {
			s.runner.Stop(ctx)
		}
	}()
	err := s.http.Shutdown(ctx)
	<-jobsDone
	s.hub.Close()
	for _, drain := range append(s.drains, safego.Wait) {
		if !drain(ctx) {
			s.log.Warn().Msg("shutdown deadline passed before background work finished")
		}
	}
	return err
}
