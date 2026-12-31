import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_controller.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_state.dart';
import 'package:eyye24_app/features/family/presentation/screens/create_family_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_setup_create_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_setup_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/safe_circle_screen.dart';
import 'package:eyye24_app/features/family/presentation/utils/family_errors.dart';
import 'package:eyye24_app/features/family/presentation/widgets/one_circle_limit.dart';

import 'family_test_doubles.dart';

// One Safe Circle per user (docs/ONE_TAP_SOS_AND_SINGLE_CIRCLE.md): every
// create entry point, owner detection from `is_owner` only (unknown is
// never guessed), backend refusals, and that joining is not limited.
// Fakes only: no HTTP.

const _owned = FamilyGroup(
  id: '10',
  name: 'Rihan Family',
  isOwner: true,
  membersCount: 3,
);
const _invitedTo = FamilyGroup(
  id: '20',
  name: 'Chauhan Family',
  isOwner: false,
);

late FakeFamilyRemoteDataSource remote;

Widget _app(String initial) => ProviderScope(
  overrides: familyTestOverrides(remote),
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: RoutePaths.safeCircle,
          builder: (context, state) => const SafeCircleScreen(),
        ),
        GoRoute(
          path: RoutePaths.familyCreate,
          builder: (context, state) => const CreateFamilyScreen(),
        ),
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
          builder: (context, state) => const Text('JOIN FORM'),
        ),
        GoRoute(
          path: RoutePaths.familySetupMembers,
          builder: (context, state) => Text('MEMBERS ${state.extra}'),
        ),
        GoRoute(
          path: RoutePaths.familyDashboard,
          builder: (context, state) => Text('DASHBOARD ${state.extra}'),
        ),
        GoRoute(
          path: RoutePaths.familyInvitations,
          builder: (context, state) => const Text('INVITATIONS'),
        ),
      ],
    ),
  ),
);

Future<void> _pump(WidgetTester tester, String initial) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(initial));
  await tester.pumpAndSettle();
}

final _createLabels = [
  find.text('Create Family Group'),
  find.text('Create Family'),
  find.text('Create Group'),
  find.text('Create Safe Circle'),
];

void _expectNoCreate() {
  for (final label in _createLabels) {
    expect(label, findsNothing);
  }
}

