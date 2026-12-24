import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/demo/demo_mode.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../location/domain/location_access.dart';
import '../../../location/presentation/providers/location_providers.dart';
import '../../data/sos_location_reader.dart';
import '../../data/sos_location_remote_data_source.dart';
import '../../data/sos_remote_data_source.dart';
import '../../domain/sos_mode.dart';

/// Whether this is a production build (`APP_ENV=production`). Overridable
/// in tests.
final sosIsProductionBuildProvider = Provider<bool>(
  (ref) => AppConfig.isProduction,
);

/// The `EYYE24_SOS_API` define. Ignored in production builds (always live
/// there). Overridable in tests.
final sosApiFlagProvider = Provider<bool>((ref) => AppConfig.sosApiEnabled);

/// Which SOS flow this build runs, see [resolveSosMode]. Production is
/// always [SosMode.live].
final sosModeProvider = Provider<SosMode>(
  (ref) => resolveSosMode(
    isProduction: ref.watch(sosIsProductionBuildProvider),
    sosApiFlag: ref.watch(sosApiFlagProvider),
    demoMode: ref.watch(demoModeProvider),
  ),
);

/// Whether the SOS API is used: true in every production build, and in
/// other builds with `EYYE24_SOS_API=true`. Home, `/sos`, the alert screen
/// and SOS notification taps all read this. Overridable in tests.
final sosApiEnabledProvider = Provider<bool>(
  (ref) => ref.watch(sosModeProvider) == SosMode.live,
);

/// The SOS endpoints over the shared authenticated client. Null while the
/// API is not used (development builds without the flag).
final sosRemoteDataSourceProvider = Provider<SosRemoteDataSource?>((ref) {
  if (!ref.watch(sosApiEnabledProvider)) return null;
  return SosRemoteDataSourceImpl(ref.watch(authApiClientProvider));
});

/// Reads the live location of an active SOS, over the same client. Null
/// while the SOS API is not used.
final sosLocationRemoteDataSourceProvider =
    Provider<SosLocationRemoteDataSource?>((ref) {
      if (!ref.watch(sosApiEnabledProvider)) return null;
      return SosLocationRemoteDataSourceImpl(ref.watch(authApiClientProvider));
    });

/// The current time, for the location freshness check. Overridable in tests.
final sosClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Reads the device location for an SOS (never prompts, never delays it).
final sosLocationReaderProvider = Provider<SosLocationReader>(
  (ref) => SosLocationReader(
    ref.watch(deviceLocationServiceProvider),
    ref.watch(sosClockProvider),
    ref.watch(allowMockLocationsProvider),
  ),
);

/// Location access as shown on the SOS compose screen. Checked without
/// prompting; invalidate it to check again.
final sosLocationAccessProvider = FutureProvider.autoDispose<LocationAccess>(
  (ref) => ref.watch(deviceLocationServiceProvider).checkAccess(),
);
