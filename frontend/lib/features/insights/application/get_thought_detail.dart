import '../domain/thought_detail.dart';

final class GetThoughtDetail {
  const GetThoughtDetail(this._repository);

  final ThoughtDetailRepository _repository;

  Future<ThoughtDetail> call(String id) => _repository.getThought(id);
}
