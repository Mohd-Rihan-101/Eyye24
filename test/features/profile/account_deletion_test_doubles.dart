import 'package:eyye24_app/features/profile/data/account_deletion_remote_data_source.dart';

/// Records Account Deletion API calls. Both succeed unless an `*Impl` says
/// otherwise.
class FakeAccountDeletionRemoteDataSource
    implements AccountDeletionRemoteDataSource {
  Future<void> Function()? sendOtpImpl;
  Future<void> Function(String otp)? deleteAccountImpl;

  int sendOtpCallCount = 0;
  final List<String> deleteAccountCalls = [];

  @override
  Future<void> sendOtp() async {
    sendOtpCallCount++;
    await sendOtpImpl?.call();
  }

  @override
  Future<void> deleteAccount({required String otp}) async {
    deleteAccountCalls.add(otp);
    await deleteAccountImpl?.call(otp);
  }
}