void main() {
  setUp(() => remote = FakeFamilyRemoteDataSource([_owned]));

  group('owner detection (is_owner only, never guessed)', () {
    FamilyState state(
      List<FamilyGroup> groups, [
      FamilyListStatus status = FamilyListStatus.loaded,
    ]) => FamilyState(groups: groups, listStatus: status);

    test('loading or failed: unknown', () {
      expect(state(const [], FamilyListStatus.initial).ownsCircle, isNull);
      expect(state(const [], FamilyListStatus.loading).ownsCircle, isNull);
      expect(state(const [], FamilyListStatus.error).ownsCircle, isNull);
    });

    test('no circle: does not own one', () {
      expect(state(const []).ownsCircle, isFalse);
    });

    test('any is_owner true: owns one (even among unknowns)', () {
      expect(state(const [_owned]).ownsCircle, isTrue);
      expect(
        state(const [FamilyGroup(id: '1', name: 'x'), _owned]).ownsCircle,
        isTrue,
      );
      expect(state(const [_invitedTo, _owned]).ownedGroup?.id, '10');
    });

    test('only invited circles: does not own one', () {
      expect(state(const [_invitedTo]).ownsCircle, isFalse);
    });

    test('a circle without is_owner and no owned one: unknown', () {
      expect(
        state(const [_invitedTo, FamilyGroup(id: '1', name: 'x')]).ownsCircle,
        isNull,
      );
    });
  });

  group('create request', () {
    ProviderContainer container() {
      final c = ProviderContainer(overrides: familyTestOverrides(remote));
      addTearDown(c.dispose);
      return c;
    }

    test('an owner never sends POST /families; the reason is shown', () async {
      final c = container();
      await c.read(familyProvider.notifier).loadFamilies();
      final result = await c
          .read(familyProvider.notifier)
          .createGroup(name: 'Second', type: GroupType.home);
      expect(result.outcome, CreateFamilyOutcome.failed);
      expect(remote.createCalls, isEmpty);
      expect(c.read(familyProvider).createGroupError, oneCircleLimitMessage);
      expect(c.read(familyProvider).groups, [_owned]);
    });

    for (final (label, error, shown) in <(String, Object, String)>[
      (
        '409 with the server reason',
        const ServerException(
          'You already have a Safe Circle',
          statusCode: 409,
        ),
        'You already have a Safe Circle',
      ),
      (
        '409 without a reason',
        const ServerException('', statusCode: 409),
        oneCircleLimitMessage,
      ),
      (
        '422 with the server reason',
        const ValidationException('You can only create one Safe Circle.'),
        'You can only create one Safe Circle.',
      ),
      (
        '403 without a reason',
        const UnauthorizedException('', statusCode: 403),
        createRefusedMessage,
      ),
    ]) {
      test('a backend refusal ($label) is shown, nothing is added locally, '
          'and the list is read again', () async {
        remote = FakeFamilyRemoteDataSource([_invitedTo])
          ..createFamilyImpl = (_, _) async => throw error;
        final c = container();
        await c.read(familyProvider.notifier).loadFamilies();
        final fetches = remote.fetchCount;

        final result = await c
            .read(familyProvider.notifier)
            .createGroup(name: 'Mine', type: GroupType.home);
        await pumpEventQueue();

        expect(result.outcome, CreateFamilyOutcome.failed);
        expect(remote.createCalls, hasLength(1));
        expect(c.read(familyProvider).createGroupError, shown);
        expect(c.read(familyProvider).groups, [_invitedTo]);
        if (error is! ValidationException) {
          expect(remote.fetchCount, fetches + 1, reason: 'list re-read');
        }
      });
    }
  });

  group('every create entry point', () {
    testWidgets('Safe Circle tab, owner: no Create anywhere; the notice '
        'opens the existing circle', (tester) async {
      await _pump(tester, RoutePaths.safeCircle);
      _expectNoCreate();
      await tester.scrollUntilVisible(
        find.text(oneCircleLimitMessage),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(oneCircleLimitMessage), findsOneWidget);

      await tester.tap(find.text('Open My Safe Circle'));
      await tester.pumpAndSettle();
      expect(find.text('DASHBOARD 10'), findsOneWidget);
    });

    testWidgets('Safe Circle tab, legacy owner of several circles: all are '
        'kept and shown, none can be added', (tester) async {
      remote = FakeFamilyRemoteDataSource([
        for (final id in ['1', '2', '3'])
          FamilyGroup(id: id, name: 'Test Family', isOwner: true),
      ]);
      await _pump(tester, RoutePaths.safeCircle);
      for (final id in ['1', '2', '3']) {
        expect(find.byKey(ValueKey(id)), findsOneWidget);
      }
      expect(find.text('3 family groups'), findsOneWidget);
      _expectNoCreate();
    });

    testWidgets('Safe Circle tab, only invited circles: Create is offered; '
        'joining stays available', (tester) async {
      remote = FakeFamilyRemoteDataSource([_invitedTo]);
      await _pump(tester, RoutePaths.safeCircle);
      expect(find.text('Create Family Group'), findsOneWidget);
      expect(find.text(oneCircleLimitMessage), findsNothing);
      expect(find.text('Join with a code'), findsOneWidget);
    });

    testWidgets('Safe Circle tab, owner: Pending invitations and Join with a '
        'code are NOT limited', (tester) async {
      await _pump(tester, RoutePaths.safeCircle);
      expect(find.text('Join with a code'), findsOneWidget);
      await tester.tap(find.text('Pending invitations'));
      await tester.pumpAndSettle();
      expect(find.text('INVITATIONS'), findsOneWidget);
    });

    testWidgets('Safe Circle tab, ownership unknown: no Create and no "you '
        'already have one" — it says it could not check', (tester) async {
      remote = FakeFamilyRemoteDataSource([
        const FamilyGroup(id: '1', name: 'No is_owner'),
      ]);
      await _pump(tester, RoutePaths.safeCircle);
      _expectNoCreate();
      expect(find.text(oneCircleLimitMessage), findsNothing);
      expect(find.text(ownerUnknownMessage), findsOneWidget);
    });

    testWidgets('Safe Circle tab, no circle: Create is offered', (
      tester,
    ) async {
      remote = FakeFamilyRemoteDataSource();
      await _pump(tester, RoutePaths.safeCircle);
      expect(find.text('Create Family Group'), findsOneWidget);
    });

    for (final route in [
      RoutePaths.familyCreate,
      RoutePaths.familySetupCreate,
    ]) {
      testWidgets('$route opened directly by an owner: no form; the notice '
          'replaces it', (tester) async {
        await _pump(tester, route);
        expect(find.byKey(const ValueKey('one-circle-limit')), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(find.byType(TextFormField), findsNothing);
        expect(find.text('Create Group'), findsNothing);
        expect(remote.createCalls, isEmpty);
      });

      testWidgets('$route, ownership unknown: no form', (tester) async {
        remote = FakeFamilyRemoteDataSource([
          const FamilyGroup(id: '1', name: 'No is_owner'),
        ]);
        await _pump(tester, route);
        expect(find.text(ownerUnknownMessage), findsOneWidget);
        expect(find.text('Create Group'), findsNothing);
      });

      testWidgets('$route, list failed to load: no form, Try Again', (
        tester,
      ) async {
        remote = FakeFamilyRemoteDataSource()
          ..fetchFamiliesImpl = () async =>
              throw const NetworkException('offline');
        await _pump(tester, route);
        expect(find.text(ownerUnknownMessage), findsOneWidget);
        expect(find.text('Create Group'), findsNothing);
        remote.fetchFamiliesImpl = null;
        remote.families.add(_invitedTo);
        await tester.tap(find.text('Try Again'));
        await tester.pumpAndSettle();
        expect(find.text('Create Group'), findsOneWidget);
      });

      testWidgets('$route, user owns none: the form, and it creates', (
        tester,
      ) async {
        remote = FakeFamilyRemoteDataSource([_invitedTo]);
        await _pump(tester, route);
        expect(find.text('Create Group'), findsOneWidget);
      });
    }

    testWidgets('/family/create, owns none: a successful create goes on to '
        'the list without flashing the one-circle notice', (tester) async {
      remote = FakeFamilyRemoteDataSource();
      await _pump(tester, RoutePaths.familyCreate);
      await tester.enterText(find.byType(TextField).first, 'My Family');
      await tester.tap(find.text('Create Group'));
      // Every frame of the exit animation still shows the form, never the
      // notice (the list it goes to does show the notice: an owner now).
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          find.descendant(
            of: find.byType(CreateFamilyScreen),
            matching: find.byKey(const ValueKey('one-circle-limit')),
          ),
          findsNothing,
        );
      }
      await tester.pumpAndSettle();
      expect(remote.createCalls, hasLength(1));
      expect(find.byType(SafeCircleScreen), findsOneWidget);
    });

    testWidgets('onboarding create, owns none: after the create, the screen '
        'animating out never flashes the one-circle notice', (tester) async {
      remote = FakeFamilyRemoteDataSource();
      await _pump(tester, RoutePaths.familySetupCreate);
      await tester.enterText(find.byType(TextFormField), 'My Family');
      await tester.tap(find.text('Select Group Type'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(GroupType.home.label).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create Group'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(const ValueKey('one-circle-limit')), findsNothing);
      }
      await tester.pumpAndSettle();
      expect(remote.createCalls, hasLength(1));
      expect(find.text('MEMBERS 101'), findsOneWidget);
    });

    testWidgets('onboarding Create or Join, owner: Create is replaced by the '
        'notice; Join Family stays', (tester) async {
      await _pump(tester, RoutePaths.familySetup);
      expect(find.text('Create Family'), findsNothing);
      expect(find.text(oneCircleLimitMessage), findsOneWidget);
      await tester.ensureVisible(find.text('Join Family'));
      await tester.tap(find.text('Join Family'));
      await tester.pumpAndSettle();
      expect(find.text('JOIN FORM'), findsOneWidget);
    });

    testWidgets('onboarding Create or Join, owns none: Create Family is '
        'offered', (tester) async {
      remote = FakeFamilyRemoteDataSource();
      await _pump(tester, RoutePaths.familySetup);
      expect(find.text('Create Family'), findsOneWidget);
    });
  });
}
