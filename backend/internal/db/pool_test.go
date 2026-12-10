package db

import (
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"
)

// The pool keeps a warm pair of connections and recycles each about once a
// day, spread out, instead of reconnecting (and re-preparing every
// statement) every hour.
func TestApplyDefaults_KeepsConnectionsForADay(t *testing.T) {
	cfg, err := pgxpool.ParseConfig("postgres://u:p@localhost:5432/db")
	require.NoError(t, err)
	applyDefaults(cfg)

	require.GreaterOrEqual(t, cfg.MinConns, int32(2))
	require.GreaterOrEqual(t, cfg.MaxConnLifetime, 24*time.Hour)
	require.Positive(t, cfg.MaxConnLifetimeJitter)
}
