@TestOn('browser')
library;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/core/network/http_adapter.dart'
    if (dart.library.js_interop) 'package:mindgraph/core/network/http_adapter_web.dart';

const _fixtureOrigin = 'http://127.0.0.1:18374';

void main() {
  late DioClient client;

  setUp(() {
    client = createDioClient(
      baseUrl: _fixtureOrigin,
      readAccessToken: () async => 'browser-test-token',
    );
    addTearDown(client.close);
  });

  test('Fetch handles protected JSON, Go text errors, and empty 204', () async {
    const entry = {'text': 'Тестовая запись'};
    expect(
      await client.request(
        HttpMethod.post,
        '/entries',
        body: entry,
        authenticated: true,
      ),
      entry,
    );
    expect(await client.request(HttpMethod.get, '/empty'), isNull);
    await expectLater(
      client.request(HttpMethod.get, '/unavailable'),
      throwsA(Failure.serviceUnavailable),
    );
  });

  test('Fetch does not follow a protected POST redirect', () async {
    final before = await _fixtureState(client);
    await expectLater(
      client.request(
        HttpMethod.post,
        '/redirect',
        body: const {'text': 'Тестовая запись'},
        authenticated: true,
      ),
      throwsA(Failure.unexpectedResponse),
    );
    final after = await _fixtureState(client);
    expect(after['redirectHits'], before['redirectHits']);
  });

  test(
    'Fetch preserves literal query values without sending a bearer',
    () async {
      await client.request(
        HttpMethod.post,
        '/entries',
        body: const {'text': 'Тестовая запись'},
        authenticated: true,
      );

      const query = 'запись + & = # % / ?';
      expect(
        await client.request(
          HttpMethod.get,
          '/query',
          queryParameters: const {'q': query},
        ),
        {'q': query},
      );
    },
  );

  test('cancelling while Fetch reads the body closes the request', () async {
    final token = CancelToken();
    addTearDown(token.cancel);
    final cancelled = expectLater(
      client.request(HttpMethod.get, '/stall', cancelToken: token),
      throwsA(Failure.cancelled),
    );
    await _waitForPendingRequests(client, 1);
    token.cancel();
    await cancelled;
    await _waitForPendingRequests(client, 0);
  });

  test('cancelling one Fetch leaves a concurrent response open', () async {
    final firstToken = CancelToken();
    final secondToken = CancelToken();
    addTearDown(firstToken.cancel);
    addTearDown(secondToken.cancel);
    final firstStatus = expectLater(
      client.request(HttpMethod.get, '/stall', cancelToken: firstToken),
      throwsA(Failure.cancelled),
    );
    var secondCancelled = false;
    final secondStatus = expectLater(
      client.request(HttpMethod.get, '/stall', cancelToken: secondToken),
      throwsA(Failure.cancelled),
    ).then((_) {
      secondCancelled = true;
    });

    await _waitForPendingRequests(client, 2);
    firstToken.cancel();
    await firstStatus;
    await _waitForPendingRequests(client, 1);
    expect(await client.request(HttpMethod.get, '/empty'), isNull);
    expect((await _fixtureState(client))['pendingRequests'], 1);
    expect(secondCancelled, isFalse);

    secondToken.cancel();
    await secondStatus;
    await _waitForPendingRequests(client, 0);
  });

  test('Fetch times out while the response body stalls', () async {
    final adapter = createHttpAdapter();
    addTearDown(() => adapter.close(force: true));
    await expectLater(
      adapter.fetch(
        RequestOptions(
          method: 'GET',
          path: '$_fixtureOrigin/stall',
          receiveTimeout: const Duration(seconds: 1),
        ),
        null,
        null,
      ),
      throwsA(
        isA<DioException>().having(
          (error) => error.type,
          'type',
          DioExceptionType.receiveTimeout,
        ),
      ),
    );
    await _waitForPendingRequests(client, 0);
  });

  test('Fetch maps a dropped connection to an offline failure', () async {
    await expectLater(
      client.request(HttpMethod.get, '/disconnect'),
      throwsA(Failure.offline),
    );
  });

  test('Fetch maps a truncated success body to an offline failure', () async {
    await expectLater(
      client.request(HttpMethod.get, '/truncated'),
      throwsA(Failure.offline),
    );
  });

  test('Fetch maps a 503 and closes the stalled error body', () async {
    await expectLater(
      client
          .request(HttpMethod.get, '/stalled-error')
          .timeout(const Duration(seconds: 5)),
      throwsA(Failure.serviceUnavailable),
    );
    await _waitForPendingRequests(client, 0);
  });
}

Future<Map<String, Object?>> _fixtureState(DioClient client) async =>
    await client.request(HttpMethod.get, '/state') as Map<String, Object?>;

Future<void> _waitForPendingRequests(DioClient client, int count) async {
  final elapsed = Stopwatch()..start();
  while (true) {
    final state = await _fixtureState(client);
    if (state['pendingRequests'] == count) return;
    if (elapsed.elapsed >= const Duration(seconds: 5)) {
      fail('Expected $count active requests, got ${state['pendingRequests']}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}
