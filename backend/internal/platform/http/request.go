package http

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
)

var ErrInvalidJSON = errors.New("invalid JSON body")

func DecodeJSON(w http.ResponseWriter, r *http.Request, maxBytes int64, target any) error {
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxBytes))
	decoder.DisallowUnknownFields()
	err := decoder.Decode(target)
	if err == nil {
		if err = decoder.Decode(new(json.RawMessage)); err == io.EOF {
			return nil
		}
	}
	if IsBodyTooLarge(err) {
		return err
	}
	return ErrInvalidJSON
}

func IsBodyTooLarge(err error) bool {
	var limit *http.MaxBytesError
	return errors.As(err, &limit)
}
