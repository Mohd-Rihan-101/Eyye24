// READ-ONLY live verification of the Phase 1 location GET endpoints
// (EYYE24_Location_Tracking_Phase1 Postman collection). Its main job: print
// each real response's SHAPE so the app's tolerant parsers can be checked
// against what the backend actually returns.
//
// SKIPPED unless set in your own shell (never committed, never printed):
//
//   PowerShell:
//     $env:EYYE24_LIVE_LOCATION_READS = 'true'
//     $env:EYYE24_LIVE_ACCESS_TOKEN   = '<TEST account token>'
//     $env:EYYE24_LIVE_FAMILY_ID      = '<id of a TEST family it belongs to>'
//     flutter test test/live/location_api_live_test.dart
//
// Optional:
//   EYYE24_LIVE_MEMBER_USER_ID   account id (user.id) of another member of
//                                that family: reads their location and
//                                tracking status
//   EYYE24_LIVE_NON_MEMBER_ACCESS_TOKEN
//                                an account NOT in that family: expects its
//                                family-locations read to be refused
//                                (403/404). The backend, not the app, must
//                                protect other people's locations.
//   EYYE24_LIVE_API_BASE_URL     default AppConfig.apiBaseUrl
//   EYYE24_LIVE_BATCH_PROBE=true Phase 2 contract discovery: POSTs only
//                                INVALID bodies to /locations/batch (no
//                                coordinates at all) and prints the
//                                validation errors — required fields, batch
//                                size limit, error format.
//
// Safety:
//   * Only GET requests are possible: _ReadOnlyGuard rejects any other
//     method before it leaves the process. Nothing here enables tracking,
//     uploads a location or changes sharing.
//   * The batch probe has its own guard (_ProbeOnlyGuard): POST to
//     /locations/batch only, and only bodies whose items carry NO latitude
//     or longitude — so the server cannot store a location from it.
//   * Output is pass/fail and each response's SHAPE (key names and value
//     types) — never values, so no coordinates, names or tokens.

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
import 'package:eyye24_app/features/location/data/location_remote_data_source.dart';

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

class _ReadOnlyGuard extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.method.toUpperCase() != 'GET') {
      handler.reject(
        DioException(
          requestOptions: options,
          message: 'Blocked: live location tests are read-only.',
        ),
      );
      return;
    }
    handler.next(options);
  }
}

/// The batch probe's guard: POST /locations/batch only, and only bodies
/// with no coordinates anywhere — whatever the server does with them, it
/// cannot store a location.
class _ProbeOnlyGuard extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final data = options.data;
    final items = data is Map ? data['locations'] : null;
    final safe =
        options.method.toUpperCase() == 'POST' &&
        options.path == ApiEndpoints.locationBatch &&
        items is List &&
        items.every(
          (i) =>
              i is Map &&
              !i.containsKey('latitude') &&
              !i.containsKey('longitude'),
        );
    if (!safe) {
      handler.reject(
        DioException(
          requestOptions: options,
          message:
              'Blocked: the batch probe only sends coordinate-free '
              'bodies to /locations/batch.',
        ),
      );
      return;
    }
    handler.next(options);
  }
}

/// Status, error KEYS and the backend's validation messages of a refused
/// probe (Laravel's messages name fields and limits, not values).
Future<void> _probe(
  String label,
  String token,
  String baseUrl,
  Object body,
) async {
  final dio =
      Dio(
          BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 30),
            receiveTimeout: const Duration(seconds: 30),
            validateStatus: (_) => true,
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
          ),
        )
        ..interceptors.addAll([
          _ProbeOnlyGuard(),
          AuthInterceptor(_MemoryAuthStorage(token)),
        ]);
  try {
    final response = await dio.post<dynamic>(
      ApiEndpoints.locationBatch,
      data: body,
    );
    final data = response.data;
    final errors = data is Map ? data['errors'] : null;
    final keys = errors is Map ? errors.keys.take(6).toList() : const [];
    final messages = errors is Map
        ? errors.values
              .expand((v) => v is List ? v : [v])
              .whereType<String>()
              .toSet()
              .take(6)
              .toList()
        : const [];
    debugPrint(
      'PROBE $label: HTTP ${response.statusCode}; '
      'message=${data is Map ? data['message'] : '(not JSON)'}; '
      'error keys=$keys; messages=$messages; shape=${_shape(data)}',
    );
  } on DioException catch (e) {
    debugPrint('PROBE $label: ${e.type.name} (${e.message})');
  } finally {
    dio.close();
  }
}

