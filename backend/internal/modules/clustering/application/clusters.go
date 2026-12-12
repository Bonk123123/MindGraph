package application

import (
	"context"

	"github.com/google/uuid"

	"MindGraph/internal/modules/clustering/domain/entity"
)

type Store interface {
	List(ctx context.Context, userID uuid.UUID) ([]entity.Cluster, error)
	Get(ctx context.Context, userID, id uuid.UUID) (entity.Cluster, error)
	Update(ctx context.Context, userID, id uuid.UUID, changes entity.Changes) (entity.Cluster, error)
	Delete(ctx context.Context, userID, id uuid.UUID) error
	ListMembers(ctx context.Context, userID, id uuid.UUID) ([]Member, error)
	RemoveMember(ctx context.Context, userID, id, thoughtID uuid.UUID) error
}

type Member struct {
	entity.ClusterMembership
	EntryID uuid.UUID
	Title   string
	Content string
	Type    string
}

type Clusters struct {
	store  Store
	within WriteScope
}

type Writes struct {
	Store        Store
	RefreshGraph func(context.Context, uuid.UUID) error
}

type WriteScope func(context.Context, uuid.UUID, func(Writes) error) error

func NewClusters(store Store, within WriteScope) *Clusters {
	return &Clusters{store: store, within: within}
}

func (s *Clusters) write(ctx context.Context, userID uuid.UUID, run func(Store) error) error {
	return s.within(ctx, userID, func(writes Writes) error {
		if err := run(writes.Store); err != nil {
			return err
		}
		return writes.RefreshGraph(ctx, userID)
	})
}

func (s *Clusters) List(ctx context.Context, userID uuid.UUID) ([]entity.Cluster, error) {
	return s.store.List(ctx, userID)
}

func (s *Clusters) Get(ctx context.Context, userID, id uuid.UUID) (entity.Cluster, error) {
	return s.store.Get(ctx, userID, id)
}

func (s *Clusters) Update(ctx context.Context, userID, id uuid.UUID, changes entity.Changes) (entity.Cluster, error) {
	normalized, err := changes.Normalize()
	if err != nil {
		return entity.Cluster{}, err
	}
	var updated entity.Cluster
	err = s.write(ctx, userID, func(store Store) error {
		var err error
		updated, err = store.Update(ctx, userID, id, normalized)
		return err
	})
	return updated, err
}

func (s *Clusters) Delete(ctx context.Context, userID, id uuid.UUID) error {
	return s.write(ctx, userID, func(store Store) error {
		return store.Delete(ctx, userID, id)
	})
}

func (s *Clusters) ListMembers(ctx context.Context, userID, id uuid.UUID) ([]Member, error) {
	return s.store.ListMembers(ctx, userID, id)
}

func (s *Clusters) RemoveMember(ctx context.Context, userID, id, thoughtID uuid.UUID) error {
	return s.write(ctx, userID, func(store Store) error {
		return store.RemoveMember(ctx, userID, id, thoughtID)
	})
}
