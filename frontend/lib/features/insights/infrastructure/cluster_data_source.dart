import '../../../core/errors/failure.dart';
import '../../../core/network/dio_client.dart';

typedef ClusterRequest =
    Future<Object?> Function(
      HttpMethod method,
      String path, {
      Map<String, Object?>? body,
    });

final class ClusterDataSource {
  const ClusterDataSource(this._request);

  final ClusterRequest _request;

  Future<Object?> list() => _request(HttpMethod.get, '/clusters');

  Future<Object?> get(String id) => _request(HttpMethod.get, _cluster(id));
  Future<Object?> getThought(String id) =>
      _request(HttpMethod.get, '/thoughts/${_idSegment(id)}');

  Future<Object?> listMembers(String id) =>
      _request(HttpMethod.get, '${_cluster(id)}/thoughts');

  Future<Object?> update(String id, Map<String, Object?> body) =>
      _request(HttpMethod.patch, _cluster(id), body: body);

  Future<void> delete(String id) async {
    await _request(HttpMethod.delete, _cluster(id));
  }

  Future<void> removeMember(String id, String thoughtId) async {
    await _request(
      HttpMethod.delete,
      '${_cluster(id)}/thoughts/${_idSegment(thoughtId)}',
    );
  }

  String _cluster(String id) => '/clusters/${_idSegment(id)}';

  static final _unsafeIdCharacter = RegExp(r'[^A-Za-z0-9-]');

  String _idSegment(String id) {
    if (id.isEmpty || _unsafeIdCharacter.hasMatch(id)) {
      throw Failure.invalidRequest;
    }
    return id;
  }
}
