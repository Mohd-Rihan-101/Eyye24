import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Local, in-memory tracking-mode choice made on the Tracking Mode screen.
///
/// UI-only mock: no real location tracking is started by selecting a mode,
/// and nothing is persisted or sent to a backend.
enum TrackingMode { undetermined, always, emergencyOnly }

class TrackingModeController extends Notifier<TrackingMode> {
  @override
  TrackingMode build() => TrackingMode.undetermined;

  void select(TrackingMode mode) => state = mode;
}

final trackingModeProvider =
    NotifierProvider<TrackingModeController, TrackingMode>(
      TrackingModeController.new,
    );
