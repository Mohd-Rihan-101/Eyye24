import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/local_subscription_repository.dart';
import '../../domain/plan_option.dart';
import '../../domain/user_subscription.dart';
import '../providers/plan_prompt_controller.dart';
import '../providers/selected_plan_option_provider.dart';
import '../providers/subscription_plans_provider.dart';
import '../providers/subscription_status_provider.dart';
import '../utils/subscription_dates.dart';

/// Choose Plan: the plans from `GET /plans` (active ones, backend order).
///
/// Name, price, duration, description and features are the backend's text,
/// shown as they are; nothing is hardcoded. While the plans load a spinner
/// takes the cards' place; a failure shows a message with Retry (never
/// stale or invented plans). Selecting a plan only updates
/// [selectedPlanOptionProvider] — nothing is activated until the payment is
/// confirmed. Continue opens Payment (no API call).
///
/// Buying is OPTIONAL: the × (top right) always closes the screen without
/// touching the subscription. Opened automatically at launch (the plan
/// prompt — it is then the root of the stack) × and system Back go Home;
/// opened from Profile or elsewhere they return to the previous screen.
/// With an active subscription it shows the current plan and doesn't
/// offer another purchase.
class ChoosePlanScreen extends ConsumerWidget {
  const ChoosePlanScreen({super.key});

