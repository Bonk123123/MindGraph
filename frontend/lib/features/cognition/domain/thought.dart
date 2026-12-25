enum ThoughtOrigin { manual, ai }

enum ThoughtType {
  observation,
  belief,
  question,
  hypothesis,
  emotion,
  idea,
  intention,
}

enum ReviewStatus { pending, accepted, rejected }

enum SearchMode { hybrid, text }

enum EntryProcessingStatus { pending, processing, processed, failed, outdated }

typedef SearchHit = ({Thought thought, double? similarity});

final class Thought {
  const Thought({
    required this.id,
    required this.entryId,
    required this.title,
    required this.content,
    required this.origin,
    required this.type,
    required this.reviewStatus,
    required this.importance,
    required this.source,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String entryId;
  final String title;
  final String content;
  final ThoughtOrigin origin;
  final ThoughtType type;
  final ReviewStatus reviewStatus;
  final double importance;
  final SourceSpan source;
  final DateTime createdAt;
  final DateTime updatedAt;

  ThoughtChanges changesFor({
    required String title,
    required String content,
    required ThoughtType type,
    required double importance,
  }) => ThoughtChanges(
    title: title.trim() == this.title ? null : title,
    content: content.trim() == this.content ? null : content,
    type: type == this.type ? null : type,
    importance: importance == this.importance ? null : importance,
  );
}

final class EntrySource {
  const EntrySource({
    required this.id,
    required this.text,
    required this.version,
    required this.processingStatus,
  });

  final String id;
  final String text;
  final int version;
  final EntryProcessingStatus processingStatus;

  String? excerptFor(Thought thought, {bool manualSourceVerified = false}) {
    final span = thought.source;
    if ((thought.origin == ThoughtOrigin.manual && !manualSourceVerified) ||
        thought.entryId != id ||
        span.entryVersion != version ||
        span.start < 0 ||
        span.end <= span.start) {
      return null;
    }
    final codePoints = text.runes.toList();
    if (span.end > codePoints.length) return null;
    return String.fromCharCodes(codePoints.getRange(span.start, span.end));
  }
}

final class SourceSpan {
  const SourceSpan({
    required this.start,
    required this.end,
    required this.entryVersion,
  });

  final int start;
  final int end;
  final int entryVersion;

  /// Maps the selection's UTF-16 boundaries to the backend's rune offsets.
  static SourceSpan? fromSelection(EntrySource entry, int first, int last) {
    final start = first <= last ? first : last;
    final end = first <= last ? last : first;
    if (entry.version < 1 ||
        start < 0 ||
        end <= start ||
        end > entry.text.length) {
      return null;
    }

    var index = 0;
    var offset = 0;
    int? startOffset;
    for (final rune in entry.text.runes) {
      if (index == start) startOffset = offset;
      if (index >= end) break;
      index += rune > 0xffff ? 2 : 1;
      offset++;
    }
    if (startOffset == null || index != end) return null;
    return SourceSpan(
      start: startOffset,
      end: offset,
      entryVersion: entry.version,
    );
  }
}

final class ThoughtChanges {
  const ThoughtChanges({
    this.title,
    this.content,
    this.type,
    this.reviewStatus,
    this.importance,
  });

  final String? title;
  final String? content;
  final ThoughtType? type;
  final ReviewStatus? reviewStatus;
  final double? importance;

  bool get isEmpty =>
      title == null &&
      content == null &&
      type == null &&
      reviewStatus == null &&
      importance == null;

  bool get isValid =>
      !isEmpty &&
      (title == null || validThoughtText(title!, 200)) &&
      (content == null || validThoughtText(content!, 20000)) &&
      (importance == null || (importance! >= 0 && importance! <= 1));
}

bool validThoughtText(String input, int maxLength) {
  final text = input.trim();
  return text.isNotEmpty &&
      !text.contains('\u0000') &&
      text.runes.length <= maxLength;
}
