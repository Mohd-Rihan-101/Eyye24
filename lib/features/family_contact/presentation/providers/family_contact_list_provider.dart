import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../family/domain/family_member.dart';
import '../../../family/presentation/providers/family_controller.dart';
import '../../../family/presentation/providers/family_providers.dart';
import '../../../family/presentation/utils/family_errors.dart';
import '../../domain/family_contact.dart';

/// How many circles' members are requested at the same time.
const int maxParallelCircleRequests = 3;

/// How long a complete result is reused after it was loaded, so opening Call
/// and then WhatsApp does not load every circle twice.
const Duration familyContactsCacheDuration = Duration(minutes: 2);

/// The real people behind Call Family and Message Family.
class FamilyContactList {
  const FamilyContactList({required this.contacts, this.isPartial = false});

  final List<FamilyContact> contacts;

  /// Some circles' members could not be loaded.
  final bool isPartial;
}

/// Whether [error] means the server could not be reached.
bool isContactsConnectionError(Object? error) =>
    error is NetworkException || error is RequestTimeoutException;

bool _isUnauthenticated(Object? error) =>
    error is UnauthorizedException && error.statusCode == 401;

/// The active members of all the user's circles, merged by
/// [buildFamilyContacts]. The argument is the signed-in user's ID, so one
/// account's people can never be shown to another.
///
/// There is no endpoint for all members at once, so this sends one
/// `GET /families/{id}/members` per circle in `familyProvider`,
/// [maxParallelCircleRequests] at a time, and stops early on a 401 or a lost
/// connection. It runs again whenever the circle list is reloaded, which the
/// family feature does after every member change. Only read it once that list
/// has loaded.
///
/// A complete result is kept in memory for [familyContactsCacheDuration];
/// failures and partial results are not. Nothing is written to disk.
final familyContactListProvider = FutureProvider.autoDispose
    .family<FamilyContactList, String>((ref, userId) async {
      final circles = ref.watch(familyProvider.select((s) => s.groups));
      final repository = ref.watch(familyRepositoryProvider);
      final myMobile = ref.read(authSessionProvider).user?.mobile;

      final loaded = List<List<FamilyMember>?>.filled(circles.length, null);
      Object? failure;
      var stopped = false;
      var next = 0;

      Future<void> worker() async {
        while (!stopped && ref.mounted && next < circles.length) {
          final index = next++;
          try {
            loaded[index] = await repository.fetchMembers(circles[index].id);
          } catch (e) {
            // A 401, then a lost connection, explains the result better than
            // one circle's own error.
            if (failure == null ||
                _isUnauthenticated(e) ||
                (isContactsConnectionError(e) &&
                    !_isUnauthenticated(failure))) {
              failure = e;
            }
            if (_isUnauthenticated(e) || isContactsConnectionError(e)) {
              stopped = true;
            }
          }
        }
      }

      await Future.wait([
        for (
          var i = 0;
          i < math.min(maxParallelCircleRequests, circles.length);
          i++
        )
          worker(),
      ]);

      final error = failure;
      if (error != null) {
        final unauthenticated = _isUnauthenticated(error);
        if (unauthenticated) {
          await expireFamilySessionIfUnauthenticated(ref, error);
        }
        if (unauthenticated || loaded.every((members) => members == null)) {
          throw error;
        }
      }

      final result = FamilyContactList(
        contacts: buildFamilyContacts(
          [
            for (final (index, circle) in circles.indexed)
              if (loaded[index] case final members?)
                (circle: circle, members: members),
          ],
          myUserId: userId,
          myMobile: myMobile,
        ),
        isPartial: error != null,
      );

      if (!result.isPartial && ref.mounted) {
        final link = ref.keepAlive();
        final timer = Timer(familyContactsCacheDuration, link.close);
        ref.onDispose(timer.cancel);
        // Logout or another account: forget these people at once.
        ref.listen(authSessionProvider.select((s) => s.user?.id), (_, _) {
          timer.cancel();
          link.close();
        });
      }
      return result;
    }, retry: (_, _) => null);
