import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../family/domain/family_member.dart';
import '../../../family/presentation/providers/family_providers.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';
import '../../../notifications/presentation/utils/notification_time.dart';
import '../../domain/sos_alert.dart';
import '../../domain/sos_responses.dart';

/// Shown when neither the Safe Circle nor the server gives a name.
const sosResponderFallbackName = 'A member of this Safe Circle';

/// The name for [responder]: "You", else the member's name from the
/// loaded Safe Circle, else the name the server sent, else
/// [sosResponderFallbackName]. Never made up.
String sosResponderName(
  SosResponder responder, {
  required List<FamilyMember>? members,
  required String? myUserId,
}) {
  if (myUserId != null && responder.userId == myUserId) return 'You';
  for (final member in members ?? const <FamilyMember>[]) {
    if (member.userId != responder.userId) continue;
    final name = member.displayName.trim();
    if (name.isNotEmpty && name != FamilyMember.unnamed) return name;
    break;
  }
  return responder.name ?? sosResponderFallbackName;
}

/// "Responses" on the sender's SOS alert screen: who has acknowledged,
/// only as the server reported it.
///
///  * the last reload failed → "Could not check responses" + Retry (no
///    list: it may be out of date);
///  * no acknowledgement data from the server → "Responses are not
///    available yet" (an older backend);
///  * an empty list from the server → "Nobody has acknowledged yet";
///  * otherwise the summary and one row per member.
class SosResponsesSection extends ConsumerWidget {
  const SosResponsesSection({
    super.key,
    required this.alert,
    required this.isRefreshing,
    required this.hasError,
    required this.onRetry,
    required this.myUserId,
  });

  final SosAlert alert;
  final bool isRefreshing;
  final bool hasError;
  final VoidCallback onRetry;
  final String? myUserId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final responses = alert.responses;
    final Widget content;
    if (hasError) {
      content = _Status(
        icon: Icons.cloud_off_rounded,
        title: isRefreshing
            ? 'Checking responses…'
            : 'Could not check responses',
        message: 'Check your connection. What you see here may be out of date.',
        action: isRefreshing
            ? null
            : TextButton.icon(
                key: const ValueKey('sos-responses-retry'),
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
      );
    } else if (responses == null) {
      content = const _Status(
        icon: Icons.hourglass_empty_rounded,
        title: 'Responses are not available yet',
        message:
            'Your Safe Circle was alerted. This app cannot show yet who has '
            'seen your SOS.',
      );
    } else if (responses.isEmpty) {
      content = _Status(
        icon: Icons.schedule_rounded,
        title: 'Nobody has acknowledged yet',
        message: alert.isActive
            ? 'You will see here when a member acknowledges your SOS.'
            : null,
      );
    } else {
      content = _ResponderList(
        alert: alert,
        responses: responses,
        myUserId: myUserId,
      );
    }
    return Semantics(
      key: const ValueKey('sos-responses-section'),
      container: true,
      liveRegion: true,
      child: AppCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Responses', style: AppTextStyles.titleMedium),
            const SizedBox(height: 10),
            content,
          ],
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ExcludeSemantics(
              child: Icon(icon, size: 20, color: AppColors.textSecondary),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: AppTextStyles.bodyLarge.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        if (message != null) ...[
          const SizedBox(height: 4),
          Text(
            message!,
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
        ?action,
      ],
    );
  }
}

class _ResponderList extends ConsumerWidget {
  const _ResponderList({
    required this.alert,
    required this.responses,
    required this.myUserId,
  });

  final SosAlert alert;
  final SosResponses responses;
  final String? myUserId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Names from the Safe Circle the user can already see; loaded only
    // when there is someone to name.
    final members = ref.watch(familyMembersProvider(alert.familyId)).value;
    final now = ref.watch(notificationClockProvider)();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const ExcludeSemantics(
              child: Icon(
                Icons.done_all_rounded,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                sosResponsesSummary(responses),
                style: AppTextStyles.bodyLarge.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (final responder in responses.acknowledgements)
          Padding(
            key: ValueKey('sos-responder-${responder.userId}'),
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _line(
                sosResponderName(
                  responder,
                  members: members,
                  myUserId: myUserId,
                ),
                responder.acknowledgedAt,
                now,
              ),
              style: AppTextStyles.bodyMedium,
            ),
          ),
      ],
    );
  }

  static String _line(String name, DateTime? at, DateTime now) {
    final verb = name == 'You' ? 'You acknowledged' : '$name acknowledged';
    if (at == null) return verb;
    return '$verb · ${formatNotificationTime(at.toLocal(), now: now)}';
  }
}
