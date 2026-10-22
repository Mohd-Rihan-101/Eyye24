import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/profile_photo_picker.dart';
import '../../data/profile_remote_data_source.dart';
import '../../data/profile_repository.dart';

/// Dependency wiring for the profile feature. Reuses the authenticated
/// [authApiClientProvider] — no second Dio client, no token handling here.
final profileRemoteDataSourceProvider = Provider<ProfileRemoteDataSource>((
  ref,
) {
  return ProfileRemoteDataSourceImpl(ref.watch(authApiClientProvider));
});

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  return ProfileRepository(ref.watch(profileRemoteDataSourceProvider));
});

final profilePhotoPickerProvider = Provider<ProfilePhotoPicker>((ref) {
  return ImagePickerProfilePhotoPicker();
});
