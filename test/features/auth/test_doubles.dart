import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/auth/data/auth_local_storage.dart';
import 'package:eyye24_app/features/auth/data/auth_remote_data_source.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/profile/data/profile_photo_picker.dart';
import 'package:eyye24_app/features/profile/data/profile_remote_data_source.dart';
import 'package:eyye24_app/features/profile/domain/profile_update.dart';

/// In-memory [AuthLocalStorage] fake for tests - no real secure storage.
class FakeAuthLocalStorage implements AuthLocalStorage {
  String? token;
  String? tokenType;

  @override
  Future<void> saveToken({required String accessToken, String? tokenType}) async {
    token = accessToken;
    this.tokenType = tokenType;
  }

  @override
  Future<String?> readAccessToken() async => token;

  @override
  Future<String?> readTokenType() async => tokenType;

  @override
  Future<void> clear() async {
    token = null;
    tokenType = null;
  }
}

/// Configurable [AuthRemoteDataSource] fake.
///
/// Every method records its calls so tests can assert exactly what was
/// sent (e.g. the mobile number really is E.164). Default behavior for
/// [verifyOtp] throws — there is deliberately no built-in "magic OTP" here,
/// mirroring the fact the real app has none either.
class FakeAuthRemoteDataSource implements AuthRemoteDataSource {
  Future<SendOtpResult> Function(String mobile)? sendOtpImpl;
  Future<SendOtpResult> Function(String mobile)? resendOtpImpl;
  Future<VerifyOtpResult> Function({required String mobile, required String otp})?
  verifyOtpImpl;
  Future<MeResult> Function()? fetchMeImpl;
  Future<void> Function()? logoutImpl;

  final List<String> sendOtpCalls = [];
  final List<String> resendOtpCalls = [];
  final List<({String mobile, String otp})> verifyOtpCalls = [];
  int fetchMeCallCount = 0;
  int logoutCallCount = 0;

  @override
  Future<SendOtpResult> sendOtp(String mobile) async {
    sendOtpCalls.add(mobile);
    if (sendOtpImpl != null) return sendOtpImpl!(mobile);
    return const SendOtpResult(expiresIn: 300, resendAfter: 60);
  }

  @override
  Future<SendOtpResult> resendOtp(String mobile) async {
    resendOtpCalls.add(mobile);
    if (resendOtpImpl != null) return resendOtpImpl!(mobile);
    return const SendOtpResult(expiresIn: 300, resendAfter: 60);
  }

  @override
  Future<VerifyOtpResult> verifyOtp({
    required String mobile,
    required String otp,
  }) async {
    verifyOtpCalls.add((mobile: mobile, otp: otp));
    if (verifyOtpImpl != null) return verifyOtpImpl!(mobile: mobile, otp: otp);
    throw const ValidationException('Invalid or expired OTP.');
  }

  @override
  Future<MeResult> fetchMe() async {
    fetchMeCallCount++;
    if (fetchMeImpl != null) return fetchMeImpl!();
    throw const UnauthorizedException('Unauthorized.', statusCode: 401);
  }

  @override
  Future<void> logout() async {
    logoutCallCount++;
    if (logoutImpl != null) return logoutImpl!();
  }
}

const testAuthUser = AuthUser(
  id: 1,
  mobile: '+919876543210',
  name: null,
  email: null,
  mobileVerifiedAt: '2026-01-01T00:00:00Z',
  gender: null,
  status: 'active',
);

const testAuthUserComplete = AuthUser(
  id: 1,
  mobile: '+919876543210',
  name: 'Asha Verma',
  email: null,
  mobileVerifiedAt: '2026-01-01T00:00:00Z',
  gender: null,
  status: 'active',
);

/// Configurable [ProfileRemoteDataSource] fake that records every request.
/// Default behavior succeeds; set [updateProfileImpl] to throw instead.
class FakeProfileRemoteDataSource implements ProfileRemoteDataSource {
  Future<void> Function(ProfileUpdateRequest request)? updateProfileImpl;
  final List<ProfileUpdateRequest> updateProfileCalls = [];

  @override
  Future<void> updateProfile(ProfileUpdateRequest request) async {
    updateProfileCalls.add(request);
    if (updateProfileImpl != null) return updateProfileImpl!(request);
  }
}

/// [ProfilePhotoPicker] fake returning [next] (null = user cancelled).
class FakeProfilePhotoPicker implements ProfilePhotoPicker {
  FakeProfilePhotoPicker([this.next]);
  ProfilePhotoFile? next;

  @override
  Future<ProfilePhotoFile?> pickFromGallery() async => next;
}

/// What `/me` returns once the profile has been saved.
const testAuthUserProfiled = AuthUser(
  id: 1,
  mobile: '+919876543210',
  name: 'Asha Verma',
  email: null,
  mobileVerifiedAt: '2026-01-01T00:00:00Z',
  gender: 'female',
  status: 'active',
  ageGroup: 'adult',
  relationship: 'mother',
);
