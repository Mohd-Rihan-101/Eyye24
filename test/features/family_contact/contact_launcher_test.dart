import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import 'package:eyye24_app/features/family_contact/domain/family_contact.dart';
import 'package:eyye24_app/features/family_contact/presentation/providers/contact_launcher.dart';

/// Nothing here opens a dialer or WhatsApp: `open` is always a fake.
void main() {
  for (final (action, link, expected) in [
    (ContactAction.call, 'tel:+919000000001', LaunchMode.externalApplication),
    (
      ContactAction.whatsapp,
      'https://wa.me/919000000001',
      // A browser must not count as WhatsApp.
      LaunchMode.externalNonBrowserApplication,
    ),
  ]) {
    test('$action opens $link once', () async {
      final calls = <(Uri, LaunchMode)>[];
      final opened = await openContactUri(
        action,
        Uri.parse(link),
        open: (uri, {mode = LaunchMode.platformDefault}) async {
          calls.add((uri, mode));
          return true;
        },
      );
      expect(opened, isTrue);
      expect(calls, [(Uri.parse(link), expected)]);
    });
  }

  test('no app for the link, or a platform error, is false', () async {
    final uri = Uri.parse('tel:+919000000001');
    expect(
      await openContactUri(
        ContactAction.call,
        uri,
        open: (_, {mode = LaunchMode.platformDefault}) async => false,
      ),
      isFalse,
    );
    expect(
      await openContactUri(
        ContactAction.call,
        uri,
        open: (_, {mode = LaunchMode.platformDefault}) async =>
            throw PlatformException(code: 'ERROR'),
      ),
      isFalse,
    );
  });
}
