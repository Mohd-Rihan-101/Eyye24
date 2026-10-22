import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Local, in-memory choice made on the Location Permission screen.
///
/// This is a UI-only mock: no real Android location permission is ever
/// requested here, and nothing is persisted or sent to a backend. Once real
/// permission handling is added, this should reflect the actual OS
/// permission result instead of a simulated choice.
enum LocationPermissionChoice { undetermined, granted, skipped }

class LocationPermissionController extends Notifier<LocationPermissionChoice> {
  @override
  LocationPermissionChoice build() => LocationPermissionChoice.undetermined;

  void grant() => state = LocationPermissionChoice.granted;

  void skip() => state = LocationPermissionChoice.skipped;
}

final locationPermissionProvider =
    NotifierProvider<LocationPermissionController, LocationPermissionChoice>(
      LocationPermissionController.new,
    );
