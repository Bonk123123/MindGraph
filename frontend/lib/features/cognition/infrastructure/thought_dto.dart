import '../domain/thought.dart';

typedef JsonObject = Map<String, Object?>;

final class ThoughtDto {
  const ThoughtDto(this.json);

  final JsonObject json;

  Thought toDomain() => Thought(
    id: json['id'] as String,
    entryId: json['entry_id'] as String,
    title: json['title'] as String,
    content: json['content'] as String,
    origin: ThoughtOrigin.values.byName(json['origin'] as String),
    type: ThoughtType.values.byName(json['type'] as String),
    reviewStatus: ReviewStatus.values.byName(json['review_status'] as String),
    importance: (json['importance'] as num).toDouble(),
    source: SourceSpan(
      start: json['source_start'] as int,
      end: json['source_end'] as int,
      entryVersion: json['entry_version'] as int,
    ),
    createdAt: DateTime.parse(json['created_at'] as String),
    updatedAt: DateTime.parse(json['updated_at'] as String),
  );
}

JsonObject createThoughtBody(
  String title,
  String content,
  ThoughtType type,
  SourceSpan source,
) => {
  'title': title,
  'content': content,
  'type': type.name,
  'source_start': source.start,
  'source_end': source.end,
};

JsonObject updateThoughtBody(ThoughtChanges changes) => {
  if (changes.title case final title?) 'title': title.trim(),
  if (changes.content case final content?) 'content': content.trim(),
  if (changes.type case final type?) 'type': type.name,
  if (changes.reviewStatus case final status?) 'review_status': status.name,
  if (changes.importance case final importance?) 'importance': importance,
};

SearchHit searchHitFromJson(JsonObject json) => (
  thought: ThoughtDto(json['thought'] as JsonObject).toDomain(),
  similarity: (json['similarity'] as num?)?.toDouble(),
);

EntrySource entrySourceFromJson(JsonObject json) => EntrySource(
  id: json['id'] as String,
  text: json['content'] as String,
  version: json['version'] as int,
  processingStatus: EntryProcessingStatus.values.byName(
    json['status'] as String,
  ),
);