/// Remembers the TYPE of the last transport failure — `ApiClient` maps a
/// `DioExceptionType.unknown` to a bare `UnknownException`, which hides
/// the cause. Only types are kept: the cause's message can echo request
/// header values (the token).
class _CauseRecorder extends Interceptor {
  static String? lastCause;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    lastCause =
        '${err.type.name}'
        '${err.error == null ? '' : ' / ${err.error.runtimeType}'}'
        '${err.response == null ? ', no response received' : ''}';
    handler.next(err);
  }
}

/// Why [token] can't be sent as `Authorization: Bearer <token>`, or empty.
/// Describes problems by category and count only — never the token itself.
/// A Sanctum plain-text token looks like `<id>|<40 characters>`, all
/// printable ASCII with no spaces.
List<String> _tokenProblems(String token) {
  final lineBreaks = RegExp(r'[\r\n]').allMatches(token).length;
  final otherSpace = RegExp(r'[ \t]').allMatches(token).length;
  final nonAscii = token.runes.where((r) => r > 0x7E).length;
  final control = token.runes
      .where((r) => r < 0x20 && r != 0x0A && r != 0x0D && r != 0x09)
      .length;
  return [
    if (token.toLowerCase().startsWith('bearer '))
      'starts with "Bearer " — paste only the token; the app adds "Bearer"',
    if (token.startsWith('"') || token.startsWith("'"))
      'is wrapped in quotes — paste it without quotes',
    if (lineBreaks > 0)
      'contains $lineBreaks line break(s) — it was copied across lines',
    if (otherSpace > 0) 'contains $otherSpace space/tab character(s)',
    if (nonAscii > 0)
      'contains $nonAscii non-ASCII character(s) — e.g. "…" from a truncated '
          'copy, or a smart quote',
    if (control > 0) 'contains $control control character(s)',
  ];
}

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
          _CauseRecorder(),
        ]);
  return ApiClient(dio: dio);
}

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

Future<void> _reportShape(String label, ApiClient client, String path) async {
  _CauseRecorder.lastCause = null;
  try {
    final response = await client.get<dynamic>(
      path,
      options: Options(headers: {'Accept': 'application/json'}),
    );
    debugPrint(
      'SHAPE $label (${response.statusCode}): ${_shape(response.data)}',
    );
  } on AppException catch (e) {
    final status = switch (e) {
      ServerException(:final statusCode) => statusCode,
      UnauthorizedException(:final statusCode) => statusCode,
      _ => null,
    };
    final cause = _CauseRecorder.lastCause;
    debugPrint(
      'SHAPE $label: ${e.runtimeType} '
      '(${status == null ? 'no HTTP status' : 'HTTP $status'})'
      '${cause == null ? '' : ' — cause: $cause'}',
    );
  }
}

