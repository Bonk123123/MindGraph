import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../di/insights_providers.dart';
import '../di/mind_map_providers.dart';

/// A thought or entry change can affect an unknown set of memberships.
/// Only refresh views that are already open.
final refreshInsightsProvider = Provider<void Function()>(
  (ref) => () {
    if (ref.exists(clusterListProvider)) {
      ref.invalidate(clusterListProvider);
    }
    ref.invalidate(clusterDetailProvider);
    ref.invalidate(thoughtDetailProvider);
    if (ref.exists(graphControllerProvider)) {
      ref.read(graphControllerProvider.notifier).requestRefresh();
    }
  },
);
