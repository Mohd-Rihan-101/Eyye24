import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/settings_tile.dart';
import '../../../auth/domain/auth_user.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../domain/profile_update.dart';
import '../widgets/delete_account_widgets.dart';
import '../widgets/logout_action.dart';

/// Profile tab: the signed-in user's saved profile (from `GET /me`, held by
/// [authSessionProvider] — real account data, never invented) and the entry
/// points to Edit Profile, Subscription and Settings.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authSessionProvider.select((s) => s.user));

    return AppScaffold(
      title: 'Profile',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          _ProfileHeader(
            user: user,
            onEdit: () => context.push(RoutePaths.profileEdit),
          ),
          const SizedBox(height: 24),
          SettingsSection(
            title: 'Account',
            children: [
              SettingsTile(
                icon: Icons.badge_outlined,
                title: 'Edit profile',
                subtitle: 'Name, photo, age group and relationship',
                onTap: () => context.push(RoutePaths.profileEdit),
              ),
              SettingsTile(
                icon: Icons.workspace_premium_outlined,
                title: 'Subscription',
                subtitle: 'Your plan and its validity',
                // Choose Plan shows the current plan; it only offers a
                // purchase when there is no active one.
                onTap: () => context.push(RoutePaths.securityPlans),
              ),
              SettingsTile(
                icon: Icons.notifications_none_rounded,
                title: 'Notifications',
                subtitle: 'Alerts received on this device',
                onTap: () => context.push(RoutePaths.notifications),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SettingsSection(
            title: 'App',
            children: [
              SettingsTile(
                icon: Icons.settings_outlined,
                title: 'Settings',
                subtitle: 'Notifications, location, privacy and more',
                onTap: () => context.push(RoutePaths.settings),
              ),
              SettingsTile(
                icon: Icons.help_outline_rounded,
                title: 'Help & support',
                onTap: () => context.push(RoutePaths.settingsHelp),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SettingsSection(
            children: [
              SettingsTile(
                icon: Icons.logout_rounded,
                title: 'Log Out',
                destructive: true,
                onTap: () => confirmAndLogout(context, ref),
              ),
              const DeleteAccountTile(),
            ],
          ),
        ],
      ),
    );
  }
}

/// `+919876543210` → `+91 •••••• 3210`. The full number is not needed on
/// screen to recognise the account.
String maskMobile(String mobile) {
  final digits = mobile.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 7) return mobile;
  final country = digits.length > 10
      ? '+${digits.substring(0, digits.length - 10)} '
      : '';
  return '$country•••••• ${digits.substring(digits.length - 4)}';
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.user, required this.onEdit});

  final AuthUser? user;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final user = this.user;
    final name = user?.name?.trim() ?? '';
    final details = [
      ?ProfileRelationship.fromApiValue(user?.relationship)?.label,
      ?ProfileAgeGroup.fromApiValue(user?.ageGroup)?.label,
    ].join(' · ');

    return AppCard(
      tone: AppCardTone.blush,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          ProfileAvatar(name: name, photoUrl: user?.profilePhoto, size: 64),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Your profile' : name,
                  style: AppTextStyles.titleLarge,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (user != null && user.mobile.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(maskMobile(user.mobile), style: AppTextStyles.bodySmall),
                ],
                if (details.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(details, style: AppTextStyles.bodySmall),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: 'Edit profile',
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, color: AppColors.primary),
          ),
        ],
      ),
    );
  }
}

/// The saved profile photo when `/me` gave an absolute http(s) URL;
/// otherwise the user's initial. A relative path is never joined onto a
/// guessed host.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.name,
    required this.photoUrl,
    this.size = 64,
  });

  final String name;
  final String? photoUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.primaryLight,
      ),
      child: name.isEmpty
          ? Icon(
              Icons.person_rounded,
              size: size * 0.5,
              color: AppColors.primaryDark,
            )
          : Text(
              name.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: AppTextStyles.titleLarge.copyWith(
                fontSize: size * 0.4,
                color: AppColors.primaryDark,
              ),
            ),
    );
    final uri = Uri.tryParse(photoUrl?.trim() ?? '');
    final usable =
        uri != null &&
        uri.host.isNotEmpty &&
        (uri.isScheme('https') || uri.isScheme('http'));
    return ExcludeSemantics(
      child: !usable
          ? fallback
          : ClipOval(
              child: Image.network(
                uri.toString(),
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : fallback,
              ),
            ),
    );
  }
}
