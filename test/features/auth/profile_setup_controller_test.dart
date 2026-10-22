import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/auth/presentation/providers/profile_setup_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/profile_setup_state.dart';
import 'package:eyye24_app/features/profile/domain/profile_update.dart';
import 'package:eyye24_app/features/profile/presentation/providers/profile_providers.dart';

import 'test_doubles.dart';

class _Harness {
  _Harness({AuthUser user = testAuthUser}) {
    authRemote.fetchMeImpl = () async =>
        const MeResult(user: testAuthUserProfiled, isProfileComplete: true);
    container = ProviderContainer(
      overrides: [
        authRemoteDataSourceProvider.overrideWithValue(authRemote),
        authLocalStorageProvider.overrideWithValue(local),
        profileRemoteDataSourceProvider.overrideWithValue(profileRemote),
        profilePhotoPickerProvider.overrideWithValue(picker),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(authSessionProvider.notifier)
        .setAuthenticated(user: user, isProfileComplete: false);
    // Keep the auto-disposed controller alive for the whole test.
    container.listen(profileSetupProvider, (_, _) {}, fireImmediately: true);
  }

  final authRemote = FakeAuthRemoteDataSource();
  final local = FakeAuthLocalStorage()
    ..token = 'token'
    ..tokenType = 'Bearer';
  final profileRemote = FakeProfileRemoteDataSource();
  final picker = FakeProfilePhotoPicker();
  late final ProviderContainer container;

  ProfileSetupController get controller =>
      container.read(profileSetupProvider.notifier);
  ProfileSetupState get state => container.read(profileSetupProvider);
  AuthSessionState get session => container.read(authSessionProvider);

  void fillValid({String name = 'Asha Verma'}) {
    controller
      ..updateName(name)
      ..selectAgeGroup(ProfileAgeGroup.adult)
      ..selectRelationship(ProfileRelationship.mother);
  }
}

void main() {
  group('local validation: no API call when invalid', () {
    test('empty form -> invalid, errors on every required field', () async {
      final h = _Harness();
      expect(await h.controller.submit(), ProfileSubmitOutcome.invalid);
      expect(h.profileRemote.updateProfileCalls, isEmpty);
      expect(h.state.nameError, 'Enter your full name');
      expect(h.state.ageGroupError, 'Select your age group');
      expect(h.state.relationshipError, 'Select a relationship');
    });

    test('name shorter than 2 characters', () async {
      final h = _Harness()..fillValid(name: ' A ');
      expect(await h.controller.submit(), ProfileSubmitOutcome.invalid);
      expect(h.profileRemote.updateProfileCalls, isEmpty);
      expect(h.state.nameError, contains('at least 2'));
    });

    test('name longer than 100 characters', () async {
      final h = _Harness()..fillValid(name: 'a' * 101);
      expect(await h.controller.submit(), ProfileSubmitOutcome.invalid);
      expect(h.profileRemote.updateProfileCalls, isEmpty);
      expect(h.state.nameError, contains('100'));
    });

    test('missing age group', () async {
      final h = _Harness();
      h.controller
        ..updateName('Asha')
        ..selectRelationship(ProfileRelationship.mother);
      expect(await h.controller.submit(), ProfileSubmitOutcome.invalid);
      expect(h.profileRemote.updateProfileCalls, isEmpty);
      expect(h.state.ageGroupError, isNotNull);
    });

    test('missing relationship', () async {
      final h = _Harness();
      h.controller
        ..updateName('Asha')
        ..selectAgeGroup(ProfileAgeGroup.adult);
      expect(await h.controller.submit(), ProfileSubmitOutcome.invalid);
      expect(h.profileRemote.updateProfileCalls, isEmpty);
      expect(h.state.relationshipError, isNotNull);
    });
  });

  group('photo selection', () {
    test('valid photo is kept and sent with the request', () async {
      final h = _Harness()..fillValid();
      h.picker.next = const ProfilePhotoFile(
        path: '/p/me.webp',
        fileName: 'me.webp',
        sizeBytes: 2048,
      );
      await h.controller.pickPhoto();
      expect(h.state.photoPath, '/p/me.webp');

      await h.controller.submit();
      expect(h.profileRemote.updateProfileCalls.single.photo?.fileName, 'me.webp');
    });

    test('unsupported type rejected locally and not uploaded', () async {
      final h = _Harness()..fillValid();
      h.picker.next = const ProfilePhotoFile(
        path: '/p/me.heic',
        fileName: 'me.heic',
        sizeBytes: 2048,
      );
      await h.controller.pickPhoto();
      expect(h.state.photo, isNull);
      expect(h.state.displayedPhotoError, contains('JPG, PNG or WEBP'));

      await h.controller.submit();
      expect(h.profileRemote.updateProfileCalls.single.photo, isNull);
    });

    test('file over 5 MB rejected locally', () async {
      final h = _Harness();
      h.picker.next = const ProfilePhotoFile(
        path: '/p/big.jpg',
        fileName: 'big.jpg',
        sizeBytes: 5 * 1024 * 1024 + 1,
      );
      await h.controller.pickPhoto();
      expect(h.state.photo, isNull);
      expect(h.state.displayedPhotoError, contains('5 MB'));
    });

    test('cancelled pick changes nothing', () async {
      final h = _Harness();
      await h.controller.pickPhoto();
      expect(h.state.photo, isNull);
      expect(h.state.displayedPhotoError, isNull);
    });
  });

  group('successful save', () {
    test('trims name, sends exact enums, gender/photo omitted, then GET /me '
        'refreshes the session', () async {
      final h = _Harness()..fillValid(name: '  Asha Verma  ');

      expect(await h.controller.submit(), ProfileSubmitOutcome.success);

      final sent = h.profileRemote.updateProfileCalls.single;
      expect(sent.toFields(), {
        'name': 'Asha Verma',
        'age_group': 'adult',
        'relationship': 'mother',
      });
      expect(sent.photo, isNull);
      expect(h.authRemote.fetchMeCallCount, 1);
      expect(h.session.isProfileComplete, isTrue);
      expect(h.session.user?.name, 'Asha Verma');
      expect(h.session.user?.ageGroup, 'adult');
      expect(h.session.user?.relationship, 'mother');
    });

    test('/me only runs after POST /profile succeeds', () async {
      final h = _Harness()..fillValid();
      final gate = Completer<void>();
      h.profileRemote.updateProfileImpl = (_) => gate.future;

      final pending = h.controller.submit();
      await Future<void>.delayed(Duration.zero);
      expect(h.state.isSubmitting, isTrue);
      expect(h.authRemote.fetchMeCallCount, 0);
      expect(h.session.isProfileComplete, isFalse);

      gate.complete();
      expect(await pending, ProfileSubmitOutcome.success);
      expect(h.authRemote.fetchMeCallCount, 1);
    });

    test('duplicate taps while submitting send one request', () async {
      final h = _Harness()..fillValid();
      final gate = Completer<void>();
      h.profileRemote.updateProfileImpl = (_) => gate.future;

      final first = h.controller.submit();
      expect(await h.controller.submit(), ProfileSubmitOutcome.busy);
      gate.complete();
      await first;
      expect(h.profileRemote.updateProfileCalls, hasLength(1));
    });

    test('never fakes completion: /me says incomplete -> failed', () async {
      final h = _Harness()..fillValid();
      h.authRemote.fetchMeImpl = () async =>
          const MeResult(user: testAuthUser, isProfileComplete: false);

      expect(await h.controller.submit(), ProfileSubmitOutcome.failed);
      expect(h.session.isProfileComplete, isFalse);
      expect(h.state.submitError, contains('not marked complete'));
      expect(h.state.isSubmitting, isFalse);
    });

    test('/me fails after a successful save -> failed, not success', () async {
      final h = _Harness()..fillValid();
      h.authRemote.fetchMeImpl = () async =>
          throw const NetworkException('offline');

      expect(await h.controller.submit(), ProfileSubmitOutcome.failed);
      expect(h.session.isProfileComplete, isFalse);
      expect(h.state.submitError, contains('Unable to connect'));
    });
  });

  group('POST /profile errors', () {
    Future<_Harness> failWith(Object error) async {
      final h = _Harness()..fillValid();
      h.profileRemote.updateProfileImpl = (_) async => throw error;
      final outcome = await h.controller.submit();
      if (error is! UnauthorizedException || error.statusCode != 401) {
        expect(outcome, ProfileSubmitOutcome.failed);
        expect(h.state.isSubmitting, isFalse);
      }
      expect(h.authRemote.fetchMeCallCount, 0);
      return h;
    }

    test('401 -> existing session is cleared, outcome sessionExpired', () async {
      final h = _Harness()..fillValid();
      h.profileRemote.updateProfileImpl = (_) async =>
          throw const UnauthorizedException('Unauthenticated.', statusCode: 401);

      expect(await h.controller.submit(), ProfileSubmitOutcome.sessionExpired);
      expect(h.session.status, AuthSessionStatus.unauthenticated);
      expect(h.local.token, isNull);
    });

    test('403 -> backend message shown, session kept', () async {
      final h = await failWith(
        const UnauthorizedException('Your account is suspended.', statusCode: 403),
      );
      expect(h.state.submitError, 'Your account is suspended.');
      expect(h.session.status, AuthSessionStatus.authenticated);
      expect(h.local.token, 'token');
    });

    test('422 -> backend message plus field-level errors', () async {
      final h = await failWith(
        const ValidationException(
          'The relationship field is invalid.',
          fieldErrors: {
            'relationship': ['The selected relationship is invalid.'],
          },
        ),
      );
      expect(h.state.submitError, 'The relationship field is invalid.');
      expect(h.state.relationshipError, 'The selected relationship is invalid.');

      // Editing the field clears its backend error.
      h.controller.selectRelationship(ProfileRelationship.father);
      expect(h.state.relationshipError, isNull);
    });

    test('429 -> backend message with retry time', () async {
      final h = await failWith(
        const ServerException(
          'Too many requests.',
          statusCode: 429,
          retryAfterSeconds: 30,
        ),
      );
      expect(h.state.submitError, 'Too many requests. Try again in 30 seconds.');
    });

    test('5xx -> server-trouble message', () async {
      final h = await failWith(
        const ServerException('Server Error', statusCode: 503),
      );
      expect(h.state.submitError, contains('server is having trouble'));
    });

    test('network error -> connection message', () async {
      final h = await failWith(const NetworkException('x'));
      expect(h.state.submitError, contains('Unable to connect'));
    });

    test('timeout -> timeout message', () async {
      final h = await failWith(const RequestTimeoutException('x'));
      expect(h.state.submitError, contains('timed out'));
    });
  });

  group('reopening for an already-profiled user', () {
    test('form is prefilled from the session user, not empty', () {
      final h = _Harness(user: testAuthUserProfiled);
      expect(h.state.name, 'Asha Verma');
      expect(h.state.ageGroup, ProfileAgeGroup.adult);
      expect(h.state.gender, ProfileGender.female);
      expect(h.state.relationship, ProfileRelationship.mother);
      expect(h.controller.buildRequest(), isNotNull);
    });
  });
}
