import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../domain/family_member.dart';
import '../providers/family_controller.dart';
import '../providers/family_members_draft.dart';
import '../../../../core/theme/app_colors.dart';

/// "Add Family Members" - lists the invitations the backend confirmed during
/// this onboarding session and lets the user send more. An invited person
/// is not a member until they accept, so nothing here is shown as one.
class FamilyMembersScreen extends ConsumerWidget {
  const FamilyMembersScreen({super.key, this.familyId});

  /// The family just created in onboarding; null falls back to the user's
  /// first family.
  final String? familyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = familyId ?? ref.watch(familyProvider).primaryGroup?.id;
    final members = [
      for (final invitation in ref.watch(sentInvitationsProvider))
        if (invitation.familyId == id) invitation,
    ];
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    return AuthLayout(
      compact: true,
      showBack: true,
      // Centering only the empty state keeps a short screen from leaving a
      // large blank gap below the card; once members exist the list grows
      // downward from the top instead, which already reads as balanced.
      verticalCenter: members.isEmpty,
      children: [
        _FadeSlideIn(
          reduceMotion: reduceMotion,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add Family Members',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: 6),
              Text(
                'Invite your family members to your safety circle.',
                style: TextStyle(fontSize: 15, color: Color(0xFF626268)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        AuthOutlinedButton(
          label: '+ Add Member',
          onPressed: () =>
              context.push(RoutePaths.familySetupAddMember, extra: id),
        ),
        const SizedBox(height: 24),
        if (members.isEmpty)
          _FadeSlideIn(reduceMotion: reduceMotion, child: const _EmptyState())
        else
          Column(
            children: [
              for (final (index, member) in members.indexed)
                _MemberCard(key: ValueKey(index), member: member),
            ],
          ),
        const SizedBox(height: 24),
        AuthButton(
          label: 'Continue to Location Setup',
          onPressed: () => context.push(RoutePaths.locationPermission),
        ),
      ],
    );
  }
}

/// Shared fade + slight-upward entrance used for this screen's static
/// content blocks. Skips the motion when the OS reduce-motion setting is on.
class _FadeSlideIn extends StatelessWidget {
  const _FadeSlideIn({required this.reduceMotion, required this.child});
  final bool reduceMotion;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
    duration: const Duration(milliseconds: 380),
    curve: Curves.easeOutCubic,
    builder: (context, t, child) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
    ),
    child: child,
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF8F9),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFF3E1E6)),
    ),
    child: Column(
      children: [
        const _EmptyStateIcon(),
        const SizedBox(height: 20),
        const Text(
          'Build your Safe Circle',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Add trusted family members so you can stay connected and '
          'protected together.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, height: 1.5, color: Color(0xFF626268)),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFF3E1E6)),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 15,
                color: AppColors.primary,
              ),
              SizedBox(width: 7),
              Flexible(
                child: Text(
                  'You can add members and choose their permission level.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF626268)),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Layered circular icon treatment: a soft outer glow, a bordered inner
/// circle, and a small coral accent badge - kept within this app's existing
/// pink/coral system rather than a new illustration/dependency.
class _EmptyStateIcon extends StatelessWidget {
  const _EmptyStateIcon();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 96,
    height: 96,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 96,
          height: 96,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFFFFE7EC),
          ),
        ),
        Container(
          width: 68,
          height: 68,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            border: Border.all(color: const Color(0xFFFFD3DD)),
          ),
          child: const Icon(
            Icons.groups_rounded,
            size: 34,
            color: AppColors.primary,
          ),
        ),
        Positioned(
          right: 2,
          bottom: 4,
          child: Container(
            padding: const EdgeInsets.all(5),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: AppColors.brandGradient,
            ),
            child: const Icon(Icons.add_rounded, size: 13, color: Colors.white),
          ),
        ),
      ],
    ),
  );
}

class _MemberCard extends StatelessWidget {
  const _MemberCard({super.key, required this.member});

  final SentFamilyInvitation member;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 10 * (1 - t)),
          child: child,
        ),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFECEAEE)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: AppColors.primarySoft,
              child: Text(
                member.relationship.label.characters.first,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    member.mobile,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${member.relationship.label} · ${member.statusLabel ?? 'Invited'}',
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: Color(0xFF626268),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _PermissionBadge(level: member.permission),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PermissionBadge extends StatelessWidget {
  const _PermissionBadge({required this.level});
  final PermissionLevel level;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      permissionLevelLabel(level),
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppColors.primary,
      ),
    ),
  );
}

/// "View Only" wording per the requirements doc; the shared
/// [PermissionLevelLabel] extension's 'View' label is used elsewhere
/// (Safe Circle badges) and is left unchanged.
String permissionLevelLabel(PermissionLevel level) =>
    level == PermissionLevel.view ? 'View Only' : level.label;
