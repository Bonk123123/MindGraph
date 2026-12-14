import 'dart:async';

import '../domain/credentials.dart';
import '../domain/identity_repository.dart';
import '../domain/session_tokens.dart';
import 'identity_failure.dart';

enum SessionStatus { restoring, signedOut, authenticating, signedIn }

typedef SessionState = ({
  SessionStatus status,
  IdentityFailure? failure,
  Object? sessionId,
});

final class SessionAccess {
  const SessionAccess._(this.sessionId, this.tokens, this._rotation);

  final Object sessionId;
  final SessionTokens tokens;
  final _RefreshAttempt _rotation;
}

final class IdentitySession {
  IdentitySession(this._identity, this._store, {DateTime Function()? now})
    : _now = now ?? DateTime.now {
    restored = _restore();
  }

  final IdentityRepository _identity;
  final SessionStore _store;
  final DateTime Function() _now;
  final _changes = StreamController<SessionState>.broadcast();
  // Provider recreation can overlap an outstanding platform storage operation.
  static final _diskOperations = Expando<Future<void>>();
  Future<SessionTokens?>? _startupRead;
  late final Future<void> restored;
  SessionState _state = (
    status: SessionStatus.restoring,
    failure: null,
    sessionId: null,
  );
  _ActiveSession? _active;
  Object _sessionId = Object();
  bool _disposed = false;

  SessionState get state => _state;
  Stream<SessionState> get changes => _changes.stream;

  Future<void> register(String username, String email, String password) async {
    final credentials = _validate(
      () => RegistrationCredentials(username, email, password),
    );
    await _establish(() => _identity.register(credentials));
  }

  Future<void> signIn(String email, String password) async {
    final credentials = _validate(() => SignInCredentials(email, password));
    await _establish(() => _identity.signIn(credentials));
  }

  Future<void> invalidateLocalSession({Object? sessionId}) async {
    if (sessionId != null && !isCurrent(sessionId)) return;
    await _clearLocal();
  }

  Future<void> signOut() async {
    final active = _active;
    final startup = _startupRead;
    try {
      await _clearLocal();
    } on IdentityFailure {
      try {
        await _revokeSession(active, startup);
      } on IdentityFailure {
        // Report the local persistence failure when both operations fail.
      }
      rethrow;
    }
    await _revokeSession(active, startup);
  }

  Future<void> _revokeSession(
    _ActiveSession? active,
    Future<SessionTokens?>? startup,
  ) async {
    if (active != null) {
      try {
        await active.refreshing;
      } on IdentityFailure {
        // Revoke the last token issued even if rotation could not be saved.
      }
      await _revoke(active.latestRefreshToken);
    } else if (startup != null) {
      final saved = await startup;
      if (saved != null) await _revoke(saved.refreshToken);
    }
  }

  bool isCurrent(Object sessionId) =>
      !_disposed && identical(sessionId, _sessionId);

  Future<SessionAccess> access() async {
    final sessionId = _sessionId;
    await _waitForRestoration(sessionId);
    final active = _requireActive(sessionId);
    final inFlight = active.refreshing;
    if (inFlight != null) return inFlight;
    if (active.tokens.isExpired(_now())) {
      return _refresh(sessionId, active);
    }
    return active.access(sessionId);
  }

  Future<void> refresh() async {
    final sessionId = _sessionId;
    await _waitForRestoration(sessionId);
    await _refresh(sessionId, _requireActive(sessionId));
  }

  Future<void> _waitForRestoration(Object sessionId) async {
    if (_state.status != SessionStatus.restoring) return;
    await restored;
    final failure = _state.failure;
    if (isCurrent(sessionId) && failure != null) throw failure;
  }

  Future<SessionAccess> recover(SessionAccess failed) async {
    final sessionId = failed.sessionId;
    final active = _requireActive(sessionId);
    final attempted = failed._rotation.result;
    if (attempted == null) return _refresh(sessionId, active);

    // Keep this request's outcome even if a newer request starts a rotation.
    await attempted;
    _requireCurrent(sessionId);
    final inFlight = active.refreshing;
    if (inFlight != null) return inFlight;
    return active.access(sessionId);
  }

  Future<void> _restore() async {
    final sessionId = _sessionId;
    final read = _serialize(_store.read);
    _startupRead = read;
    try {
      final tokens = await read;
      if (!isCurrent(sessionId)) return;
      if (tokens == null) {
        _publish(SessionStatus.signedOut);
        return;
      }

      final active = _active = _ActiveSession(tokens);
      if (tokens.isExpired(_now())) {
        await _refresh(sessionId, active);
      } else {
        _publish(SessionStatus.signedIn);
      }
    } on IdentityFailure catch (failure) {
      if (isCurrent(sessionId)) {
        _publish(
          _active == null ? SessionStatus.signedOut : SessionStatus.signedIn,
          failure,
        );
      }
    } finally {
      _startupRead = null;
    }
  }

  Future<void> _establish(Future<SessionTokens> Function() issue) async {
    final previous = _active;
    final startup = _startupRead;
    final sessionId = _advance();
    final clearing = _serialize(_store.clear);
    _publish(SessionStatus.authenticating);
    if (previous != null || startup != null) {
      final revocation = _revokeSession(previous, startup);
      unawaited(revocation.onError<IdentityFailure>((_, _) {}));
    }
    try {
      await clearing;
      _requireCurrent(sessionId);
      final tokens = await issue();
      try {
        await _commit(sessionId, tokens);
        _requireCurrent(sessionId);
      } on IdentityFailure {
        await _revokeBestEffort(tokens.refreshToken);
        rethrow;
      }
      _active = _ActiveSession(tokens);
      _publish(SessionStatus.signedIn);
    } on IdentityFailure catch (failure) {
      if (isCurrent(sessionId)) _publish(SessionStatus.signedOut, failure);
      rethrow;
    }
  }

