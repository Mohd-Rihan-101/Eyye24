import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/demo/demo_mode.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/core/widgets/app_loader.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family_contact/domain/family_contact.dart';
import 'package:eyye24_app/features/family_contact/presentation/providers/contact_launcher.dart';
import 'package:eyye24_app/features/family_contact/presentation/providers/family_contact_list_provider.dart';
import 'package:eyye24_app/features/family_contact/presentation/screens/family_contacts_screen.dart';

import '../family/family_test_doubles.dart';

/// Stands in for raw backend text, which must never reach the screen.
const _serverText = 'SQLSTATE[42S02] /var/www/app.php';

late FakeFamilyRemoteDataSource remote;
late List<(ContactAction, Uri)> launched;
late bool launchResult;

/// The signed-in user's own row (account 1, see [AuthenticatedSession]).
const _me = FamilyMember(
  id: '1',
  userId: '1',
  displayName: 'Asha Verma',
  mobileNumber: '+919876543210',
  status: 'active',
);

FamilyMember _member(
  String userId,
  String name, {
  String? mobile,
  String relationship = 'son',
  String status = 'active',
}) => FamilyMember(
  id: 'm$userId',
  userId: userId,
  displayName: name,
  mobileNumber: mobile,
  relationship: relationship,
  status: status,
);

GoRoute _stub(String path, Widget child) =>
    GoRoute(path: path, builder: (context, state) => child);

/// Starts on a stub Home that can open either screen, as the app does.
Widget _app({bool demoMode = false}) => ProviderScope(
  overrides: [
    ...familyTestOverrides(remote),
    demoModeProvider.overrideWithValue(demoMode),
    // No test ever opens a dialer or WhatsApp.
    contactActionLauncherProvider.overrideWithValue((action, uri) async {
      launched.add((action, uri));
      return launchResult;
    }),
  ],
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => context.push(RoutePaths.contactCall),
                  child: const Text('OPEN CALL'),
                ),
                TextButton(
                  onPressed: () => context.push(RoutePaths.contactWhatsApp),
                  child: const Text('OPEN WHATSAPP'),
                ),
              ],
            ),
          ),
        ),
        _stub(
          RoutePaths.contactCall,
          const FamilyContactsScreen(action: ContactAction.call),
        ),
        _stub(
          RoutePaths.contactWhatsApp,
          const FamilyContactsScreen(action: ContactAction.whatsapp),
        ),
        _stub(
          RoutePaths.safeCircle,
          const Scaffold(body: Text('SAFE CIRCLE STUB')),
        ),
      ],
    ),
  ),
);