  /// Skip: no subscription is created or changed, and this launch won't
  /// prompt again (see [PlanPromptController]).
  static void _close(BuildContext context, WidgetRef ref) {
    ref.read(planPromptProvider.notifier).dismiss();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.home);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedPlanOptionProvider);
    final controller = ref.read(selectedPlanOptionProvider.notifier);
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    final status = ref.watch(subscriptionStatusProvider);
    final plans = ref.watch(subscriptionPlansProvider);
    final now = ref.read(subscriptionClockProvider)();
    final subscription = status.value?.userId == userId ? status.value : null;
    final isActive =
        userId != null && (subscription?.isActiveFor(userId, now) ?? false);

    return PopScope(
      // At the root (the launch prompt) Back means "skip", not "exit app".
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close(context, ref);
      },
      child: Scaffold(
        backgroundColor: _Ui.pageBackground,
        body: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final header = _ScreenHeader(onClose: () => _close(context, ref));
              // The header stays fixed on normal screens; on very short
              // screens (or very large text) it scrolls with the plans so
              // they always have room.
              final pinHeader =
                  constraints.maxHeight >= _Ui.pinnedHeaderMinHeight &&
                  MediaQuery.textScalerOf(context).scale(1) <= 1.3;
              return Column(
                children: [
                  if (pinHeader) header,
                  Expanded(
                    child: SingleChildScrollView(
                      child: _CenteredColumn(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!pinHeader) header,
                            Padding(
                              // Cards sit inside a 5 dp selection-outline
                              // slot, so their visible edge lands on the
                              // 16 dp gutter.
                              padding: const EdgeInsets.fromLTRB(
                                _Ui.gutter - _Ui.outlineSlot,
                                8,
                                _Ui.gutter - _Ui.outlineSlot,
                                AppConstants.spacingMd,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (subscription != null) ...[
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: _Ui.outlineSlot,
                                      ),
                                      child: _CurrentPlanBanner(
                                        subscription: subscription,
                                        isActive: isActive,
                                      ),
                                    ),
                                    const SizedBox(height: _Ui.cardGap),
                                  ],
                                  ...switch (plans) {
                                    AsyncData(value: final list)
                                        when list.isEmpty =>
                                      [
                                        const _PlansMessage(
                                          key: ValueKey('plans-empty'),
                                          message:
                                              'No plans are available right '
                                              'now. Please check again later.',
                                        ),
                                      ],
                                    AsyncData(value: final list) => [
                                      for (final (index, option)
                                          in list.indexed) ...[
                                        _EntranceTransition(
                                          index: index,
                                          child: _PlanCard(
                                            option: option,
                                            color: _Ui.cardColorAt(index),
                                            selected:
                                                !isActive &&
                                                selected?.id == option.id,
                                            onTap: isActive
                                                ? null
                                                : () =>
                                                      controller.select(option),
                                          ),
                                        ),
                                        // 12 dp between the visible card
                                        // edges.
                                        const SizedBox(
                                          height:
                                              _Ui.cardGap - 2 * _Ui.outlineSlot,
                                        ),
                                      ],
                                    ],
                                    AsyncError(:final error) => [
                                      _PlansMessage(
                                        key: const ValueKey('plans-error'),
                                        message: describePlansError(error),
                                        onRetry: () => ref.invalidate(
                                          subscriptionPlansProvider,
                                        ),
                                      ),
                                    ],
                                    _ => [
                                      const Padding(
                                        key: ValueKey('plans-loading'),
                                        padding: EdgeInsets.symmetric(
                                          vertical: 48,
                                        ),
                                        child: AppLoader(),
                                      ),
                                    ],
                                  },
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _BottomBar(
                    selected: isActive ? null : selected,
                    isActive: isActive,
                    onContinue:
                        selected == null || status.isLoading || !plans.hasValue
                        ? null
                        : () => context.push(RoutePaths.securityPayment),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Local design tokens and display helpers
// ---------------------------------------------------------------------------

/// Style tokens for this screen only (values the shared theme doesn't
/// have). Nothing here is added to the shared theme.
abstract final class _Ui {
  static const double gutter = 16;
  static const double maxContentWidth = 460;
  static const double cardRadius = 20;
  static const double cardGap = 12;

  /// Selection outline: 2 dp stroke, 3 dp outside the card.
  static const double outlineWidth = 2;
  static const double outlineGap = 3;
  static const double outlineSlot = outlineWidth + outlineGap;

  /// Below this body height the header scrolls instead of staying fixed.
  static const double pinnedHeaderMinHeight = 520;

  /// Very light cool grey.
  static const Color pageBackground = Color(0xFFF6F7FB);

  /// Dark navy (same value as [AppColors.textPrimary]).
  static const Color ink = AppColors.textPrimary;

  /// Muted grey for the subtitle / summary (≈ 4.6:1 on [pageBackground]).
  static const Color muted = Color(0xFF6B6F85);

  /// Trial card: solid indigo (white text ≈ 8.8:1).
  static const Color indigo = Color(0xFF3B3F9E);

  /// Family card: brand red, deepened slightly from #D92D4A so 88 % white
  /// secondary text still clears 4.5:1 (solid white ≈ 6:1).
  static const Color brandRed = Color(0xFFC4233D);

  /// Secondary white text on the cards (description, price period).
  static final Color whiteSoft = Colors.white.withValues(alpha: 0.88);
  static final Color whiteDivider = Colors.white.withValues(alpha: 0.2);

  // Current-plan banner (active / expired).
  static const Color bannerGreenFill = Color(0xFFE6F6EC);
  static const Color bannerGreenBorder = Color(0xFF9AD3AE);
  static const Color bannerGreenText = Color(0xFF1B5E3A);
  static final Color bannerAmberBorder = Color.lerp(
    AppColors.warning,
    Colors.white,
    0.55,
  )!;
  static final Color bannerAmberText = Color.lerp(
    AppColors.warning,
    AppColors.textPrimary,
    0.35,
  )!;

  /// Display-only color by position in the backend's list: indigo, red,
  /// indigo, … (never by plan ID).
  static Color cardColorAt(int index) => index.isEven ? indigo : brandRed;

  /// 250 ms selection animations, or none when reduced motion is requested.
  static Duration motion(BuildContext context) =>
      MediaQuery.of(context).disableAnimations
      ? Duration.zero
      : const Duration(milliseconds: 250);

  static const Curve curve = Curves.easeOutCubic;
}

/// Members chip label (the app's own text, from `total_users`): none for a
/// single-user plan, "2+ Member" for two (the established design), "N
/// Members" otherwise. Backend text (names, features) is never rewritten.
String? _membersChipLabel(PlanOption option) => switch (option.totalUsers) {
  <= 1 => null,
  2 => '2+ Member',
  final n => '$n Members',
};

// ---------------------------------------------------------------------------
// Layout helpers
// ---------------------------------------------------------------------------

/// Centers content and caps its width on wide screens.
class _CenteredColumn extends StatelessWidget {
  const _CenteredColumn({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _Ui.maxContentWidth),
      child: child,
    ),
  );
}

/// Staggered fade/slide-in for the plan cards on first load (skipped when
/// the platform asks for reduced motion).
class _EntranceTransition extends StatelessWidget {
  const _EntranceTransition({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return child;
    final start = (0.15 * index).clamp(0.0, 0.5);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + 110 * index),
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 18 * (1 - t)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

// ---------------------------------------------------------------------------
// Header
// ---------------------------------------------------------------------------

/// Plain header: the × on the right, then the title and muted subtitle.
class _ScreenHeader extends StatelessWidget {
  const _ScreenHeader({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => _CenteredColumn(
    child: Padding(
      // The × has a 48 dp tap target around its 36 dp circle; trim the
      // right gutter so the visible circle lines up with the cards.
      padding: const EdgeInsets.fromLTRB(_Ui.gutter, 2, _Ui.gutter - 6, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: _CloseButton(onPressed: onClose),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Choose Your Plan',
                  style: AppTextStyles.headlineMedium.copyWith(
                    fontWeight: FontWeight.w800,
                    color: _Ui.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Select the safety plan that suits you and your family.',
                  style: AppTextStyles.bodySmall.copyWith(color: _Ui.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// 36 dp white circle with a thin grey border and a dark ×, inside a
/// 48 dp tap target.
class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 48,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.surface,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.border),
          ),
        ),
        IconButton(
          key: const ValueKey('close-plans'),
          tooltip: 'Close subscription plans',
          style: IconButton.styleFrom(
            minimumSize: const Size.square(48),
            fixedSize: const Size.square(48),
          ),
          icon: const Icon(Icons.close_rounded, size: 18, color: _Ui.ink),
          onPressed: onPressed,
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Current plan banner
// ---------------------------------------------------------------------------

/// Slim banner for the account's saved plan: green when active (with its
/// end date), amber when expired, plus the DEMO pill for local demo plans.
class _CurrentPlanBanner extends StatelessWidget {
  const _CurrentPlanBanner({
    required this.subscription,
    required this.isActive,
  });

  final UserSubscription subscription;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final fill = isActive ? _Ui.bannerGreenFill : AppColors.warningSoft;
    final border = isActive ? _Ui.bannerGreenBorder : _Ui.bannerAmberBorder;
    final text = isActive ? _Ui.bannerGreenText : _Ui.bannerAmberText;
    final icon = isActive ? AppColors.success : AppColors.warning;
    return Container(
      key: const ValueKey('current-plan'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border, width: 0.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              isActive ? Icons.check_circle_rounded : Icons.history_rounded,
              size: 20,
              color: icon,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isActive ? 'Your current plan' : 'Your plan has expired',
                  style: AppTextStyles.bodySmall.copyWith(
                    fontSize: 12,
                    color: text,
                  ),
                ),
                // A server subscription's details may be unknown: show only
                // what the backend sent.
                if (subscription.planName case final name?)
                  Text(
                    name,
                    style: AppTextStyles.titleMedium.copyWith(
                      fontSize: 15,
                      color: text,
                    ),
                  ),
                const SizedBox(height: 2),
                Text(
                  switch ((isActive, subscription.expiresAt)) {
                    (true, final expiry?) =>
                      'Active until ${formatSubscriptionDateTime(expiry)}',
                    (true, null) => 'Active',
                    (false, final expiry?) =>
                      'Expired on ${formatSubscriptionDateTime(expiry)}. '
                          'Choose a plan to continue.',
                    (false, null) => 'Choose a plan to continue.',
                  },
                  style: AppTextStyles.bodySmall.copyWith(
                    fontSize: 12.5,
                    color: text,
                  ),
                ),
              ],
            ),
          ),
          if (subscription.isLocalDemo) ...[
            const SizedBox(width: 8),
            const _DemoPill(),
          ],
        ],
      ),
    );
  }
}

/// Small amber "DEMO" pill.
class _DemoPill extends StatelessWidget {
  const _DemoPill();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: AppColors.warningSoft,
      borderRadius: BorderRadius.circular(AppConstants.radiusPill),
      border: Border.all(color: _Ui.bannerAmberBorder, width: 0.5),
    ),
    child: Text(
      'DEMO',
      style: AppTextStyles.labelSmall.copyWith(color: _Ui.bannerAmberText),
    ),
  );
}

// ---------------------------------------------------------------------------
// Plan card
// ---------------------------------------------------------------------------

/// One solid-color plan card with white text. Selected = 2 dp dark navy
/// outline 3 dp outside the card, a filled white check radio and a 1.02
/// scale-up.
class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.option,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final PlanOption option;
  final Color color;
  final bool selected;

  /// Null while the account already has an active plan.
  final VoidCallback? onTap;

  String get _semanticLabel {
    final members = option.totalUsers == 1
        ? '1 member'
        : _membersChipLabel(option);
    return '${option.name} plan'
        '${selected ? ', selected' : ''}. '
        '${option.priceLabel} for ${option.durationLabel}, '
        '$members. ${option.description} '
        'Includes: ${option.features.join(', ')}.';
  }

  @override
  Widget build(BuildContext context) {
    final duration = _Ui.motion(context);
    final radius = BorderRadius.circular(_Ui.cardRadius);
    final members = _membersChipLabel(option);
    final chipFill = Color.lerp(color, Colors.white, 0.12)!;

    return Semantics(
      key: ValueKey('plan-${option.id}'),
      container: true,
      button: true,
      enabled: onTap != null,
      selected: selected,
      label: _semanticLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: AnimatedScale(
        scale: selected ? 1.02 : 1,
        duration: duration,
        curve: _Ui.curve,
        // Outline slot: a 2 dp navy ring 3 dp outside the card when
        // selected, transparent otherwise (constant size, so no layout
        // jump).
        child: AnimatedContainer(
          duration: duration,
          curve: _Ui.curve,
          padding: const EdgeInsets.all(_Ui.outlineGap),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(
              _Ui.cardRadius + _Ui.outlineSlot,
            ),
            border: Border.all(
              color: selected ? _Ui.ink : Colors.transparent,
              width: _Ui.outlineWidth,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: selected ? 0.32 : 0.18),
                  blurRadius: selected ? 18 : 10,
                  offset: Offset(0, selected ? 8 : 4),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                splashColor: Colors.white.withValues(alpha: 0.12),
                highlightColor: Colors.white.withValues(alpha: 0.06),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                option.name,
                                style: AppTextStyles.titleMedium.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          _RadioMark(selected: selected, color: color),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _PriceLine(option: option),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _InfoChip(
                            icon: Icons.schedule_rounded,
                            label: option.durationLabel,
                            fill: chipFill,
                          ),
                          if (members != null)
                            _InfoChip(
                              icon: Icons.people_alt_rounded,
                              label: members,
                              fill: chipFill,
                            ),
                        ],
                      ),
                      // The backend may send an empty description or no
                      // items: skip those parts rather than draw blanks.
                      if (option.description.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          option.description,
                          style: AppTextStyles.bodySmall.copyWith(
                            height: 1.45,
                            color: _Ui.whiteSoft,
                          ),
                        ),
                      ],
                      if (option.features.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Divider(height: 1, color: _Ui.whiteDivider),
                        ),
                        for (final (i, feature) in option.features.indexed)
                          _FeatureRow(
                            feature,
                            color: color,
                            isLast: i == option.features.length - 1,
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Large bold white price + softer "/ duration" on one baseline, kept as
/// one rich text ("₹1 / 15 Days").
class _PriceLine extends StatelessWidget {
  const _PriceLine({required this.option});

  final PlanOption option;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: option.priceLabel,
          style: AppTextStyles.hero.copyWith(
            fontSize: 32,
            height: 1.1,
            color: Colors.white,
          ),
        ),
        TextSpan(
          text: ' / ${option.durationLabel}',
          style: AppTextStyles.bodySmall.copyWith(
            fontWeight: FontWeight.w500,
            color: _Ui.whiteSoft,
          ),
        ),
      ],
    ),
  );
}

/// Empty white ring when unselected; white filled circle with a check in
/// the card color when selected.
class _RadioMark extends StatelessWidget {
  const _RadioMark({required this.selected, required this.color});

  final bool selected;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 24,
    child: AnimatedSwitcher(
      duration: _Ui.motion(context),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) =>
          ScaleTransition(scale: animation, child: child),
      child: selected
          ? Container(
              key: const ValueKey('on'),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
              ),
              child: Icon(Icons.check_rounded, size: 16, color: color),
            )
          : Container(
              key: const ValueKey('off'),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
    ),
  );
}

/// Pill in a slightly lighter shade of the card color, white icon + bold
/// 12 sp label.
class _InfoChip extends StatelessWidget {
  const _InfoChip({
    required this.icon,
    required this.label,
    required this.fill,
  });

  final IconData icon;
  final String label;
  final Color fill;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(AppConstants.radiusPill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: Colors.white),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: AppTextStyles.bodySmall.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Small white circle with a check in the card color, then white text.
class _FeatureRow extends StatelessWidget {
  const _FeatureRow(this.feature, {required this.color, this.isLast = false});

  final String feature;
  final Color color;
  final bool isLast;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 18,
          height: 18,
          margin: const EdgeInsets.only(top: 1),
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.check_rounded, size: 13, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            feature,
            style: AppTextStyles.bodyMedium.copyWith(color: Colors.white),
          ),
        ),
      ],
    ),
  );
}

