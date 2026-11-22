import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/profile_setup_controller.dart';
import 'package:eyye24_app/features/auth/presentation/screens/profile_setup_screen.dart';
import 'package:eyye24_app/features/auth/presentation/widgets/auth_layout.dart';
import 'package:eyye24_app/features/profile/domain/profile_update.dart';
import 'package:eyye24_app/features/profile/presentation/providers/profile_providers.dart';

import 'test_doubles.dart';
import '../../support/subscription_test_doubles.dart';

late FakeAuthRemoteDataSource authRemote;
late FakeAuthLocalStorage local;
late FakeProfileRemoteDataSource profileRemote;
late FakeProfilePhotoPicker picker;

Widget _app() {
  final container = ProviderContainer(
    overrides: [
      // A subscribed account lands on Home (no optional plan prompt).
      ...activeSubscriptionOverrides,
      authRemoteDataSourceProvider.overrideWithValue(authRemote),
      authLocalStorageProvider.overrideWithValue(local),
      profileRemoteDataSourceProvider.overrideWithValue(profileRemote),
      profilePhotoPickerProvider.overrideWithValue(picker),
    ],
  );
  addTearDown(container.dispose);
  container
      .read(authSessionProvider.notifier)
      .setAuthenticated(user: testAuthUser, isProfileComplete: false);
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      routerConfig: GoRouter(
        initialLocation: RoutePaths.authProfileSetup,
        routes: [
          GoRoute(
            path: RoutePaths.authProfileSetup,
            builder: (context, state) => const ProfileSetupScreen(),
          ),
          GoRoute(
            path: RoutePaths.home,
            builder: (context, state) =>
                const Scaffold(body: Text('HOME STUB')),
          ),
          GoRoute(
            path: RoutePaths.authMobileNumber,
            builder: (context, state) =>
                const Scaffold(body: Text('LOGIN STUB')),
          ),
        ],
      ),
    ),
  );
}

Future<void> _pick(WidgetTester tester, String hint, String option) async {
  await tester.ensureVisible(find.text(hint));
  await tester.tap(find.text(hint));
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

Future<void> _fillValid(WidgetTester tester) async {
  await tester.enterText(find.byType(TextFormField), '  Asha Verma ');
  await _pick(tester, 'Select Age Group', 'Adult');
  await _pick(tester, 'Select Relationship', 'Mother');
}

Future<void> _tapContinue(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Continue'));
  await tester.tap(find.text('Continue'));
}

ProviderContainer _container(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(ProfileSetupScreen)),
);

