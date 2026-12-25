import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/identity/application/identity_failure.dart';
import 'package:mindgraph/features/identity/application/identity_session.dart';
import 'package:mindgraph/features/identity/domain/credentials.dart';
import 'package:mindgraph/features/identity/domain/session_tokens.dart';
import 'package:mindgraph/features/identity/infrastructure/authenticated_dio_client.dart';
import 'package:mindgraph/features/identity/infrastructure/remote_identity_repository.dart';

import 'fakes.dart';

void main() {
  late FakeIdentityRepository repository;
  late MemorySessionStore store;
  late IdentitySession session;
  late _Adapter adapter;
  late AuthenticatedDioClient client;

  setUp(() async {
    repository = FakeIdentityRepository();
    store = MemorySessionStore(pair('old'));
    session = IdentitySession(repository, store, now: () => now);
    adapter = _Adapter();
    client = AuthenticatedDioClient(
      baseUrl: 'https://api.example.test',
      session: session,
      adapter: adapter,
    );
    addTearDown(session.dispose);
    addTearDown(client.close);
    await session.restored;
  });

  test('concurrent 401s share one rotation and each request retries once', () async {
    final bothStarted = Completer<void>();
    final respondUnauthorized = Completer<void>();
    final rotationStarted = Completer<void>();
    final rotation = Completer<SessionTokens>();
    final rotated = pair('rotated');
    repository.onRefresh = (_) {
      rotationStarted.complete();
      return rotation.future;
    };
    var oldRequests = 0;
    adapter.respond = (request) async {
      if (request.headers['Authorization'] == 'Bearer access-old') {
        if (++oldRequests == 2) bothStarted.complete();
        await respondUnauthorized.future;
        return _unauthorized();
      }
      expect(store.saved, same(rotated));
      return request.path.endsWith('/second') ? _unauthorized() : _ok();
    };

    final first = client.request(HttpMethod.get, '/first');
    final rejected = expectLater(
      client.request(HttpMethod.get, '/second'),
      throwsA(Failure.unauthorized),
    );
    await bothStarted.future;
    respondUnauthorized.complete();
    await rotationStarted.future;
    await Future<void>.delayed(Duration.zero);
    expect(repository.refreshed, ['refresh-old']);
    expect(adapter.requests, hasLength(2));
    expect(store.saved?.accessToken, 'access-old');
    rotation.complete(rotated);

    expect(await first, {'ok': true});
    await rejected;
    _expectHeaders(adapter.requests, '/first', ['access-old', 'access-rotated']);
    _expectHeaders(adapter.requests, '/second', ['access-old', 'access-rotated']);
    expect(repository.refreshed, ['refresh-old']);
    expect(store.writes, [rotated]);
  });

  test('a delayed 401 uses the already rotated pair', () async {
    final slowStarted = Completer<void>();
    final slowResponse = Completer<ResponseBody>();
    repository.onRefresh = (_) async => pair('rotated');
    adapter.respond = (request) async {
      if (request.headers['Authorization'] == 'Bearer access-rotated') {
        return _ok();
      }
      if (request.path.endsWith('/slow')) {
        slowStarted.complete();
        return slowResponse.future;
      }
      return _unauthorized();
    };

    final slow = client.request(HttpMethod.get, '/slow');
    await slowStarted.future;
    expect(await client.request(HttpMethod.get, '/fast'), {'ok': true});
    slowResponse.complete(_unauthorized());
    expect(await slow, {'ok': true});

    expect(repository.refreshed, ['refresh-old']);
    _expectHeaders(adapter.requests, '/slow', ['access-old', 'access-rotated']);
  });

  test('POST replay preserves inputs and waits for storage', () async {
    final writing = Completer<void>();
    final finishWrite = Completer<void>();
    final rotated = pair('rotated');
    repository.onRefresh = (_) async => rotated;
    store.onWrite = (_) {
      writing.complete();
      return finishWrite.future;
    };
    SessionTokens? storedAtReplay;
    adapter.respond = (request) async {
      if (request.headers['Authorization'] == 'Bearer access-old') {
        return _unauthorized();
      }
      storedAtReplay = store.saved;
      return _ok();
    };
    final labels = ['original'];
    final body = <String, Object?>{'labels': labels};
    final query = {'view': 'original'};
    final request = client.request(
      HttpMethod.post,
      '/protected',
      body: body,
      queryParameters: query,
    );

    await writing.future;
    await Future<void>.delayed(Duration.zero);
    expect(adapter.requests, hasLength(1));
    expect(store.saved?.refreshToken, 'refresh-old');
    labels.add('added after the first attempt');
    query['view'] = 'edited';
    finishWrite.complete();

    expect(await request, {'ok': true});
    expect(storedAtReplay, same(rotated));
    expect(store.saved, same(rotated));
    expect(repository.refreshed, ['refresh-old']);
    _expectHeaders(adapter.requests, '/protected', [
      'access-old',
      'access-rotated',
    ]);
    expect(adapter.requests, hasLength(2));
    for (final attempt in adapter.requests) {
      expect(attempt.method, 'POST');
      expect(attempt.uri.queryParameters, {'view': 'original'});
      expect(jsonDecode(attempt.data as String), {
        'labels': ['original'],
      });
    }
  });

  test('a delayed 401 shares a failed rotation with its request cohort', () async {
    final slowStarted = Completer<void>();
    final slowResponse = Completer<ResponseBody>();
    repository.onRefresh = (_) async => throw IdentityFailure.serviceUnavailable;
    adapter.respond = (request) async {
      if (request.headers['Authorization'] == 'Bearer access-rotated') {
        return _ok();
      }
      if (request.path.endsWith('/slow')) {
        slowStarted.complete();
        return slowResponse.future;
      }
      return _unauthorized();
    };

    final delayed = expectLater(
      client.request(HttpMethod.get, '/slow'),
      throwsA(Failure.serviceUnavailable),
    );
    await slowStarted.future;
    await expectLater(
      client.request(HttpMethod.get, '/fast'),
      throwsA(Failure.serviceUnavailable),
    );
    slowResponse.complete(_unauthorized());
    await delayed;
    expect(repository.refreshed, ['refresh-old']);

    repository.onRefresh = (_) async => pair('rotated');
    expect(await client.request(HttpMethod.get, '/new'), {'ok': true});
    expect(repository.refreshed, ['refresh-old', 'refresh-old']);
  });

  test('sign-out during rotation revokes the new pair without replay', () async {
    final rotationStarted = Completer<void>();
    final rotation = Completer<SessionTokens>();
    repository.onRefresh = (_) {
      rotationStarted.complete();
      return rotation.future;
    };
    adapter.respond = (_) async => _unauthorized();

    final request = expectLater(
      client.request(HttpMethod.get, '/protected'),
      throwsA(Failure.cancelled),
    );
    await rotationStarted.future;
    final logout = session.signOut();
    expect(session.state.status, SessionStatus.signedOut);
    rotation.complete(pair('rotated'));
    await Future.wait([request, logout]);

    expect(adapter.requests, hasLength(1));
    expect(repository.revoked, ['refresh-rotated']);
    expect(store.saved, isNull);
    expect(store.writes, isEmpty);
  });

  test('a 401 from a superseded user is never retried as the new user', () async {
    final started = Completer<void>();
    final response = Completer<ResponseBody>();
    adapter.respond = (_) {
      started.complete();
      return response.future;
    };
    repository.onSignIn = (_) async => pair('different-user');

    final request = expectLater(
      client.request(HttpMethod.get, '/protected'),
      throwsA(Failure.cancelled),
    );
    await started.future;
    await session.signIn('b@example.test', 'password');
    response.complete(_unauthorized());
    await request;

    expect(adapter.requests, hasLength(1));
    expect(repository.refreshed, isEmpty);
    expect(store.saved?.accessToken, 'access-different-user');
  });

  test('session replacement discards a late successful response', () async {
    final started = Completer<void>();
    final response = Completer<ResponseBody>();
    final replacement = pair('replacement');
    repository.onSignIn = (_) async => replacement;
    adapter.respond = (_) {
      started.complete();
      return response.future;
    };

    final rejected = expectLater(
      client.request(HttpMethod.get, '/protected'),
      throwsA(Failure.cancelled),
    );
    await started.future;
    await session.invalidateLocalSession(sessionId: session.state.sessionId!);
    await session.signIn('other@example.test', 'password');
    response.complete(_ok());
    await rejected;

    expect(adapter.requests, hasLength(1));
    expect(repository.refreshed, isEmpty);
    expect(store.saved, same(replacement));
  });

  test('cancelling a request waiting on refresh suppresses its replay', () async {
    final refreshStarted = Completer<void>();
    final rotation = Completer<SessionTokens>();
    repository.onRefresh = (_) {
      refreshStarted.complete();
      return rotation.future;
    };
    adapter.respond = (_) async => _unauthorized();
    final cancellation = CancelToken();

    final request = expectLater(
      client.request(HttpMethod.get, '/protected', cancelToken: cancellation),
      throwsA(Failure.cancelled),
    );
    await refreshStarted.future;
    cancellation.cancel();
    await request;
    rotation.complete(pair('rotated'));
    await session.refresh();

    expect(adapter.requests, hasLength(1));
    expect(repository.refreshed, ['refresh-old']);
    expect(store.saved?.accessToken, 'access-rotated');
  });

  test('public auth calls use the backend fields and map auth failures', () async {
    final remoteAdapter = _Adapter();
    final transport = createDioClient(
      baseUrl: 'https://api.example.test',
      adapter: remoteAdapter,
    );
    addTearDown(transport.close);
    final remote = RemoteIdentityRepository(
      AuthDataSource(transport),
      now: () => now,
    );
    const body = '{"access_token":"access","refresh_token":"refresh",'
        '"token_type":"Bearer","expires_in":60}';
    var status = 201;
    var response = body;
    remoteAdapter.respond = (_) async =>
        ResponseBody.fromString(response, status);

    final registration = RegistrationCredentials(
      ' Example ',
      ' A@Example.test ',
      'password',
    );
    final registered = await remote.register(registration);
    expect(registered.accessToken, 'access');
    expect(registered.refreshToken, 'refresh');
    expect(registered.accessExpiresAt, now.add(const Duration(seconds: 60)));
    status = 200;
    await remote.signIn(registration.signIn);
    await remote.refresh(registered.refreshToken);
    status = 204;
    response = '';
    await remote.signOut(registered.refreshToken);

    expect(remoteAdapter.requests.map((request) => request.uri.path), [
      '/auth/register',
      '/auth/login',
      '/auth/refresh',
      '/auth/logout',
    ]);
    expect(remoteAdapter.requests.map((request) => request.method), [
      'POST',
      'POST',
      'POST',
      'POST',
    ]);
    expect(
      remoteAdapter.requests.map((request) => jsonDecode(request.data as String)),
      [
        {'username': 'Example', 'email': 'a@example.test', 'password': 'password'},
        {'email': 'a@example.test', 'password': 'password'},
        {'refresh_token': 'refresh'},
        {'refresh_token': 'refresh'},
      ],
    );
    expect(
      remoteAdapter.requests.every(
        (request) => request.headers['Authorization'] == null,
      ),
      isTrue,
    );

    status = 401;
    await expectLater(
      remote.signIn(registration.signIn),
      throwsA(IdentityFailure.invalidCredentials),
    );
    status = 409;
    await expectLater(
      remote.register(registration),
      throwsA(IdentityFailure.duplicateEmail),
    );
    status = 503;
    await expectLater(
      remote.signIn(registration.signIn),
      throwsA(IdentityFailure.serviceUnavailable),
    );
    status = 200;
    response = body.replaceFirst('Bearer', 'Other');
    await expectLater(
      remote.refresh(registered.refreshToken),
      throwsA(IdentityFailure.unexpectedResponse),
    );
  });
}

void _expectHeaders(
  List<RequestOptions> requests,
  String path,
  List<String> tokens,
) {
  expect(
    requests
        .where((request) => request.uri.path.endsWith(path))
        .map((request) => request.headers['Authorization']),
    tokens.map((token) => 'Bearer $token'),
  );
}

ResponseBody _unauthorized() => ResponseBody.fromString('', 401);
ResponseBody _ok() => ResponseBody.fromString('{"ok":true}', 200);

final class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  late Future<ResponseBody> Function(RequestOptions) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}
