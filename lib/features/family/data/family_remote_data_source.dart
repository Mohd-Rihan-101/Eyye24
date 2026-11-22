import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/family_group.dart';
import '../domain/family_invitation.dart';
import '../domain/family_join_code.dart';
import '../domain/family_member.dart';

/// What `POST /families/{id}/invitations` answered with on success.
class SentInvitation {
  const SentInvitation({this.invitation, this.message});

  /// The created invitation, when the response body included one that could
  /// be read (the body is not documented). Null does not mean failure: the
  /// backend confirmed creation with a 2xx status.
  final FamilyInvitation? invitation;

  /// The backend's own `message`, if any.
  final String? message;
}

/// Talks to the real Family API. Abstracted so tests can supply a fake
/// instead of hitting the network.
abstract class FamilyRemoteDataSource {
  /// `GET /families` — the signed-in user's families.
  Future<List<FamilyGroup>> fetchFamilies();

  /// `GET /families/{familyId}` — one family's details.
  Future<FamilyGroup> fetchFamily(String familyId);

  /// `POST /families` — returns the family exactly as the backend created
  /// it. Never retried automatically.
  Future<FamilyGroup> createFamily({
    required String name,
    required GroupType type,
  });

  /// `GET /families/{familyId}/members` — the members of that family.
  Future<List<FamilyMember>> fetchMembers(String familyId);

  /// `POST /families/{familyId}/invitations`
  /// `{name, mobile, relationship, permission}`. [name] must already be
  /// trimmed and [mobile] already E.164. Never retried automatically: a
  /// repeat could create a second invitation and send a second SMS.
  Future<SentInvitation> inviteMember({
    required String familyId,
    required String name,
    required String mobile,
    required FamilyRelationship relationship,
    required PermissionLevel permission,
  });

  /// `GET /family-invitations` — invitations for the signed-in user's
  /// verified mobile number.
  Future<List<FamilyInvitation>> fetchMyInvitations();

  /// `POST /family-invitations/{id}/accept`. Returns the backend's message.
  Future<String?> acceptInvitation(String invitationId);

  /// `POST /family-invitations/{id}/reject`. Returns the backend's message.
  Future<String?> rejectInvitation(String invitationId);

  /// `PATCH /families/{familyId}` with only the fields given. Returns the
  /// updated family when the (undocumented) body includes one, else null —
  /// a 2xx alone confirms the update.
  Future<FamilyGroup?> updateFamily({
    required String familyId,
    String? name,
    GroupType? type,
  });

  /// `PATCH /families/{familyId}/members/{memberId}` `{permission}`.
  /// Returns the backend's message.
  Future<String?> updateMemberPermission({
    required String familyId,
    required String memberId,
    required PermissionLevel permission,
  });

  /// `DELETE /families/{familyId}/members/{memberId}`. Never retried.
  Future<String?> removeMember({
    required String familyId,
    required String memberId,
  });

  /// `POST /families/{familyId}/leave`. Never retried.
  Future<String?> leaveFamily(String familyId);

  /// `POST /families/{familyId}/transfer-ownership` `{member_id}`. Never
  /// retried.
  Future<String?> transferOwnership({
    required String familyId,
    required String memberId,
  });

  /// `POST /families/join-code/validate` `{join_code}` — basic family
  /// information only; does not join.
  Future<JoinCodePreview> validateJoinCode(String joinCode);

  /// `POST /families/join` `{join_code, relationship}` — creates a pending
  /// join request. Never retried.
  Future<String?> joinFamily({
    required String joinCode,
    required FamilyRelationship relationship,
  });

  /// `GET /families/{familyId}/join-requests` — pending requests, each a
  /// pending membership keyed by `member_id`.
  Future<List<FamilyMember>> fetchJoinRequests(String familyId);

  /// `POST /families/{familyId}/join-requests/{memberId}/approve`.
  Future<String?> approveJoinRequest({
    required String familyId,
    required String memberId,
  });

