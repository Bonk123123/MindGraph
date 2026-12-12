package port

type Hasher interface {
	Hash(password string) (string, error)
	Matches(hash, password string) bool
}
