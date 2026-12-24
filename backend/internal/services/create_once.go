package services

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/replay"
)

// createOnce settles the id of the thing a request is about to make. When an
// earlier try of the request already made it, load reads it back and done is
// true: the request is answered with it and nothing is made again. load also
// publishes its live event: that try may have ended between the two, and
// hearing it twice only makes an app look again.
func createOnce(ctx context.Context, kind string, id *uuid.UUID, load func(uuid.UUID) error) (done bool, err error) {
	if *id != uuid.Nil {
		return false, nil
	}
	made := replay.ID(ctx, kind)
	*id = made
	if !replay.Again(ctx) {
		return false, nil
	}
	err = load(made)
	if errors.Is(err, pgx.ErrNoRows) || isNotFound(err) {
		return false, nil
	}
	return err == nil, err
}
