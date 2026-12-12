package api

import (
	"net/http"

	authhttp "MindGraph/internal/modules/accounts/delivery/http/auth"
	userhttp "MindGraph/internal/modules/accounts/delivery/http/profile"
	clusterhttp "MindGraph/internal/modules/clustering/delivery/http"
	graphhttp "MindGraph/internal/modules/graph/delivery/http"
	journalhttp "MindGraph/internal/modules/journal/delivery/http"

	thoughthttp "MindGraph/internal/modules/thinking/delivery/http"
)

func newWithoutDatabase() http.Handler {
	return NewRouter(authhttp.NewHandler(nil),
		journalhttp.NewEntryHandler(nil, nil).Register,
		thoughthttp.NewHandler(nil).Register,
		userhttp.NewHandler(nil).Register,
		thoughthttp.NewRelationHandler(nil).Register,
		clusterhttp.NewHandler(nil).Register,
		graphhttp.NewHandler(nil).Register,
		thoughthttp.RetryRoutes(nil),
		thoughthttp.SearchRoutes(nil),
	)
}

type authentication interface {
	Register(*http.ServeMux)
	RequireAccess(http.Handler) http.Handler
}

// NewRouter registers the API routes and applies access-token authentication.
func NewRouter(auth authentication, routes ...func(*http.ServeMux)) http.Handler {
	public := http.NewServeMux()
	auth.Register(public)
	mux := http.NewServeMux()

	for _, register := range routes {
		register(mux)
	}

	public.Handle("/", auth.RequireAccess(mux))
	return public
}
