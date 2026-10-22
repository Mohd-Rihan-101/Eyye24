import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/app_config.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/sos_remote_data_source.dart';

/// Whether the SOS API may be used ([AppConfig.sosApiEnabled], off by
/// default). Overridable in tests.
final sosApiEnabledProvider = Provider<bool>(
  (ref) => AppConfig.sosApiEnabled,
);

/// The SOS endpoints over the shared authenticated client. Null while the
/// API is switched off. Nothing in the UI reads it yet: the SOS screen
/// stays a local demo.
final sosRemoteDataSourceProvider = Provider<SosRemoteDataSource?>((ref) {
  if (!ref.watch(sosApiEnabledProvider)) return null;
  return SosRemoteDataSourceImpl(ref.watch(authApiClientProvider));
});
