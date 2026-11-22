import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../profile/presentation/screens/profile_screen.dart'
    show maskMobile;
import '../../../subscription/presentation/providers/plan_prompt_controller.dart';
import '../providers/auth_flow_controller.dart';
import '../widgets/auth_layout.dart';
import '../../../../core/theme/app_colors.dart';

const _otpLength = 6;

class OtpVerificationScreen extends ConsumerStatefulWidget {
  const OtpVerificationScreen({super.key});
  @override
  ConsumerState<OtpVerificationScreen> createState() =>
      _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends ConsumerState<OtpVerificationScreen> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  bool _verified = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _code.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _verify() async {
    final state = ref.read(authFlowProvider);
    if (_verified ||
        state.isVerifyingOtp ||
        state.isRequestingOtp ||
        _code.text.length != _otpLength) {
      return;
    }
    FocusScope.of(context).unfocus();
    final result = await ref
        .read(authFlowProvider.notifier)
        .verifyOtp(_code.text);
    if (!mounted) return;
    if (result == null) {
      // The field only becomes focusable again after the next rebuild.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
      return;
    }
    setState(() => _verified = true);
    if (!result.isProfileComplete) {
      context.go(RoutePaths.authProfileSetup);
      return;
    }
    // Home with an active plan, otherwise the optional plan prompt.
    final route = await ref.read(planPromptProvider.notifier).landingRoute();
    if (mounted) context.go(route);
  }

  void _changeNumber() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.authMobileNumber);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authFlowProvider);
    final busy = state.isVerifyingOtp || state.isRequestingOtp;
    final mobile = ref.read(authFlowProvider.notifier).e164Mobile;
    final error =
        state.otpError ??
        state.requestError ??
        (state.isOtpExpired
            ? 'This code has expired. Resend to get a new one.'
            : null);
    return PopScope(
      // Leaving mid-verify would strand a session that then gets created
      // with no screen left to navigate from it.
      canPop: !state.isVerifyingOtp,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) ref.read(authFlowProvider.notifier).clearOtpStepErrors();
      },
      child: AuthLayout(
        dense: true,
        showBack: true,
        children: [
          const _CenteredText(
            'We just sent an SMS',
            style: AppTextStyles.headlineMedium,
          ),
          const SizedBox(height: 8),
          _CenteredText(
            'Enter the security code we sent to',
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  maskMobile(mobile),
                  style: AppTextStyles.bodyLarge.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Change mobile number',
                icon: const Icon(Icons.edit_outlined, size: 18),
                color: AppColors.primary,
                onPressed: busy ? null : _changeNumber,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _OtpInput(
            controller: _code,
            focusNode: _focus,
            // Stays enabled during a resend so the keyboard doesn't drop.
            enabled: !state.isVerifyingOtp && !_verified,
            hasError: state.otpError != null,
            onChanged: (_) {
              if (state.otpError != null) {
                ref.read(authFlowProvider.notifier).clearOtpStepErrors();
              }
              setState(() {});
            },
            onSubmitted: _verify,
          ),
          if (error != null) ...[
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: _CenteredText(
                error,
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
              ),
            ),
          ],
          const SizedBox(height: 20),
          AuthButton(
            label: 'Verify',
            loading: state.isVerifyingOtp || _verified,
            onPressed: !busy && !_verified && _code.text.length == _otpLength
                ? _verify
                : null,
          ),
          const SizedBox(height: 16),
          if (!_verified) ...[
            _CenteredText(
              "Didn't receive code?",
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            Center(
              child: TextButton(
                style: TextButton.styleFrom(
                  disabledForegroundColor: AppColors.textSecondary,
                ),
                onPressed: state.canResend && !busy
                    ? () => ref.read(authFlowProvider.notifier).resendOtp()
                    : null,
                child: Text(
                  state.isRequestingOtp
                      ? 'Sending OTP...'
                      : state.canResend
                      ? 'Resend OTP'
                      : 'Resend - ${_formatDuration(state.resendCooldownSeconds)}',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// [AuthLayout]'s column is start-aligned, so text needs the full width for
/// centering to apply.
class _CenteredText extends StatelessWidget {
  const _CenteredText(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Text(text, textAlign: TextAlign.center, style: style),
  );
}

/// Six boxes drawn over one transparent field, so paste and SMS autofill
/// hit a single input and backspace needs no focus hand-off between boxes.
class _OtpInput extends StatelessWidget {
  const _OtpInput({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.hasError,
    required this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final bool hasError;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final code = controller.text;
    final active = focusNode.hasFocus
        ? code.length.clamp(0, _otpLength - 1)
        : null;
    return Stack(
      children: [
        ExcludeSemantics(
          child: Row(
            spacing: 8,
            children: [
              for (var i = 0; i < _otpLength; i++)
                Expanded(
                  child: _OtpCell(
                    key: ValueKey('otp-cell-$i'),
                    digit: i < code.length ? code[i] : '',
                    active: i == active,
                    hasError: hasError,
                  ),
                ),
            ],
          ),
        ),
        Positioned.fill(
          child: TextSelectionTheme(
            data: const TextSelectionThemeData(
              selectionColor: Colors.transparent,
            ),
            child: Semantics(
              label: 'Security code',
              child: TextFormField(
                controller: controller,
                focusNode: focusNode,
                enabled: enabled,
                autofocus: true,
                // Reveals Verify too, not just the boxes, above the keyboard.
                scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 170),
                showCursor: false,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: const [_OtpInputFormatter()],
                style: const TextStyle(color: Colors.transparent),
                // Spelled out: the global theme's state borders would
                // otherwise draw over the boxes.
                decoration: const InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                ),
                // There's no visible caret, so keep it where typing continues.
                onTap: () => controller.selection = TextSelection.collapsed(
                  offset: controller.text.length,
                ),
                onChanged: onChanged,
                onFieldSubmitted: (_) => onSubmitted(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _OtpCell extends StatelessWidget {
  const _OtpCell({
    super.key,
    required this.digit,
    required this.active,
    required this.hasError,
  });

  final String digit;
  final bool active;
  final bool hasError;

  @override
  Widget build(BuildContext context) => Container(
    height: 56,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: hasError
            ? AppColors.error
            : active
            ? AppColors.primary
            : AppColors.borderStrong,
        width: active ? 2 : 1,
      ),
    ),
    child: Text(
      digit,
      style: AppTextStyles.numericLarge.copyWith(color: AppColors.textPrimary),
    ),
  );
}

/// Keeps digits only, at most [_otpLength]. A full code pasted over a partly
/// typed one replaces it rather than being cut off by what's already there.
class _OtpInputFormatter extends TextInputFormatter {
  const _OtpInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final inserted = digits.startsWith(oldValue.text)
        ? digits.substring(oldValue.text.length)
        : digits;
    final code = inserted.length >= _otpLength ? inserted : digits;
    final text = code.length > _otpLength
        ? code.substring(0, _otpLength)
        : code;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// `56` → `00:56`.
String _formatDuration(int seconds) =>
    '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
    '${(seconds % 60).toString().padLeft(2, '0')}';
