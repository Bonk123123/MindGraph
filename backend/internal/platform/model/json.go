package model

import "context"

type JSONRequest struct {
	Task, Instructions, Input string
	SchemaName                string
	Schema                    map[string]any
	MaxOutputTokens           int64
}

type JSONGenerator interface {
	GenerateJSON(context.Context, JSONRequest) (string, error)
}
