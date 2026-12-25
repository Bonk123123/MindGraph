import 'package:dio/dio.dart';

import '../../../core/errors/failure.dart';
import '../../../core/network/dio_client.dart';

typedef JournalRequest = Future<Object?> Function(
  HttpMethod method,
  String path, {
  Map<String, Object?>? body,
  Map<String, String>? queryParameters,
  CancelToken? cancelToken,
});

final class EntryDataSource {
  EntryDataSource(this._request);

  final JournalRequest _request;
  final _inFlight = <CancelToken>{};
  bool _closed = false;

  Future<Object?> list({required int limit, required int offset}) =>
      _send(HttpMethod.get, '/entries', query: {
        'limit': '$limit',
        'offset': '$offset',
      });

  Future<Object?> get(String id) => _send(HttpMethod.get, _entryPath(id));

  Future<Object?> create(String content) =>
      _send(HttpMethod.post, '/entries', body: {'content': content});

  Future<Object?> update(String id, String content) =>
      _send(HttpMethod.patch, _entryPath(id), body: {'content': content});

  Future<Object?> delete(String id) =>
      _send(HttpMethod.delete, _entryPath(id));

  Future<Object?> retry(String id) =>
      _send(HttpMethod.post, '${_entryPath(id)}/retry');

  String _entryPath(String id) {
    if (id.isEmpty || RegExp(r'[^a-zA-Z0-9_-]').hasMatch(id)) {
      throw Failure.invalidRequest;
    }
    return '/entries/$id';
  }

  Future<Object?> _send(
    HttpMethod method,
    String path, {
    Map<String, Object?>? body,
    Map<String, String>? query,
  }) async {
    if (_closed) throw Failure.cancelled;
    final token = CancelToken();
    _inFlight.add(token);
    try {
      return await _request(
        method,
        path,
        body: body,
        queryParameters: query,
        cancelToken: token,
      );
    } finally {
      _inFlight.remove(token);
    }
  }

  void close() {
    _closed = true;
    for (final token in _inFlight) {
      token.cancel();
    }
  }
}