void main() {
  final env = Platform.environment;
  String? read(String key) {
    final value = env[key]?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  final optedIn = env['EYYE24_LIVE_LOCATION_READS'] == 'true';
  final token = read('EYYE24_LIVE_ACCESS_TOKEN');
  final familyId = read('EYYE24_LIVE_FAMILY_ID');
  final memberUserId = read('EYYE24_LIVE_MEMBER_USER_ID');
  final nonMemberToken = read('EYYE24_LIVE_NON_MEMBER_ACCESS_TOKEN');
  final batchProbe = env['EYYE24_LIVE_BATCH_PROBE'] == 'true';
  final baseUrl = read('EYYE24_LIVE_API_BASE_URL') ?? AppConfig.apiBaseUrl;

  final Object skip = optedIn && token != null && familyId != null
      ? false
      : 'Set EYYE24_LIVE_LOCATION_READS=true, EYYE24_LIVE_ACCESS_TOKEN and '
            'EYYE24_LIVE_FAMILY_ID to run (read-only).';

  group('Phase 1 location API (live, read-only)', () {
    late ApiClient client;
    late LocationRemoteDataSourceImpl source;
    setUpAll(() {
      // A token dart:io can't put in a header fails every request locally
      // (FormatException → DioExceptionType.unknown → UnknownException)
      // without reaching the server. Say so plainly instead.
      for (final (name, value) in [
        ('EYYE24_LIVE_ACCESS_TOKEN', token),
        ('EYYE24_LIVE_NON_MEMBER_ACCESS_TOKEN', nonMemberToken),
      ]) {
        if (value == null) continue;
        final problems = _tokenProblems(value);
        if (problems.isNotEmpty) {
          fail(
            '$name cannot be sent as an HTTP header (length ${value.length}): '
            '${problems.join('; ')}. Copy the access_token value again as a '
            'single line and re-run. Nothing was sent to the server.',
          );
        }
      }
      client = _client(token ?? '', baseUrl);
      source = LocationRemoteDataSourceImpl(client);
    });

    test('raw response shapes', () async {
      await _reportShape('GET status', client, ApiEndpoints.myLocationStatus);
      await _reportShape('GET me', client, ApiEndpoints.myLocation);
      await _reportShape('GET sharing', client, ApiEndpoints.locationSharing);
      await _reportShape(
        'GET family locations',
        client,
        ApiEndpoints.familyLocations(familyId!),
      );
      if (memberUserId != null) {
        await _reportShape(
          'GET member location',
          client,
          ApiEndpoints.familyMemberLocation(familyId, memberUserId),
        );
        await _reportShape(
          'GET member tracking-status',
          client,
          ApiEndpoints.familyMemberTrackingStatus(familyId, memberUserId),
        );
      }
    });

    test('the app parses every response', () async {
      final status = await source.fetchMyStatus();
      debugPrint(
        'parsed status: tracking=${status.trackingEnabled != null}, '
        'sharing=${status.sharingEnabled != null}, '
        'history=${status.historyEnabled != null} (fields present)',
      );
      await source.fetchMyLocation();
      final sharing = await source.fetchSharing();
      final myFamilyIds = {
        for (final family in await FamilyRemoteDataSourceImpl(
          client,
        ).fetchFamilies())
          family.id,
      };
      debugPrint(
        'parsed sharing: global present=${sharing.sharingEnabled != null}, '
        'family entries=${sharing.families.length}, '
        'entry for family $familyId present='
        '${sharing.families.containsKey(familyId)}, '
        'every family_group_id is one of my GET /families ids='
        '${sharing.families.keys.every(myFamilyIds.contains)}',
      );
      final locations = await source.fetchFamilyLocations(familyId!);
      debugPrint(
        'parsed family locations: ${locations.length} entries, '
        '${locations.where((l) => l.userId != null).length} with a user id, '
        '${locations.where((l) => l.hasCoordinates).length} with coordinates',
      );
    });

    test(
      'member location / tracking-status: correct ids, and a refusal only '
      'for a member who is not visible',
      () async {
        final id = memberUserId!;
        // Is [id] an ACCOUNT id (user.id) in this family — what the member
        // routes take — or a membership id (member_id)? Booleans only.
        final members = await FamilyRemoteDataSourceImpl(
          client,
        ).fetchMembers(familyId!);
        final byUser = members.where((m) => m.userId == id).firstOrNull;
        final byMembership = members.any((m) => m.id == id);
        final visible = await source.fetchFamilyLocations(familyId);
        final listed = visible.any((l) => l.userId == id);
        final listedWithCoords = visible.any(
          (l) => l.userId == id && l.hasCoordinates,
        );
        debugPrint(
          'member $id: is a user.id in family $familyId=${byUser != null}, '
          'is a member_id instead=$byMembership, '
          'status=${byUser?.status ?? 'n/a'}, '
          'in visible family locations=$listed '
          '(with coordinates=$listedWithCoords)',
        );
        expect(
          byUser,
          isNotNull,
          reason: byMembership
              ? '$id is a member_id (membership row), not a user.id: the '
                    'member routes take the ACCOUNT id. Use that member\'s '
                    'user.id in EYYE24_LIVE_MEMBER_USER_ID.'
              : '$id is not a member of family $familyId.',
        );

        Future<String> outcome(Future<Object?> Function() call) async {
          try {
            await call();
            return 'ok';
          } on UnauthorizedException catch (e) {
            return 'refused (${e.statusCode})';
          } on AppException catch (e) {
            return '${e.runtimeType}';
          }
        }

        final location = await outcome(
          () => source.fetchMemberLocation(familyId: familyId, userId: id),
        );
        final tracking = await outcome(
          () =>
              source.fetchMemberTrackingStatus(familyId: familyId, userId: id),
        );
        debugPrint('member $id: location=$location, tracking-status=$tracking');
        if (location.startsWith('refused') || tracking.startsWith('refused')) {
          // Correct privacy behaviour when the member has not turned on
          // tracking + global + this family's sharing — but then they must
          // not be visible in the family list either.
          expect(
            listedWithCoords,
            isFalse,
            reason:
                'Backend inconsistency: the member is visible with '
                'coordinates in /families/$familyId/locations, but their '
                'own location/status endpoint refuses access.',
          );
        }
      },
      skip: memberUserId == null
          ? 'Set EYYE24_LIVE_MEMBER_USER_ID to check.'
          : false,
    );

    test(
      'a non-member cannot read the family locations',
      () async {
        final outsider = LocationRemoteDataSourceImpl(
          _client(nonMemberToken!, baseUrl),
        );
        Object? error;
        try {
          await outsider.fetchFamilyLocations(familyId!);
        } catch (e) {
          error = e;
        }
        final status = switch (error) {
          ServerException(:final statusCode) => statusCode,
          UnauthorizedException(:final statusCode) => statusCode,
          _ => null,
        };
        expect(
          status == 403 || status == 404,
          isTrue,
          reason: error == null
              ? 'A NON-MEMBER WAS ALLOWED to read the family locations.'
              : 'Expected HTTP 403 or 404, got ${status ?? error.runtimeType}.',
        );
      },
      skip: nonMemberToken == null
          ? 'Set EYYE24_LIVE_NON_MEMBER_ACCESS_TOKEN to check.'
          : false,
    );
  }, skip: skip);

  test(
    'Phase 2 batch contract probe (coordinate-free invalid bodies only)',
    () async {
      const device = '__eyye24_contract_probe__';
      // Item without coordinates: shows which item fields are required.
      const item = {'event_uuid': '00000000-0000-4000-8000-000000000000'};
      await _probe('empty body', token!, baseUrl, <String, Object>{
        'locations': <Object>[],
      });
      await _probe('empty list', token, baseUrl, {
        'device_id': device,
        'locations': <Object>[],
      });
      await _probe('one item, no coordinates', token, baseUrl, {
        'device_id': device,
        'locations': [item],
      });
      // Oversized list of coordinate-free items: shows a max-items rule.
      await _probe('1001 items, no coordinates', token, baseUrl, {
        'device_id': device,
        'locations': List.filled(1001, item),
      });
    },
    skip: batchProbe && token != null
        ? false
        : 'Set EYYE24_LIVE_BATCH_PROBE=true and EYYE24_LIVE_ACCESS_TOKEN.',
  );
}
