import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/router/route_paths.dart';
import '../providers/auth_flow_controller.dart';
import '../widgets/auth_layout.dart';
import '../../../../core/theme/app_colors.dart';

class OtpVerificationScreen extends ConsumerStatefulWidget {
  const OtpVerificationScreen({super.key});
  @override
  ConsumerState<OtpVerificationScreen> createState() =>
      _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends ConsumerState<OtpVerificationScreen> {
  final _code = TextEditingController();
  bool _verified = false;
  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final state = ref.read(authFlowProvider);
    if (_verified ||
        state.isVerifyingOtp ||
        state.isRequestingOtp ||
        _code.text.length != 6) {
      return;
    }
    FocusScope.of(context).unfocus();
    final result = await ref.read(authFlowProvider.notifier).verifyOtp(_code.text);
    if (!mounted || result == null) return;
    setState(() => _verified = true);
    context.go(
      result.isProfileComplete
          ? RoutePaths.home
          : RoutePaths.authProfileSetup,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authFlowProvider);
    final busy = state.isVerifyingOtp || state.isRequestingOtp;
    return AuthLayout(
      children: [
        AuthHeading(
          'Verify OTP',
          'Enter the six-digit OTP for ${state.countryCode} ${state.mobileNumber}',
        ),
        Semantics(
          liveRegion: true,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _verified
                  ? 'Mobile number verified successfully.'
                  : 'Enter the 6-digit code sent to your mobile number.',
              style: const TextStyle(
                fontSize: 13,
                height: 1.5,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 26),
        const Text('OTP', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        TextFormField(
          controller: _code,
          enabled: !busy && !_verified,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          decoration: InputDecoration(
            hintText: 'Enter six-digit OTP',
            errorText: state.otpError,
          ),
          onChanged: (_) => setState(() {}),
          onFieldSubmitted: (_) => _verify(),
        ),
        const SizedBox(height: 24),
        AuthButton(
          label: _verified ? 'Verified' : 'Verify And Continue',
          loading: state.isVerifyingOtp,
          onPressed: !busy && !_verified && _code.text.length == 6
              ? _verify
              : null,
        ),
        const SizedBox(height: 16),
        Center(
          child: TextButton(
            onPressed: busy
                ? null
                : () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go(RoutePaths.authMobileNumber);
                    }
                  },
            child: const Text('Change mobile number'),
          ),
        ),
        if (!_verified)
          Center(
            child: TextButton(
              onPressed: state.canResend && !busy
                  ? () => ref.read(authFlowProvider.notifier).resendOtp()
                  : null,
              child: Text(
                state.isRequestingOtp
                    ? 'Generating OTP...'
                    : state.canResend
                    ? 'Resend OTP'
                    : 'Resend OTP in ${state.resendCooldownSeconds}s',
              ),
            ),
          ),
        if (state.requestError != null)
          Text(state.requestError!, style: const TextStyle(color: AppColors.error)),
      ],
    );
  }
}
