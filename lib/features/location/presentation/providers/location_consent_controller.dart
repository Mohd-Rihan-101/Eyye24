import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Local, in-memory consent choice made on the Location Consent screen.
///
/// UI-only mock: agreeing here does not request any real Android location
/// permission and nothing is persisted or sent to a backend.
enum LocationConsentState { notConsented, consented }

class LocationConsentController extends Notifier<LocationConsentState> {
  @override
  LocationConsentState build() => LocationConsentState.notConsented;

  void setConsented(bool value) =>
      state = value
          ? LocationConsentState.consented
          : LocationConsentState.notConsented;
}

final locationConsentProvider =
    NotifierProvider<LocationConsentController, LocationConsentState>(
      LocationConsentController.new,
    );
