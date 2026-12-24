package handlers

import (
	"context"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/prometheus/client_golang/prometheus"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/watch"
)

func init() { prometheus.MustRegister(serviceStates{}) }

type outagesDB interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}

type outageLine struct {
	Service string    `json:"service"`
	Kind    string    `json:"kind"`
	What    string    `json:"what"`
	Since   time.Time `json:"since"`
	Minor   bool      `json:"minor,omitempty"`
	// Answering: it works again, and the outage closes in a few minutes.
	Answering bool `json:"answering,omitempty"`
}

type outagesResponse struct {
	// Status: ok, down (something in down that is not minor) or unwatched
	// (no server has looked for minutes).
	Status string       `json:"status"`
	Down   []outageLine `json:"down"`
}

// NewOutagesHandler answers what is down now, on any server: 200 while all is
// well, 503 when a person should look. Mount it behind AdminGuard. It names
// services, never a person, an address or a message.
func NewOutagesHandler(db outagesDB) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
		defer cancel()
		now, err := watch.ReadNow(ctx, db)
		if err != nil {
			api.RespondError(w, err)
			return
		}
		out, status := outagesResponse{Status: "ok", Down: []outageLine{}}, http.StatusOK
		for _, o := range now.Open {
			out.Down = append(out.Down, outageLine{
				Service: string(o.Service), Kind: string(o.Kind), What: o.Service.Title() + ": " + o.Kind.Why(),
				Since: o.OpenedAt.UTC(), Minor: o.Service.Minor(), Answering: !o.Still,
			})
			if !o.Service.Minor() {
				out.Status, status = "down", http.StatusServiceUnavailable
			}
		}
		if !now.Watched() {
			out.Status, status = "unwatched", http.StatusServiceUnavailable
		}
		w.Header().Set("Cache-Control", "no-store")
		api.RespondJSON(w, status, out)
	})
}

// serviceStates puts this server's own view on /metrics.
type serviceStates struct{}

var serviceDown = prometheus.NewDesc("mitlist_service_down",
	"1 while this server finds an outside service or a job of its own down, else 0.", []string{"service"}, nil)

func (serviceStates) Describe(ch chan<- *prometheus.Desc) { ch <- serviceDown }

func (serviceStates) Collect(ch chan<- prometheus.Metric) {
	for _, v := range watch.Here().Views() {
		down := 0.0
		if v.Down {
			down = 1
		}
		ch <- prometheus.MustNewConstMetric(serviceDown, prometheus.GaugeValue, down, string(v.Service))
	}
}
