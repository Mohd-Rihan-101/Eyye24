import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/family_contact.dart';

/// Opens [uri] for [action] in another app. Returns false when no app could
/// open it.
typedef ContactActionLauncher =
    Future<bool> Function(ContactAction action, Uri uri);

/// `launchUrl`'s shape, so [openContactUri] is testable without a platform.
typedef UriOpener = Future<bool> Function(Uri uri, {LaunchMode mode});

/// Hands [uri] to the phone dialer or WhatsApp.
///
/// - A `tel:` link only OPENS the dialer with the number filled in. The app
///   does not hold `CALL_PHONE`, so it cannot place a call.
/// - The `https://wa.me/` link is opened in "non-browser" mode, so on
///   Android 11+ a phone without WhatsApp reports false instead of showing a
///   web page. Older Android versions ignore that and may open the browser.
///
/// `canLaunchUrl` is deliberately not used: it would need manifest
/// `<queries>` entries, and it logs the link (the number) in debug builds.
Future<bool> openContactUri(
  ContactAction action,
  Uri uri, {
  UriOpener open = launchUrl,
}) async {
  try {
    return await open(
      uri,
      mode: switch (action) {
        ContactAction.call => LaunchMode.externalApplication,
        ContactAction.whatsapp => LaunchMode.externalNonBrowserApplication,
      },
    );
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

/// The single seam for leaving the app. Tests override it, so no test ever
/// opens a dialer or WhatsApp.
final contactActionLauncherProvider = Provider<ContactActionLauncher>(
  (ref) => openContactUri,
);
