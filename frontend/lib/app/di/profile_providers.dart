import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/profile/application/manage_profile.dart';
import '../../features/profile/application/profile_failure.dart';
import '../../features/profile/domain/profile_repository.dart';
import '../../features/profile/infrastructure/profile_data_source.dart';
import '../../features/profile/infrastructure/remote_profile_repository.dart';
import '../../features/profile/presentation/profile_controller.dart';
import 'identity_providers.dart';

final profileRepositoryProvider = Provider.autoDispose<ProfileRepository>((ref) {
  final client = ref.watch(authenticatedDioProvider);
  return RemoteProfileRepository(ProfileDataSource(client.request));
});

final manageProfileProvider = Provider.autoDispose<ManageProfile>((ref) {
  final sessionId = ref.watch(
    sessionControllerProvider.select((state) => state.sessionId),
  );
  final session = ref.watch(sessionControllerProvider.notifier);
  return ManageProfile(ref.watch(profileRepositoryProvider), () async {
    if (sessionId == null) return;
    try {
      await session.invalidateLocalSession(sessionId: sessionId);
    } on IdentityFailure {
      throw ProfileFailure.sessionCleanup;
    }
  });
});

final profileControllerProvider =
    StateNotifierProvider.autoDispose<ProfileController, ProfileState>((ref) {
      final profile = ref.watch(manageProfileProvider);
      final signedIn = ref.watch(
        sessionControllerProvider.select((state) => state.sessionId != null),
      );
      if (!signedIn) return ProfileController.signedOut(profile);
      final controller = ProfileController(profile);
      // Keep a pending write alive if the user leaves the page.
      KeepAliveLink? pending;
      final removeListener = controller.addListener((state) {
        if (state.submitting) {
          pending ??= ref.keepAlive();
        } else {
          pending?.close();
          pending = null;
        }
      }, fireImmediately: false);
      ref.onDispose(removeListener);
      return controller;
    });
