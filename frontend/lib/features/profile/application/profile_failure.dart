enum ProfileFailure implements Exception {
  invalidInput,
  emailTaken,
  wrongPassword,
  passwordChanged,
  unavailable,
  sessionCleanup,
}
