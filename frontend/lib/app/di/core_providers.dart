import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/dio_client.dart';
import '../config/app_config.dart';

final apiBaseUrlProvider = Provider<String>((ref) => AppConfig.apiBaseUrl);

/// App composition supplies a reader backed by the owning session feature.
/// The transport reads it for each protected request, including after rotation.
final accessTokenReaderProvider = Provider<AccessTokenReader?>((ref) => null);

final dioProvider = Provider<DioClient>((ref) {
  final client = createDioClient(
    baseUrl: ref.watch(apiBaseUrlProvider),
    readAccessToken: ref.watch(accessTokenReaderProvider),
  );
  ref.onDispose(client.close);
  return client;
});
