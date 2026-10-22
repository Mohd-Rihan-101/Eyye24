import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../providers/family_members_draft.dart';
import 'family_members_screen.dart' show permissionLevelLabel;
import '../../../../core/theme/app_colors.dart';

/// "Invitation Sent", shown only after `POST /families/{id}/invitations`
/// succeeded. Shows what was sent and, when the backend returned one, the
/// invitation's status — nothing about delivery is assumed.
class FamilyInvitationSentScreen extends StatelessWidget {
  const FamilyInvitationSentScreen({required this.invitation, super.key});

  final SentFamilyInvitation invitation;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return AuthLayout(
      compact: true,
      verticalCenter: true,
      showBack: true,
      children: [
        _ScaleFadeIn(
          reduceMotion: reduceMotion,
          child: const Center(child: _StatusIcon()),
        ),
        const SizedBox(height: 22),
        const Text(
          'Invitation Sent',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          invitation.sent.message ??
              'The invitation was created. It is valid for 7 days.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14.5,
            height: 1.5,
            color: Color(0xFF626268),
          ),
        ),
        const SizedBox(height: 26),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFFDFAFB),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFECEAEE)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DetailRow(label: 'Mobile Number', value: invitation.mobile),
              const Divider(height: 22),
              _DetailRow(
                label: 'Relationship',
                value: invitation.relationship.label,
              ),
              const Divider(height: 22),
              _DetailRow(
                label: 'Permission Level',
                value: permissionLevelLabel(invitation.permission),
              ),
              const Divider(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Status',
                    style: TextStyle(fontSize: 13, color: Color(0xFF626268)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    // The backend's status when it returned one; otherwise
                    // nothing is claimed beyond "not answered yet".
                    child: Text(
                      invitation.statusLabel ?? 'Awaiting response',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const _NextStepNote(),
        const SizedBox(height: 26),
        AuthButton(
          label: 'Back to Family',
          onPressed: () => context.go(
            RoutePaths.familySetupMembers,
            extra: invitation.familyId,
          ),
        ),
      ],
    );
  }
}

class _ScaleFadeIn extends StatelessWidget {
  const _ScaleFadeIn({required this.reduceMotion, required this.child});
  final bool reduceMotion;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
    duration: const Duration(milliseconds: 380),
    curve: Curves.easeOutBack,
    builder: (context, t, child) => Opacity(
      opacity: t.clamp(0, 1),
      child: Transform.scale(scale: 0.7 + (0.3 * t), child: child),
    ),
    child: child,
  );
}

class _StatusIcon extends StatelessWidget {
  const _StatusIcon();

  @override
  Widget build(BuildContext context) => Container(
    width: 84,
    height: 84,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      gradient: AppColors.brandGradient,
    ),
    child: const Icon(
      Icons.mark_email_read_outlined,
      color: Colors.white,
      size: 38,
    ),
  );
}

/// Subtle, single-line informational note - deliberately not styled as
/// another card so it doesn't compete with the details card above it.
class _NextStepNote extends StatelessWidget {
  const _NextStepNote();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF8F9),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.shield_outlined, size: 17, color: AppColors.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "What's next?",
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
              ),
              const SizedBox(height: 3),
              const Text(
                'The member will appear in your Safe Circle once the '
                'invitation is accepted.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: Color(0xFF626268),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 13, color: Color(0xFF626268)),
      ),
      const SizedBox(width: 12),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.right,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );
}
