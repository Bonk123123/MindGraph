package profile

import (
	"context"
	"errors"

	"github.com/google/uuid"

	"MindGraph/internal/modules/accounts/application/port"
	"MindGraph/internal/modules/accounts/domain/entity"
)

var (
	ErrNotFound        = errors.New("user not found")
	ErrInvalidInput    = errors.New("invalid request")
	ErrEmailTaken      = errors.New("email already registered")
	ErrWrongPassword   = errors.New("current password is incorrect")
	ErrPasswordChanged = errors.New("password changed during this request")
)

type Repository interface {
	FindProfile(context.Context, uuid.UUID) (entity.User, error)
	UpdateProfile(context.Context, uuid.UUID, *string, *string) (entity.User, error)
	DeleteUser(context.Context, uuid.UUID) error
	PasswordHash(context.Context, uuid.UUID) (string, error)
	ReplacePassword(context.Context, uuid.UUID, string, string) error
	FindSettings(context.Context, uuid.UUID) (entity.UserSettings, error)
	UpdateSettings(context.Context, uuid.UUID, *string, *string) (entity.UserSettings, error)
}

type Service struct {
	repo   Repository
	hasher port.Hasher
}

func NewService(repo Repository, hasher port.Hasher) *Service {
	return &Service{repo: repo, hasher: hasher}
}

func (s *Service) Profile(ctx context.Context, id uuid.UUID) (entity.User, error) {
	return s.repo.FindProfile(ctx, id)
}

func (s *Service) UpdateProfile(ctx context.Context, id uuid.UUID, username, email *string) (entity.User, error) {
	if username == nil && email == nil {
		return entity.User{}, ErrInvalidInput
	}
	if username != nil {
		normalized := entity.NormalizeUsername(*username)
		if !entity.ValidUsername(normalized) {
			return entity.User{}, ErrInvalidInput
		}
		username = &normalized
	}
	if email != nil {
		normalized := entity.NormalizeEmail(*email)
		if !entity.ValidEmail(normalized) {
			return entity.User{}, ErrInvalidInput
		}
		email = &normalized
	}
	return s.repo.UpdateProfile(ctx, id, username, email)
}

func (s *Service) Delete(ctx context.Context, id uuid.UUID) error { return s.repo.DeleteUser(ctx, id) }

func (s *Service) ChangePassword(ctx context.Context, id uuid.UUID, current, next string) error {
	if !entity.CanCheckPassword(current) || !entity.ValidPassword(next) {
		return ErrInvalidInput
	}
	oldHash, err := s.repo.PasswordHash(ctx, id)
	if err != nil {
		return err
	}
	if !s.hasher.Matches(oldHash, current) {
		return ErrWrongPassword
	}
	newHash, err := s.hasher.Hash(next)
	if err != nil {
		return err
	}
	return s.repo.ReplacePassword(ctx, id, oldHash, newHash)
}

func (s *Service) Settings(ctx context.Context, id uuid.UUID) (entity.UserSettings, error) {
	return s.repo.FindSettings(ctx, id)
}

func (s *Service) UpdateSettings(ctx context.Context, id uuid.UUID, locale, zone *string) (entity.UserSettings, error) {
	if locale == nil && zone == nil {
		return entity.UserSettings{}, ErrInvalidInput
	}
	if locale != nil {
		normalized, ok := entity.NormalizeLanguage(*locale)
		if !ok {
			return entity.UserSettings{}, ErrInvalidInput
		}
		locale = &normalized
	}
	if zone != nil {
		normalized, ok := entity.NormalizeTimezone(*zone)
		if !ok {
			return entity.UserSettings{}, ErrInvalidInput
		}
		zone = &normalized
	}
	return s.repo.UpdateSettings(ctx, id, locale, zone)
}
