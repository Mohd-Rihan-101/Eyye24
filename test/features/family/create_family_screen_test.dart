import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/presentation/screens/create_family_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/safe_circle_screen.dart';

import 'family_test_doubles.dart';

late FakeFamilyRemoteDataSource remote;

/// Create screen on top of the real Safe Circle list, as in the app.
Widget _app() {
  return ProviderScope(
    overrides: familyTestOverrides(remote),
    child: MaterialApp.router(
      theme: AppTheme.light,
      routerConfig: GoRouter(
        initialLocation: RoutePaths.familyCreate,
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
            path: RoutePaths.authMobileNumber,
            builder: (context, state) =>
                const Scaffold(body: Text('LOGIN STUB')),
          ),
        ],
      ),
    ),
  );
}

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(_app());
  await tester.pumpAndSettle();
}

String _nameFieldText(WidgetTester tester) =>
    tester.widget<TextFormField>(find.byType(TextFormField)).controller!.text;

void main() {
  setUp(() => remote = FakeFamilyRemoteDataSource());

  testWidgets('an empty or whitespace-only name shows a validation error '
      'and sends nothing', (tester) async {
    await _open(tester);

    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a family/group name'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '   ');
    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a family/group name'), findsOneWidget);

    expect(remote.createCalls, isEmpty);
    expect(find.text('Create Family Group'), findsOneWidget); // still here
  });

  testWidgets('only Home, Villa and Mansion can be chosen, and the chosen '
      'one is what gets sent', (tester) async {
    await _open(tester);

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Villa'), findsOneWidget);
    expect(find.text('Mansion'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'Hill House');
    await tester.tap(find.text('Mansion'));
    await tester.pump();
    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();

    expect(remote.createCalls, [(name: 'Hill House', type: GroupType.mansion)]);
  });

  testWidgets('a successful create confirms it, refreshes the list from '
      'the backend and shows the new family there', (tester) async {
    await _open(tester);
    expect(remote.fetchCount, 1);

    await tester.enterText(find.byType(TextFormField), '  Chauhan Family ');
    await tester.tap(find.text('Villa'));
    await tester.pump();
    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();

    expect(remote.createCalls, [
      (name: 'Chauhan Family', type: GroupType.villa),
    ]);
    expect(remote.fetchCount, 2);

    // Back on the Safe Circle list, showing backend data.
    expect(find.text('Safe Circle'), findsOneWidget);
    expect(find.text('Chauhan Family'), findsOneWidget);
    expect(find.text('Villa'), findsOneWidget);
    expect(find.text('1 member'), findsOneWidget);
    expect(find.text('"Chauhan Family" was created.'), findsOneWidget);
    expect(find.textContaining('locally'), findsNothing);
  });

  testWidgets('the list shows what the backend returned, not what was typed', (
    tester,
  ) async {
    remote.createFamilyImpl = (name, type) async {
      const stored = FamilyGroup(
        id: '777',
        name: 'Chauhan Family (Home)',
        typeValue: 'home',
        membersCount: 1,
      );
      remote.families.add(stored);
      return stored;
    };
    await _open(tester);

    await tester.enterText(find.byType(TextFormField), 'chauhan family');
    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();

    expect(find.text('Chauhan Family (Home)'), findsOneWidget);
    expect(find.text('chauhan family'), findsNothing);
  });

  testWidgets('repeated taps while creating send exactly one POST', (
    tester,
  ) async {
    final gate = Completer<void>();
    remote.createFamilyImpl = (name, type) async {
      await gate.future;
      return remote.addFamily(name, type);
    };
    await _open(tester);

    await tester.enterText(find.byType(TextFormField), 'My Family');
    await tester.tap(find.text('Create Group'));
    await tester.pump();

    // Loading: the label is replaced by a spinner and the button is off.
    final button = find.byType(ElevatedButton);
    expect(find.text('Create Group'), findsNothing);
    expect(tester.widget<ElevatedButton>(button).onPressed, isNull);
    await tester.tap(button, warnIfMissed: false);
    await tester.tap(button, warnIfMissed: false);
    await tester.pump();
    expect(remote.createCalls, hasLength(1));

    gate.complete();
    await tester.pumpAndSettle();

    expect(remote.createCalls, hasLength(1));
    expect(find.text('My Family'), findsOneWidget);
  });

  testWidgets('a 422 keeps the form and its values, shows the backend '
      'field error, and adds no family', (tester) async {
    remote.createFamilyImpl = (_, _) async => throw const ValidationException(
      'The name has already been taken.',
      fieldErrors: {
        'name': ['The name has already been taken.'],
      },
    );
    await _open(tester);

    await tester.enterText(find.byType(TextFormField), 'My Family');
    await tester.tap(find.text('Mansion'));
    await tester.pump();
    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();

    expect(find.text('The name has already been taken.'), findsOneWidget);
    expect(find.text('Create Family Group'), findsOneWidget);
    expect(_nameFieldText(tester), 'My Family');
    expect(find.textContaining('was created'), findsNothing);
    expect(remote.families, isEmpty);
    // The button is usable again for a corrected retry.
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNotNull,
    );

    // Editing clears the server error.
    await tester.enterText(find.byType(TextFormField), 'My Family 2');
    await tester.pump();
    expect(find.text('The name has already been taken.'), findsNothing);
  });

  testWidgets('a connection failure explains the family may exist, keeps '
      'the form, does not retry, and shows no fake family', (tester) async {
    remote.createFamilyImpl = (_, _) async =>
        throw const NetworkException('SocketException: errno = 7');
    await _open(tester);

    await tester.enterText(find.byType(TextFormField), 'My Family');
    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Unable to connect'), findsOneWidget);
    expect(find.textContaining('may still have been created'), findsOneWidget);
    expect(find.textContaining('SocketException'), findsNothing);
    expect(_nameFieldText(tester), 'My Family');
    expect(remote.createCalls, hasLength(1));
    expect(find.textContaining('was created.'), findsNothing);
  });

  testWidgets('a 429 shows the rate-limit message with the wait time', (
    tester,
  ) async {
    remote.createFamilyImpl = (_, _) async => throw const ServerException(
      'Too many requests.',
      statusCode: 429,
      retryAfterSeconds: 30,
    );
    await _open(tester);

    await tester.enterText(find.byType(TextFormField), 'My Family');
    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();

    expect(
      find.text('Too many requests. Try again in 30 seconds.'),
      findsOneWidget,
    );
    expect(_nameFieldText(tester), 'My Family');
  });

  testWidgets('a 401 sends the user back to Login', (tester) async {
    remote.createFamilyImpl = (_, _) async =>
        throw const UnauthorizedException('Unauthenticated.', statusCode: 401);
    await _open(tester);

    await tester.enterText(find.byType(TextFormField), 'My Family');
    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();

    expect(find.text('LOGIN STUB'), findsOneWidget);
    expect(
      find.text('Your session has expired. Please log in again.'),
      findsOneWidget,
    );
  });

  testWidgets('POST succeeds but the refresh fails: creation is still '
      'confirmed, the list warns, and refreshing shows the family once', (
    tester,
  ) async {
    await _open(tester);
    remote.fetchFamiliesImpl = () async =>
        throw const NetworkException('Unable to reach the server.');

    await tester.enterText(find.byType(TextFormField), 'My Family');
    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();

    // Not reported as a failed creation.
    expect(find.textContaining('Could not create'), findsNothing);
    expect(find.text('Safe Circle'), findsOneWidget);
    expect(find.text('My Family'), findsOneWidget);
    expect(
      find.textContaining('your family list could not be refreshed'),
      findsWidgets,
    );
    expect(find.text('Refresh list'), findsOneWidget);

    remote.fetchFamiliesImpl = null;
    await tester.tap(find.text('Refresh list'));
    await tester.pumpAndSettle();

    expect(find.text('Refresh list'), findsNothing);
    expect(find.text('My Family'), findsOneWidget); // once — no duplicate
    expect(remote.createCalls, hasLength(1));
  });
}
