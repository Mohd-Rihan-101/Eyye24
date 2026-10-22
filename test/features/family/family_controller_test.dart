import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_controller.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_state.dart';

import '../auth/test_doubles.dart';
import 'family_test_doubles.dart';

const _smiths = FamilyGroup(
  id: '12',
  name: 'The Smiths',
  typeValue: 'home',
  membersCount: 3,
);

late FakeFamilyRemoteDataSource remote;
late FakeAuthLocalStorage local;

ProviderContainer _container({bool authenticated = true}) {
  final container = ProviderContainer(
    overrides: familyTestOverrides(
      remote,
      local: local,
      authenticated: authenticated,
    ),
  );
  addTearDown(container.dispose);
  return container;
}

/// A container whose initial family list has finished loading.
Future<ProviderContainer> _loaded() async {
  final container = _container();
  await container.read(familyProvider.notifier).loadFamilies();
  return container;
}

void main() {
  setUp(() {
    remote = FakeFamilyRemoteDataSource();
    local = FakeAuthLocalStorage()..token = 'stored-token';
  });

  group('FamilyController list', () {
    test('does not call the API without a signed-in user', () async {
      final container = _container(authenticated: false);

      expect(
        container.read(familyProvider).listStatus,
        FamilyListStatus.initial,
      );
      await pumpEventQueue();

      expect(remote.fetchCount, 0);
      expect(container.read(familyProvider).groups, isEmpty);
    });

    test('loads the signed-in user\'s families from GET /families', () async {
      remote.families.add(_smiths);
      final container = _container();

      // Loading first — never an empty or fake list before data arrives.
      final initial = container.read(familyProvider);
      expect(initial.listStatus, FamilyListStatus.loading);
      expect(initial.isListLoading, isTrue);
      expect(initial.groups, isEmpty);

      await pumpEventQueue();

      final state = container.read(familyProvider);
      expect(remote.fetchCount, 1);
      expect(state.listStatus, FamilyListStatus.loaded);
      expect(state.groups.single.id, '12');
      expect(state.groups.single.name, 'The Smiths');
      expect(state.primaryGroup!.membersCount, 3);
    });

    test('an empty backend list is "loaded and empty", not an error', () async {
      final container = await _loaded();

      final state = container.read(familyProvider);
      expect(state.listStatus, FamilyListStatus.loaded);
      expect(state.groups, isEmpty);
      expect(state.listError, isNull);
    });

    test('a failed load is an error state, not an empty list; '
        'retrying recovers without a restart', () async {
      remote.fetchFamiliesImpl = () async =>
          throw const NetworkException('Unable to reach the server.');
      final container = await _loaded();

      var state = container.read(familyProvider);
      expect(state.listStatus, FamilyListStatus.error);
      expect(state.listError, contains('Unable to connect'));
      expect(state.isListLoading, isFalse);

      remote
        ..fetchFamiliesImpl = null
        ..families.add(_smiths);
      await container.read(familyProvider.notifier).loadFamilies();

      state = container.read(familyProvider);
      expect(state.listStatus, FamilyListStatus.loaded);
      expect(state.listError, isNull);
      expect(state.groups.single.name, 'The Smiths');
    });

    test('an unexpected response format is an error state', () async {
      remote.fetchFamiliesImpl = () async => throw const ServerException(
        'The server returned an unexpected response.',
      );
      final container = await _loaded();

      final state = container.read(familyProvider);
      expect(state.listStatus, FamilyListStatus.error);
      expect(state.listError, 'The server returned an unexpected response.');
    });

    test('simultaneous loads share a single GET', () async {
      final gate = Completer<List<FamilyGroup>>();
      remote.fetchFamiliesImpl = () => gate.future;
      final container = _container();
      final controller = container.read(familyProvider.notifier);

      final loads = [
        controller.loadFamilies(),
        controller.loadFamilies(),
        controller.loadFamilies(),
      ];
      await pumpEventQueue();
      expect(remote.fetchCount, 1);

      gate.complete([_smiths]);
      await Future.wait(loads);
      expect(remote.fetchCount, 1);
      expect(container.read(familyProvider).groups.single.id, '12');
    });

    test('a failed refresh keeps the loaded list and warns', () async {
      remote.families.add(_smiths);
      final container = await _loaded();

      remote.fetchFamiliesImpl = () async =>
          throw const RequestTimeoutException('The request timed out.');
      await container.read(familyProvider.notifier).loadFamilies();

      final state = container.read(familyProvider);
      expect(state.listStatus, FamilyListStatus.loaded);
      expect(state.groups.single.name, 'The Smiths');
      expect(state.refreshWarning, contains('timed out'));
      expect(state.isRefreshing, isFalse);
    });

    test(
      '401 on the list clears the session via the existing handler',
      () async {
        remote.fetchFamiliesImpl = () async =>
            throw const UnauthorizedException(
              'Unauthenticated.',
              statusCode: 401,
            );
        final container = await _loaded();

        expect(
          container.read(authSessionProvider).status,
          AuthSessionStatus.unauthenticated,
        );
        expect(local.token, isNull);
        // No user any more: back to "nothing requested", no stale families.
        expect(
          container.read(familyProvider).listStatus,
          FamilyListStatus.initial,
        );
      },
    );

    test('403 on the list keeps the session and shows the message', () async {
      remote.fetchFamiliesImpl = () async => throw const UnauthorizedException(
        'Account blocked.',
        statusCode: 403,
      );
      final container = await _loaded();

      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.authenticated,
      );
      expect(container.read(familyProvider).listError, 'Account blocked.');
    });

    test('the list is dropped when the user signs out', () async {
      remote.families.add(_smiths);
      final container = await _loaded();
      expect(container.read(familyProvider).hasGroup, isTrue);

      await container.read(authSessionProvider.notifier).logout();

      final state = container.read(familyProvider);
      expect(state.groups, isEmpty);
      expect(state.listStatus, FamilyListStatus.initial);
    });
  });

  group('FamilyController.createGroup', () {
    test(
      'rejects an empty or whitespace-only name without calling the API',
      () async {
        final container = await _loaded();
        final controller = container.read(familyProvider.notifier);

        for (final name in ['', '   ']) {
          final result = await controller.createGroup(
            name: name,
            type: GroupType.home,
          );
          expect(result.outcome, CreateFamilyOutcome.invalid);
          expect(result.family, isNull);
        }

        expect(remote.createCalls, isEmpty);
        final state = container.read(familyProvider);
        expect(state.createFieldErrors['name'], isNotNull);
        expect(state.hasGroup, isFalse);
      },
    );

    test('a missing type cannot be submitted', () async {
      final container = await _loaded();

      final result = await container
          .read(familyProvider.notifier)
          .createGroup(name: 'My Family', type: null);

      expect(result.outcome, CreateFamilyOutcome.invalid);
      expect(remote.createCalls, isEmpty);
      expect(
        container.read(familyProvider).createFieldErrors['type'],
        isNotNull,
      );
    });

    test('POSTs the trimmed name and type once, then refreshes the list '
        'and shows the backend-returned family', () async {
      final container = await _loaded();
      expect(remote.fetchCount, 1);

      final result = await container
          .read(familyProvider.notifier)
          .createGroup(name: '  My Family  ', type: GroupType.villa);

      expect(result.outcome, CreateFamilyOutcome.created);
      expect(remote.createCalls, [(name: 'My Family', type: GroupType.villa)]);
      // The list was re-fetched after the create.
      expect(remote.fetchCount, 2);

      final state = container.read(familyProvider);
      expect(state.isCreatingGroup, isFalse);
      expect(state.refreshWarning, isNull);
      expect(state.groups, hasLength(1));
      // Backend id, never a locally generated one.
      expect(state.groups.single.id, result.family!.id);
      expect(state.groups.single.id, '101');
      expect(state.groups.single.name, 'My Family');
      expect(state.groups.single.type, GroupType.villa);
    });

    test(
      'a second create while one is in flight is ignored — one POST',
      () async {
        final container = await _loaded();
        final controller = container.read(familyProvider.notifier);
        final gate = Completer<void>();
        remote.createFamilyImpl = (name, type) async {
          await gate.future;
          return remote.addFamily(name, type);
        };

        final first = controller.createGroup(name: 'One', type: GroupType.home);
        expect(container.read(familyProvider).isCreatingGroup, isTrue);
        final second = await controller.createGroup(
          name: 'One',
          type: GroupType.home,
        );
        expect(second.outcome, CreateFamilyOutcome.busy);

        gate.complete();
        expect((await first).outcome, CreateFamilyOutcome.created);
        expect(remote.createCalls, hasLength(1));
        expect(container.read(familyProvider).groups, hasLength(1));
      },
    );

    test('waits for a GET already in flight, then fetches again', () async {
      final container = _container();
      final controller = container.read(familyProvider.notifier);
      final staleGet = Completer<List<FamilyGroup>>();
      remote.fetchFamiliesImpl = () => staleGet.future;
      final pendingLoad = controller.loadFamilies();

      final creating = controller.createGroup(
        name: 'New',
        type: GroupType.home,
      );
      await pumpEventQueue();
      expect(remote.createCalls, hasLength(1));

      // The GET that started before the POST returns a list without it.
      remote.fetchFamiliesImpl = null;
      staleGet.complete(const []);
      await pendingLoad;
      final result = await creating;

      expect(result.outcome, CreateFamilyOutcome.created);
      expect(remote.fetchCount, 2);
      expect(container.read(familyProvider).groups.single.name, 'New');
    });

    test('401 clears the session via the existing handler', () async {
      final container = await _loaded();
      remote.createFamilyImpl = (_, _) async =>
          throw const UnauthorizedException(
            'Unauthenticated.',
            statusCode: 401,
          );

      final result = await container
          .read(familyProvider.notifier)
          .createGroup(name: 'My Family', type: GroupType.home);

      expect(result.outcome, CreateFamilyOutcome.sessionExpired);
      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
      expect(local.token, isNull);
      expect(container.read(familyProvider).groups, isEmpty);
    });

    test('422 surfaces the backend field errors and inserts nothing', () async {
      final container = await _loaded();
      remote.createFamilyImpl = (_, _) async => throw const ValidationException(
        'The name has already been taken.',
        fieldErrors: {
          'name': ['The name has already been taken.'],
        },
      );

      final result = await container
          .read(familyProvider.notifier)
          .createGroup(name: 'My Family', type: GroupType.home);

      expect(result.outcome, CreateFamilyOutcome.failed);
      final state = container.read(familyProvider);
      expect(
        state.createFieldErrors['name'],
        'The name has already been taken.',
      );
      expect(state.isCreatingGroup, isFalse);
      expect(state.groups, isEmpty);
      // No refresh was triggered by a failed create.
      expect(remote.fetchCount, 1);
    });

    test('422 without field errors shows the backend message', () async {
      final container = await _loaded();
      remote.createFamilyImpl = (_, _) async =>
          throw const ValidationException('The given data was invalid.');

      await container
          .read(familyProvider.notifier)
          .createGroup(name: 'My Family', type: GroupType.home);

      expect(
        container.read(familyProvider).createGroupError,
        'The given data was invalid.',
      );
    });

    test('403 and 409 show the backend message as-is', () async {
      final container = await _loaded();
      final controller = container.read(familyProvider.notifier);

      remote.createFamilyImpl = (_, _) async =>
          throw const UnauthorizedException('Not allowed.', statusCode: 403);
      await controller.createGroup(name: 'My Family', type: GroupType.home);
      expect(container.read(familyProvider).createGroupError, 'Not allowed.');

      remote.createFamilyImpl = (_, _) async => throw const ServerException(
        'You already own a family.',
        statusCode: 409,
      );
      await controller.createGroup(name: 'My Family', type: GroupType.home);
      expect(
        container.read(familyProvider).createGroupError,
        'You already own a family.',
      );
      expect(container.read(familyProvider).groups, isEmpty);
    });

    test('429 shows the limit message with the server wait time', () async {
      final container = await _loaded();
      remote.createFamilyImpl = (_, _) async => throw const ServerException(
        'Too many requests.',
        statusCode: 429,
        retryAfterSeconds: 30,
      );

      final result = await container
          .read(familyProvider.notifier)
          .createGroup(name: 'My Family', type: GroupType.home);

      expect(result.outcome, CreateFamilyOutcome.failed);
      expect(
        container.read(familyProvider).createGroupError,
        'Too many requests. Try again in 30 seconds.',
      );
    });

    for (final (label, error) in <(String, AppException)>[
      ('a 500', const ServerException('Server Error', statusCode: 500)),
      ('a connection failure', const NetworkException('No route to host')),
      ('a timeout', const RequestTimeoutException('The request timed out.')),
      (
        'an unreadable response',
        const ServerException('The server returned an unexpected response.'),
      ),
    ]) {
      test('$label fails once, with no retry, no fake family, and a '
          '"check before retrying" caution', () async {
        final container = await _loaded();
        remote.createFamilyImpl = (_, _) async => throw error;

        final result = await container
            .read(familyProvider.notifier)
            .createGroup(name: 'My Family', type: GroupType.home);

        expect(result.outcome, CreateFamilyOutcome.failed);
        expect(result.family, isNull);
        expect(remote.createCalls, hasLength(1));
        final state = container.read(familyProvider);
        expect(state.isCreatingGroup, isFalse);
        expect(state.groups, isEmpty);
        expect(state.createGroupError, contains('may still have been created'));
        // Internals stay out of the message.
        expect(state.createGroupError, isNot(contains('No route to host')));
        expect(state.createGroupError, isNot(contains('Server Error')));
      });
    }

    test('errors are cleared when the form is edited', () async {
      final container = await _loaded();
      final controller = container.read(familyProvider.notifier);
      await controller.createGroup(name: '', type: GroupType.home);
      expect(container.read(familyProvider).createFieldErrors, isNotEmpty);

      controller.clearCreateErrors();

      expect(container.read(familyProvider).createFieldErrors, isEmpty);
      expect(container.read(familyProvider).createGroupError, isNull);
    });

    test('POST succeeds but the refresh GET fails: creation is still '
        'reported, the family is kept once, and a later refresh fixes the '
        'list without duplicating it', () async {
      remote.families.add(_smiths);
      final container = await _loaded();
      remote.fetchFamiliesImpl = () async =>
          throw const NetworkException('Unable to reach the server.');

      final result = await container
          .read(familyProvider.notifier)
          .createGroup(name: 'New Family', type: GroupType.mansion);

      expect(result.outcome, CreateFamilyOutcome.createdRefreshFailed);
      expect(result.isCreated, isTrue);
      var state = container.read(familyProvider);
      expect(state.createGroupError, isNull);
      expect(state.isCreatingGroup, isFalse);
      expect(state.listStatus, FamilyListStatus.loaded);
      expect(state.groups.map((g) => g.name), ['The Smiths', 'New Family']);
      expect(state.refreshWarning, contains('could not be refreshed'));
      expect(remote.createCalls, hasLength(1));

      // Retrying the refresh (not the POST) recovers.
      remote.fetchFamiliesImpl = null;
      await container.read(familyProvider.notifier).loadFamilies();

      state = container.read(familyProvider);
      expect(state.refreshWarning, isNull);
      expect(state.groups.map((g) => g.name), ['The Smiths', 'New Family']);
      expect(remote.createCalls, hasLength(1));
    });

    test('POST succeeds, first-ever list load had failed, refresh fails '
        'too: only the confirmed family is shown, with a warning', () async {
      remote.fetchFamiliesImpl = () async =>
          throw const NetworkException('Unable to reach the server.');
      final container = await _loaded();
      expect(container.read(familyProvider).listStatus, FamilyListStatus.error);

      final result = await container
          .read(familyProvider.notifier)
          .createGroup(name: 'New Family', type: GroupType.home);

      expect(result.outcome, CreateFamilyOutcome.createdRefreshFailed);
      final state = container.read(familyProvider);
      expect(state.groups.single.id, result.family!.id);
      expect(state.refreshWarning, isNotNull);
    });

    test('refresh succeeds but does not contain the new family: nothing is '
        'injected into the backend list', () async {
      final container = await _loaded();
      remote.createFamilyImpl = (name, type) async =>
          const FamilyGroup(id: '900', name: 'Ghost', typeValue: 'home');

      final result = await container
          .read(familyProvider.notifier)
          .createGroup(name: 'Ghost', type: GroupType.home);

      expect(result.outcome, CreateFamilyOutcome.createdRefreshFailed);
      final state = container.read(familyProvider);
      expect(state.groups, isEmpty);
      expect(state.refreshWarning, contains('not in your family list yet'));
    });
  });
}
