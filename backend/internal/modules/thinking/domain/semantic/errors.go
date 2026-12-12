package domain

import "errors"

var (
	ErrNotFound        = errors.New("relation or thought not found")
	ErrInvalidRelation = errors.New("invalid relation")
	ErrRelationExists  = errors.New("relation already exists")
	ErrRelationLimit   = errors.New("thought has reached its relation limit")
)
