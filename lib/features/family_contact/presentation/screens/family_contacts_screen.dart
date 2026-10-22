import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/app_screen_intro.dart';
import '../../domain/family_contact.dart';
import '../providers/family_contacts_provider.dart';

/// Per-action copy and accent so Call and WhatsApp share one layout but
/// stay visually distinct (brand red for calls, green for WhatsApp).
extension _ContactActionStyle on ContactAction {
  String get title => switch (this) {
    ContactAction.call => 'Call Family',
    ContactAction.whatsapp => 'Message Family',
  };

  String get description => switch (this) {
    ContactAction.call => 'Reach a family member quickly with a phone call.',
    ContactAction.whatsapp => 'Send a family member a message on WhatsApp.',
  };

  IconData get icon => switch (this) {
    ContactAction.call => Icons.call_rounded,
    ContactAction.whatsapp => Icons.chat_rounded,
  };

  String get buttonLabel => switch (this) {
    ContactAction.call => 'Call',
    ContactAction.whatsapp => 'WhatsApp',
  };

  String get confirmLabel => switch (this) {
    ContactAction.call => 'Call Now',
    ContactAction.whatsapp => 'Open WhatsApp',
  };

  String confirmTitle(FamilyContact contact) => switch (this) {
    ContactAction.call => 'Call ${contact.name}?',
    ContactAction.whatsapp => 'Message ${contact.name} on WhatsApp?',
  };

  String get handOffUnavailable => switch (this) {
    ContactAction.call =>
      "Couldn't open the phone dialer from here. Number copied — paste it "
          'in your dialer.',
    ContactAction.whatsapp =>
      "Couldn't open WhatsApp from here. Number copied — paste it in "
          'WhatsApp.',
  };

  Color get accent => switch (this) {
    ContactAction.call => AppColors.primary,
    ContactAction.whatsapp => AppColors.success,
  };

  Color get accentSoft => switch (this) {
    ContactAction.call => AppColors.primaryLight,
    ContactAction.whatsapp => AppColors.successSoft,
  };
}

/// Call Family / Message Family — a communication screen, not family
/// management (that lives in the Safe Circle screens).
///
/// One layout for both [ContactAction]s. Contacts come from
/// [familyContactsProvider]; the actual dialer/WhatsApp hand-off goes
/// through [contactActionLauncherProvider], which is not connected yet, so
/// confirming falls back to copying the number rather than pretending a
/// call or chat started.
class FamilyContactsScreen extends ConsumerWidget {
  const FamilyContactsScreen({super.key, required this.action});

  final ContactAction action;

  Future<void> _confirm(
    BuildContext context,
    WidgetRef ref,
    FamilyContact contact,
  ) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (context) => _ConfirmSheet(action: action, contact: contact),
    );
    if (confirmed != true || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final handedOff = await ref.read(contactActionLauncherProvider)(
      action,
      contact,
    );
    if (handedOff) return;

    await Clipboard.setData(ClipboardData(text: contact.mobileNumber));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(action.handOffUnavailable)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(familyContactsProvider);

    if (data.contacts.isEmpty) {
      return AppScaffold(
        title: action.title,
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppFeaturePlaceholder(
                  icon: Icons.contacts_rounded,
                  title: 'No family contacts yet',
                  message:
                      'Add family members with a mobile number to your Safe '
                      'Circle and they will appear here.',
                  badgeLabel: null,
                ),
                const SizedBox(height: 24),
                AppButton(
                  label: 'Go to Safe Circle',
                  variant: AppButtonVariant.outlined,
                  onPressed: () => context.go(RoutePaths.safeCircle),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return AppScaffold(
      title: action.title,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          AppScreenIntro(
            icon: action.icon,
            iconBackground: action.accentSoft,
            iconColor: action.accent,
            message: action.description,
          ),
          if (data.isSample) ...[
            const SizedBox(height: 16),
            const AppNotice(
              message:
                  'Showing sample contacts. Your Safe Circle members will '
                  'appear here once they are added.',
            ),
          ],
          const SizedBox(height: 24),
          Text('Family members', style: AppTextStyles.titleMedium),
          const SizedBox(height: 12),
          for (final contact in data.contacts) ...[
            _ContactCard(
              contact: contact,
              action: action,
              onAction: () => _confirm(context, ref, contact),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _ContactAvatar extends StatelessWidget {
  const _ContactAvatar({required this.contact, this.radius = 22});

  final FamilyContact contact;
  final double radius;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: radius,
    backgroundColor: AppColors.navySoft,
    child: Text(
      contact.initial,
      style: AppTextStyles.titleMedium.copyWith(
        fontSize: radius * 0.8,
        color: AppColors.navy,
      ),
    ),
  );
}

class _ContactCard extends StatelessWidget {
  const _ContactCard({
    required this.contact,
    required this.action,
    required this.onAction,
  });

  final FamilyContact contact;
  final ContactAction action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: 20,
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              _ContactAvatar(contact: contact),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      contact.name,
                      style: AppTextStyles.titleMedium.copyWith(fontSize: 15),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      contact.relationship,
                      style: AppTextStyles.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(
                Icons.phone_iphone_rounded,
                size: 16,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  contact.mobileNumber,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: onAction,
                icon: Icon(action.icon, size: 18),
                label: Text(action.buttonLabel),
                style: FilledButton.styleFrom(
                  backgroundColor: action.accent,
                  foregroundColor: AppColors.textOnPrimary,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  textStyle: AppTextStyles.buttonText.copyWith(fontSize: 13.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Confirmation step before leaving the app for the dialer / WhatsApp.
class _ConfirmSheet extends StatelessWidget {
  const _ConfirmSheet({required this.action, required this.contact});

  final ContactAction action;
  final FamilyContact contact;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ContactAvatar(contact: contact, radius: 30),
            const SizedBox(height: 14),
            Text(
              action.confirmTitle(contact),
              style: AppTextStyles.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              '${contact.relationship} · ${contact.mobileNumber}',
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(true),
                icon: Icon(action.icon, size: 20),
                label: Text(action.confirmLabel),
                style: FilledButton.styleFrom(
                  backgroundColor: action.accent,
                  foregroundColor: AppColors.textOnPrimary,
                  minimumSize: const Size(64, 52),
                  textStyle: AppTextStyles.buttonText,
                ),
              ),
            ),
            const SizedBox(height: 4),
            AppButton(
              label: 'Cancel',
              variant: AppButtonVariant.text,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}
