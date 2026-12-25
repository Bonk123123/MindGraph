import '../../../core/errors/failure.dart';
import '../domain/cognition_repository.dart';
import '../domain/thought.dart';

typedef EntryThoughts = ({
  EntrySource source,
  List<Thought> thoughts,
  Set<String> verifiedManualSourceIds,
});

enum CognitionFailure implements Exception {
  sourceChanged,
  savedAgainstNewVersion,
  savedWithUnverifiedSource,
}

abstract interface class VerifiedManualSources {
  Future<Set<String>> read(Iterable<String> thoughtIds);
  Future<void> save(String thoughtId);
}

final class CognitionActions {
  CognitionActions(
    this._repository, {
    VerifiedManualSources? verifiedManualSources,
  }) : _verifiedManualSources = verifiedManualSources;

  final CognitionRepository _repository;
  final VerifiedManualSources? _verifiedManualSources;
  final _verifiedManualSourceIds = <String>{};

  Future<EntryThoughts> browse(String entryId) async {
    final source = await _repository.readSource(entryId);
    final thoughts = await _repository.list(entryId);
    final manualIds = thoughts
        .where((thought) => thought.origin == ThoughtOrigin.manual)
        .map((thought) => thought.id);
    final storedIds = await _verifiedManualSources?.read(manualIds);
    return (
      source: source,
      thoughts: List<Thought>.unmodifiable(thoughts),
      verifiedManualSourceIds: Set<String>.unmodifiable({
        ...?storedIds,
        ...manualIds.where(_verifiedManualSourceIds.contains),
      }),
    );
  }

  Future<Thought> get(String id) => _repository.get(id);

  Future<Thought> create({
    required EntrySource entry,
    required SourceSpan source,
    required String title,
    required String content,
    required ThoughtType type,
  }) async {
    if (source.entryVersion != entry.version) {
      throw CognitionFailure.sourceChanged;
    }
    if (source.start < 0 ||
        source.end <= source.start ||
        source.end > entry.text.runes.length ||
        source.entryVersion < 1 ||
        !validThoughtText(title, 200) ||
        !validThoughtText(content, 20000)) {
      throw Failure.invalidRequest;
    }
    await _requireCurrentSource(entry);

    final Thought created;
    try {
      created = await _repository.create(
        entry.id,
        title: title.trim(),
        content: content.trim(),
        type: type,
        source: source,
      );
    } on Failure catch (failure) {
      if (failure == Failure.conflict) throw CognitionFailure.sourceChanged;
      // A concurrent edit can make the offsets invalid before the server
      // checks for a version conflict.
      if (failure == Failure.invalidRequest) {
        await _requireCurrentSource(entry);
      }
      rethrow;
    }
    if (created.source.entryVersion != entry.version) {
      throw CognitionFailure.savedAgainstNewVersion;
    }
    if (created.entryId != entry.id ||
        created.origin != ThoughtOrigin.manual ||
        created.source.start != source.start ||
        created.source.end != source.end) {
      throw CognitionFailure.savedWithUnverifiedSource;
    }
    // The source of a manual thought is immutable through the API. A matching
    // create response is the only evidence this client has of the selected version.
    _verifiedManualSourceIds.add(created.id);
    await _verifiedManualSources?.save(created.id);
    return created;
  }

  Future<void> _requireCurrentSource(EntrySource entry) async {
    final latest = await _repository.readSource(entry.id);
    if (latest.version != entry.version || latest.text != entry.text) {
      throw CognitionFailure.sourceChanged;
    }
  }

  Future<Thought> update(String id, ThoughtChanges changes) async {
    if (!changes.isValid) throw Failure.invalidRequest;
    return _repository.update(id, changes);
  }

  Future<void> delete(String id) => _repository.delete(id);

  Future<List<SearchHit>> search(
    String query, {
    SearchMode mode = SearchMode.hybrid,
    int limit = 20,
  }) async {
    if (!validThoughtText(query, 2000) || limit < 1 || limit > 100) {
      throw Failure.invalidRequest;
    }
    return List.unmodifiable(
      await _repository.search(query.trim(), mode, limit),
    );
  }
}
