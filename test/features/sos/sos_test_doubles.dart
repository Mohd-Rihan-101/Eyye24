import 'package:eyye24_app/features/sos/data/sos_remote_data_source.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';

/// The signed-in test user (`testAuthUserComplete`) has id 1.
const sosTestMe = '1';

SosAlert sosTestAlert({
  String sosId = '501',
  String familyId = '10',
  String triggeredBy = sosTestMe,
  SosStatus status = SosStatus.active,
}) => SosAlert(
  sosId: sosId,
  familyId: familyId,
  triggeredBy: triggeredBy,
  status: status,
  message: 'Need help',
  triggeredAt: DateTime.utc(2026, 10, 20, 9),
);

class FakeSosRemoteDataSource implements SosRemoteDataSource {
  final List<({String familyId, String? message})> triggers = [];
  final List<String> detailCalls = [];
  final List<String> acknowledgeCalls = [];
  final List<({String sosId, String? note})> resolveCalls = [];

  Future<SosAlert> Function(String familyId)? triggerImpl;
  SosAlert details = sosTestAlert();
  Object? acknowledgeError;
  Object? resolveError;

  @override
  Future<SosAlert> trigger({
    required String familyId,
    String? message,
    double? latitude,
    double? longitude,
  }) async {
    triggers.add((familyId: familyId, message: message));
    return triggerImpl?.call(familyId) ?? sosTestAlert(familyId: familyId);
  }

  @override
  Future<SosAlert> fetchDetails({
    required String familyId,
    required String sosId,
  }) async {
    detailCalls.add(sosId);
    return details;
  }

  @override
  Future<SosAcknowledgement> acknowledge({
    required String familyId,
    required String sosId,
  }) async {
    acknowledgeCalls.add(sosId);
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
    if (resolveError != null) throw resolveError!;
    return SosStatus.resolved;
  }
}