  /// `POST /families/{familyId}/join-requests/{memberId}/reject`.
  Future<String?> rejectJoinRequest({
    required String familyId,
    required String memberId,
  });

  /// `GET /families/{familyId}/join-code`.
  Future<JoinCodeInfo> fetchJoinCode(String familyId);

  /// `POST /families/{familyId}/join-code/regenerate`. Returns the new code
  /// when the body includes it, else null (fetch it again).
  Future<JoinCodeInfo?> regenerateJoinCode(String familyId);

  /// `PATCH /families/{familyId}/join-code` `{enabled}`. Returns the code
  /// state when the body includes it, else null.
  Future<JoinCodeInfo?> setJoinCodeEnabled({
    required String familyId,
    required bool enabled,
  });
}

class FamilyRemoteDataSourceImpl implements FamilyRemoteDataSource {
  FamilyRemoteDataSourceImpl(this._client);

  /// The shared authenticated client — its `AuthInterceptor` attaches the
  /// bearer token, so nothing here touches the token.
  final ApiClient _client;

  static final _json = Options(headers: {'Accept': 'application/json'});

  @override
  Future<List<FamilyGroup>> fetchFamilies() async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.families,
      options: _json,
    );
    final items = _familyList(response.data);
    try {
      return [
        for (final item in items)
          FamilyGroup.fromJson((item as Map).cast<String, dynamic>()),
      ];
    } on AppException {
      rethrow;
    } catch (_) {
      // A non-object item or one missing its id/name: report it rather than
      // render a partial or made-up list.
      throw _unexpected();
    }
  }

  @override
  Future<FamilyGroup> fetchFamily(String familyId) async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.family(familyId),
      options: _json,
    );
    var data = _envelope(response.data)['data'];
    // Undocumented shape: the family itself, or nested under `family`.
    if (data is Map && data['family'] is Map) data = data['family'];
    if (data is! Map) throw _unexpected();
    try {
      return FamilyGroup.fromJson(data.cast<String, dynamic>());
    } on FormatException {
      throw _unexpected();
    }
  }

  @override
  Future<FamilyGroup> createFamily({
    required String name,
    required GroupType type,
  }) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.families,
      data: {'name': name, 'type': type.apiValue},
      options: _json,
    );
    final data = _envelope(response.data)['data'];
    if (data is! Map) throw _unexpected();
    try {
      return FamilyGroup.fromJson(data.cast<String, dynamic>());
    } on FormatException {
      throw _unexpected();
    }
  }

  @override
  Future<List<FamilyMember>> fetchMembers(String familyId) async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.familyMembers(familyId),
      options: _json,
    );
    // Verified shape: `{success, data: [...]}`.
    final data = _envelope(response.data)['data'];
    if (data is! List) throw _unexpected();
    try {
      return [
        for (final item in data)
          FamilyMember.fromJson((item as Map).cast<String, dynamic>()),
      ];
    } catch (_) {
      // A non-object item or one without a member_id: report it rather
      // than render a partial list.
      throw _unexpected();
    }
  }

  @override
  Future<SentInvitation> inviteMember({
    required String familyId,
    required String name,
    required String mobile,
    required FamilyRelationship relationship,
    required PermissionLevel permission,
  }) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.familyInvitations(familyId),
      data: {
        'name': name,
        'mobile': mobile,
        'relationship': relationship.apiValue,
        'permission': permission.apiValue,
      },
      options: _json,
    );
    // The success body is not documented. A 2xx status confirms creation;
    // an `{success: false}` body is still an error. An empty or non-JSON
    // body after a 2xx is accepted, because the invitation exists.
    final body = response.data;
    if (body is! Map) return const SentInvitation();
    final envelope = _envelope(body);
    var data = envelope['data'];
    if (data is Map && data['invitation'] is Map) data = data['invitation'];
    FamilyInvitation? invitation;
    if (data is Map) {
      try {
        invitation = FamilyInvitation.fromJson(data.cast<String, dynamic>());
      } on FormatException {
        invitation = null;
      }
    }
    return SentInvitation(invitation: invitation, message: _message(envelope));
  }

  @override
  Future<List<FamilyInvitation>> fetchMyInvitations() async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.myFamilyInvitations,
      options: _json,
    );
    final items = _list(response.data, const ['invitations', 'data']);
    try {
      return [
        for (final item in items)
          FamilyInvitation.fromJson((item as Map).cast<String, dynamic>()),
      ];
    } catch (_) {
      // A non-object item or one without an id can't be accepted or
      // rejected: report it rather than render a partial list.
      throw _unexpected();
    }
  }

  @override
  Future<String?> acceptInvitation(String invitationId) =>
      _respond(ApiEndpoints.acceptFamilyInvitation(invitationId));

  @override
  Future<String?> rejectInvitation(String invitationId) =>
      _respond(ApiEndpoints.rejectFamilyInvitation(invitationId));

  /// Accept/reject: `POST` with no body. Never retried automatically.
  Future<String?> _respond(String path) async {
    final response = await _client.post<dynamic>(path, options: _json);
    return _messageOf(response.data);
  }

  /// The backend's message from a mutation's (undocumented) success body.
  /// A 2xx confirms the change; a non-JSON or empty body is accepted, but
  /// `{success: false}` is still an error.
  String? _messageOf(Object? body) =>
      body is Map ? _message(_envelope(body)) : null;

  /// `data` (or `data.<key>`) of a mutation's success body as an object,
  /// or null when the body carries none.
  Map<String, dynamic>? _dataOf(Object? body, String key) {
    if (body is! Map) return null;
    var data = _envelope(body)['data'];
    if (data is Map && data[key] is Map) data = data[key];
    return data is Map ? data.cast<String, dynamic>() : null;
  }

  @override
  Future<FamilyGroup?> updateFamily({
    required String familyId,
    String? name,
    GroupType? type,
  }) async {
    final response = await _client.patch<dynamic>(
      ApiEndpoints.family(familyId),
      data: {'name': ?name, 'type': ?type?.apiValue},
      options: _json,
    );
    final data = _dataOf(response.data, 'family');
    if (data == null) return null;
    try {
      return FamilyGroup.fromJson(data);
    } on FormatException {
      return null; // Updated; the list refresh shows the result.
    }
  }

  @override
  Future<String?> updateMemberPermission({
    required String familyId,
    required String memberId,
    required PermissionLevel permission,
  }) async {
    final response = await _client.patch<dynamic>(
      ApiEndpoints.familyMember(familyId, memberId),
      data: {'permission': permission.apiValue},
      options: _json,
    );
    return _messageOf(response.data);
  }

  @override
  Future<String?> removeMember({
    required String familyId,
    required String memberId,
  }) async {
    final response = await _client.delete<dynamic>(
      ApiEndpoints.familyMember(familyId, memberId),
      options: _json,
    );
    return _messageOf(response.data);
  }

  @override
  Future<String?> leaveFamily(String familyId) =>
      _respond(ApiEndpoints.familyLeave(familyId));

  @override
  Future<String?> transferOwnership({
    required String familyId,
    required String memberId,
  }) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.familyTransferOwnership(familyId),
      // Documented as a number (`{"member_id": 42}`).
      data: {'member_id': int.tryParse(memberId) ?? memberId},
      options: _json,
    );
    return _messageOf(response.data);
  }

  @override
  Future<JoinCodePreview> validateJoinCode(String joinCode) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.validateJoinCode,
      data: {'join_code': joinCode},
      options: _json,
    );
    final data = _envelope(response.data)['data'];
    if (data is! Map) throw _unexpected();
    try {
      return JoinCodePreview.fromJson(data.cast<String, dynamic>());
    } on FormatException {
      throw _unexpected();
    }
  }

  @override
  Future<String?> joinFamily({
    required String joinCode,
    required FamilyRelationship relationship,
  }) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.joinFamily,
      data: {'join_code': joinCode, 'relationship': relationship.apiValue},
      options: _json,
    );
    return _messageOf(response.data);
  }

  @override
  Future<List<FamilyMember>> fetchJoinRequests(String familyId) async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.familyJoinRequests(familyId),
      options: _json,
    );
    final items = _list(response.data, const ['join_requests', 'data']);
    try {
      return [
        for (final item in items)
          FamilyMember.fromJson(_withMemberId((item as Map).cast())),
      ];
    } catch (_) {
      // A request without a member_id can't be approved or rejected:
      // report it rather than render a partial list.
      throw _unexpected();
    }
  }

  /// The approve/reject paths take a `member_id`, so a request is a pending
  /// membership. Undocumented: when only `id` is sent, it is that ID.
  Map<String, dynamic> _withMemberId(Map<String, dynamic> json) =>
      json['member_id'] == null && json['id'] != null
      ? {...json, 'member_id': json['id']}
      : json;

  @override
  Future<String?> approveJoinRequest({
    required String familyId,
    required String memberId,
  }) => _respond(ApiEndpoints.approveJoinRequest(familyId, memberId));

  @override
  Future<String?> rejectJoinRequest({
    required String familyId,
    required String memberId,
  }) => _respond(ApiEndpoints.rejectJoinRequest(familyId, memberId));

  @override
  Future<JoinCodeInfo> fetchJoinCode(String familyId) async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.familyJoinCode(familyId),
      options: _json,
    );
    final code = _joinCodeOf(response.data);
    if (code == null) throw _unexpected();
    return code;
  }

  @override
  Future<JoinCodeInfo?> regenerateJoinCode(String familyId) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.regenerateJoinCode(familyId),
      options: _json,
    );
    return _joinCodeOf(response.data);
  }

  @override
  Future<JoinCodeInfo?> setJoinCodeEnabled({
    required String familyId,
    required bool enabled,
  }) async {
    final response = await _client.patch<dynamic>(
      ApiEndpoints.familyJoinCode(familyId),
      data: {'enabled': enabled},
      options: _json,
    );
    return _joinCodeOf(response.data);
  }

  /// `data` (or `data.family`) read as a Join Code; null when unreadable.
  JoinCodeInfo? _joinCodeOf(Object? body) {
    final data = _dataOf(body, 'family');
    if (data == null) return null;
    try {
      return JoinCodeInfo.fromJson(data);
    } on FormatException {
      return null;
    }
  }

  String? _message(Map<String, dynamic> envelope) {
    final message = envelope['message'];
    return message is String && message.trim().isNotEmpty
        ? message.trim()
        : null;
  }

  /// The `{success, message, data}` envelope. A non-JSON body (the backend
  /// has returned HTML for some errors) or `success: false` is an error.
  Map<String, dynamic> _envelope(Object? body) {
    if (body is! Map) throw _unexpected();
    if (body['success'] == false) {
      final message = body['message'];
      throw ServerException(
        message is String && message.trim().isNotEmpty
            ? message
            : 'The server could not complete the request.',
      );
    }
    return body.cast<String, dynamic>();
  }

  /// The list response's envelope is not documented, so the common Laravel
  /// shapes are all accepted: `data` as the list itself, `data.families`, or
  /// a paginator (`data.data`). Anything else is an error — never an empty
  /// list.
  List<dynamic> _familyList(Object? body) =>
      _list(body, const ['families', 'data']);

  /// A list response: the body itself, `data`, or `data.<key>` for one of
  /// [keys]. Anything else is an error — never an empty list.
  List<dynamic> _list(Object? body, List<String> keys) {
    if (body is List) return body;
    final data = _envelope(body)['data'];
    if (data is List) return data;
    if (data is Map) {
      for (final key in keys) {
        final nested = data[key];
        if (nested is List) return nested;
      }
    }
    throw _unexpected();
  }

  ServerException _unexpected() =>
      const ServerException('The server returned an unexpected response.');
}
