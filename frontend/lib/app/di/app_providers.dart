import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/dio_client.dart';
import '../config/app_config.dart';
import '../router/app_router.dart';

final routerProvider = Provider((ref) {
  final router = createAppRouter();
  ref.onDispose(router.dispose);
  return router;
});

final dioProvider = Provider((ref) {
  final client = createDioClient(baseUrl: AppConfig.apiBaseUrl);
  ref.onDispose(() => client.close(force: true));
  return client;
});
