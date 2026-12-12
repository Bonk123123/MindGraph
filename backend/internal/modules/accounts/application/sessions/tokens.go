package sessions

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"time"

	"MindGraph/internal/modules/accounts/domain/entity"
)

type Tokens struct {
	AccessToken  string
	RefreshToken string
	TokenType    string
	ExpiresIn    int
}

type Lifetimes func(context.Context) (access, refresh time.Duration, err error)

func (s *Service) newSession(ctx context.Context, now time.Time) (Tokens, entity.Session, error) {
	accessTTL, refreshTTL, err := s.lifetimes(ctx)
	if err != nil {
		return Tokens{}, entity.Session{}, err
	}
	access, refresh := newToken(), newToken()
	return Tokens{
		AccessToken:  access,
		RefreshToken: refresh,
		TokenType:    BearerToken,
		ExpiresIn:    int(accessTTL / time.Second),
	}, entity.Session{
		AccessHash:       sha256.Sum256([]byte(access)),
		RefreshHash:      sha256.Sum256([]byte(refresh)),
		AccessExpiresAt:  now.Add(accessTTL),
		RefreshExpiresAt: now.Add(refreshTTL),
	}, nil
}

func newToken() string {
	var raw [tokenBytes]byte
	rand.Read(raw[:])
	return base64.RawURLEncoding.EncodeToString(raw[:])
}

func tokenHash(token string) (entity.TokenHash, error) {
	if len(token) != base64.RawURLEncoding.EncodedLen(tokenBytes) {
		return entity.TokenHash{}, ErrUnauthorized
	}
	if _, err := base64.RawURLEncoding.DecodeString(token); err != nil {
		return entity.TokenHash{}, ErrUnauthorized
	}
	return sha256.Sum256([]byte(token)), nil
}
