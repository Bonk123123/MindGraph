package domain

import "errors"

var (
	ErrNotFound       = errors.New("cluster or member not found")
	ErrInvalidChanges = errors.New("invalid cluster changes")
)
