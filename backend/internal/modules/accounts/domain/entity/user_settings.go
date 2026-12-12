package entity

import (
	"time"

	"github.com/google/uuid"
)

type UserSettings struct {
	UserID    uuid.UUID
	Language  string
	Timezone  string
	CreatedAt time.Time
	UpdatedAt time.Time
}
