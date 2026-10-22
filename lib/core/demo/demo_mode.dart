import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';

/// Whether features without a backend run as labelled on-device demos (see
/// [AppConfig.demoFeaturesEnabled]). When false those features fall back to
/// their honest "not connected yet" states.
final demoModeProvider = Provider<bool>(
  (ref) => AppConfig.demoFeaturesEnabled,
);
