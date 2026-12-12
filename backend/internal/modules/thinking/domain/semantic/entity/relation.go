package entity

import (
	"bytes"
	"time"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/domain/semantic"
)

type Relation struct {
	ID         uuid.UUID
	UserID     uuid.UUID
	SourceID   uuid.UUID
	TargetID   uuid.UUID
	Similarity float64
	CreatedAt  time.Time
}

func NewRelation(userID, sourceID, targetID uuid.UUID, similarity float64) (Relation, error) {
	if userID == uuid.Nil || sourceID == uuid.Nil || targetID == uuid.Nil ||
		sourceID == targetID || !ValidSimilarity(similarity) {
		return Relation{}, domain.ErrInvalidRelation
	}
	if bytes.Compare(sourceID[:], targetID[:]) > 0 {
		sourceID, targetID = targetID, sourceID
	}
	return Relation{
		ID: uuid.New(), UserID: userID, SourceID: sourceID, TargetID: targetID,
		Similarity: similarity, CreatedAt: time.Now().UTC(),
	}, nil
}

func ValidSimilarity(value float64) bool {
	return value >= -1 && value <= 1
}
