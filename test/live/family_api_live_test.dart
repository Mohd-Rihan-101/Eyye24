// READ-ONLY live verification of the Family / Safe Circle GET endpoints
// (FAMILY-SAFE-CIRCLE-API-ENDPOINTS.txt APIs 2, 3, 6, 7, 16, 19).
//
// SKIPPED unless BOTH are set in your own shell (never committed, never
// printed):
//
//   PowerShell:
//     $env:EYYE24_LIVE_FAMILY_READS = 'true'
//     $env:EYYE24_LIVE_ACCESS_TOKEN = '<Owner/Admin TEST account token>'
//     $env:EYYE24_LIVE_FAMILY_ID    = '<id of the TEST family>'
//     flutter test test/live/family_api_live_test.dart
//
// Optional:
//   EYYE24_LIVE_MEMBER_ACCESS_TOKEN   a view-only active member of the same
//                                     family: expects 403 on join-requests and
//                                     join-code (the Owner/Admin rule)
//   EYYE24_LIVE_INVITEE_ACCESS_TOKEN  an account with a pending invitation:
//                                     reads its invitations (skipped, not
//                                     failed, when it has none)
//   EYYE24_LIVE_NON_MEMBER_ACCESS_TOKEN
//                                     an account that is NOT a member of the
//                                     family: expects access to be denied.
//                                     Defaults to the invitee token.
//   EYYE24_LIVE_API_BASE_URL          default AppConfig.apiBaseUrl
//
// Safety:
//   * Only GET requests are possible: _ReadOnlyGuard rejects any other method
//     before it leaves the process. Nothing here creates, changes or deletes
//     anything, sends SMS, or touches notification settings.
//   * Tokens only go into the Authorization header. Output shows pass/fail,
//     backend error messages, and each response's SHAPE (key names and value
//     types) — never values, so no names, mobiles, codes or tokens.

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/api_endpoints.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/auth/data/auth_local_storage.dart';
import 'package:eyye24_app/features/family/data/family_remote_data_source.dart';
import 'package:eyye24_app/features/family/data/family_repository.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';

class _MemoryAuthStorage implements AuthLocalStorage {
  _MemoryAuthStorage(this._token);

  final String _token;

  @override
  Future<String?> readAccessToken() async => _token;

  @override
  Future<String?> readTokenType() async => 'Bearer';

  @override
  Future<void> saveToken({
    required String accessToken,
    String? tokenType,
  }) async {}

  @override
  Future<void> clear() async {}
}

/// Refuses every request that is not a GET, so this file can never mutate
/// live data even if a call is added by mistake.
class _ReadOnlyGuard extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.method.toUpperCase() != 'GET') {
      handler.reject(
        DioException(
          requestOptions: options,
          message: 'Blocked: live family tests are read-only.',
        ),
      );
      return;
    }
    handler.next(options);
  }
}

/// The app's own client stack (ApiClient + AuthInterceptor) behind the
/// read-only guard.
ApiClient _client(String token, String baseUrl) {
  final dio =
      Dio(
          BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 30),
            receiveTimeout: const Duration(seconds: 30),
          ),
        )
        ..interceptors.addAll([
          _ReadOnlyGuard(),
          AuthInterceptor(_MemoryAuthStorage(token)),
        ]);
  return ApiClient(dio: dio);
}

FamilyRepository _repository(String token, String baseUrl) =>
    FamilyRepository(FamilyRemoteDataSourceImpl(_client(token, baseUrl)));

/// Key names and value types only — never values.
String _shape(Object? value, [int depth = 0]) {
  if (depth > 4) return '…';
  return switch (value) {
    null => 'null',
    bool() => 'bool',
    int() => 'int',
    double() => 'double',
    String() => 'String',
    List() when value.isEmpty => '[] (empty — item shape unknown)',
    List() => '[${value.length} × ${_shape(value.first, depth + 1)}]',
    Map() =>
      '{${value.entries.map((e) => '${e.key}: ${_shape(e.value, depth + 1)}').join(', ')}}',
    _ => value.runtimeType.toString(),
  };
}

