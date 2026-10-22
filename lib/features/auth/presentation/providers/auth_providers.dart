import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/network/interceptors/auth_interceptor.dart';
import '../../data/auth_local_storage.dart';
import '../../data/auth_remote_data_source.dart';
import '../../data/auth_repository.dart';

/// Dependency wiring for the auth feature: local storage -> API client (with
/// the auth-attaching interceptor) -> remote data source -> repository.
/// UI/controllers depend only on [authRepositoryProvider].
final authLocalStorageProvider = Provider<AuthLocalStorage>((ref) {
  return SecureAuthLocalStorage();
});

/// The single authenticated [ApiClient]: [AuthInterceptor] attaches the
/// stored bearer token to every non-public request. Other features (e.g.
/// Profile) reuse this client instead of building a second one.
final authApiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    interceptors: [AuthInterceptor(ref.watch(authLocalStorageProvider))],
  );
});

final authRemoteDataSourceProvider = Provider<AuthRemoteDataSource>((ref) {
  return AuthRemoteDataSourceImpl(ref.watch(authApiClientProvider));
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    remote: ref.watch(authRemoteDataSourceProvider),
    local: ref.watch(authLocalStorageProvider),
  );
});
