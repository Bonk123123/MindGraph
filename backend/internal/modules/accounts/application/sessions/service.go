package sessions

import (
	"context"
	"errors"
	"time"

	"MindGraph/internal/modules/accounts/application/port"
	"MindGraph/internal/modules/accounts/domain/entity"
	"github.com/google/uuid"
)

var (
	ErrInvalidInput = errors.New("invalid request")
	ErrUnauthorized = errors.New("invalid credentials or token")
	ErrEmailTaken   = errors.New("email already registered")
)

type Repository interface {
	Register(context.Context, entity.User, entity.Session) error
	UserByEmail(context.Context, string) (entity.User, error)
	CreateSession(context.Context, uuid.UUID, string, string, entity.Session) error
	Rotate(context.Context, entity.TokenHash, entity.Session) error
	Revoke(context.Context, entity.TokenHash) error
	Authenticate(context.Context, entity.TokenHash) (uuid.UUID, error)
}

type Service struct {
	repo      Repository
	hasher    port.Hasher
	dummyHash string
	lifetimes Lifetimes
}

func NewService(repo Repository, hasher port.Hasher, lifetimes Lifetimes) (*Service, error) {
	hash, err := hasher.Hash(dummyPassword)
	if err != nil {
		return nil, err
	}
	return &Service{repo: repo, hasher: hasher, dummyHash: hash, lifetimes: lifetimes}, nil
}

func (s *Service) Register(ctx context.Context, username, email, password string) (Tokens, error) {
	username = entity.NormalizeUsername(username)
	email = entity.NormalizeEmail(email)
	if !entity.ValidUsername(username) || !entity.ValidEmail(email) || !entity.ValidPassword(password) {
		return Tokens{}, ErrInvalidInput
	}
	hash, err := s.hasher.Hash(password)
	if err != nil {
		return Tokens{}, err
	}
	now := time.Now().UTC()
	user := entity.User{ID: uuid.New(), Username: username, Email: email, PasswordHash: hash, CreatedAt: now, UpdatedAt: now}
	tokens, session, err := s.newSession(ctx, now)
	if err != nil {
		return Tokens{}, err
	}
	if err := s.repo.Register(ctx, user, session); err != nil {
		return Tokens{}, err
	}
	return tokens, nil
}

func (s *Service) Login(ctx context.Context, email, password string) (Tokens, error) {
	email = entity.NormalizeEmail(email)
	if !entity.CanLookUpEmail(email) || !entity.CanCheckPassword(password) {
		return Tokens{}, ErrUnauthorized
	}
	user, err := s.repo.UserByEmail(ctx, email)
	if errors.Is(err, ErrUnauthorized) {
		s.hasher.Matches(s.dummyHash, password)
		return Tokens{}, ErrUnauthorized
	}
	if err != nil {
		return Tokens{}, err
	}
	if !s.hasher.Matches(user.PasswordHash, password) {
		return Tokens{}, ErrUnauthorized
	}
	tokens, session, err := s.newSession(ctx, time.Now().UTC())
	if err != nil {
		return Tokens{}, err
	}
	if err := s.repo.CreateSession(ctx, user.ID, email, user.PasswordHash, session); err != nil {
		return Tokens{}, err
	}
	return tokens, nil
}

func (s *Service) Refresh(ctx context.Context, refresh string) (Tokens, error) {
	hash, err := tokenHash(refresh)
	if err != nil {
		return Tokens{}, err
	}
	tokens, session, err := s.newSession(ctx, time.Now().UTC())
	if err != nil {
		return Tokens{}, err
	}
	if err := s.repo.Rotate(ctx, hash, session); err != nil {
		return Tokens{}, err
	}
	return tokens, nil
}

func (s *Service) Logout(ctx context.Context, refresh string) error {
	hash, err := tokenHash(refresh)
	if err != nil {
		return err
	}
	return s.repo.Revoke(ctx, hash)
}

func (s *Service) Authenticate(ctx context.Context, access string) (uuid.UUID, error) {
	hash, err := tokenHash(access)
	if err != nil {
		return uuid.Nil, err
	}
	return s.repo.Authenticate(ctx, hash)
}
