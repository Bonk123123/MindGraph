import 'package:shared_preferences/shared_preferences.dart';

import '../application/cognition_actions.dart';

final class LocalVerifiedManualSources implements VerifiedManualSources {
  const LocalVerifiedManualSources();

  String _key(String id) => 'cognition.verifiedManualSource.$id';

  @override
  Future<Set<String>> read(Iterable<String> thoughtIds) async {
    if (thoughtIds.isEmpty) return {};
    try {
      final preferences = await SharedPreferences.getInstance();
      return thoughtIds
          .where((id) => preferences.getBool(_key(id)) == true)
          .toSet();
    } catch (_) {
      return {};
    }
  }

  @override
  Future<void> save(String thoughtId) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool(_key(thoughtId), true);
    } catch (_) {
      // The use case still retains the verification in memory.
    }
  }
}
