package contract

import "errors"

var ErrSourceNotFound = errors.New("entry not found")

type Source struct {
	Content string
	Version int
}
