import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family/presentation/providers/demo_family_controller.dart';
import 'package:eyye24_app/features/location/presentation/screens/family_map_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import 'location_test_doubles.dart';

Widget _app(RecordingInterceptor api) => ProviderScope(
  overrides: [
    ...familyTestOverrides(
      FakeFamilyRemoteDataSource([
        const FamilyGroup(id: '10', name: 'The Smiths', typeValue: 'home'),
      ]),
    ),
    recordApiCalls(api),
    locationApiOff,
  ],
  child: MaterialApp(theme: AppTheme.light, home: const FamilyMapScreen()),
);

Offset _pin(WidgetTester tester, String id) =>
    tester.getCenter(find.byKey(ValueKey('map-pin-$id')));

void main() {
  testWidgets('shows a labelled demo map with "You" and sample people, and '
      'reads nothing from the backend', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = RecordingInterceptor();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    expect(find.text('DEMO MAP'), findsOneWidget);
    expect(find.textContaining('no real person or device is being tracked'),
        findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(find.byKey(const ValueKey('map-pin-you')), findsOneWidget);
    // You + the three sample contacts.
    expect(find.textContaining('Demo position'), findsNWidgets(4));
    expect(api.requests, isEmpty);
  });

  testWidgets('accepted demo members replace the sample people', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(RecordingInterceptor()));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(FamilyMapScreen)),
    );
    final demo = container.read(demoFamilyProvider.notifier)
      ..invite(
        familyId: '10',
        name: 'Ravi',
        mobileNumber: '9000000001',
        permission: PermissionLevel.view,
      );
    demo.setStatus(
      container.read(demoFamilyProvider).single.id,
      DemoInvitationStatus.accepted,
    );
    await tester.pumpAndSettle();

    expect(find.text('Ravi'), findsOneWidget);
    expect(find.textContaining('Demo position'), findsNWidgets(2));
  });

  testWidgets('"Simulate movement" moves the pins on a timer and stops when '
      'switched off', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(RecordingInterceptor()));
    await tester.pumpAndSettle();
    final start = _pin(tester, 'you');

    await tester.tap(find.text('Simulate movement'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));

    final moved = _pin(tester, 'you');
    expect(moved, isNot(start));
    expect(find.textContaining('Moved just now (demo)'), findsWidgets);

    await tester.tap(find.text('Simulate movement'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));

    expect(_pin(tester, 'you'), moved);
    expect(find.text('Pins are still'), findsOneWidget);
  });
}