/// Prints the raw response shape of a GET, through the same client.
Future<void> _reportShape(
  String label,
  String token,
  String baseUrl,
  String path,
) async {
  try {
    final response = await _client(token, baseUrl).get<dynamic>(
      path,
      options: Options(headers: {'Accept': 'application/json'}),
    );
    debugPrint(
      'SHAPE $label (${response.statusCode}): ${_shape(response.data)}',
    );
  } on AppException catch (e) {
    // Type and HTTP status only. The message is not printed: it carries the
    // backend's text (response data) and, for a header-level failure, can
    // echo request header values.
    final status = _statusOf(e);
    debugPrint(
      'SHAPE $label: ${e.runtimeType} '
      '(${status == null ? 'no HTTP status' : 'HTTP $status'})',
    );
  }
}

Future<Object?> _errorOf(Future<Object?> Function() call) =>
    call().then<Object?>((_) => null, onError: (Object e) => e);

int? _statusOf(Object? error) => switch (error) {
  ServerException(:final statusCode) => statusCode,
  UnauthorizedException(:final statusCode) => statusCode,
  _ => null,
};

/// Expects [call] to be refused with one of [allowed]. Reports only the
/// status code or the exception TYPE — never a message (a header-level error
/// can echo header values) and never response data.
Future<void> _expectDenied(
  Future<Object?> Function() call, {
  required String what,
  required Set<int> allowed,
  String note = '',
}) async {
  final error = await _errorOf(call);
  expect(error, isNotNull, reason: '$what SUCCEEDED — access was not denied.');
  final status = _statusOf(error);
  expect(
    allowed.contains(status),
    isTrue,
    reason:
        '$what: expected HTTP ${allowed.join(' or ')}, got '
        '${status ?? error.runtimeType}. $note',
  );
}

