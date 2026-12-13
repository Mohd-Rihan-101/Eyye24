import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/demo/demo_mode.dart';
import 'package:eyye24_app/features/family_contact/presentation/providers/family_contacts_provider.dart';

/// The sample names survive only for the simulated map in demo mode.
void main() {
  test('production never yields sample people, whatever the demo flag', () {
    for (final demoFlag in [true, false, null]) {
      for (final isReleaseBuild in [true, false]) {
        final container = ProviderContainer(
          overrides: [
            demoModeProvider.overrideWithValue(
              resolveDemoMode(
                isProduction: true,
                isReleaseBuild: isReleaseBuild,
                demoFlag: demoFlag,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        expect(container.read(familyContactsProvider).contacts, isEmpty);
      }
    }
  });

  test('the Call/WhatsApp code does not use the sample people at all', () {
    final sample = RegExp(
      r'\bfamilyContactsProvider\b|family_contacts_provider\.dart|Ayesha Khan',
    );
    final users = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            sample.hasMatch(file.readAsStringSync()))
          file.uri.pathSegments.last,
    ]..sort();
    expect(users, ['family_contacts_provider.dart', 'family_map_screen.dart']);
  });
}
