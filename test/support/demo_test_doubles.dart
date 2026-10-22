import 'package:dio/dio.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';

/// In-memory [LocalStore].
class FakeLocalStore implements LocalStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// Records every HTTP request the app's shared API client attempts, and
/// fails it before it leaves the process. A test asserts [requests] is
/// empty to prove a demo action made no backend call.
class RecordingInterceptor extends Interceptor {
  final List<String> requests = [];

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    requests.add('${options.method} ${options.path}');
    handler.reject(
      DioException(requestOptions: options, message: 'Blocked in test.'),
    );
  }
}

/// Routes the app's single authenticated API client through [recorder], so
/// any real remote data source left un-faked would be caught.
Override recordApiCalls(RecordingInterceptor recorder) =>
    authApiClientProvider.overrideWithValue(
      ApiClient(interceptors: [recorder]),
    );
