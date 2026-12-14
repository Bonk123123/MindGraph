import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/identity_session.dart';

final class SessionController extends StateNotifier<SessionState> {
  SessionController(this._session) : super(_session.state) {
    _subscription = _session.changes.listen((_) => _syncState());
  }

  final IdentitySession _session;
  late final StreamSubscription<SessionState> _subscription;

  Future<void> get restored => _run(() => _session.restored);

  Future<void> register(String username, String email, String password) =>
      _run(() => _session.register(username, email, password));

  Future<void> signIn(String email, String password) =>
      _run(() => _session.signIn(email, password));

  Future<void> refresh() => _run(_session.refresh);

  Future<void> signOut() => _run(_session.signOut);

  Future<void> invalidateLocalSession({Object? sessionId}) =>
      _run(() => _session.invalidateLocalSession(sessionId: sessionId));

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } finally {
      // The operation may finish before the broadcast event is delivered.
      _syncState();
    }
  }

  void _syncState() {
    final current = _session.state;
    if (mounted && state != current) state = current;
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
