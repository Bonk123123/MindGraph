enum Failure implements Exception {
  cancelled,
  timeout,
  offline,
  invalidRequest,
  unauthorized,
  forbidden,
  notFound,
  conflict,
  rateLimited,
  serviceUnavailable,
  unexpectedResponse,
  unknown,
}
