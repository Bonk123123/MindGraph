enum IdentityFailure implements Exception {
  invalidUsername,
  invalidEmail,
  invalidPassword,
  invalidRequest,
  invalidCredentials,
  duplicateEmail,
  sessionExpired,
  serviceUnavailable,
  unexpectedResponse,
  storageUnavailable,
  superseded,
}
