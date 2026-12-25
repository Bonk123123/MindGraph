import '../../../core/errors/failure.dart';
import '../../../core/network/dio_client.dart';
import '../domain/cognition_repository.dart';
import '../domain/thought.dart';
import 'thought_dto.dart';

typedef CognitionRequest =
    Future<Object?> Function(
      HttpMethod method,
      String path, {
      JsonObject? body,
    });

final class CognitionDataSource {
  const CognitionDataSource(this._request);

  final CognitionRequest _request;

  String _entry(String id) => '/entries/${Uri.encodeComponent(id)}';
  String _thought(String id) => '/thoughts/${Uri.encodeComponent(id)}';

  Future<Object?> readSource(String id) => _request(HttpMethod.get, _entry(id));

  Future<Object?> list(String id) =>
      _request(HttpMethod.get, '${_entry(id)}/thoughts');

  Future<Object?> get(String id) => _request(HttpMethod.get, _thought(id));

  Future<Object?> create(String id, JsonObject body) =>
      _request(HttpMethod.post, '${_entry(id)}/thoughts', body: body);

  Future<Object?> update(String id, JsonObject body) =>
      _request(HttpMethod.patch, _thought(id), body: body);

  Future<void> delete(String id) async {
    await _request(HttpMethod.delete, _thought(id));
  }

  Future<Object?> search(JsonObject body) =>
      _request(HttpMethod.post, '/search', body: body);
}

final class RemoteCognitionRepository implements CognitionRepository {
  const RemoteCognitionRepository(this._source);

  final CognitionDataSource _source;

  @override
  Future<EntrySource> readSource(String entryId) => _decode(
    _source.readSource(entryId),
    (json) => entrySourceFromJson(json as JsonObject),
  );

  @override
  Future<List<Thought>> list(String entryId) => _decode(
    _source.list(entryId),
    (json) => (json as List<Object?>).map(_thought).toList(),
  );

  @override
  Future<Thought> get(String id) => _decode(_source.get(id), _thought);

  @override
  Future<Thought> create(
    String entryId, {
    required String title,
    required String content,
    required ThoughtType type,
    required SourceSpan source,
  }) => _decode(
    _source.create(entryId, createThoughtBody(title, content, type, source)),
    _thought,
  );

  @override
  Future<Thought> update(String id, ThoughtChanges changes) =>
      _decode(_source.update(id, updateThoughtBody(changes)), _thought);

  @override
  Future<void> delete(String id) => _source.delete(id);

  @override
  Future<List<SearchHit>> search(String query, SearchMode mode, int limit) =>
      _decode(
        _source.search({'query': query, 'mode': mode.name, 'limit': limit}),
        (json) => (json as List<Object?>)
            .map((item) => searchHitFromJson(item as JsonObject))
            .toList(),
      );

  static Thought _thought(Object? json) =>
      ThoughtDto(json as JsonObject).toDomain();

  Future<T> _decode<T>(
    Future<Object?> response,
    T Function(Object?) map,
  ) async {
    final json = await response;
    try {
      return map(json);
    } on TypeError {
      throw Failure.unexpectedResponse;
    } on ArgumentError {
      throw Failure.unexpectedResponse;
    } on FormatException {
      throw Failure.unexpectedResponse;
    }
  }
}