Future<void> _tapOpen(
  WidgetTester tester,
  ContactAction action, {
  bool settle = true,
}) async {
  await tester.tap(
    find.text(action == ContactAction.call ? 'OPEN CALL' : 'OPEN WHATSAPP'),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Future<void> _open(
  WidgetTester tester,
  ContactAction action, {
  bool demoMode = false,
  bool settle = true,
}) async {
  await tester.pumpWidget(_app(demoMode: demoMode));
  await tester.pumpAndSettle();
  await _tapOpen(tester, action, settle: settle);
}

Future<void> _back(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
}

ProviderContainer _container(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(FamilyContactsScreen)),
);

void _expectNoSamples() {
  for (final text in ['Ayesha', 'Imran', 'Sara Khan', '98765 4321', 'sample']) {
    expect(find.textContaining(text), findsNothing, reason: text);
  }
}

void main() {
  setUp(() {
    launched = [];
    launchResult = true;
    remote =
        FakeFamilyRemoteDataSource(const [
            FamilyGroup(id: '10', name: 'Khan Family'),
            FamilyGroup(id: '20', name: 'Villa'),
          ])
          ..membersByFamily['10'] = [
            _me,
            _member('12', 'Zoya', mobile: '+91 90000 00002'),
            _member('11', 'Bilal', mobile: '+919000000001'),
            _member('13', 'Invited Person', status: 'pending'),
          ]
          ..membersByFamily['20'] = [
            _me,
            _member(
              '11',
              'Bilal',
              mobile: '+919000000001',
              relationship: 'other',
            ),
          ];
  });

  testWidgets('Call Family lists the real members once each, by name', (
    tester,
  ) async {
    await _open(tester, ContactAction.call);

    expect(find.text('Call Family'), findsOneWidget);
    expect(find.text('Bilal'), findsOneWidget);
    expect(find.text('+919000000001'), findsOneWidget);
    expect(find.text('Son · Khan Family +1 more'), findsOneWidget);
    expect(find.text('Zoya'), findsOneWidget);
    expect(find.text('+91 90000 00002'), findsOneWidget);
    expect(find.text('Son · Khan Family'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Bilal')).dy,
      lessThan(tester.getTopLeft(find.text('Zoya')).dy),
    );
    expect(find.text('Asha Verma'), findsNothing);
    expect(find.text('Invited Person'), findsNothing);
    expect(find.text('Call'), findsNWidgets(2));
    expect(find.text('WhatsApp'), findsNothing);
    _expectNoSamples();
  });

  testWidgets('Message Family uses the WhatsApp action', (tester) async {
    await _open(tester, ContactAction.whatsapp);

    expect(find.text('Message Family'), findsOneWidget);
    expect(find.text('WhatsApp'), findsNWidgets(2));
    expect(find.text('Call'), findsNothing);
    _expectNoSamples();
  });

  testWidgets('no sample contacts even with demo mode on and no members', (
    tester,
  ) async {
    remote.membersByFamily.clear();
    await _open(tester, ContactAction.call, demoMode: true);

    expect(find.text('No family members yet'), findsOneWidget);
    _expectNoSamples();
  });

  testWidgets('confirming Call opens the dialer link', (tester) async {
    await _open(tester, ContactAction.call);
    await tester.tap(find.text('Call').first);
    await tester.pumpAndSettle();
    expect(find.text('Call Bilal?'), findsOneWidget);
    expect(launched, isEmpty);

    await tester.tap(find.text('Open Dialer'));
    await tester.pumpAndSettle();

    expect(launched, [(ContactAction.call, Uri.parse('tel:+919000000001'))]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('confirming WhatsApp opens wa.me with digits only', (
    tester,
  ) async {
    await _open(tester, ContactAction.whatsapp);
    await tester.tap(find.text('WhatsApp').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open WhatsApp'));
    await tester.pumpAndSettle();

    expect(launched, [
      (ContactAction.whatsapp, Uri.parse('https://wa.me/919000000002')),
    ]);
  });

  for (final (action, button, confirm, message) in const [
    (
      ContactAction.call,
      'Call',
      'Open Dialer',
      "Couldn't open the phone dialer on this phone.",
    ),
    (
      ContactAction.whatsapp,
      'WhatsApp',
      'Open WhatsApp',
      "Couldn't open WhatsApp. Check that it is installed on this phone.",
    ),
  ]) {
    testWidgets('$button that cannot open shows a fixed message and copies '
        'nothing', (tester) async {
      var copied = false;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = true;
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      launchResult = false;
      await _open(tester, action);
      await tester.tap(find.text(button).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(confirm));
      await tester.pumpAndSettle();

      expect(find.text(message), findsOneWidget);
      expect(copied, isFalse);
    });
  }

  testWidgets('cancelling the sheet does nothing', (tester) async {
    await _open(tester, ContactAction.call);
    await tester.tap(find.text('Call').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(launched, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Call Family'), findsOneWidget);
  });

  group('numbers that cannot be used', () {
    setUp(() {
      remote.families.removeLast();
      remote.membersByFamily['10'] = [
        _me,
        _member('11', 'No Number'),
        _member('12', 'Bad Number', mobile: '*#06#'),
        _member('13', 'Local Number', mobile: '9000000003'),
      ];
    });

    testWidgets('Call: listed without a button; a local number is dialled '
        'as stored', (tester) async {
      await _open(tester, ContactAction.call);

      expect(find.text('No Number'), findsOneWidget);
      expect(find.text('No phone number'), findsOneWidget);
      expect(find.text('Bad Number'), findsOneWidget);
      expect(find.text('Phone number not valid'), findsOneWidget);
      expect(find.text('*#06#'), findsNothing);
      expect(find.text('Local Number'), findsOneWidget);

      await tester.tap(find.text('Call')); // Exactly one button.
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Dialer'));
      await tester.pumpAndSettle();
      expect(launched, [(ContactAction.call, Uri.parse('tel:9000000003'))]);
    });

    testWidgets('WhatsApp: no button without a country code', (tester) async {
      await _open(tester, ContactAction.whatsapp);

      expect(find.text('9000000003'), findsOneWidget);
      expect(find.text('Country code missing'), findsOneWidget);
      expect(find.text('WhatsApp'), findsNothing);
    });
  });

  group('states', () {
    testWidgets('a loader until the members arrive', (tester) async {
      final gate = Completer<List<FamilyMember>>();
      remote.fetchMembersImpl = (_) => gate.future;
      await _open(tester, ContactAction.call, settle: false);

      expect(find.byType(AppLoader), findsOneWidget);
      expect(find.text('No family members yet'), findsNothing);
      _expectNoSamples();

      gate.complete([_member('11', 'Bilal')]);
      await tester.pumpAndSettle();
      expect(find.text('Bilal'), findsOneWidget);
    });

    for (final (label, change) in <(String, void Function())>[
      ('no circles', () => remote.families.clear()),
      (
        'only me',
        () => remote.membersByFamily
          ..['10'] = [_me]
          ..['20'] = [_me],
      ),
    ]) {
      testWidgets('empty ($label) leads to the Safe Circle tab', (
        tester,
      ) async {
        change();
        await _open(tester, ContactAction.whatsapp);

        expect(find.text('No family members yet'), findsOneWidget);
        await tester.tap(find.text('Go to Safe Circle'));
        await tester.pumpAndSettle();
        expect(find.text('SAFE CIRCLE STUB'), findsOneWidget);
      });
    }

    for (final (label, error, text) in const [
      ('offline', NetworkException(_serverText), 'You appear to be offline'),
      ('timeout', RequestTimeoutException(_serverText), 'You appear to be'),
      (
        'a server error',
        ServerException(_serverText, statusCode: 500),
        'Could not load your family members. Please try again.',
      ),
      (
        'a 403',
        UnauthorizedException(_serverText, statusCode: 403),
        'Could not load your family members. Please try again.',
      ),
    ]) {
      testWidgets('$label: fixed text, and Retry loads the members', (
        tester,
      ) async {
        remote.fetchMembersImpl = (_) async => throw error;
        await _open(tester, ContactAction.call);

        expect(find.textContaining(text), findsOneWidget);
        expect(find.textContaining('SQLSTATE'), findsNothing);
        expect(find.text('No family members yet'), findsNothing);
        expect(
          _container(tester).read(authSessionProvider).status,
          AuthSessionStatus.authenticated,
        );
        _expectNoSamples();

        remote.fetchMembersImpl = null;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('Bilal'), findsOneWidget);
      });
    }

    testWidgets('the circle list failing: fixed text and Retry', (
      tester,
    ) async {
      remote.fetchFamiliesImpl = () async =>
          throw const ServerException(_serverText, statusCode: 404);
      await _open(tester, ContactAction.call);

      expect(
        find.textContaining('Could not load your family members'),
        findsOneWidget,
      );
      expect(find.textContaining('SQLSTATE'), findsNothing);
      expect(remote.fetchMembersCalls, isEmpty);

      remote.fetchFamiliesImpl = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Bilal'), findsOneWidget);
    });

    testWidgets('one circle failing: the rest show, with a notice and Retry', (
      tester,
    ) async {
      remote.fetchMembersImpl = (id) async => id == '20'
          ? throw const UnauthorizedException(_serverText, statusCode: 403)
          : remote.membersByFamily[id]!;
      await _open(tester, ContactAction.call);

      expect(find.text('Bilal'), findsOneWidget);
      expect(
        find.text('Some family members could not be loaded.'),
        findsOneWidget,
      );

      remote.fetchMembersImpl = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be loaded'), findsNothing);
      expect(find.text('Son · Khan Family +1 more'), findsOneWidget);
    });

    testWidgets('nobody in the circles that loaded is not "no members"', (
      tester,
    ) async {
      remote.fetchMembersImpl = (id) async => id == '20'
          ? throw const ServerException(_serverText, statusCode: 500)
          : [_me];
      await _open(tester, ContactAction.call);

      expect(find.text('No family members yet'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('a 401 ends the session, and stops asking', (tester) async {
      remote.families.addAll([
        for (var i = 30; i < 40; i++) FamilyGroup(id: '$i', name: 'C$i'),
      ]);
      remote.fetchMembersImpl = (_) async =>
          throw const UnauthorizedException(_serverText, statusCode: 401);
      await _open(tester, ContactAction.call, settle: false);

      expect(
        _container(tester).read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
      expect(remote.fetchMembersCalls, hasLength(maxParallelCircleRequests));
      expect(find.textContaining('SQLSTATE'), findsNothing);
    });
  });

  group('requests', () {
    testWidgets('15 circles: one request each, never more than 3 at once', (
      tester,
    ) async {
      remote.families
        ..clear()
        ..addAll([
          for (var i = 1; i <= 15; i++) FamilyGroup(id: '$i', name: 'C$i'),
        ]);
      var running = 0;
      var most = 0;
      remote.fetchMembersImpl = (id) async {
        running++;
        if (running > most) most = running;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        running--;
        return [_member('11', 'Bilal', mobile: '+919000000001')];
      };
      await _open(tester, ContactAction.call);

      expect(most, maxParallelCircleRequests);
      expect(remote.fetchMembersCalls.toSet(), hasLength(15));
      expect(remote.fetchMembersCalls, hasLength(15));
      expect(find.text('Son · C1 +14 more'), findsOneWidget);
    });

    testWidgets('a lost connection stops the remaining requests', (
      tester,
    ) async {
      remote.families.addAll([
        for (var i = 30; i < 40; i++) FamilyGroup(id: '$i', name: 'C$i'),
      ]);
      remote.fetchMembersImpl = (_) async => throw const NetworkException('x');
      await _open(tester, ContactAction.call);
      expect(remote.fetchMembersCalls, hasLength(maxParallelCircleRequests));
    });

    testWidgets('Call then WhatsApp shares one result for two minutes', (
      tester,
    ) async {
      await _open(tester, ContactAction.call);
      expect(remote.fetchMembersCalls, hasLength(2));

      await _back(tester);
      await _tapOpen(tester, ContactAction.whatsapp);
      expect(find.text('Bilal'), findsOneWidget);
      expect(remote.fetchMembersCalls, hasLength(2));

      await _back(tester);
      await tester.pump(familyContactsCacheDuration);
      await _tapOpen(tester, ContactAction.call);
      expect(remote.fetchMembersCalls, hasLength(4));
    });

    testWidgets('pull-to-refresh loads circles and members once more', (
      tester,
    ) async {
      await _open(tester, ContactAction.call);
      remote.membersByFamily['10'] = [_me, _member('14', 'New Person')];

      await tester.fling(find.text('Bilal'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(find.text('New Person'), findsOneWidget);
      expect(find.text('Zoya'), findsNothing);
      expect(remote.fetchCount, 2);
      expect(remote.fetchMembersCalls, hasLength(4));
    });

    testWidgets('a failed refresh keeps the list and says so', (tester) async {
      await _open(tester, ContactAction.call);
      remote.fetchMembersImpl = (_) async => throw const NetworkException('x');

      await tester.fling(find.text('Bilal'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(find.text('Bilal'), findsOneWidget);
      expect(find.textContaining('may be out of date'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets("another account never sees the previous one's people", (
      tester,
    ) async {
      await _open(tester, ContactAction.call);
      expect(find.text('Bilal'), findsOneWidget);

      final gate = Completer<List<FamilyMember>>();
      remote.fetchMembersImpl = (_) => gate.future;
      _container(
        tester,
      ).read(authSessionProvider.notifier).state = const AuthSessionState(
        status: AuthSessionStatus.authenticated,
        user: AuthUser(id: 2, mobile: '+919000000099'),
        isProfileComplete: true,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Bilal'), findsNothing);
      expect(find.byType(AppLoader), findsOneWidget);

      gate.complete([_member('21', 'Someone Else')]);
      await tester.pumpAndSettle();
      expect(find.text('Someone Else'), findsOneWidget);
    });
  });

  testWidgets('small screen with large text does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(tester, ContactAction.whatsapp);
    await tester.tap(find.text('WhatsApp').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
