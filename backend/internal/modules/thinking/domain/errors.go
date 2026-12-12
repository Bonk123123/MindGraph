package domain

import "errors"

var (
	ErrNotFound       = errors.New("thought not found")
	ErrEntryChanged   = errors.New("entry version changed")
	ErrInvalidThought = errors.New("invalid thought")
)
