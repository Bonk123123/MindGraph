package http

const (
	AccountBodyLimit  = 4 * 1024
	DocumentBodyLimit = 256 * 1024

	ContentTypeHeader  = "Content-Type"
	JSONContentType    = "application/json"
	CacheControlHeader = "Cache-Control"
	NoStore            = "no-store"
	InternalError      = "internal server error"
	BodyTooLarge       = "request body too large"
	ServiceUnavailable = "service unavailable"
	Unauthorized       = "unauthorized"
	IDParam            = "id"
	LocationHeader     = "Location"
)
