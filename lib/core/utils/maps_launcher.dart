import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens a Google Maps link in another app: the Maps app, or the browser
/// without it. Returns false when nothing could open it.
///
/// `canLaunchUrl` is deliberately not used: it needs manifest `<queries>`
/// entries. Overridden in tests, so no test ever leaves the app.
final mapsLauncherProvider = Provider<Future<bool> Function(Uri uri)>(
  (ref) => (uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  },
);

/// The Google Maps link for driving directions to a position, or null when
/// it is not a valid one.
///
/// There is no `origin`: Google Maps starts from the phone's own location,
/// which this app does not pass on. The user can change the travel mode in
/// Google Maps, and starts the navigation there.
Uri? directionsUri(double latitude, double longitude) {
  if (!latitude.isFinite ||
      !longitude.isFinite ||
      latitude.abs() > 90 ||
      longitude.abs() > 180) {
    return null;
  }
  return Uri.parse(
    'https://www.google.com/maps/dir/?api=1&destination='
    // Fixed notation: a tiny value must not become "1e-7".
    '${latitude.toStringAsFixed(6)},${longitude.toStringAsFixed(6)}'
    '&travelmode=driving',
  );
}
