import 'dart:async';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/location/domain/location_tracking_status.dart';
import 'package:eyye24_app/features/location/domain/member_location.dart';

import '../location/location_test_doubles.dart';

/// The backend's answer when a member doesn't share with the user
/// (`LocationController::canSee` → 403).
const notShared = UnauthorizedException('Forbidden', statusCode: 403);

/// The member location endpoints, answered per circle.
///
/// [locations] maps a circle ID to a [MemberLocation], to null (no
/// location saved yet) or to an error to throw. A circle that isn't listed
/// refuses with [notShared], as the backend does for a circle where the
/// member doesn't share.
class FakeMemberLocationRemote extends FakeLocationRemoteDataSource {
  final Map<String, Object?> locations = {};

  /// Per circle, like [locations]; a circle that isn't listed answers
  /// `tracking_enabled: true`.
  final Map<String, Object?> statuses = {};

  /// `(familyId, userId)` of every location request, in order.
  final List<(String, String)> locationCalls = [];

  /// When set, location requests wait for it.
  Completer<void>? gate;

  @override
  Future<MemberLocation?> fetchMemberLocation({
    required String familyId,
    required String userId,
  }) async {
    locationCalls.add((familyId, userId));
    await gate?.future;
    if (!locations.containsKey(familyId)) throw notShared;
    final answer = locations[familyId];
    if (answer is MemberLocation?) return answer;
    throw answer;
  }

  @override
  Future<LocationTrackingStatus> fetchMemberTrackingStatus({
    required String familyId,
    required String userId,
  }) async {
    if (!statuses.containsKey(familyId)) {
      return const LocationTrackingStatus(trackingEnabled: true);
    }
    final answer = statuses[familyId];
    if (answer is LocationTrackingStatus) return answer;
    throw answer!;
  }
}
