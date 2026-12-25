enum EntryStatus {
  pending,
  processing,
  processed,
  failed,
  outdated;

  bool get isProcessing => this == pending || this == processing;
}

final class Entry {
  const Entry({
    required this.id,
    required this.content,
    required this.status,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final EntryContent content;
  final EntryStatus status;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;

  Entry withStatus(EntryStatus status) => Entry(
    id: id,
    content: content,
    status: status,
    version: version,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

enum InvalidEntryContent implements Exception { blank, tooLong, containsNul }

final class EntryContent {
  factory EntryContent(String value) {
    if (value.contains('\u0000')) throw InvalidEntryContent.containsNul;
    if (value.runes.every(_isSpace)) throw InvalidEntryContent.blank;
    if (value.runes.length > maxCodePoints) throw InvalidEntryContent.tooLong;
    return EntryContent._(value);
  }

  const EntryContent._(this.value);

  static const maxCodePoints = 20000;
  final String value;

  // Go's strings.TrimSpace uses the Unicode White_Space property.
  static bool _isSpace(int rune) =>
      (rune >= 0x09 && rune <= 0x0d) ||
      (rune >= 0x2000 && rune <= 0x200a) ||
      const {0x20, 0x85, 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000}
          .contains(rune);

  @override
  bool operator ==(Object other) =>
      other is EntryContent && other.value == value;

  @override
  int get hashCode => value.hashCode;
}
