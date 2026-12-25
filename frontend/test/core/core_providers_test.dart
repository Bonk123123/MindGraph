@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/di/core_providers.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';

void main() {
  test(
    'native transport handles JSON, Go text errors, and empty 204',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <(String, String, String?, Object?)>[];
      server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        requests.add((
          request.method,
          request.uri.path,
          request.headers.contentType?.mimeType,
          body.isEmpty ? null : jsonDecode(body),
        ));
        final response = request.response;
        switch (request.method) {
          case 'POST':
            response.statusCode = HttpStatus.created;
            response.headers.contentType = ContentType.json;
            response.add(utf8.encode('{"value":"\u0436"}'));
          case 'PATCH':
            response.statusCode = HttpStatus.serviceUnavailable;
            response.headers.contentType = ContentType.text;
            response.write('synthetic server diagnostic\n');
          case 'DELETE':
            response.statusCode = HttpStatus.noContent;
        }
        await response.close();
      });

      final client = createDioClient(
        baseUrl: 'http://${server.address.address}:${server.port}',
      );
      addTearDown(client.close);
      const path = '/example';
      const body = {'value': '\u0436'};

      expect(await client.request(HttpMethod.post, path, body: body), body);
      await expectLater(
        client.request(HttpMethod.patch, path, body: body),
        throwsA(Failure.serviceUnavailable),
      );
      expect(await client.request(HttpMethod.delete, path), isNull);
      expect(requests.map((request) => (request.$1, request.$2, request.$3)), [
        ('POST', path, 'application/json'),
        ('PATCH', path, 'application/json'),
        ('DELETE', path, null),
      ]);
      expect(requests.map((request) => request.$4), [body, body, null]);
    },
  );

  test(
    'composes the native client with an origin and a live token reader',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final origin = 'http://${server.address.address}:${server.port}';
      final requests = <(String, String?)>[];
      server.listen((request) async {
        final path = request.uri.path;
        requests.add((
          path,
          request.headers.value(HttpHeaders.authorizationHeader),
        ));
        final response = request.response;
        if (path == '/gateway/redirect') {
          response.statusCode = HttpStatus.temporaryRedirect;
          response.headers.set(
            HttpHeaders.locationHeader,
            '$origin/redirected',
          );
        } else {
          response.statusCode = HttpStatus.noContent;
        }
        await response.close();
      });

      var token = 'first-example-token';
      final container = ProviderContainer(
        overrides: [
          apiBaseUrlProvider.overrideWithValue('$origin/gateway'),
          accessTokenReaderProvider.overrideWithValue(() async => token),
        ],
      );
      addTearDown(container.dispose);
      final client = container.read(dioProvider);

      expect(await client.request(HttpMethod.get, '/example'), isNull);
      expect(
        await client.request(HttpMethod.get, '/example', authenticated: true),
        isNull,
      );
      token = 'rotated-example-token';
      await expectLater(
        client.request(HttpMethod.get, '/redirect', authenticated: true),
        throwsA(Failure.unexpectedResponse),
      );
      expect(requests, [
        ('/gateway/example', null),
        ('/gateway/example', 'Bearer first-example-token'),
        ('/gateway/redirect', 'Bearer rotated-example-token'),
      ]);
    },
  );
}
