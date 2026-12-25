@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';

void main() {
  late HttpServer server;
  late DioClient client;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    client = createDioClient(baseUrl: 'http://127.0.0.1:${server.port}');
    addTearDown(client.close);
  });

  test(
    'does not forward a protected POST body or token across a redirect',
    () async {
      final destination = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => destination.close(force: true));
      var redirectedRequests = 0;
      destination.listen((request) async {
        redirectedRequests++;
        await request.drain<void>();
        request.response.statusCode = HttpStatus.noContent;
        await request.response.close();
      });

      const token = 'synthetic-access-token';
      const body = {'content': 'synthetic journal text'};
      final initialRequests = <(String, Uri, String?, Object?)>[];
      var redirectStatus = HttpStatus.seeOther;
      server.listen((request) async {
        initialRequests.add((
          request.method,
          request.uri,
          request.headers.value(HttpHeaders.authorizationHeader),
          jsonDecode(await utf8.decoder.bind(request).join()),
        ));
        request.response.statusCode = redirectStatus;
        request.response.headers.set(
          HttpHeaders.locationHeader,
          'http://127.0.0.1:${destination.port}/redirect-target',
        );
        await request.response.close();
      });

      final protectedClient = createDioClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        readAccessToken: () async => token,
      );
      addTearDown(protectedClient.close);

      for (final status in [
        HttpStatus.seeOther,
        HttpStatus.temporaryRedirect,
      ]) {
        redirectStatus = status;
        await expectLater(
          protectedClient.request(
            HttpMethod.post,
            '/example',
            body: body,
            authenticated: true,
          ),
          throwsA(Failure.unexpectedResponse),
        );
      }
      expect(initialRequests, hasLength(2));
      for (final (method, uri, authorization, payload) in initialRequests) {
        expect(method, 'POST');
        expect(uri, Uri.parse('/example'));
        expect(authorization, 'Bearer $token');
        expect(payload, body);
      }
      expect(redirectedRequests, isZero);
    },
  );

  test(
    'drains native text errors so subsequent requests reuse the connection',
    () async {
      final remotePorts = <int>[];
      server.listen((request) async {
        remotePorts.add(request.connectionInfo!.remotePort);
        final response = request.response;
        if (request.uri.path == '/error') {
          response.statusCode = HttpStatus.serviceUnavailable;
          response.headers.contentType = ContentType.text;
          response.write('synthetic text error\n');
        } else {
          response.headers.contentType = ContentType.json;
          response.write('{"ok":true}');
        }
        await response.close();
      });

      for (var attempt = 0; attempt < 3; attempt++) {
        await expectLater(
          client.request(HttpMethod.get, '/error'),
          throwsA(Failure.serviceUnavailable),
        );
      }
      expect(await client.request(HttpMethod.get, '/ok'), {'ok': true});
      expect(remotePorts, hasLength(4));
      expect(remotePorts.toSet(), hasLength(1));
    },
  );

  test(
    'cancels a native request while waiting for the response',
    () async {
      final requestReceived = Completer<void>();
      server.listen((_) => requestReceived.complete());

      final cancelToken = CancelToken();
      final result = expectLater(
        client.request(HttpMethod.get, '/slow', cancelToken: cancelToken),
        throwsA(Failure.cancelled),
      );
      await requestReceived.future.timeout(const Duration(seconds: 10));
      cancelToken.cancel('synthetic private context');
      await result;
    },
  );

  test(
    'maps a native disconnect before the response headers to offline',
    () async {
      server.listen((request) async {
        await request.drain<void>();
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
      });

      await expectLater(
        client.request(HttpMethod.post, '/interrupted', body: {'sample': true}),
        throwsA(Failure.offline),
      );
    },
  );

  test(
    'maps a native disconnect during the response body to offline',
    () async {
      server.listen((request) async {
        final socket = await request.response.detachSocket(writeHeaders: false);
        try {
          socket.write(
            'HTTP/1.1 200 OK\r\n'
            'Content-Type: application/json\r\n'
            'Content-Length: 100\r\n'
            '\r\n'
            '{"partial":',
          );
          await socket.flush();
          await socket.close();
        } finally {
          socket.destroy();
        }
      });

      await expectLater(
        client.request(HttpMethod.get, '/interrupted'),
        throwsA(Failure.offline),
      );
    },
  );
}
