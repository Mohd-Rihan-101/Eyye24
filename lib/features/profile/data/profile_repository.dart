import '../domain/profile_update.dart';
import 'profile_remote_data_source.dart';

/// Single entry point the presentation layer uses for profile writes —
/// controllers never call [ProfileRemoteDataSource] directly.
///
/// Reading the profile back is deliberately not here: the existing
/// `GET /me` (via `AuthRepository`/`AuthSessionController`) already returns
/// it, so there is exactly one `/me` implementation.
class ProfileRepository {
  ProfileRepository(this._remote);

  final ProfileRemoteDataSource _remote;

  Future<void> updateProfile(ProfileUpdateRequest request) =>
      _remote.updateProfile(request);
}
