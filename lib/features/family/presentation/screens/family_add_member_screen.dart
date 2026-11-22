import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../domain/family_invitation.dart';
import '../../domain/family_member.dart';
import '../providers/family_controller.dart';
import '../providers/family_invitation_providers.dart';
import '../providers/family_members_draft.dart';
import 'family_members_screen.dart' show permissionLevelLabel;
import '../../../../core/theme/app_colors.dart';

String? _validateMobile(String value) {
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return 'Enter a mobile number';
  if (digits.length != 10) return 'Enter a valid 10-digit mobile number';
  return null;
}

/// "Add Family Member" form: Name, Mobile Number, Relationship, Permission
/// Level.
///
/// A valid submit sends the real `POST /families/{id}/invitations` (the
/// backend sends the SMS) and, only once the backend has confirmed it,
/// moves to "Invitation Sent". Never retried automatically.
class FamilyAddMemberScreen extends ConsumerStatefulWidget {
  const FamilyAddMemberScreen({super.key, this.familyId});

  /// The family just created in onboarding; null falls back to the user's
  /// first family.
  final String? familyId;

  @override
  ConsumerState<FamilyAddMemberScreen> createState() =>
      _FamilyAddMemberScreenState();
}

class _FamilyAddMemberScreenState extends ConsumerState<FamilyAddMemberScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _mobileController = TextEditingController();
  FamilyRelationship? _relationship;
  PermissionLevel? _permissionLevel;
  bool _touched = false;

  @override
  void dispose() {
    _nameController.dispose();
    _mobileController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _touched = true);
    final formValid = _formKey.currentState?.validate() ?? false;
    if (!formValid || _permissionLevel == null) return;
    FocusScope.of(context).unfocus();

    final familyId =
        widget.familyId ?? ref.read(familyProvider).primaryGroup?.id;
    final result = await ref
        .read(familyInviteProvider.notifier)
        .send(
          familyId: familyId,
          name: _nameController.text,
          mobile: '$defaultCountryCode${_mobileController.text.trim()}',
          relationship: _relationship,
          permission: _permissionLevel,
        );
    if (!mounted) return;
    switch (result.outcome) {
      case InviteOutcome.sent:
        final invitation = SentFamilyInvitation(
          familyId: familyId!,
          mobile: result.mobile!,
          relationship: _relationship!,
          permission: _permissionLevel!,
          sent: result.sent!,
        );
        ref.read(sentInvitationsProvider.notifier).add(invitation);
        context.push(RoutePaths.familySetupInvitationSent, extra: invitation);
      case InviteOutcome.sessionExpired:
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Your session has expired. Please log in again.'),
            ),
          );
        context.go(RoutePaths.authMobileNumber);
      case InviteOutcome.invalid:
      case InviteOutcome.failed:
      case InviteOutcome.busy:
        break; // Errors are rendered from state.
    }
  }

  @override
  Widget build(BuildContext context) {
    final invite = ref.watch(familyInviteProvider);
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return AuthLayout(
      compact: true,
      showBack: true,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, 14 * (1 - t)),
              child: child,
            ),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add Family Member',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: 6),
              Text(
                'Enter their details and choose what they can see.',
                style: TextStyle(fontSize: 15, color: Color(0xFF626268)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AuthFieldLabel('Name'),
              TextFormField(
                controller: _nameController,
                keyboardType: TextInputType.name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  hintText: "Enter member's full name",
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? "Enter the member's name"
                    : null,
                forceErrorText: invite.fieldErrors['name'],
                enabled: !invite.isSending,
                onChanged: (_) {
                  ref.read(familyInviteProvider.notifier).clearErrors();
                  setState(() => _touched = true);
                },
              ),
              const SizedBox(height: 16),
              const AuthFieldLabel('Mobile Number'),
              TextFormField(
                controller: _mobileController,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: const InputDecoration(
                  hintText: 'Enter mobile number',
                  prefixText: '+91  ',
                ),
                validator: (value) => _validateMobile(value ?? ''),
                forceErrorText: invite.fieldErrors['mobile'],
                enabled: !invite.isSending,
                onChanged: (_) {
                  ref.read(familyInviteProvider.notifier).clearErrors();
                  setState(() => _touched = true);
                },
              ),
              const SizedBox(height: 16),
              const AuthFieldLabel('Relationship'),
              AuthSelectField(
                hint: 'Select Relationship',
                value: _relationship?.label,
                options: [
                  for (final option in FamilyRelationship.values) option.label,
                ],
                onChanged: (label) {
                  if (invite.isSending) return;
                  ref.read(familyInviteProvider.notifier).clearErrors();
                  setState(
                    () => _relationship = FamilyRelationship.values
                        .where((option) => option.label == label)
                        .firstOrNull,
                  );
                },
                validator: (value) =>
                    value == null ? 'Select a relationship' : null,
                errorText: invite.fieldErrors['relationship'],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const AuthFieldLabel('Permission Level'),
        _PermissionLevelSelector(
          value: _permissionLevel,
          onChanged: (level) {
            if (invite.isSending) return;
            ref.read(familyInviteProvider.notifier).clearErrors();
            setState(() => _permissionLevel = level);
          },
        ),
        if (_touched && _permissionLevel == null)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Select a permission level',
              style: TextStyle(fontSize: 12.5, color: AppColors.error),
            ),
          )
        else if (invite.fieldErrors['permission'] case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              error,
              style: const TextStyle(fontSize: 12.5, color: AppColors.error),
            ),
          ),
        if (invite.error case final error?) ...[
          const SizedBox(height: 16),
          Text(error, style: const TextStyle(color: AppColors.error)),
        ],
        const SizedBox(height: 28),
        AuthButton(
          label: 'Send Invite',
          loading: invite.isSending,
          onPressed: _submit,
        ),
      ],
    );
  }
}

class _PermissionLevelSelector extends StatelessWidget {
  const _PermissionLevelSelector({
    required this.value,
    required this.onChanged,
  });

  final PermissionLevel? value;
  final ValueChanged<PermissionLevel> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final level in PermissionLevel.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _PermissionOption(
            level: level,
            selected: value == level,
            onTap: () => onChanged(level),
          ),
        ),
    ],
  );
}

class _PermissionOption extends StatelessWidget {
  const _PermissionOption({
    required this.level,
    required this.selected,
    required this.onTap,
  });

  final PermissionLevel level;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? AppColors.primarySoft : Colors.white,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.borderStrong,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            const SizedBox(width: 14),
            _RadioDot(selected: selected),
            const SizedBox(width: 14),
            Expanded(
              child: Semantics(
                button: true,
                label: permissionLevelLabel(level),
                child: Text(
                  permissionLevelLabel(level),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
        ),
      ),
    ),
  );
}

class _RadioDot extends StatelessWidget {
  const _RadioDot({required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) => Container(
    width: 20,
    height: 20,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        color: selected ? AppColors.primary : AppColors.borderStrong,
        width: 2,
      ),
    ),
    child: selected
        ? Center(
            child: Container(
              width: 10,
              height: 10,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primary,
              ),
            ),
          )
        : null,
  );
}
