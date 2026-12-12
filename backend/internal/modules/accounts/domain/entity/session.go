package entity

import (
	"crypto/sha256"
	"time"
)

type TokenHash = [sha256.Size]byte

type Session struct {
	AccessHash, RefreshHash           TokenHash
	AccessExpiresAt, RefreshExpiresAt time.Time
}
