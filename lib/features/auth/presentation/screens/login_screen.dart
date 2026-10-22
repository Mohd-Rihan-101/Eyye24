import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../providers/auth_flow_controller.dart';
import '../widgets/auth_layout.dart';
import '../widgets/country_code_field.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  late final TextEditingController _numberController;
  bool _touched = false;
  @override
  void initState() {
    super.initState();
    _numberController = TextEditingController(
      text: ref.read(authFlowProvider).mobileNumber,
    );
  }

  @override
  void dispose() {
    _numberController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final state = ref.read(authFlowProvider);
    if (state.isRequestingOtp ||
        validateMobileNumber(state.countryCode, state.mobileNumber) != null) {
      return;
    }
    FocusScope.of(context).unfocus();
    final success = await ref.read(authFlowProvider.notifier).requestOtp();
    if (success && mounted) context.push(RoutePaths.authOtp);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authFlowProvider);
    final error = validateMobileNumber(state.countryCode, state.mobileNumber);
    return AuthLayout(
      children: [
        const AuthHeading(
          'Login',
          'Enter your mobile number to receive an OTP.',
        ),
        const Text(
          'Mobile Number',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        TextFormField(
          controller: _numberController,
          enabled: !state.isRequestingOtp,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.telephoneNumberNational],
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(15),
          ],
          decoration: InputDecoration(
            hintText: 'Enter mobile number',
            errorText: state.requestError ?? (_touched ? error : null),
            prefixIcon: Padding(
              padding: const EdgeInsets.only(left: 12, right: 8),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: state.countryCode,
                  items: CountryCodes.options
                      .map(
                        (option) => DropdownMenuItem(
                          value: option.code,
                          child: Text(option.code),
                        ),
                      )
                      .toList(),
                  onChanged: state.isRequestingOtp
                      ? null
                      : (code) {
                          if (code != null) {
                            ref
                                .read(authFlowProvider.notifier)
                                .updateCountryCode(code);
                          }
                        },
                ),
              ),
            ),
          ),
          onChanged: (value) {
            ref.read(authFlowProvider.notifier).updateMobileNumber(value);
            setState(() => _touched = true);
          },
          onFieldSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 24),
        AuthButton(
          label: 'Send OTP',
          loading: state.isRequestingOtp,
          onPressed: error == null && !state.isRequestingOtp ? _submit : null,
        ),
        const SizedBox(height: 22),
        const Center(
          child: Text(
            'Login securely using your registered mobile\nnumber.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, height: 1.5),
          ),
        ),
      ],
    );
  }
}
