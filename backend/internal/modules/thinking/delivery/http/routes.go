package http

import "net/http"

const thoughtsPath = "/thoughts"

func (h *Handler) Register(mux *http.ServeMux) {
	mux.HandleFunc("POST /entries/{id}/thoughts", h.serve(h.create))
	mux.HandleFunc("GET /entries/{id}/thoughts", h.serve(h.list))
	mux.HandleFunc("GET "+thoughtsPath+"/{id}", h.serve(h.get))
	mux.HandleFunc("PATCH "+thoughtsPath+"/{id}", h.serve(h.update))
	mux.HandleFunc("DELETE "+thoughtsPath+"/{id}", h.serve(h.delete))
}