void main() {
  final env = Platform.environment;
  String? read(String key) {
    final value = env[key]?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  final optedIn = env['EYYE24_LIVE_FAMILY_READS'] == 'true';
  final token = read('EYYE24_LIVE_ACCESS_TOKEN');
  final familyId = read('EYYE24_LIVE_FAMILY_ID');
  final memberToken = read('EYYE24_LIVE_MEMBER_ACCESS_TOKEN');
  final inviteeToken = read('EYYE24_LIVE_INVITEE_ACCESS_TOKEN');
  final nonMemberToken =
      read('EYYE24_LIVE_NON_MEMBER_ACCESS_TOKEN') ?? inviteeToken;
  final baseUrl = read('EYYE24_LIVE_API_BASE_URL') ?? AppConfig.apiBaseUrl;

  final Object skipAll = optedIn && token != null
      ? false
      : 'Live read-only family test: set EYYE24_LIVE_FAMILY_READS=true and '
            'EYYE24_LIVE_ACCESS_TOKEN (test account) to run.';
  final Object skipFamily = skipAll != false
      ? skipAll
      : (familyId == null ? 'Set EYYE24_LIVE_FAMILY_ID.' : false);
  final Object skipMember = skipFamily != false
      ? skipFamily
      : (memberToken == null
            ? 'Set EYYE24_LIVE_MEMBER_ACCESS_TOKEN to check the Owner/Admin '
                  'rule.'
            : false);
  final Object skipInvitee = skipAll != false
      ? skipAll
      : (inviteeToken == null
            ? 'Set EYYE24_LIVE_INVITEE_ACCESS_TOKEN.'
            : false);
  final Object skipNonMember = skipFamily != false
      ? skipFamily
      : (nonMemberToken == null
            ? 'Set EYYE24_LIVE_NON_MEMBER_ACCESS_TOKEN (or '
                  'EYYE24_LIVE_INVITEE_ACCESS_TOKEN).'
            : false);

  /// The test family as `GET /families` reports it (the role source).
  Future<FamilyGroup> testFamily() async {
    final families = await _repository(token!, baseUrl).fetchFamilies();
    final match = families.where((f) => f.id == familyId);
    expect(
      match,
      hasLength(1),
      reason: 'EYYE24_LIVE_FAMILY_ID must be one of this account\'s families.',
    );
    return match.single;
  }

  group('LIVE ${Uri.parse(baseUrl).host} family API (read-only, Owner/Admin '
      'token)', () {
    test('API 2 — GET /families parses every family', () async {
      await _reportShape(
        'GET /families',
        token!,
        baseUrl,
        ApiEndpoints.families,
      );
      final families = await _repository(token, baseUrl).fetchFamilies();
      for (final family in families) {
        expect(family.id, isNotEmpty);
        expect(family.name, isNotEmpty);
      }
      debugPrint(
        'API 2: ${families.length} famil${families.length == 1 ? 'y' : 'ies'}; '
        'known type on ${families.where((f) => f.type != null).length}, '
        'is_owner on ${families.where((f) => f.isOwner != null).length}, '
        'my_permission on ${families.where((f) => f.myPermission != null).length}, '
        'members_count on ${families.where((f) => f.membersCount != null).length}',
      );
    }, skip: skipAll);

    test('API 3 — GET /families/{id} matches the list entry', () async {
      await _reportShape(
        'GET /families/{id}',
        token!,
        baseUrl,
        ApiEndpoints.family(familyId!),
      );
      final listed = await testFamily();
      final detail = await _repository(token, baseUrl).fetchFamily(familyId);
      expect(detail.id, listed.id);
      expect(detail.name, listed.name);
      expect(detail.typeValue, listed.typeValue);
    }, skip: skipFamily);

    test('API 6 — GET /families/{id}/members: active members, exactly one '
        'owner', () async {
      await _reportShape(
        'GET /families/{id}/members',
        token!,
        baseUrl,
        ApiEndpoints.familyMembers(familyId!),
      );
      final members = await _repository(token, baseUrl).fetchMembers(familyId);
      expect(members, isNotEmpty);
      expect(members.where((m) => m.isOwner), hasLength(1));
      debugPrint(
        'API 6: ${members.length} member(s); statuses '
        '${members.map((m) => m.status).toSet()}; permissions '
        '${members.map((m) => m.permissionValue).toSet()}',
      );
    }, skip: skipFamily);

    test('API 7 — GET /family-invitations parses (this account)', () async {
      await _reportShape(
        'GET /family-invitations',
        token!,
        baseUrl,
        ApiEndpoints.myFamilyInvitations,
      );
      final invitations = await _repository(
        token,
        baseUrl,
      ).fetchMyInvitations();
      for (final invitation in invitations) {
        expect(invitation.id, isNotEmpty);
      }
    }, skip: skipAll);

    test(
      'API 16 — GET /families/{id}/join-requests follows the role',
      () async {
        await _reportShape(
          'GET /families/{id}/join-requests',
          token!,
          baseUrl,
          ApiEndpoints.familyJoinRequests(familyId!),
        );
        final family = await testFamily();
        final manages =
            family.isOwner == true || family.myPermission == 'admin';
        final error = await _errorOf(
          () => _repository(token, baseUrl).fetchJoinRequests(familyId),
        );
        if (manages) {
          expect(error, isNull, reason: 'Owner/Admin may list join requests.');
        } else {
          expect(_statusOf(error), 403);
        }
      },
      skip: skipFamily,
    );

    test('API 19 — GET /families/{id}/join-code follows the role', () async {
      await _reportShape(
        'GET /families/{id}/join-code',
        token!,
        baseUrl,
        ApiEndpoints.familyJoinCode(familyId!),
      );
      final family = await testFamily();
      final manages = family.isOwner == true || family.myPermission == 'admin';
      final repository = _repository(token, baseUrl);
      if (manages) {
        final code = await repository.fetchJoinCode(familyId);
        // Presence only — the code itself is never printed.
        debugPrint(
          'API 19: code ${code.code == null ? 'absent' : 'present'}, '
          'enabled=${code.enabled}',
        );
        expect(code.code != null || code.enabled != null, isTrue);
      } else {
        expect(
          _statusOf(await _errorOf(() => repository.fetchJoinCode(familyId))),
          403,
        );
      }
    }, skip: skipFamily);

    test('an invalid token is a 401 (GET /families)', () async {
      final error = await _errorOf(
        () => _repository('invalid-test-token', baseUrl).fetchFamilies(),
      );
      expect(error, isA<UnauthorizedException>());
      expect(_statusOf(error), 401);
    }, skip: skipAll);
  });

  group('LIVE family API — view-only member (read-only)', () {
    test('APIs 2/3/6 succeed; 16 and 19 are 403 (Owner/Admin only)', () async {
      final repository = _repository(memberToken!, baseUrl);
      final families = await repository.fetchFamilies();
      final match = families.where((f) => f.id == familyId).toList();
      expect(
        match,
        hasLength(1),
        reason:
            'EYYE24_LIVE_FAMILY_ID is not in the family list of the '
            'EYYE24_LIVE_MEMBER_ACCESS_TOKEN account. That account must be '
            'an active view-only or emergency-only member of the selected '
            'family.',
      );
      final family = match.single;
      expect(
        family.isOwner,
        isNot(true),
        reason:
            'The member account is the OWNER of this family; use a '
            'view-only or emergency-only member.',
      );
      expect(
        family.myPermission,
        isNot('admin'),
        reason:
            'The member account is an ADMIN of this family; use a '
            'view-only or emergency-only member.',
      );
      await repository.fetchFamily(familyId!);
      await repository.fetchMembers(familyId);

      expect(
        _statusOf(await _errorOf(() => repository.fetchJoinRequests(familyId))),
        403,
      );
      expect(
        _statusOf(await _errorOf(() => repository.fetchJoinCode(familyId))),
        403,
      );
    }, skip: skipMember);
  });

  group('LIVE family API — invitee (read-only)', () {
    test('API 7 lists its pending invitation(s)', () async {
      await _reportShape(
        'GET /family-invitations (invitee)',
        inviteeToken!,
        baseUrl,
        ApiEndpoints.myFamilyInvitations,
      );
      final invitations = await _repository(
        inviteeToken,
        baseUrl,
      ).fetchMyInvitations();
      if (invitations.isEmpty) {
        // A precondition, not a backend fault: the invitation may have been
        // handled or expired (7 days). Independent of the non-member check.
        markTestSkipped(
          'The invitee account has no pending invitation, so the item '
          'shape cannot be checked.',
        );
        return;
      }
      for (final invitation in invitations) {
        expect(invitation.id, isNotEmpty);
        expect(invitation.familyName, isNotNull, reason: 'family name shown');
      }
    }, skip: skipInvitee);
  });

  group('LIVE family API — non-member (read-only)', () {
    test('a non-member is denied the family, its members, join requests and '
        'Join Code', () async {
      final repository = _repository(nonMemberToken!, baseUrl);

      final isMember = (await repository.fetchFamilies()).any(
        (f) => f.id == familyId,
      );
      expect(
        isMember,
        isFalse,
        reason:
            'The non-member account IS in EYYE24_LIVE_FAMILY_ID\'s family; '
            'use an account that is not a member of the selected family.',
      );

      // Contract: "VIEW FAMILY: Active family members only" — no status code
      // is given for a non-member. 403 (permission denied) and 404 (not
      // found) are both accepted here, as before; confirm with the backend.
      const viewNote =
          'UNCERTAIN: the contract names no status code for a non-member '
          'viewing a family.';
      await _expectDenied(
        () => repository.fetchFamily(familyId!),
        what: 'GET /families/{id}',
        allowed: {403, 404},
        note: viewNote,
      );
      await _expectDenied(
        () => repository.fetchMembers(familyId!),
        what: 'GET /families/{id}/members',
        allowed: {403, 404},
        note: viewNote,
      );

      // Contract: join requests and the Join Code are "Owner or Admin" only,
      // and "403 = Permission denied". A non-member is neither, so only 403
      // is accepted. 404 is documented only as "resource not found / invalid
      // Join Code", so it is NOT accepted: if the backend answers 404 to hide
      // the family, this fails and must be recorded as a contract question.
      const managerNote =
          'Contract: Owner/Admin only, 403 = permission denied. A 404 means '
          'the backend hides the family from non-members — a contract '
          'question to record, not a pass.';
      await _expectDenied(
        () => repository.fetchJoinRequests(familyId!),
        what: 'GET /families/{id}/join-requests',
        allowed: {403},
        note: managerNote,
      );
      await _expectDenied(
        () => repository.fetchJoinCode(familyId!),
        what: 'GET /families/{id}/join-code',
        allowed: {403},
        note: managerNote,
      );
    }, skip: skipNonMember);
  });
}
