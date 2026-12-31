import 'dart:async';

import 'package:eyye24_app/features/location/domain/location_update.dart';
import 'package:eyye24_app/features/sos/data/sos_location_remote_data_source.dart';
import 'package:eyye24_app/features/sos/data/sos_remote_data_source.dart';
import 'package:eyye24_app/features/sos/domain/active_sos_alert.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/domain/sos_live_location.dart';

/// The signed-in test user (`testAuthUserComplete`) has id 1.
const sosTestMe = '1';

SosAlert sosTestAlert({
  String sosId = '501',
  String familyId = '10',
  String triggeredBy = sosTestMe,
  SosStatus status = SosStatus.active,
  DateTime? resolvedAt,
}) => SosAlert(
  sosId: sosId,
  familyId: familyId,
  triggeredBy: triggeredBy,
  status: status,
  message: 'Need help',
  triggeredAt: DateTime.utc(2026, 10, 20, 9),
  resolvedAt: resolvedAt,
);

class FakeSosRemoteDataSource implements SosRemoteDataSource {
  final List<({String familyId, String? message})> triggers = [];

  /// The coordinates of each trigger, in order; null when none were sent.
  final List<({double lat, double lng})?> triggerLocations = [];
  final List<String> detailCalls = [];
  final List<String> acknowledgeCalls = [];
  final List<({String sosId, String? note})> resolveCalls = [];

  /// The family id of every details / acknowledge / resolve call, in order.
  final List<String> alertFamilyIds = [];

  Future<SosAlert> Function(String familyId)? triggerImpl;
  SosAlert details = sosTestAlert();
  Object? detailsError;

  /// When set, `fetchDetails` decides its answer at once but delivers it only
  /// when this completes (a slow connection: the answer arrives late).
  Completer<void>? detailsGate;

  /// Per-alert answers for `fetchDetails`, checked before [detailsError] /
  /// [details] (several alerts with different statuses).
  final Map<String, SosAlert> detailsById = {};
  final Map<String, Object> detailsErrorById = {};
  Object? acknowledgeError;
  Object? resolveError;

  /// What `listActive` answers; [activeError] wins when set.
  List<ActiveSosAlert> active = const [];
  Object? activeError;

  /// When set, `listActive` waits for it before answering.
  Completer<void>? activeGate;
  int activeCalls = 0;

  @override
  Future<List<ActiveSosAlert>> listActive() async {
    activeCalls++;
    await activeGate?.future;
    if (activeError != null) throw activeError!;
    return active;
  }

  /// What [details] becomes once a resolve succeeds, as on the server.
  SosAlert? detailsAfterResolve;

  @override
  Future<SosAlert> trigger({
    required String familyId,
    String? message,
    double? latitude,
    double? longitude,
  }) async {
    triggers.add((familyId: familyId, message: message));
    triggerLocations.add(
      latitude == null ? null : (lat: latitude, lng: longitude!),
    );
    return triggerImpl?.call(familyId) ?? sosTestAlert(familyId: familyId);
  }

  @override
  Future<SosAlert> fetchDetails({
    required String familyId,
    required String sosId,
  }) async {
    detailCalls.add(sosId);
    alertFamilyIds.add(familyId);
    final error = detailsErrorById[sosId] ?? detailsError;
    final answer = detailsById[sosId] ?? details;
    final gate = detailsGate;
    if (gate != null) await gate.future;
    if (error != null) throw error;
    return answer;
  }

  @override
  Future<SosAcknowledgement> acknowledge({
    required String familyId,
    required String sosId,
  }) async {
    acknowledgeCalls.add(sosId);
    alertFamilyIds.add(familyId);
    if (acknowledgeError != null) throw acknowledgeError!;
    return SosAcknowledgement(sosId: sosId, userId: sosTestMe);
  }

  @override
  Future<SosStatus> resolve({
    required String familyId,
    required String sosId,
    String? resolutionNote,
  }) async {
    resolveCalls.add((sosId: sosId, note: resolutionNote));
    alertFamilyIds.add(familyId);
    if (resolveError != null) throw resolveError!;
    details = detailsAfterResolve ?? details;
    return SosStatus.resolved;
  }
}


/// The sender's positions, as the server would answer: the newest page is
/// the last one. No positions by default, as while no phone uploads any.
class FakeSosLocationRemoteDataSource implements SosLocationRemoteDataSource {
  FakeSosLocationRemoteDataSource([this.points = const []]);

  /// Oldest first.
  List<SosLocationPoint> points;
  int perPage = 100;
  SosStatus status = SosStatus.active;
  bool isStale = false;

  /// Thrown by both calls / by the trail only.
  Object? error;
  Object? trailError;

  /// When set, `fetchTrackingStatus` waits for it before answering.
  Completer<void>? gate;

  int statusCalls = 0;
  final List<int> trailPages = [];

  /// Every position sent, in order, including those answered with an error.
  final List<({String familyId, String sosId, LocationUpdate update})>
  uploads = [];

  /// Answers for the next uploads to an alert, in order; null accepts it.
  final Map<String, List<Object?>> uploadAnswers = {};

  /// When set, uploads to that alert wait for it before being answered.
  final Map<String, Completer<void>> uploadGates = {};

  @override
  Future<void> uploadPoint({
    required String familyId,
    required String sosId,
    required LocationUpdate update,
  }) async {
    uploads.add((familyId: familyId, sosId: sosId, update: update));
    final answers = uploadAnswers[sosId];
    final answer = answers == null || answers.isEmpty
        ? null
        : answers.removeAt(0);
    await uploadGates[sosId]?.future;
    if (answer != null) throw answer;
  }

  @override
  Future<SosTrackingStatus> fetchTrackingStatus({
    required String familyId,
    required String sosId,
  }) async {
    statusCalls++;
    await gate?.future;
    if (error != null) throw error!;
    return SosTrackingStatus(
      status: status,
      isStale: points.isEmpty || isStale,
      lastRecordedAt: points.lastOrNull?.recordedAt,
    );
  }

  @override
  Future<SosTrailPage> fetchTrailPage({
    required String familyId,
    required String sosId,
    int page = 1,
  }) async {
    trailPages.add(page);
    if (error != null) throw error!;
    if (trailError != null) throw trailError!;
    return SosTrailPage(
      points: points.skip((page - 1) * perPage).take(perPage).toList(),
      lastPage: points.isEmpty ? 1 : (points.length / perPage).ceil(),
    );
  }
}
