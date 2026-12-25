enum JournalFailure implements Exception {
  cancelled,
  unavailable,
  unauthorized,
  notFound,
  conflict,
  invalidRequest,
  unexpectedResponse,
}
