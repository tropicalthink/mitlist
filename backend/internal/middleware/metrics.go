package middleware

import (
	"net/http"
	"strconv"
	"sync"
	"sync/atomic"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/prometheus/client_golang/prometheus"
)

// Metrics holds Prometheus metric collectors.
type Metrics struct {
	requestsTotal   *prometheus.CounterVec
	requestDuration *prometheus.HistogramVec
	db              atomic.Pointer[pgxpool.Pool]
}

var dbConnections = prometheus.NewDesc("db_connections_active", "Active database connections.", []string{"state"}, nil)

// Describe and Collect report the database connections when they are asked
// for.
func (m *Metrics) Describe(ch chan<- *prometheus.Desc) { ch <- dbConnections }

func (m *Metrics) Collect(ch chan<- prometheus.Metric) {
	db := m.db.Load()
	if db == nil {
		return
	}
	stats := db.Stat()
	for state, n := range map[string]int32{"acquired": stats.AcquiredConns(), "idle": stats.IdleConns(), "total": stats.TotalConns()} {
		ch <- prometheus.MustNewConstMetric(dbConnections, prometheus.GaugeValue, float64(n), state)
	}
}

var (
	metricsOnce sync.Once
	metricsInst *Metrics
)

// GetMetrics returns the singleton Metrics instance.
func GetMetrics() *Metrics {
	metricsOnce.Do(func() {
		m := &Metrics{
			requestsTotal: prometheus.NewCounterVec(prometheus.CounterOpts{
				Name: "http_requests_total",
				Help: "Total number of HTTP requests.",
			}, []string{"method", "status"}),
			requestDuration: prometheus.NewHistogramVec(prometheus.HistogramOpts{
				Name:    "http_request_duration_seconds",
				Help:    "HTTP request duration in seconds.",
				Buckets: prometheus.DefBuckets,
			}, []string{"method", "status"}),
		}
		prometheus.MustRegister(m.requestsTotal, m.requestDuration, m)
		metricsInst = m
	})
	return metricsInst
}

// MetricsMiddleware records request metrics and exposes infrastructure stats.
func MetricsMiddleware(db *pgxpool.Pool) func(next http.Handler) http.Handler {
	m := GetMetrics()
	m.db.Store(db)
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			start := time.Now()
			rec := &statusRecorder{ResponseWriter: w, statusCode: http.StatusOK}
			next.ServeHTTP(rec, r)
			duration := time.Since(start).Seconds()
			status := strconv.Itoa(rec.statusCode)

			m.requestsTotal.WithLabelValues(r.Method, status).Inc()
			m.requestDuration.WithLabelValues(r.Method, status).Observe(duration)
		})
	}
}

type statusRecorder struct {
	http.ResponseWriter
	statusCode int
}

func (sr *statusRecorder) WriteHeader(code int) {
	sr.statusCode = code
	sr.ResponseWriter.WriteHeader(code)
}

func (sr *statusRecorder) Flush() {
	if f, ok := sr.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

func (sr *statusRecorder) Unwrap() http.ResponseWriter {
	return sr.ResponseWriter
}
