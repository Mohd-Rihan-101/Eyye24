import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';

void main() {
  group('resolveDemoMode', () {
    test('APP_ENV=production is always off, even with EYYE24_DEMO=true', () {
      for (final release in [true, false]) {
        for (final flag in [true, false, null]) {
          expect(
            resolveDemoMode(
              isProduction: true,
              isReleaseBuild: release,
              demoFlag: flag,
            ),
            isFalse,
            reason: 'release=$release flag=$flag',
          );
        }
      }
    });

    test('an unflagged release build is not a demo build', () {
      expect(
        resolveDemoMode(isProduction: false, isReleaseBuild: true, demoFlag: null),
        isFalse,
      );
    });

    test('the client demo release build opts in explicitly', () {
      expect(
        resolveDemoMode(isProduction: false, isReleaseBuild: true, demoFlag: true),
        isTrue,
      );
    });

    test('debug/profile builds default to demo on, and can turn it off', () {
      expect(
        resolveDemoMode(isProduction: false, isReleaseBuild: false, demoFlag: null),
        isTrue,
      );
      expect(
        resolveDemoMode(isProduction: false, isReleaseBuild: false, demoFlag: false),
        isFalse,
      );
    });
  });

  group('dart_defines files', () {
    Map<String, dynamic> read(String name) =>
        (jsonDecode(File('dart_defines/$name').readAsStringSync()) as Map)
            .cast<String, dynamic>();

    bool demoFor(Map<String, dynamic> defines) => resolveDemoMode(
      isProduction: defines['APP_ENV'] == 'production',
      isReleaseBuild: true,
      demoFlag: switch (defines['EYYE24_DEMO']) {
        'true' => true,
        'false' => false,
        _ => null,
      },
    );

    test('production.json disables demo mode explicitly', () {
      final defines = read('production.json');
      expect(defines['APP_ENV'], 'production');
      expect(defines['EYYE24_DEMO'], 'false');
      expect(demoFor(defines), isFalse);
    });

    test('client_demo.json is a demo build but not a production one', () {
      final defines = read('client_demo.json');
      expect(defines['APP_ENV'], isNot('production'));
      expect(demoFor(defines), isTrue);
    });
  });
}
