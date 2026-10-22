import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/app_config.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/safety_check_remote_data_source.dart';

/// Whether the Safety Check API may be used
/// ([AppConfig.safetyCheckApiEnabled], off by default). Overridable in
/// tests.
final safetyCheckApiEnabledProvider = Provider<bool>(
  (ref) => AppConfig.safetyCheckApiEnabled,
);

/// `POST /families/{id}/safety-check` over the shared authenticated client.
/// Null while the API is switched off. Nothing in the UI reads it yet.
final safetyCheckRemoteDataSourceProvider =
    Provider<SafetyCheckRemoteDataSource?>((ref) {
      if (!ref.watch(safetyCheckApiEnabledProvider)) return null;
      return SafetyCheckRemoteDataSourceImpl(ref.watch(authApiClientProvider));
    });
