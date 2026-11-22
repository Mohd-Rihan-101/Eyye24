import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_alert_screen.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_live_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import 'sos_test_doubles.dart';

// Layout and state rendering of the real SOS screens, against a FAKE
// SosRemoteDataSource. Every test asserts that no HTTP request was made.

late FakeFamilyRemoteDataSource families;
late FakeSosRemoteDataSource sos;
late RecordingInterceptor api;

const _longName =
    'The Extended Khan-Rodriguez Family Safe Circle For Weekend Trips '
    'And School Pickups';
const _longMessage =
    'Car broke down on the highway near the second toll plaza, phone '
    'battery is low, please call me as soon as you see this message and '
    'let the others know where I am.';

Widget _app(String initial) => ProviderScope(
  overrides: [
    ...familyTestOverrides(families),
    localStoreProvider.overrideWithValue(FakeLocalStore()),
    recordApiCalls(api),
    sosApiEnabledProvider.overrideWithValue(true),
    sosRemoteDataSourceProvider.overrideWithValue(sos),
  ],
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: RoutePaths.sos,
          builder: (context, state) => const SosRouteScreen(),
        ),
        GoRoute(
          path: RoutePaths.sosAlert,
          builder: (context, state) => SosAlertScreen(
            familyId: state.pathParameters['familyId']!,
            sosId: state.pathParameters['sosId']!,
          ),
        ),
      ],
    ),
  ),
);

