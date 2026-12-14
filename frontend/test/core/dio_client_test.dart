import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';

void main() {
  const path = '/entries';
  late _Adapter adapter;
  late DioClient client;
  String? token;
  late int tokenReads;

  setUp(() {
    adapter = _Adapter();
    token = 'example-opaque-token';
    tokenReads = 0;
    client = createDioClient(
      baseUrl: 'https://example.test/gateway/',
      adapter: adapter,
      readAccessToken: () async {
        tokenReads++;
        return token;
      },
    );
    addTearDown(client.close);
  });

  test(
    'sends JSON only to the API path and reads fresh tokens on demand',
    () async {
      adapter.respond = (_) async =>
          ResponseBody.fromString('{"value":"ёж"}', 201);
      final result = await client.request(
        HttpMethod.post,
        path,
        body: {'content': 'sample entry'},
      );
      expect(result, {'value': 'ёж'});
      expect(
        adapter.options!.uri.toString(),
        'https://example.test/gateway/entries',
      );
      expect(adapter.options!.followRedirects, isFalse);
      expect(adapter.options!.contentType, Headers.jsonContentType);
      expect(adapter.body, '{"content":"sample entry"}');
      expect(adapter.options!.headers['Authorization'], isNull);
      expect(tokenReads, 0);

      await client.request(HttpMethod.get, path, authenticated: true);
      expect(adapter.options!.headers['Authorization'], 'Bearer ${token!}');
      token = 'rotated';
      await client.request(
        HttpMethod.get,
        '$path/example%20id',
        authenticated: true,
        queryParameters: {'limit': '2'},
      );
      expect(adapter.options!.headers['Authorization'], 'Bearer rotated');
      expect(
        adapter.options!.uri.toString(),
        'https://example.test/gateway/entries/example%20id?limit=2',
      );
      expect(tokenReads, 2);
    },
  );

  test(
    'blocks absolute and authority-relative URLs before reading a token',
    () async {
      for (final unsafe in [
        'https://other.test/entries',
        '//other.test/entries',
        '/entries?token=sample',
        r'/\other.test/entries',
      ]) {
        await expectLater(
          client.request(HttpMethod.get, unsafe, authenticated: true),
          throwsA(Failure.invalidRequest),
        );
      }
      expect(tokenReads, 0);
      expect(adapter.options, isNull);
    },
  );

  test('missing or malformed credentials never reach the adapter', () async {
    for (final value in [null, '', 'bad\r\nheader']) {
      token = value;
      await expectLater(
        client.request(HttpMethod.get, path, authenticated: true),
        throwsA(Failure.unauthorized),
      );
    }
    expect(adapter.options, isNull);
  });

  test(
    'a failing credential reader returns a typed failure before I/O',
    () async {
      final securedClient = createDioClient(
        baseUrl: 'https://example.test',
        adapter: adapter,
        readAccessToken: () async =>
            throw StateError('synthetic storage error'),
      );
      addTearDown(securedClient.close);

      await expectLater(
        securedClient.request(HttpMethod.get, path, authenticated: true),
        throwsA(Failure.unknown),
      );
      expect(adapter.options, isNull);
    },
  );

  test(
    'rejects remote HTTP before reading credentials or sending a body',
    () async {
      for (final host in [
        'example.test',
        '192.168.1.1',
        'localhost.example.test',
      ]) {
        final insecureClient = createDioClient(
          baseUrl: 'http://$host:8080',
          adapter: adapter,
          readAccessToken: () async {
            tokenReads++;
            return token;
          },
        );
        addTearDown(insecureClient.close);

        await expectLater(
          insecureClient.request(
            HttpMethod.post,
            path,
            body: {'content': 'sample entry'},
            authenticated: true,
          ),
          throwsA(Failure.invalidRequest),
        );
      }
      expect(tokenReads, 0);
      expect(adapter.options, isNull);
    },
  );

  test(
    'allows explicit HTTP loopback origins with development ports',
    () async {
      for (final host in ['localhost', '127.0.0.1', '[::1]']) {
        final origin = 'http://$host:8080';
        final localClient = createDioClient(baseUrl: origin, adapter: adapter);
        addTearDown(localClient.close);

        await localClient.request(HttpMethod.get, path);
        expect(adapter.options!.uri.toString(), '$origin$path');
      }
    },
  );

  test('accepts 204 and empty success bodies', () async {
    adapter.respond = (_) async => ResponseBody.fromString('', 204);
    expect(await client.request(HttpMethod.delete, path), isNull);
    adapter.respond = (_) async => ResponseBody.fromString('', 200);
    expect(await client.request(HttpMethod.get, path), isNull);
  });

  test(
    'sends PUT with a JSON body and preserves literal query values',
    () async {
      const filter = 'first & second+third';
      await client.request(
        HttpMethod.put,
        '$path/example',
        body: {'content': 'edited entry', 'archived': false},
        queryParameters: {'filter': filter},
      );

      expect(adapter.options!.method, 'PUT');
      expect(adapter.options!.uri.path, '/gateway/entries/example');
      expect(adapter.options!.uri.queryParameters, {'filter': filter});
      expect(jsonDecode(adapter.body!), {
        'content': 'edited entry',
        'archived': false,
      });
    },
  );

  test('decodes UTF-8 JSON and rejects invalid UTF-8', () async {
    adapter.respond = (_) async =>
        ResponseBody.fromBytes(utf8.encode('["запись", 42]'), 200);
    expect(await client.request(HttpMethod.get, path), ['запись', 42]);

    adapter.respond = (_) async => ResponseBody.fromBytes([0xff], 200);
    await expectLater(
      client.request(HttpMethod.get, path),
      throwsA(Failure.unexpectedResponse),
    );
  });

  test(
    'invalid JSON input and pre-cancelled calls skip auth and I/O',
    () async {
      await expectLater(
        client.request(
          HttpMethod.post,
          path,
          body: {'content': Object()},
          authenticated: true,
        ),
        throwsA(Failure.invalidRequest),
      );

      final cancelToken = CancelToken()..cancel('private cancellation context');
      await expectLater(
        client.request(
          HttpMethod.get,
          path,
          authenticated: true,
          cancelToken: cancelToken,
        ),
        throwsA(Failure.cancelled),
      );
      expect(tokenReads, 0);
      expect(adapter.options, isNull);
    },
  );

  test('sensitive exchanges emit no logs or raw transport errors', () async {
    const password = 'synthetic-password';
    const content = 'synthetic-private-journal-entry';
    final logs = <String>[];

    await runZoned(
      () async {
        adapter.respond = (_) async => ResponseBody.fromString('{}', 200);
        await client.request(
          HttpMethod.post,
          path,
          body: {'password': password},
        );

        adapter.respond = (_) async =>
            ResponseBody.fromString('{"content":"$content"}', 201);
        expect(
          await client.request(
            HttpMethod.post,
            path,
            authenticated: true,
            body: {'content': content},
          ),
          {'content': content},
        );

        adapter.respond = (options) async => throw DioException(
          requestOptions: options,
          message: 'Synthetic diagnostic echo: $content ${token!}',
        );
        await expectLater(
          client.request(HttpMethod.get, path, authenticated: true),
          throwsA(Failure.unknown),
        );
      },
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, message) => logs.add(message),
      ),
    );

    expect(logs, isEmpty);
  });

  test(
    'maps text errors by status and malformed JSON without retaining bodies',
    () async {
      const cases = {
        307: Failure.unexpectedResponse,
        400: Failure.invalidRequest,
        401: Failure.unauthorized,
        403: Failure.forbidden,
        404: Failure.notFound,
        409: Failure.conflict,
        413: Failure.invalidRequest,
        422: Failure.invalidRequest,
        429: Failure.rateLimited,
        500: Failure.serviceUnavailable,
        503: Failure.serviceUnavailable,
        200: Failure.unexpectedResponse,
      };
      for (final entry in cases.entries) {
        adapter.respond = (_) async => ResponseBody.fromString(
          'sensitive sample echoed by server\n',
          entry.key,
          headers: {
            Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
          },
        );
        await expectLater(
          client.request(HttpMethod.post, path, body: {'password': 'example'}),
          throwsA(entry.value),
        );
      }
    },
  );

  test('maps connection and timeout failures', () async {
    final cases = {
      DioExceptionType.connectionError: Failure.offline,
      DioExceptionType.connectionTimeout: Failure.timeout,
      DioExceptionType.sendTimeout: Failure.timeout,
      DioExceptionType.receiveTimeout: Failure.timeout,
      DioExceptionType.transformTimeout: Failure.timeout,
      DioExceptionType.badCertificate: Failure.unknown,
    };
    for (final entry in cases.entries) {
      adapter.respond = (options) async =>
          throw DioException(requestOptions: options, type: entry.key);
      await expectLater(
        client.request(HttpMethod.get, path),
        throwsA(entry.value),
      );
    }
  });

  testWidgets('a stalled error body times out and releases its stream', (
    tester,
  ) async {
    var subscribed = false;
    var released = false;
    final responseStream = StreamController<Uint8List>(
      onListen: () => subscribed = true,
      onCancel: () => released = true,
    );
    adapter.respond = (_) async => ResponseBody(responseStream.stream, 503);

    Object? requestFailure;
    unawaited(
      client.request(HttpMethod.get, path).then<void>(
        (_) {},
        onError: (Object error) {
          requestFailure = error;
        },
      ),
    );
    try {
      // An explicit duration runs Dio's queued zero-delay dispatch timers.
      await tester.pump(Duration.zero);
      expect(subscribed, isTrue);
      final timeout = adapter.options!.receiveTimeout!;
      expect(timeout, greaterThan(Duration.zero));

      const tick = Duration(milliseconds: 1);
      final beforeTimeout = timeout - tick;
      await tester.pump(beforeTimeout);
      expect(released, isFalse);
      final chunk = Uint8List.fromList(utf8.encode('Service unavailable'));
      responseStream.add(chunk);
      await tester.pump(Duration.zero);
      await tester.pump(beforeTimeout);
      expect(released, isFalse);
      expect(requestFailure, isNull);

      await tester.pump(tick);
      await tester.pump(Duration.zero);
      expect(released, isTrue);
      expect(requestFailure, Failure.timeout);

      adapter.respond = (_) async =>
          ResponseBody.fromString('{"ok":true}', 200);
      Object? followUpResult;
      unawaited(
        client.request(HttpMethod.get, path).then<void>((result) {
          followUpResult = result;
        }),
      );
      await tester.pump(Duration.zero);
      expect(followUpResult, {'ok': true});
    } finally {
      // Closing an unlistened stream may leave the close future pending.
      unawaited(responseStream.close());
      await tester.pump(Duration.zero);
    }
  });

  test('caller cancellation tokens carry no protected request data', () async {
    final callerToken = CancelToken();
    final started = Completer<void>();
    final wireResponse = Completer<ResponseBody>();
    adapter.respond = (_) {
      started.complete();
      return wireResponse.future;
    };

    final request = expectLater(
      client.request(
        HttpMethod.post,
        path,
        body: {'content': 'sample private entry'},
        authenticated: true,
        cancelToken: callerToken,
      ),
      throwsA(Failure.cancelled),
    );
    await started.future;
    expect(adapter.body, '{"content":"sample private entry"}');
    expect(adapter.options!.headers['Authorization'], 'Bearer $token');
    expect(callerToken.requestOptions, isNull);

    callerToken.cancel();
    await request;
    expect(callerToken.cancelError!.requestOptions.data, isNull);
    expect(
      callerToken.cancelError!.requestOptions.headers['Authorization'],
      isNull,
    );
    wireResponse.complete(ResponseBody.fromString('{}', 200));
  });

  test('cancelling one request leaves a shared token read usable', () async {
    final pendingToken = Completer<String?>();
    final bothReading = Completer<void>();
    var reads = 0;
    final securedClient = createDioClient(
      baseUrl: 'https://example.test',
      adapter: adapter,
      readAccessToken: () {
        if (++reads == 2) bothReading.complete();
        return pendingToken.future;
      },
    );
    addTearDown(securedClient.close);
    final sent = <(String, Object?)>[];
    adapter.respond = (options) async {
      sent.add((options.uri.path, options.headers['Authorization']));
      return ResponseBody.fromString('{"ok":true}', 200);
    };

    final cancelToken = CancelToken();
    final cancelled = expectLater(
      securedClient.request(
        HttpMethod.get,
        '$path/cancelled',
        authenticated: true,
        cancelToken: cancelToken,
      ),
      throwsA(Failure.cancelled),
    );
    final remaining = expectLater(
      securedClient.request(
        HttpMethod.get,
        '$path/remaining',
        authenticated: true,
      ),
      completion({'ok': true}),
    );

    await bothReading.future;
    cancelToken.cancel();
    await cancelled;
    expect(sent, isEmpty);

    pendingToken.complete('shared-example-token');
    await remaining;
    expect(sent, [('$path/remaining', 'Bearer shared-example-token')]);
  });

  test('cancels while awaiting a credential and while fetching', () async {
    final pendingToken = Completer<String?>();
    final securedClient = createDioClient(
      baseUrl: 'https://example.test',
      adapter: adapter,
      readAccessToken: () => pendingToken.future,
    );
    addTearDown(securedClient.close);
    final authCancel = CancelToken();
    final authResult = expectLater(
      securedClient.request(
        HttpMethod.get,
        path,
        authenticated: true,
        cancelToken: authCancel,
      ),
      throwsA(Failure.cancelled),
    );
    authCancel.cancel('private cancellation context');
    await authResult;
    pendingToken.complete('late');
    expect(adapter.options, isNull);

    final started = Completer<void>();
    final wireResponse = Completer<ResponseBody>();
    adapter.respond = (_) {
      started.complete();
      return wireResponse.future;
    };
    final wireCancel = CancelToken();
    final wireResult = expectLater(
      client.request(HttpMethod.get, path, cancelToken: wireCancel),
      throwsA(Failure.cancelled),
    );
    await started.future;
    wireCancel.cancel();
    await wireResult;
    wireResponse.complete(ResponseBody.fromString('{}', 200));
  });
}

class _Adapter implements HttpClientAdapter {
  RequestOptions? options;
  String? body;
  Future<ResponseBody> Function(RequestOptions) respond = (_) async =>
      ResponseBody.fromString('{}', 200);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    this.options = options;
    body = requestStream == null
        ? null
        : await utf8.decoder.bind(requestStream).join();
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}
