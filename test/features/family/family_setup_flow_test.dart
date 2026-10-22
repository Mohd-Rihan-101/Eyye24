import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_members_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_setup_create_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_setup_join_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_setup_screen.dart';

import 'family_test_doubles.dart';

late FakeFamilyRemoteDataSource remote;

Widget _app({String initial = RoutePaths.familySetup}) => ProviderScope(
  overrides: familyTestOverrides(remote),
  child: MaterialApp.router(
    routerConfig: GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: RoutePaths.familySetup,
          builder: (context, state) => const FamilySetupScreen(),
        ),
        GoRoute(
          path: RoutePaths.familySetupCreate,
          builder: (context, state) => const FamilySetupCreateScreen(),
        ),
        GoRoute(
          path: RoutePaths.familySetupJoin,
          builder: (context, state) => const FamilySetupJoinScreen(),
        ),
        GoRoute(
          path: RoutePaths.familySetupMembers,
          builder: (context, state) => const FamilyMembersScreen(),
        ),
      ],
    ),
  ),
);

ElevatedButton _createGroup(WidgetTester tester) =>
    tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text('Create Group'),
        matching: find.byType(ElevatedButton),
      ),
    );

void main() {
  setUp(() => remote = FakeFamilyRemoteDataSource());

  testWidgets('Create or Join screen renders both actions, no logo', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.text('Create Your Safe Circle'), findsOneWidget);
    expect(
      find.text('Connect your family members in one private safety group.'),
      findsOneWidget,
    );
    expect(find.text('Create Family'), findsOneWidget);
    expect(find.text('Join Family'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('Create Family opens the Create Family form', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create Family'));
    await tester.pumpAndSettle();
    expect(find.text('Family Group Name'), findsOneWidget);
    expect(find.text('Group Type'), findsOneWidget);
    expect(find.text('Create Group'), findsOneWidget);
  });

  testWidgets('Join Family opens the Join Code form; nothing is sent until '
      'Check Code', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Join Family'));
    await tester.pumpAndSettle();
    expect(find.text('Join Code'), findsOneWidget);
    expect(find.text('Check Code'), findsOneWidget);
    expect(remote.mutationCalls, isEmpty);
  });

  testWidgets('Create Family: blank name errors, blocked until valid', (
    tester,
  ) async {
    await tester.pumpWidget(_app(initial: RoutePaths.familySetupCreate));
    await tester.pumpAndSettle();
    expect(_createGroup(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextFormField), '   ');
    await tester.pump();
    expect(find.text('Enter a family group name'), findsOneWidget);
    expect(_createGroup(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextFormField), 'Verma Family');
    await tester.pump();
    expect(_createGroup(tester).onPressed, isNull);
  });

  testWidgets('Group Type offers exactly Home, Villa, Mansion', (tester) async {
    await tester.pumpWidget(_app(initial: RoutePaths.familySetupCreate));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select Group Type'));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Villa'), findsOneWidget);
    expect(find.text('Mansion'), findsOneWidget);
  });

  testWidgets('Valid Create Group creates the family through the API, then '
      'opens Add Family Members', (tester) async {
    await tester.pumpWidget(_app(initial: RoutePaths.familySetupCreate));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Verma Family');
    await tester.tap(find.text('Select Group Type'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Villa').last);
    await tester.pumpAndSettle();
    expect(_createGroup(tester).onPressed, isNotNull);
    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();
    expect(remote.createCalls, [(name: 'Verma Family', type: GroupType.villa)]);
    expect(find.text('Add Family Members'), findsOneWidget);
    expect(find.text('Create Group'), findsNothing);
  });

  testWidgets('A failed create stays on the form with the error and the '
      'entered values, and does not move on', (tester) async {
    remote.createFamilyImpl = (_, _) async =>
        throw const ServerException('Server Error', statusCode: 500);
    await tester.pumpWidget(_app(initial: RoutePaths.familySetupCreate));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Verma Family');
    await tester.tap(find.text('Select Group Type'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();

    expect(remote.createCalls, hasLength(1));
    expect(find.textContaining('server is having trouble'), findsOneWidget);
    expect(find.text('Add Family Members'), findsNothing);
    expect(find.text('Verma Family'), findsOneWidget);
    expect(_createGroup(tester).onPressed, isNotNull);
  });

  testWidgets('small screen with keyboard does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    addTearDown(tester.view.reset);
    for (final route in [
      RoutePaths.familySetup,
      RoutePaths.familySetupCreate,
      RoutePaths.familySetupJoin,
    ]) {
      await tester.pumpWidget(_app(initial: route));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