Future<void> _pump(
  WidgetTester tester,
  String initial, {
  Size size = const Size(800, 2000),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(_app(initial));
  await tester.pumpAndSettle();
}

Future<void> _openCompose(WidgetTester tester, {Size? size, double? scale}) =>
    _pump(
      tester,
      RoutePaths.sos,
      size: size ?? const Size(800, 2000),
      textScale: scale ?? 1,
    );

Future<void> _openAlert(WidgetTester tester, {Size? size, double? scale}) =>
    _pump(
      tester,
      RoutePaths.sosAlertFor('10', '501'),
      size: size ?? const Size(800, 2000),
      textScale: scale ?? 1,
    );

RadioListTile<String> _option(WidgetTester tester, String familyId) =>
    tester.widget<RadioListTile<String>>(
      find.byWidgetPredicate(
        (w) => w is RadioListTile<String> && w.value == familyId,
      ),
    );

void main() {
  setUp(() {
    families = FakeFamilyRemoteDataSource([
      const FamilyGroup(id: '10', name: 'The Smiths', typeValue: 'home'),
    ]);
    sos = FakeSosRemoteDataSource();
    api = RecordingInterceptor();
  });

  tearDown(() => expect(api.requests, isEmpty));

  group('compose: Safe Circle selection', () {
    testWidgets('tapping a circle selects exactly that one, with radio '
        'semantics', (tester) async {
      families = FakeFamilyRemoteDataSource([
        const FamilyGroup(id: '10', name: 'The Smiths', typeValue: 'home'),
        const FamilyGroup(id: '11', name: 'Grandparents', typeValue: 'villa'),
      ]);
      await _openCompose(tester);
      expect(_option(tester, '10').selected, isFalse);
      expect(_option(tester, '11').selected, isFalse);

      await tester.tap(find.text('Grandparents'));
      await tester.pumpAndSettle();

      expect(_option(tester, '11').selected, isTrue);
      expect(_option(tester, '10').selected, isFalse);
      expect(
        tester.getSemantics(find.text('Grandparents')),
        isSemantics(isInMutuallyExclusiveGroup: true, isChecked: true),
      );
      expect(sos.triggers, isEmpty, reason: 'selecting never sends');
    });

    testWidgets('circles that share a name stay separate rows, are told '
        'apart by their details, and send their own id', (tester) async {
      families = FakeFamilyRemoteDataSource([
        const FamilyGroup(
          id: '7',
          name: 'Test Family',
          typeValue: 'home',
          membersCount: 1,
        ),
        const FamilyGroup(
          id: '8',
          name: 'Test Family',
          typeValue: 'villa',
          membersCount: 3,
          isOwner: true,
        ),
      ]);
      await _openCompose(tester);

      expect(find.text('Test Family'), findsNWidgets(2));
      expect(find.text('Home · 1 member'), findsOneWidget);
      expect(find.text('Villa · 3 members · Owner'), findsOneWidget);

      await tester.tap(find.text('Villa · 3 members · Owner'));
      await tester.pumpAndSettle();
      expect(_option(tester, '8').selected, isTrue);
      expect(_option(tester, '7').selected, isFalse);

      await tester.tap(find.text('Review Alert'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send SOS Alert'));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(sos.triggers, [(familyId: '8', message: null)]);
    });

    testWidgets('a long circle name and the details do not overflow on a '
        'small screen with large text', (tester) async {
      families = FakeFamilyRemoteDataSource([
        const FamilyGroup(
          id: '10',
          name: _longName,
          typeValue: 'home',
          membersCount: 12,
        ),
        const FamilyGroup(id: '11', name: 'Grandparents'),
      ]);
      await _openCompose(tester, size: const Size(320, 640), scale: 1.6);
      expect(tester.takeException(), isNull);
      expect(find.text(_longName), findsOneWidget);
      expect(find.text('Review Alert').hitTestable(), findsOneWidget);
    });
  });

  group('compose: message and keyboard', () {
    testWidgets('with the keyboard open on a small screen, Review Alert '
        'stays reachable and nothing overflows', (tester) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await _openCompose(tester, size: const Size(360, 720));
      await tester.enterText(find.byType(TextField), _longMessage);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Review Alert').hitTestable(), findsOneWidget);
      expect(find.text('${_longMessage.length}/500'), findsOneWidget);
    });

    testWidgets('a long message wraps in the review summary', (tester) async {
      await _openCompose(tester, size: const Size(360, 720), scale: 1.3);
      await tester.enterText(find.byType(TextField), _longMessage);
      await tester.tap(find.text('Review Alert'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Review your alert'), findsOneWidget);
      expect(find.text(_longMessage), findsOneWidget);
      expect(find.text('Send SOS Alert').hitTestable(), findsOneWidget);
      expect(sos.triggers, isEmpty);
    });
  });

  group('alert screen states', () {
    testWidgets('active, raised by another member: Acknowledge with an '
        'explanation; ordinary member cannot resolve', (tester) async {
      sos.details = sosTestAlert(triggeredBy: '7');
      await _openAlert(tester);

      expect(find.text('This SOS is active.'), findsOneWidget);
      expect(
        find.text('A member of your Safe Circle needs help.'),
        findsOneWidget,
      );
      expect(find.text('Acknowledge'), findsOneWidget);
      expect(
        find.textContaining('stays active until it is resolved'),
        findsOneWidget,
      );
      expect(find.text('Mark as Resolved'), findsNothing);
      expect(find.text('You acknowledged this alert.'), findsNothing);
    });

    testWidgets('acknowledged: still shown as active, never as resolved', (
      tester,
    ) async {
      sos.details = sosTestAlert(triggeredBy: '7');
      await _openAlert(tester);
      await tester.tap(find.text('Acknowledge'));
      await tester.pumpAndSettle();

      expect(find.text('This SOS is active.'), findsOneWidget);
      expect(find.text('You acknowledged this alert.'), findsOneWidget);
      expect(
        find.text('It stays active until it is resolved.'),
        findsOneWidget,
      );
      expect(find.text('This SOS has been resolved.'), findsNothing);
      expect(find.text('RESOLVED'), findsNothing);
      expect(find.text('Acknowledge'), findsNothing);
    });

    testWidgets('raised by me: resolve action, no Acknowledge', (tester) async {
      await _openAlert(tester);
      expect(
        find.text(
          'Your Safe Circle has been alerted. Resolve it once you '
          'are safe.',
        ),
        findsOneWidget,
      );
      expect(find.text("I'm Safe — Resolve"), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);
    });

    testWidgets('resolved: calm, complete, no actions; resolved time only '
        'when the server sent one', (tester) async {
      sos.details = sosTestAlert(
        triggeredBy: '7',
        status: SosStatus.resolved,
        resolvedAt: DateTime.utc(2026, 10, 20, 10),
      );
      await _openAlert(tester);

      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text('No further action is needed.'), findsOneWidget);
      expect(find.text('RESOLVED'), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);
      expect(find.text('Mark as Resolved'), findsNothing);
      expect(find.text("I'm Safe — Resolve"), findsNothing);
    });

    testWidgets('resolved without resolved_at shows no resolved time', (
      tester,
    ) async {
      sos.details = sosTestAlert(status: SosStatus.resolved);
      await _openAlert(tester);
      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text('RESOLVED'), findsNothing);
    });

    testWidgets('a long message wraps without overflow on a small screen '
        'with large text', (tester) async {
      sos.details = SosAlert(
        sosId: '501',
        familyId: '10',
        triggeredBy: '7',
        status: SosStatus.active,
        message: _longMessage,
        triggeredAt: DateTime.utc(2026, 10, 20, 9),
      );
      await _openAlert(tester, size: const Size(320, 640), scale: 1.6);
      // Below the fold here: the details scroll while the action stays put.
      await tester.scrollUntilVisible(
        find.text(_longMessage),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text(_longMessage), findsOneWidget);
      expect(find.text('Acknowledge').hitTestable(), findsOneWidget);
    });

    testWidgets('a failed load shows the reason and Retry loads the alert', (
      tester,
    ) async {
      sos.detailsError = const NetworkException(
        'Unable to connect. Please check your internet connection and try '
        'again.',
      );
      await _openAlert(tester);
      expect(find.textContaining('Unable to connect'), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);

      sos.detailsError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(sos.detailCalls, ['501', '501']);
      expect(find.text('This SOS is active.'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });
  });
}
