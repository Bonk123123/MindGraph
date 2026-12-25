import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:web/web.dart' as web;

const allowsAndroidEmulatorHttp = false;

bool isNativeConnectionFailure(Object? error) => false;

// Dio's default browser adapter uses XMLHttpRequest, which follows redirects.
HttpClientAdapter createHttpAdapter() => _FetchAdapter();

final class _FetchAdapter implements HttpClientAdapter {
  final _requests = <web.AbortController>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final controller = web.AbortController();
    _requests.add(controller);
    unawaited(
      cancelFuture?.then((_) {
        if (_requests.contains(controller)) controller.abort();
      }),
    );

    try {
      final body = BytesBuilder(copy: false);
      if (requestStream != null) {
        await requestStream.forEach(body.add);
      }
      final bytes = body.takeBytes();
      final response = _fetchResponse(options, bytes, controller.signal);
      // Fetch doesn't expose a separate connection phase. Use one receive
      // budget for upload, response headers, and the response body.
      final timeout = options.receiveTimeout;
      if (timeout == null || timeout == Duration.zero) return await response;
      return await response.timeout(
        timeout,
        onTimeout: () => throw DioException.receiveTimeout(
          timeout: timeout,
          requestOptions: options,
        ),
      );
    } on DioException {
      rethrow;
    } catch (_) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'Browser request failed',
      );
    } finally {
      _requests.remove(controller);
      controller.abort();
    }
  }

  Future<ResponseBody> _fetchResponse(
    RequestOptions options,
    Uint8List bytes,
    web.AbortSignal signal,
  ) async {
    final headers = web.Headers();
    for (final entry in options.headers.entries) {
      if (entry.key.toLowerCase() != Headers.contentLengthHeader) {
        headers.set(entry.key, entry.value.toString());
      }
    }
    final response = await web.window
        .fetch(
          options.uri.toString().toJS,
          web.RequestInit(
            method: options.method,
            headers: headers,
            body: bytes.isEmpty ? null : bytes.toJS,
            signal: signal,
            redirect: 'manual',
            credentials: 'omit',
            cache: 'no-store',
          ),
        )
        .toDart;
    final status = response.status;
    if (status < 200 || status >= 300 || status == 204) {
      return ResponseBody.fromBytes([], status);
    }
    final buffer = await response.arrayBuffer().toDart;
    return ResponseBody.fromBytes(buffer.toDart.asUint8List(), status);
  }

  @override
  void close({bool force = false}) {
    for (final controller in _requests) {
      controller.abort();
    }
  }
}