/// Shown in the cards' place when the plans can't be loaded (with Retry)
/// or none are offered. The app's own text — never a raw error.
class _PlansMessage extends StatelessWidget {
  const _PlansMessage({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: _Ui.outlineSlot,
      vertical: 24,
    ),
    child: onRetry == null
        ? Text(
            message,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodySmall.copyWith(color: _Ui.muted),
          )
        : AppErrorView(message: message, onRetry: onRetry),
  );
}

// ---------------------------------------------------------------------------
// Bottom bar
// ---------------------------------------------------------------------------

/// Fixed bar in the page color: the "plan is active" note, or the selected
/// plan summary above the Continue button. Respects the bottom safe area.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.selected,
    required this.isActive,
    required this.onContinue,
  });

  final PlanOption? selected;
  final bool isActive;

  /// Null while disabled (no selection, or status still loading).
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final plan = selected;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _Ui.pageBackground,
        boxShadow: [
          BoxShadow(
            color: _Ui.ink.withValues(alpha: 0.07),
            blurRadius: 14,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: _CenteredColumn(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(_Ui.gutter, 12, _Ui.gutter, 12),
            child: isActive
                ? const _ActivePlanNote()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AnimatedSize(
                        duration: _Ui.motion(context),
                        curve: _Ui.curve,
                        alignment: Alignment.topCenter,
                        child: plan == null
                            ? const SizedBox(width: double.infinity)
                            : Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(
                                  '${plan.name} · ${plan.priceLabel} / '
                                  '${plan.durationLabel}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: _Ui.muted,
                                  ),
                                ),
                              ),
                      ),
                      _ContinueButton(onPressed: onContinue),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Soft green panel shown instead of the button while a plan is active.
class _ActivePlanNote extends StatelessWidget {
  const _ActivePlanNote();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: _Ui.bannerGreenFill,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _Ui.bannerGreenBorder, width: 0.5),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.info_outline_rounded,
          size: 20,
          color: AppColors.success,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Your plan is active. You can choose a new plan after it '
            'expires.',
            style: AppTextStyles.bodySmall.copyWith(color: _Ui.bannerGreenText),
          ),
        ),
      ],
    ),
  );
}

/// Full-width 52 dp dark navy pill with a white bold label and a trailing
/// arrow; faded while disabled.
class _ContinueButton extends StatelessWidget {
  const _ContinueButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: _Ui.ink,
        foregroundColor: Colors.white,
        disabledBackgroundColor: _Ui.ink.withValues(alpha: 0.3),
        disabledForegroundColor: Colors.white,
        minimumSize: const Size(0, 52),
        shape: const StadiumBorder(),
        textStyle: AppTextStyles.buttonText,
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text('Continue', textAlign: TextAlign.center)),
          SizedBox(width: 8),
          Icon(Icons.arrow_forward_rounded, size: 20),
        ],
      ),
    ),
  );
}
