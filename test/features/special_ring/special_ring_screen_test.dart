import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/special_ring/domain/safety_device.dart';
import 'package:eyye24_app/features/special_ring/presentation/providers/devices_provider.dart';
import 'package:eyye24_app/features/special_ring/presentation/screens/special_ring_screen.dart';

Widget _app({List<SafetyDevice>? devices}) => ProviderScope(
  overrides: [if (devices != null) devicesProvider.overrideWithValue(devices)],
  child: MaterialApp(theme: AppTheme.light, home: const SpecialRingScreen()),
);

ElevatedButton _ringButton(WidgetTester tester, String label) =>
    tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.byType(ElevatedButton),
      ),
    );

void main() {
  testWidgets(
    'lists devices with the ring action disabled until one is selected',
    (tester) async {
      await tester.pumpWidget(_app());
      await tester.pump();

      expect(find.text('Special Ring'), findsOneWidget);
      expect(find.text('My Phone'), findsOneWidget);
      expect(find.text('Family Tablet'), findsOneWidget);
      expect(find.text('Select a device to ring.'), findsOneWidget);
      expect(_ringButton(tester, 'Ring Device').onPressed, isNull);
    },
  );

  testWidgets('ring goes Idle → Ringing → Stopped using local state', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    await tester.tap(find.text('My Phone'));
    await tester.pump();
    expect(find.text('Ready to ring My Phone.'), findsOneWidget);

    await tester.tap(find.text('Ring Device'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Ringing My Phone (preview)'), findsOneWidget);
    expect(find.text('Stop Ringing'), findsOneWidget);

    await tester.tap(find.text('Stop Ringing'));
    await tester.pump();
    expect(find.text('Ringing stopped for My Phone.'), findsOneWidget);
    expect(find.text('Ring Again'), findsOneWidget);
  });

  testWidgets('an offline device cannot be rung', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    await tester.ensureVisible(find.text('Spare Phone'));
    await tester.pump();
    await tester.tap(find.text('Spare Phone'));
    await tester.pump();

    expect(find.textContaining('Spare Phone is offline'), findsOneWidget);
    expect(_ringButton(tester, 'Ring Device').onPressed, isNull);
  });

  testWidgets('shows an empty state when there are no devices', (tester) async {
    await tester.pumpWidget(_app(devices: const []));
    await tester.pump();

    expect(find.text('No devices available'), findsOneWidget);
    expect(find.text('Ring Device'), findsNothing);
  });

  testWidgets('small screen does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pump();
    await tester.tap(find.text('My Phone'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
