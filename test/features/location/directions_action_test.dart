import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/core/utils/maps_launcher.dart';
import 'package:eyye24_app/features/location/domain/member_location.dart';
import 'package:eyye24_app/features/location/presentation/utils/location_freshness.dart';
import 'package:eyye24_app/features/location/presentation/widgets/directions_action.dart';

final _now = DateTime.utc(2026, 12, 22, 10);

late List<Uri> opened;
late bool opens;

MemberLocation _location({
  Duration? age = const Duration(minutes: 2),
  bool? isStale,
  double? latitude = 28.6139,
}) => MemberLocation(
  userId: '2',
  latitude: latitude,
  longitude: 77.209,
  recordedAt: age == null ? null : _now.subtract(age),
  isStale: isStale,
);

Future<void> _pump(WidgetTester tester, MemberLocation location) =>
    tester.pumpWidget(
      ProviderScope(
        overrides: [
          mapsLauncherProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return opens;
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(28),
              child: DirectionsAction.toMember(
                location: location,
                freshness: freshnessOf(location, _now),
                now: _now,
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  setUp(() {
    opened = [];
    opens = true;
  });

  testWidgets('fresh: its age only; opens Google Maps only on tap', (
    tester,
  ) async {
    await _pump(tester, _location());
    expect(find.text('Last seen 2 min ago'), findsOneWidget);
    expect(find.textContaining('may have moved'), findsNothing);
    expect(opened, isEmpty);

    await tester.tap(find.text('Directions'));
    await tester.pump();
    expect(opened, [directionsUri(28.6139, 77.209)]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('stale by the server flag or by age: they may have moved', (
    tester,
  ) async {
    await _pump(
      tester,
      _location(age: const Duration(minutes: 8), isStale: true),
    );
    expect(
      find.text('Last seen 8 min ago. They may have moved since.'),
      findsOneWidget,
    );

    await _pump(tester, _location(age: const Duration(minutes: 30)));
    expect(
      find.text('Last seen 30 min ago. They may have moved since.'),
      findsOneWidget,
    );
  });

  testWidgets('no time: never presented as current', (tester) async {
    await _pump(tester, _location(age: null));
    expect(
      find.text('Last seen time unknown. They may have moved since.'),
      findsOneWidget,
    );
  });

  testWidgets('no or invalid coordinates: nothing', (tester) async {
    for (final latitude in [null, 91.0, double.nan]) {
      await _pump(tester, _location(latitude: latitude));
      expect(find.text('Directions'), findsNothing, reason: '$latitude');
      expect(find.textContaining('Last seen'), findsNothing);
    }
  });

  testWidgets('nothing can open it: a short message', (tester) async {
    opens = false;
    await _pump(tester, _location());
    await tester.tap(find.text('Directions'));
    await tester.pump();
    expect(find.text('Could not open the map on this phone.'), findsOneWidget);
  });

  testWidgets('fits a small screen with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester, _location(age: const Duration(days: 2)));
    expect(tester.takeException(), isNull);
    expect(find.text('Directions').hitTestable(), findsOneWidget);
  });
}
