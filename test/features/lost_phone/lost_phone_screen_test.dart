import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/lost_phone/presentation/screens/lost_phone_screen.dart';
import 'package:eyye24_app/features/special_ring/domain/safety_device.dart';
import 'package:eyye24_app/features/special_ring/presentation/providers/devices_provider.dart';

Widget _app({List<SafetyDevice>? devices}) => ProviderScope(
  overrides: [if (devices != null) devicesProvider.overrideWithValue(devices)],
  child: MaterialApp(theme: AppTheme.light, home: const LostPhoneScreen()),
);

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pump();
  await tester.tap(find.text(text));
  await tester.pump();
}

void main() {
  testWidgets('prompts for a device, then shows its details', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    expect(find.text('Lost Phone'), findsOneWidget);
    expect(find.textContaining('Select a device above'), findsOneWidget);
    expect(find.text('Track Location'), findsNothing);

    await _tap(tester, 'My Phone');

    expect(find.text('Sector 18, Noida'), findsOneWidget);
    expect(find.text('82%'), findsOneWidget);
    expect(find.text('Track Location'), findsOneWidget);
    expect(find.text('Ring Phone'), findsOneWidget);
  });

  testWidgets('Track Location shows a local "updated" state', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();
    await _tap(tester, 'My Phone');

    await _tap(tester, 'Track Location');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('Location updated (preview).'), findsOneWidget);
    expect(find.text('Refresh Location'), findsOneWidget);
  });

  testWidgets('Ring Phone toggles a local ringing state', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();
    await _tap(tester, 'My Phone');

    await _tap(tester, 'Ring Phone');
    expect(find.text('Ringing My Phone (preview)'), findsOneWidget);

    await _tap(tester, 'Stop Ringing');
    expect(find.text('Ringing My Phone (preview)'), findsNothing);
    expect(find.text('Ring Phone'), findsOneWidget);
  });

  testWidgets('an offline device is reported unreachable and cannot be rung', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pump();
    await _tap(tester, 'Spare Phone');

    final ring = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('Ring Phone'),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(ring.onPressed, isNull);

    await _tap(tester, 'Track Location');
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.textContaining("Couldn't reach Spare Phone"), findsOneWidget);
  });

  testWidgets('shows an empty state when there are no devices', (tester) async {
    await tester.pumpWidget(_app(devices: const []));
    await tester.pump();

    expect(find.text('No device found'), findsOneWidget);
  });

  testWidgets('small screen does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pump();
    await _tap(tester, 'Family Tablet');
    expect(tester.takeException(), isNull);
  });
}
