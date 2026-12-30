import '../../../core/errors/failure.dart';
import '../../../core/network/dio_client.dart';

typedef GraphRequest =
    Future<Object?> Function(
      HttpMethod method,
      String path, {
      Map<String, Object?>? body,
    });

final class GraphDataSource {
  const GraphDataSource(this._request);

  final GraphRequest _request;

  Future<Object?> load() => _request(HttpMethod.get, '/graph');

  Future<Object?> savePositions(Map<String, Object?> body) =>
      _request(HttpMethod.put, '/graph/positions', body: body);

  Future<Object?> listRelations(String id) =>
      _request(HttpMethod.get, '/thoughts/${_segment(id)}/relations');

  Future<Object?> getRelation(String id) =>
      _request(HttpMethod.get, '/relations/${_segment(id)}');

  Future<Object?> createRelation(Map<String, Object?> body) =>
      _request(HttpMethod.post, '/relations', body: body);

  Future<Object?> updateRelation(String id, Map<String, Object?> body) =>
      _request(HttpMethod.patch, '/relations/${_segment(id)}', body: body);

  Future<void> deleteRelation(String id) async {
    await _request(HttpMethod.delete, '/relations/${_segment(id)}');
  }

  String _segment(String id) {
    if (id.isEmpty || RegExp(r'[^A-Za-z0-9-]').hasMatch(id)) {
      throw Failure.invalidRequest;
    }
    return id;
  }
}
