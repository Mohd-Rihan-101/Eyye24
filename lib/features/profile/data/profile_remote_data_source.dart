import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/profile_update.dart';

/// Talks to the real Profile API. Abstracted so tests can supply a fake
/// instead of hitting the network.
abstract class ProfileRemoteDataSource {
  /// `POST /profile` as multipart/form-data. Completes normally on a 2xx
  /// response; throws an `AppException` otherwise. The response body isn't
  /// relied on — callers re-read the user from `GET /me`.
  Future<void> updateProfile(ProfileUpdateRequest request);
}

class ProfileRemoteDataSourceImpl implements ProfileRemoteDataSource {
  ProfileRemoteDataSourceImpl(this._client);

  /// The shared authenticated client — its `AuthInterceptor` attaches the
  /// bearer token, so nothing here touches the token.
  final ApiClient _client;

  @override
  Future<void> updateProfile(ProfileUpdateRequest request) async {
    await _client.post<dynamic>(
      ApiEndpoints.profile,
      data: await buildProfileFormData(request),
      options: Options(headers: {'Accept': 'application/json'}),
    );
  }
}

/// Builds the multipart body. Dio's [FormData] generates the boundary and
/// the `multipart/form-data` content type. `profile_photo` is only added
/// when a photo was actually picked.
Future<FormData> buildProfileFormData(ProfileUpdateRequest request) async {
  final formData = FormData.fromMap(request.toFields());
  final photo = request.photo;
  if (photo != null) {
    formData.files.add(
      MapEntry(
        'profile_photo',
        await MultipartFile.fromFile(
          photo.path,
          filename: photo.fileName,
          contentType: DioMediaType.parse(photo.mimeType),
        ),
      ),
    );
  }
  return formData;
}
