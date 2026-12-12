package http

import "net/http"

const entriesPath = "/entries"

func (h *EntryHandler) Register(mux *http.ServeMux) {
	mux.HandleFunc("POST "+entriesPath, h.Create)
	mux.HandleFunc("GET "+entriesPath, h.serve(false, h.list))
	mux.HandleFunc("GET "+entriesPath+"/{id}", h.serve(true, h.get))
	mux.HandleFunc("PATCH "+entriesPath+"/{id}", h.serve(true, h.update))
	mux.HandleFunc("DELETE "+entriesPath+"/{id}", h.serve(true, h.delete))
}
