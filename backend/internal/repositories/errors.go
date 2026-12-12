package repositories

import "github.com/jackc/pgx/v5"

// notFoundError is a repository's answer for a row that does not exist. Its
// text is "<what> not found", which services compare against, and it unwraps
// to pgx.ErrNoRows, which the API answers with 404.
type notFoundError struct{ what string }

func (e *notFoundError) Error() string { return e.what + " not found" }

func (e *notFoundError) Unwrap() error { return pgx.ErrNoRows }

func notFound(what string) error { return &notFoundError{what: what} }
