import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/app_screen_intro.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../family/presentation/providers/family_controller.dart';
import '../../../family/presentation/providers/family_state.dart';
import '../../domain/contact_phone.dart';
import '../../domain/family_contact.dart';
import '../providers/contact_launcher.dart';
import '../providers/family_contact_list_provider.dart';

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
    ContactAction.call => 'Open Dialer',
    ContactAction.whatsapp => 'Open WhatsApp',
  };

  String confirmTitle(FamilyContact contact) => switch (this) {
    ContactAction.call => 'Call ${contact.name}?',
    ContactAction.whatsapp => 'Message ${contact.name} on WhatsApp?',
  };

  String get handOffUnavailable => switch (this) {
    ContactAction.call => "Couldn't open the phone dialer on this phone.",
    ContactAction.whatsapp =>
      "Couldn't open WhatsApp. Check that it is installed on this phone.",
  };

  /// Why there is no button for a number this action can't use.
  String unavailableReason(ContactPhone phone) => switch (phone.kind) {
    ContactPhoneKind.missing => 'No phone number',
    ContactPhoneKind.invalid => 'Phone number not valid',
    // Only WhatsApp: the dialer can still use such a number.
    ContactPhoneKind.withoutCountryCode ||
    ContactPhoneKind.international => 'Country code missing',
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

// Fixed texts only: these screens never show the backend's own message.
const _offlineText =
    'You appear to be offline. Check your internet connection and try again.';
const _errorText = 'Could not load your family members. Please try again.';

/// For the circle list, whose error doesn't say which of the two it was.
const _circlesErrorText =
    'Could not load your family members. Check your internet connection and '
    'try again.';
const _partialText = 'Some family members could not be loaded.';
const _outdatedText = 'Could not refresh. This list may be out of date.';

/// Call Family / Message Family — a communication screen, not family
/// management (that lives in the Safe Circle screens).
///
/// One layout for both [ContactAction]s. Lists the real active members of
/// all the user's Safe Circles ([familyContactListProvider]), with the name
/// and relationship Group detail shows. Never sample data, in any build.
/// The dialer/WhatsApp hand-off goes through
/// [contactActionLauncherProvider].
class FamilyContactsScreen extends ConsumerWidget {
  const FamilyContactsScreen({super.key, required this.action});

  final ContactAction action;

  Future<void> _confirm(
    BuildContext context,
    WidgetRef ref,
    FamilyContact contact,
  ) async {
    final uri = contact.uriFor(action);
    if (uri == null) return;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (context) => _ConfirmSheet(action: action, contact: contact),
    );
    if (confirmed != true || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final opened = await ref.read(contactActionLauncherProvider)(action, uri);
    if (opened) return;

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(action.handOffUnavailable)));
  }

  /// Retry and pull-to-refresh: the circle list, then every circle's
  /// members. Failures show up in the watched state.
  Future<void> _refresh(WidgetRef ref, String userId) async {
    final container = ProviderScope.containerOf(ref.context, listen: false);
    final before = container.read(familyProvider).groups;
    await container.read(familyProvider.notifier).loadFamilies();
    if (container.read(authSessionProvider).user?.id.toString() != userId) {
      return;
    }
    final families = container.read(familyProvider);
    if (families.listStatus != FamilyListStatus.loaded) return;
    final provider = familyContactListProvider(userId);
    // A new circle list already makes the members load again.
    if (identical(families.groups, before)) container.invalidate(provider);
    if (!ref.context.mounted) return;
    try {
      await container.read(provider.future);
    } catch (_) {
      // Shown by the screen.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(
      authSessionProvider.select((s) => s.user?.id.toString()),
    );
    // Signed out: the router is already on its way to Login.
    if (userId == null) return _scaffold(const AppLoader());

    final listStatus = ref.watch(familyProvider.select((s) => s.listStatus));
    switch (listStatus) {
      case FamilyListStatus.initial:
      case FamilyListStatus.loading:
        return _scaffold(const AppLoader());
      case FamilyListStatus.error:
        return _scaffold(
          AppErrorView(
            message: _circlesErrorText,
            onRetry: () => _refresh(ref, userId),
          ),
        );
      case FamilyListStatus.loaded:
        break;
    }

    final people = ref.watch(familyContactListProvider(userId));
    final data = people.value;
    if (data == null) {
      if (people.isLoading) return _scaffold(const AppLoader());
      return _scaffold(_errorView(ref, userId, people.error));
    }
    // Nobody in the circles that loaded, but others failed: that is not
    // "no members".
    if (data.contacts.isEmpty && data.isPartial) {
      return _scaffold(
        people.isLoading ? const AppLoader() : _errorView(ref, userId, null),
      );
    }

    final circlesOutdated = ref.watch(
      familyProvider.select((s) => s.refreshWarning != null),
    );
    final notice = people.hasError || circlesOutdated
        ? _outdatedText
        : data.isPartial
        ? _partialText
        : null;

    return _scaffold(
      RefreshIndicator(
        onRefresh: () => _refresh(ref, userId),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            if (notice != null) ...[
              AppNotice(message: notice),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: people.isLoading
                      ? null
                      : () => _refresh(ref, userId),
                  child: const Text('Retry'),
                ),
              ),
            ],
            if (data.contacts.isEmpty)
              const _NoMembers()
            else ...[
              AppScreenIntro(
                icon: action.icon,
                iconBackground: action.accentSoft,
                iconColor: action.accent,
                message: action.description,
              ),
              const SizedBox(height: 24),
              Text('Family members', style: AppTextStyles.titleMedium),
              const SizedBox(height: 12),
              for (final contact in data.contacts)
                Padding(
                  key: ValueKey(contact.id),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _ContactCard(
                    contact: contact,
                    action: action,
                    onAction: () => _confirm(context, ref, contact),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _scaffold(Widget body) => AppScaffold(title: action.title, body: body);

  Widget _errorView(WidgetRef ref, String userId, Object? error) =>
      AppErrorView(
        message: isContactsConnectionError(error) ? _offlineText : _errorText,
        onRetry: () => _refresh(ref, userId),
      );
}

class _NoMembers extends StatelessWidget {
  const _NoMembers();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 40),
    child: Column(
      children: [
        const AppFeaturePlaceholder(
          icon: Icons.contacts_rounded,
          title: 'No family members yet',
          message:
              'Invite your family to your Safe Circle. They appear here once '
              'they accept.',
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
  );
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
    final canUse = contact.uriFor(action) != null;
    final hasNumber = contact.phone.display.isNotEmpty;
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
                      contact.subtitle,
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
              Icon(
                hasNumber
                    ? Icons.phone_iphone_rounded
                    : Icons.phone_disabled_rounded,
                size: 16,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasNumber)
                      Text(
                        contact.phone.display,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (!canUse)
                      Text(
                        action.unavailableReason(contact.phone),
                        style: AppTextStyles.bodySmall,
                      ),
                  ],
                ),
              ),
              if (canUse) ...[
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
                    textStyle: AppTextStyles.buttonText.copyWith(
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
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
              '${contact.subtitle}\n${contact.phone.display}',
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