void main() {
  setUp(() {
    authRemote = FakeAuthRemoteDataSource()
      ..fetchMeImpl = () async => const MeResult(
        user: testAuthUserProfiled,
        isProfileComplete: true,
      );
    local = FakeAuthLocalStorage()
      ..token = 'token'
      ..tokenType = 'Bearer';
    profileRemote = FakeProfileRemoteDataSource();
    picker = FakeProfilePhotoPicker();
  });

  testWidgets('renders all sections', (tester) async {
    await tester.pumpWidget(_app());
    expect(find.text('Create Your Profile'), findsOneWidget);
    expect(find.bySemanticsLabel('Add profile photo, optional'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.text('Full Name'), findsOneWidget);
    expect(find.text('Age Group'), findsOneWidget);
    expect(find.text('Gender  (Optional)', findRichText: true), findsOneWidget);
    expect(find.text('Relationship'), findsOneWidget);
  });

  testWidgets('dropdowns offer exactly the documented API options', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    List<String> optionsFor(String hint) => tester
        .widget<AuthSelectField>(
          find.byWidgetPredicate((w) => w is AuthSelectField && w.hint == hint),
        )
        .options;

    expect(optionsFor('Select Age Group'), ['Child', 'Teen', 'Adult', 'Senior']);
    expect(optionsFor('Select Gender'), ['Male', 'Female', 'Other']);
    expect(optionsFor('Select Relationship'), [
      for (final v in ProfileRelationship.values) v.label,
    ]);
    expect(optionsFor('Select Relationship'), hasLength(12));
  });

  // Previously Continue was disabled until the form was valid; it now stays
  // tappable so a tap can explain what's missing.
  testWidgets('Continue on an empty form shows every required-field error '
      'and makes no API call', (tester) async {
    await tester.pumpWidget(_app());
    await _tapContinue(tester);
    await tester.pumpAndSettle();
    // Hint + error share this text.
    expect(find.text('Enter your full name'), findsNWidgets(2));
    expect(find.text('Select your age group'), findsOneWidget);
    expect(find.text('Select a relationship'), findsOneWidget);
    expect(profileRemote.updateProfileCalls, isEmpty);
    expect(find.text('HOME STUB'), findsNothing);
  });

  testWidgets('whitespace-only name shows an error and is not submitted', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.enterText(find.byType(TextFormField), '   ');
    await tester.pump();
    expect(find.text('Enter your full name'), findsWidgets);
    await _pick(tester, 'Select Age Group', 'Teen');
    await _pick(tester, 'Select Relationship', 'Father');
    await _tapContinue(tester);
    await tester.pumpAndSettle();
    expect(profileRemote.updateProfileCalls, isEmpty);
  });

  testWidgets('a 101-character name is flagged, not truncated', (tester) async {
    await tester.pumpWidget(_app());
    await tester.enterText(find.byType(TextFormField), 'a' * 101);
    await tester.pump();
    expect(find.text('Name must be 100 characters or fewer'), findsOneWidget);
    expect(_container(tester).read(profileSetupProvider).name, 'a' * 101);
  });

  testWidgets('required fields are enough; gender and photo optional', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await _fillValid(tester);
    final request = _container(
      tester,
    ).read(profileSetupProvider.notifier).buildRequest()!;
    expect(request.name, 'Asha Verma');
    expect(request.gender, isNull);
    expect(request.photo, isNull);
  });

  testWidgets('valid Continue -> POST /profile -> GET /me -> Home', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await _fillValid(tester);
    await _pick(tester, 'Select Gender', 'Female');
    await _tapContinue(tester);
    await tester.pumpAndSettle();

    expect(profileRemote.updateProfileCalls.single.toFields(), {
      'name': 'Asha Verma',
      'age_group': 'adult',
      'gender': 'female',
      'relationship': 'mother',
    });
    expect(authRemote.fetchMeCallCount, 1);
    expect(find.text('HOME STUB'), findsOneWidget);
  });

  testWidgets('shows a loading Continue and blocks re-taps while saving', (
    tester,
  ) async {
    final gate = Completer<void>();
    profileRemote.updateProfileImpl = (_) => gate.future;
    await tester.pumpWidget(_app());
    await _fillValid(tester);
    await _tapContinue(tester);
    await tester.pump();

    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(button.onPressed, isNull);
    expect(find.text('HOME STUB'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(profileRemote.updateProfileCalls, hasLength(1));
    expect(find.text('HOME STUB'), findsOneWidget);
  });

  testWidgets('network failure: error shown, no false success, stays put', (
    tester,
  ) async {
    profileRemote.updateProfileImpl = (_) async =>
        throw const NetworkException('offline');
    await tester.pumpWidget(_app());
    await _fillValid(tester);
    await _tapContinue(tester);
    await tester.pumpAndSettle();

    expect(find.textContaining('Unable to connect'), findsOneWidget);
    expect(find.text('Create Your Profile'), findsOneWidget);
    expect(find.text('HOME STUB'), findsNothing);
    expect(authRemote.fetchMeCallCount, 0);
  });

  testWidgets('422 field error is shown under its field', (tester) async {
    profileRemote.updateProfileImpl = (_) async => throw const ValidationException(
      'The name has already been taken.',
      fieldErrors: {
        'name': ['The name has already been taken.'],
      },
    );
    await tester.pumpWidget(_app());
    await _fillValid(tester);
    await _tapContinue(tester);
    await tester.pumpAndSettle();

    // Once under the field, once as the request-level message.
    expect(find.text('The name has already been taken.'), findsNWidgets(2));
    expect(find.text('HOME STUB'), findsNothing);
  });

  testWidgets('401 while saving -> back to Login', (tester) async {
    profileRemote.updateProfileImpl = (_) async =>
        throw const UnauthorizedException('Unauthenticated.', statusCode: 401);
    await tester.pumpWidget(_app());
    await _fillValid(tester);
    await _tapContinue(tester);
    await tester.pumpAndSettle();

    expect(find.text('LOGIN STUB'), findsOneWidget);
    expect(local.token, isNull);
  });

  testWidgets('oversized photo is rejected with a message', (tester) async {
    picker.next = const ProfilePhotoFile(
      path: '/p/big.png',
      fileName: 'big.png',
      sizeBytes: 6 * 1024 * 1024,
    );
    await tester.pumpWidget(_app());
    await tester.tap(find.bySemanticsLabel('Add profile photo, optional'));
    await tester.pumpAndSettle();
    expect(find.text('Photo must be 5 MB or smaller'), findsOneWidget);
    expect(_container(tester).read(profileSetupProvider).photo, isNull);
  });

  testWidgets('small screen with keyboard does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
