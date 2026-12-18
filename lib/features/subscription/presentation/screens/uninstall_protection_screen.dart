import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../../auth/presentation/widgets/country_code_field.dart';
import '../../domain/guardian_contact.dart';
import '../providers/plan_access_provider.dart';
import '../providers/subscription_flow_controller.dart';
import '../widgets/subscription_widgets.dart';

/// Uninstall Protection: collect 2 guardian numbers.
///
/// UI/state only — no guardian-contacts API exists yet, so valid numbers
/// are kept in [subscriptionFlowProvider] for this flow and nothing claims
/// they were saved to the backend.
class UninstallProtectionScreen extends ConsumerStatefulWidget {
  const UninstallProtectionScreen({super.key});

  @override
  ConsumerState<UninstallProtectionScreen> createState() =>
      _UninstallProtectionScreenState();
}

class _UninstallProtectionScreenState
    extends ConsumerState<UninstallProtectionScreen> {
  late final TextEditingController _firstController;
  late final TextEditingController _secondController;
  late String _firstCode;
  late String _secondCode;

  /// Errors appear once Save & Continue has been tapped, then update live.
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    final flow = ref.read(subscriptionFlowProvider);
    _firstController = TextEditingController(text: flow.firstGuardian?.number);
    _secondController = TextEditingController(
      text: flow.secondGuardian?.number,
    );
    _firstCode = flow.firstGuardian?.countryCode ?? '+91';
    _secondCode = flow.secondGuardian?.countryCode ?? '+91';
  }

  @override
  void dispose() {
    _firstController.dispose();
    _secondController.dispose();
    super.dispose();
  }

  GuardianContact get _first =>
      GuardianContact(countryCode: _firstCode, number: _firstController.text);
  GuardianContact get _second =>
      GuardianContact(countryCode: _secondCode, number: _secondController.text);

  ({String? first, String? second}) get _errors => validateGuardianPair(
    first: _first,
    second: _second,
    ownMobileE164: ref.read(authSessionProvider).user?.mobile,
  );

  void _submit() {
    setState(() => _submitted = true);
    final errors = _errors;
    if (errors.first != null || errors.second != null) return;
    FocusScope.of(context).unfocus();
    ref.read(subscriptionFlowProvider.notifier).setGuardians(_first, _second);
    // The plans are for Safe Circle admins only. Everyone else keeps the
    // numbers (in memory, as before) and goes back — never to the plans.
    if (ref.read(planAccessProvider) == PlanAccess.admin) {
      context.push(RoutePaths.securityPlans);
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Guardian numbers entered on this device.'),
        ),
      );
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    final errors = _submitted ? _errors : (first: null, second: null);
    return AuthLayout(
      compact: true,
      showBack: true,
      children: [
        const SubscriptionHeading(
          leading: AppIconBadge(
            icon: Icons.shield_rounded,
            size: AppIconBadgeSize.large,
          ),
          title: 'Protect Your Account',
          subtitle: 'Add 2 guardian numbers for additional security.',
        ),
        const SizedBox(height: 20),
        AppCard(
          tone: AppCardTone.cream,
          radius: 18,
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.lock_outline_rounded,
                size: 20,
                color: AppColors.warning,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'If someone tries to uninstall EYYE24 or change critical '
                  'settings, a verification code goes to your guardians — '
                  'not to this phone.',
                  style: AppTextStyles.bodySmall.copyWith(
                    height: 1.45,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const AuthFieldLabel('Guardian Contact 1'),
        _GuardianNumberField(
          fieldKey: const ValueKey('guardian-1'),
          controller: _firstController,
          countryCode: _firstCode,
          errorText: errors.first,
          textInputAction: TextInputAction.next,
          onCountryChanged: (code) => setState(() => _firstCode = code),
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 18),
        const AuthFieldLabel('Guardian Contact 2'),
        _GuardianNumberField(
          fieldKey: const ValueKey('guardian-2'),
          controller: _secondController,
          countryCode: _secondCode,
          errorText: errors.second,
          textInputAction: TextInputAction.done,
          onCountryChanged: (code) => setState(() => _secondCode = code),
          onChanged: () => setState(() {}),
          onSubmitted: _submit,
        ),
        const SizedBox(height: 28),
        AuthButton(label: 'Save & Continue', onPressed: _submit),
      ],
    );
  }
}

/// Mobile field with the Login screen's country-code prefix selector.
class _GuardianNumberField extends StatelessWidget {
  const _GuardianNumberField({
    required this.fieldKey,
    required this.controller,
    required this.countryCode,
    required this.errorText,
    required this.textInputAction,
    required this.onCountryChanged,
    required this.onChanged,
    this.onSubmitted,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String countryCode;
  final String? errorText;
  final TextInputAction textInputAction;
  final ValueChanged<String> onCountryChanged;
  final VoidCallback onChanged;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
    key: fieldKey,
    controller: controller,
    keyboardType: TextInputType.phone,
    textInputAction: textInputAction,
    autofillHints: const [AutofillHints.telephoneNumberNational],
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(15),
    ],
    decoration: InputDecoration(
      hintText: 'Enter mobile number',
      errorText: errorText,
      prefixIcon: Padding(
        padding: const EdgeInsets.only(left: 12, right: 8),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: countryCode,
            items: [
              for (final option in CountryCodes.options)
                DropdownMenuItem(value: option.code, child: Text(option.code)),
            ],
            onChanged: (code) {
              if (code != null) onCountryChanged(code);
            },
          ),
        ),
      ),
    ),
    onChanged: (_) => onChanged(),
    onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
  );
}
