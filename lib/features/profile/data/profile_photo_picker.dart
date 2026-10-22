import 'package:image_picker/image_picker.dart';

import '../domain/profile_update.dart';

/// Lets the user choose a profile photo. Abstracted so widget tests can
/// supply a fake instead of opening the platform gallery.
abstract class ProfilePhotoPicker {
  /// Returns the chosen photo, or null if the user cancelled. Does not
  /// validate it — see [validateProfilePhoto].
  Future<ProfilePhotoFile?> pickFromGallery();
}

class ImagePickerProfilePhotoPicker implements ProfilePhotoPicker {
  ImagePickerProfilePhotoPicker({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<ProfilePhotoFile?> pickFromGallery() async {
    // No resizing/re-encoding: the original file is validated and uploaded
    // as-is, so the user's image is never silently altered.
    final file = await _picker.pickImage(source: ImageSource.gallery);
    if (file == null) return null;
    return ProfilePhotoFile(
      path: file.path,
      fileName: file.name,
      sizeBytes: await file.length(),
    );
  }
}
