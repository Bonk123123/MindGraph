package entity

import (
	"errors"
	"math"
	"strings"
	"unicode/utf8"
)

const maxVectorDimensions = 16_000

type Embedding struct {
	Vector []float32
	Model  string
}

func NewEmbedding(model string, vector []float32) (Embedding, error) {
	if strings.TrimSpace(model) == "" || !utf8.ValidString(model) || strings.ContainsRune(model, 0) {
		return Embedding{}, errors.New("invalid embedding model")
	}
	if len(vector) == 0 || len(vector) > maxVectorDimensions {
		return Embedding{}, errors.New("invalid embedding dimensions")
	}
	nonzero := false
	for _, value := range vector {
		if math.IsNaN(float64(value)) || math.IsInf(float64(value), 0) {
			return Embedding{}, errors.New("embedding contains a non-finite value")
		}
		nonzero = nonzero || value != 0
	}
	if !nonzero {
		return Embedding{}, errors.New("zero embedding has no cosine similarity")
	}
	return Embedding{Model: model, Vector: vector}, nil
}