  Future<void> _revokeBestEffort(String refreshToken) async {
    try {
      await _revoke(refreshToken);
    } on IdentityFailure {
      // The remote credentials cannot be used by this local session.
    }
  }

  Future<void> _revoke(String refreshToken) async {
    try {
      await _identity.signOut(refreshToken);
    } on IdentityFailure catch (failure) {
      if (failure != IdentityFailure.sessionExpired) rethrow;
    }
  }

  Future<SessionAccess> _refresh(Object sessionId, _ActiveSession active) {
    final inFlight = active.refreshing;
    if (inFlight != null) return inFlight;
    final attempt = active.nextRotation;
    active.nextRotation = _RefreshAttempt();
    final rotation = _rotate(sessionId, active).whenComplete(() {
      active.refreshing = null;
    });
    attempt.result = rotation;
    active.refreshing = rotation;
    return rotation;
  }

  Future<SessionAccess> _rotate(Object sessionId, _ActiveSession active) async {
    try {
      final tokens = await _identity.refresh(active.tokens.refreshToken);
      active.latestRefreshToken = tokens.refreshToken;
      _requireCurrent(sessionId);
      await _commit(sessionId, tokens);
      _requireCurrent(sessionId);
      active.tokens = tokens;
      _publish(SessionStatus.signedIn);
      return active.access(sessionId);
    } on IdentityFailure catch (failure) {
      if (_disposed &&
          identical(sessionId, _sessionId) &&
          active.latestRefreshToken != active.tokens.refreshToken) {
        unawaited(_revokeBestEffort(active.latestRefreshToken));
      }
      _requireCurrent(sessionId);
      if (failure == IdentityFailure.sessionExpired ||
          failure == IdentityFailure.storageUnavailable ||
          failure == IdentityFailure.unexpectedResponse) {
        try {
          await _clearLocal(failure);
        } finally {
          if (failure != IdentityFailure.sessionExpired) {
            unawaited(_revokeBestEffort(active.latestRefreshToken));
          }
        }
      }
      rethrow;
    }
  }

  Future<void> _commit(Object sessionId, SessionTokens tokens) =>
      _serialize(() async {
        _requireCurrent(sessionId);
        try {
          await _store.write(tokens);
        } on IdentityFailure {
          // A platform write can fail after modifying the stored record.
          await _store.clear();
          rethrow;
        }
        if (_disposed) {
          await _store.clear();
          throw IdentityFailure.superseded;
        }
      });

  Future<void> _clearLocal([IdentityFailure? failure]) async {
    final sessionId = _advance();
    final clearing = _serialize(_store.clear);
    _publish(SessionStatus.signedOut, failure);
    try {
      await clearing;
    } on IdentityFailure catch (failure) {
      if (isCurrent(sessionId)) _publish(SessionStatus.signedOut, failure);
      rethrow;
    }
  }

  Object _advance() {
    if (_disposed) throw IdentityFailure.superseded;
    _active = null;
    // Only the operation superseding startup can revoke its stored session.
    _startupRead = null;
    return _sessionId = Object();
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final previous = _diskOperations[_store] ?? Future<void>.value();
    final operation = previous.then((_) => action());
    _diskOperations[_store] = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  _ActiveSession _requireActive(Object sessionId) {
    _requireCurrent(sessionId);
    return _active ?? (throw IdentityFailure.sessionExpired);
  }

  void _requireCurrent(Object sessionId) {
    if (!isCurrent(sessionId)) throw IdentityFailure.superseded;
  }

  void _publish(SessionStatus status, [IdentityFailure? failure]) {
    if (_disposed) return;
    _state = (
      status: status,
      failure: failure,
      sessionId: status == SessionStatus.signedIn ? _sessionId : null,
    );
    _changes.add(_state);
  }

  T _validate<T>(T Function() make) {
    try {
      return make();
    } on InvalidCredential catch (field) {
      throw switch (field) {
        InvalidCredential.username => IdentityFailure.invalidUsername,
        InvalidCredential.email => IdentityFailure.invalidEmail,
        InvalidCredential.password => IdentityFailure.invalidPassword,
      };
    }
  }

  void dispose() {
    _disposed = true;
    if (_active?.refreshing != null) {
      // Rotation may have invalidated the previous pair on the server.
      // Queue removal before another coordinator can restore that pair.
      unawaited(_serialize(_store.clear).onError<IdentityFailure>((_, _) {}));
    }
    _active = null;
    unawaited(_changes.close());
  }
}

final class _ActiveSession {
  _ActiveSession(this.tokens) : latestRefreshToken = tokens.refreshToken;

  SessionTokens tokens;
  String latestRefreshToken;
  _RefreshAttempt nextRotation = _RefreshAttempt();
  Future<SessionAccess>? refreshing;

  SessionAccess access(Object sessionId) =>
      SessionAccess._(sessionId, tokens, nextRotation);
}

final class _RefreshAttempt {
  Future<SessionAccess>? result;
}
