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
import '../../../family_contact/domain/family_contact.dart';
import '../../../family_contact/presentation/providers/family_contact_list_provider.dart';

// Fixed texts only, as on Call Family: the backend's own message is never
// shown.
const _offlineText =
    'You appear to be offline. Check your internet connection and try again.';
const _errorText = 'Could not load your family members. Please try again.';

/// For the circle list, whose error doesn't say which of the two it was.
const _circlesErrorText =
    'Could not load your family members. Check your internet connection and '
    'try again.';
const _partialText = 'Some family members could not be loaded.';
const _outdatedText = 'Could not refresh. This list may be out of date.';

/// Lost Phone: the members of the user's Safe Circles, each with a Track
/// button that opens their live location ([RoutePaths.lostPhoneTrack]).
///
/// The same people, merge rules and states as Call Family
/// ([familyContactListProvider]: active members of every circle, one entry
/// per person, never the user). Whether a location may be shown is decided
/// by the backend on the Track screen; a member without an account ID can't
/// be tracked and says so.
class LostPhoneScreen extends ConsumerWidget {
  const LostPhoneScreen({super.key});

  /// Retry and pull-to-refresh: the circle list, then every circle's
  /// members — exactly as Call Family.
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
              const AppScreenIntro(
                icon: Icons.phone_locked,
                iconBackground: AppColors.navySoft,
                iconColor: AppColors.navy,
                message:
                    'See where a family member is right now. Their location '
                    'is shown only if they share it with you.',
              ),
              const SizedBox(height: 24),
              Text('Family members', style: AppTextStyles.titleMedium),
              const SizedBox(height: 12),
              for (final contact in data.contacts)
                Padding(
                  key: ValueKey(contact.id),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _MemberCard(
                    contact: contact,
                    onTrack: () =>
                        context.push(RoutePaths.lostPhoneTrack, extra: contact),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _scaffold(Widget body) => AppScaffold(title: 'Lost Phone', body: body);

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
          icon: Icons.groups_outlined,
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

/// Same card as Call Family's, with Track instead of Call.
class _MemberCard extends StatelessWidget {
  const _MemberCard({required this.contact, required this.onTrack});

  final FamilyContact contact;
  final VoidCallback onTrack;

  @override
  Widget build(BuildContext context) {
    final canTrack = contact.userId != null && contact.circleIds.isNotEmpty;
    return AppCard(
      radius: 20,
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: AppColors.navySoft,
                child: Text(
                  contact.initial,
                  style: AppTextStyles.titleMedium.copyWith(
                    fontSize: 17.6,
                    color: AppColors.navy,
                  ),
                ),
              ),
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
                canTrack
                    ? Icons.location_on_outlined
                    : Icons.location_off_outlined,
                size: 16,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  canTrack ? 'Live location' : 'Location not available',
                  style: AppTextStyles.bodySmall,
                ),
              ),
              if (canTrack) ...[
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: onTrack,
                  icon: const Icon(Icons.my_location_rounded, size: 18),
                  label: const Text('Track'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.navy,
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
