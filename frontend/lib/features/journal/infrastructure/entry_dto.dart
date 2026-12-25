import '../domain/entry.dart';

final class EntryDto {
  const EntryDto(
    this.id,
    this.content,
    this.status,
    this.version,
    this.createdAt,
    this.updatedAt,
  );

  factory EntryDto.fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'content': final String content,
      'status': final String status,
      'version': final int version,
      'created_at': final String createdAt,
      'updated_at': final String updatedAt,
    } when id.isNotEmpty && version > 0 =>
      EntryDto(id, content, status, version, createdAt, updatedAt),
    _ => throw const FormatException('Invalid entry response'),
  };

  final String id;
  final String content;
  final String status;
  final int version;
  final String createdAt;
  final String updatedAt;

  Entry toDomain() => Entry(
    id: id,
    content: EntryContent(content),
    status: switch (status) {
      'pending' => EntryStatus.pending,
      'processing' => EntryStatus.processing,
      'processed' => EntryStatus.processed,
      'failed' => EntryStatus.failed,
      'outdated' => EntryStatus.outdated,
      _ => throw const FormatException('Invalid entry status'),
    },
    version: version,
    createdAt: DateTime.parse(createdAt),
    updatedAt: DateTime.parse(updatedAt),
  );
}
