package db

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"
)

func uuidTestPool(t *testing.T) *pgxpool.Pool {
	t.Helper()
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	cfg, err := pgxpool.ParseConfig(url)
	require.NoError(t, err)
	applyDefaults(cfg)
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	require.NoError(t, err)
	t.Cleanup(pool.Close)
	return pool
}

// Ids keep their value through every way the app sends and reads them.
func TestPoolUUIDs(t *testing.T) {
	pool := uuidTestPool(t)
	ctx := context.Background()
	a, b := uuid.New(), uuid.New()

	var text string
	var back uuid.UUID
	require.NoError(t, pool.QueryRow(ctx, "SELECT $1::uuid::text, $1::uuid", a).Scan(&text, &back))
	require.Equal(t, a.String(), text)
	require.Equal(t, a, back)

	var some, none *uuid.UUID
	require.NoError(t, pool.QueryRow(ctx, "SELECT $1::uuid, NULL::uuid", &b).Scan(&some, &none))
	require.NotNil(t, some)
	require.Equal(t, b, *some)
	require.Nil(t, none)

	var missing *uuid.UUID
	var isNull bool
	require.NoError(t, pool.QueryRow(ctx, "SELECT $1::uuid IS NULL", missing).Scan(&isNull))
	require.True(t, isNull)

	// A NULL read into a plain id leaves it as it was, as uuid.UUID's Scan does.
	kept := a
	require.NoError(t, pool.QueryRow(ctx, "SELECT NULL::uuid").Scan(&kept))
	require.Equal(t, a, kept)

	var ids []uuid.UUID
	require.NoError(t, pool.QueryRow(ctx, "SELECT ARRAY[$1::uuid, $2::uuid]", a, b).Scan(&ids))
	require.Equal(t, []uuid.UUID{a, b}, ids)

	var matched int
	require.NoError(t, pool.QueryRow(ctx,
		"SELECT count(*) FROM unnest(ARRAY[$1::uuid, $2::uuid]) x WHERE x = ANY($3)", a, b, []uuid.UUID{b, uuid.New()},
	).Scan(&matched))
	require.Equal(t, 1, matched)

	var nullable uuid.NullUUID
	require.NoError(t, pool.QueryRow(ctx, "SELECT $1::uuid", a).Scan(&nullable))
	require.True(t, nullable.Valid)
	require.Equal(t, a, nullable.UUID)
}
