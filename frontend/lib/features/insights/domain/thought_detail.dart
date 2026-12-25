final class ThoughtDetail {
  const ThoughtDetail({
    required this.id,
    required this.title,
    required this.content,
  });

  final String id;
  final String title;
  final String content;
}

abstract interface class ThoughtDetailRepository {
  Future<ThoughtDetail> getThought(String id);
}
