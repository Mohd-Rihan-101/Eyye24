import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/presentation/screens/safe_circle_screen.dart';

import 'family_test_doubles.dart';

Widget _wrap(FakeFamilyRemoteDataSource remote) {
  return ProviderScope(
    overrides: familyTestOverrides(remote),
    child: MaterialApp(theme: AppTheme.light, home: const SafeCircleScreen()),
  );
}

void main() {
  testWidgets('shows loading placeholders — no cards, count, empty state or '
      'create action — until the backend answers', (tester) async {
    final gate = Completer<List<FamilyGroup>>();
    final remote = FakeFamilyRemoteDataSource()
      ..fetchFamiliesImpl = () => gate.future;
    await tester.pumpWidget(_wrap(remote));
    await tester.pump();

    expect(find.bySemanticsLabel('Loading your families'), findsOneWidget);
    expect(find.text('Safe Circle'), findsOneWidget);
    expect(find.text('No Safe Circle yet'), findsNothing);
    expect(find.textContaining('member'), findsNothing);
    expect(find.textContaining('family group'), findsNothing);
    expect(find.text('Create Family Group'), findsNothing);

    gate.complete(const [
      FamilyGroup(id: '12', name: 'The Smiths', typeValue: 'home'),
    ]);
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Loading your families'), findsNothing);
    expect(find.text('The Smiths'), findsOneWidget);
  });

  testWidgets('the header count comes from the loaded list and follows it', (
    tester,
  ) async {
    final remote = FakeFamilyRemoteDataSource(const [
      FamilyGroup(id: '12', name: 'The Smiths', typeValue: 'home'),
    ]);
    await tester.pumpWidget(_wrap(remote));
    await tester.pumpAndSettle();

    expect(find.text('Your family, connected and protected.'), findsOneWidget);
    expect(find.text('1 family group'), findsOneWidget);

    remote.families.addAll(const [
      FamilyGroup(id: '13', name: 'Beach House', typeValue: 'villa'),
      FamilyGroup(id: '14', name: 'Beach House', typeValue: 'mansion'),
    ]);
    await tester.fling(find.text('The Smiths'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(find.text('3 family groups'), findsOneWidget);
    expect(find.text('1 family group'), findsNothing);
  });

  testWidgets('with a long list, the create action stays on screen without '
      'scrolling and opens nothing by itself', (tester) async {
    final remote = FakeFamilyRemoteDataSource([
      // CHANGED 2026-12-20 (one circle per user): Create is offered only
      // when `is_owner` says the user owns none, so the data says so.
      for (var id = 1; id <= 9; id++)
        FamilyGroup(
          id: '$id',
          name: 'Test Family',
          typeValue: 'home',
          isOwner: false,
        ),
    ]);
    await tester.pumpWidget(_wrap(remote));
    await tester.pumpAndSettle();

    expect(find.text('9 family groups'), findsOneWidget);
    // Pinned: hittable straight away, though the list runs off-screen.
    expect(find.text('Create Family Group').hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('9')).hitTestable(), findsNothing);
    expect(remote.createCalls, isEmpty);
  });

  for (final (label, size, scale) in const [
    ('a small screen', Size(320, 480), 1.0),
    ('large accessibility text', Size(360, 640), 2.0),
  ]) {
    testWidgets('long names, unknown types and big counts do not overflow '
        'on $label', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const longName =
          'The Extraordinarily Long Chauhan-Verma-Rihan Extended Family '
          'Of Greater Lucknow And Surrounding Districts';
      final remote = FakeFamilyRemoteDataSource(const [
        FamilyGroup(
          id: '1',
          name: longName,
          typeValue: 'a-very-long-unknown-family-type-value',
          membersCount: 123456,
          // CHANGED 2026-12-20 (one circle per user): not an owner, so
          // Create is offered.
          isOwner: false,
        ),
        FamilyGroup(
          id: '2',
          name: 'Supercalifragilisticexpialidocious',
          isOwner: false,
        ),
      ]);
      await tester.pumpWidget(_wrap(remote));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('2')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Create Family Group'), findsOneWidget);
    });
  }

  testWidgets('loading, empty and error states fit a small screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final gate = Completer<List<FamilyGroup>>();
    final remote = FakeFamilyRemoteDataSource()
      ..fetchFamiliesImpl = () => gate.future;
    await tester.pumpWidget(_wrap(remote));
    await tester.pump();
    expect(tester.takeException(), isNull);

    gate.completeError(const NetworkException('Unable to reach the server.'));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);

    remote.fetchFamiliesImpl = null;
    // The whole error card is reachable by scrolling.
    await tester.ensureVisible(find.text('Retry'));
    await tester.pump();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No Safe Circle yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty backend list shows the empty state with a create '
      'action and no fake group data', (tester) async {
    final remote = FakeFamilyRemoteDataSource();
    await tester.pumpWidget(_wrap(remote));
    await tester.pumpAndSettle();

    expect(remote.fetchCount, 1);
    expect(find.text('No Safe Circle yet'), findsOneWidget);
    expect(find.text('Create Family Group'), findsOneWidget);
    // No fabricated group/member text anywhere.
    expect(find.textContaining('member'), findsNothing);
  });

  testWidgets('renders every family from GET /families with its own name, '
      'count and type', (tester) async {
    final remote = FakeFamilyRemoteDataSource(const [
      FamilyGroup(
        id: '12',
        name: 'The Smiths',
        typeValue: 'home',
        membersCount: 1,
        isOwner: true,
      ),
      FamilyGroup(
        id: '13',
        name: 'Beach House',
        typeValue: 'villa',
        membersCount: 4,
        isOwner: false,
      ),
      // Unknown type and no count: shown as sent / omitted, not guessed.
      FamilyGroup(id: '14', name: 'Old Fort', typeValue: 'castle'),
    ]);
    await tester.pumpWidget(_wrap(remote));
    await tester.pumpAndSettle();

    expect(find.text('The Smiths'), findsOneWidget);
    expect(find.text('Beach House'), findsOneWidget);
    expect(find.text('Old Fort'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Villa'), findsOneWidget);
    expect(find.text('castle'), findsOneWidget);
    expect(find.text('1 member'), findsOneWidget);
    expect(find.text('4 members'), findsOneWidget);
    expect(find.textContaining('member'), findsNWidgets(2));
    expect(find.text('No Safe Circle yet'), findsNothing);
  });

  testWidgets('a long backend list is shown in full, including families '
      'that share a name — reachable by scrolling on a normal screen', (
    tester,
  ) async {
    final remote = FakeFamilyRemoteDataSource([
      const FamilyGroup(
        id: '12',
        name: 'Chauhan Family',
        typeValue: 'home',
        ownerId: '11',
        isOwner: false,
      ),
      // CHANGED 2026-12-20 (one circle per user): explicit `is_owner`, so
      // the Create action (not the one-circle notice) ends the list.
      const FamilyGroup(id: '10', name: 'Rihan Family Updated', isOwner: false),
      for (final id in const ['9', '8', '7', '4', '3', '2', '1'])
        FamilyGroup(
          id: id,
          name: 'Test Family',
          typeValue: 'home',
          isOwner: false,
        ),
    ]);
    await tester.pumpWidget(_wrap(remote));
    await tester.pumpAndSettle();

    // Every family, in backend order, each exactly once.
    for (final family in remote.families) {
      final card = find.byKey(ValueKey(family.id));
      await tester.scrollUntilVisible(
        card,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text(family.name)),
        findsOneWidget,
      );
    }
    // The create action sits after the last card.
    await tester.scrollUntilVisible(
      find.text('Create Family Group'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Create Family Group'), findsOneWidget);
  });

  testWidgets('a failed load shows an error with Retry — not the empty '
      'state — and Retry recovers', (tester) async {
    final remote = FakeFamilyRemoteDataSource()
      ..fetchFamiliesImpl = () async =>
          throw const NetworkException('Unable to reach the server.');
    await tester.pumpWidget(_wrap(remote));
    await tester.pumpAndSettle();

    expect(find.textContaining('Unable to connect'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('No Safe Circle yet'), findsNothing);
    expect(find.text('Create Family Group'), findsNothing);

    remote
      ..fetchFamiliesImpl = null
      ..families.add(
        const FamilyGroup(id: '12', name: 'The Smiths', typeValue: 'home'),
      );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('The Smiths'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('a server error page is an error state, not an empty list', (
    tester,
  ) async {
    final remote = FakeFamilyRemoteDataSource()
      ..fetchFamiliesImpl = () async =>
          throw const ServerException('Server Error', statusCode: 500);
    await tester.pumpWidget(_wrap(remote));
    await tester.pumpAndSettle();

    expect(find.textContaining('server is having trouble'), findsOneWidget);
    expect(find.text('Server Error'), findsNothing);
    expect(find.text('No Safe Circle yet'), findsNothing);
  });

  testWidgets('pull-to-refresh re-fetches; a failed refresh keeps the list '
      'and warns, and "Refresh list" recovers', (tester) async {
    final remote = FakeFamilyRemoteDataSource(const [
      FamilyGroup(id: '12', name: 'The Smiths', typeValue: 'home'),
    ]);
    await tester.pumpWidget(_wrap(remote));
    await tester.pumpAndSettle();
    expect(remote.fetchCount, 1);

    remote.fetchFamiliesImpl = () async =>
        throw const RequestTimeoutException('The request timed out.');
    await tester.fling(find.text('The Smiths'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(remote.fetchCount, 2);
    expect(find.text('The Smiths'), findsOneWidget);
    expect(find.textContaining('timed out'), findsOneWidget);

    remote
      ..fetchFamiliesImpl = null
      ..families.add(
        const FamilyGroup(id: '13', name: 'Beach House', typeValue: 'villa'),
      );
    await tester.tap(find.text('Refresh list'));
    await tester.pumpAndSettle();

    expect(find.textContaining('timed out'), findsNothing);
    expect(find.text('The Smiths'), findsOneWidget);
    expect(find.text('Beach House'), findsOneWidget);
  });
}
