import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../family/domain/family_group.dart';
import '../../../family/presentation/providers/family_controller.dart';
import '../../../notifications/presentation/utils/notification_time.dart';
import '../../data/sos_remote_data_source.dart';
import '../../domain/sos_alert.dart';
import '../providers/sos_live_controllers.dart';

/// One real SOS alert: `GET /families/{id}/sos/{sos}`, plus Acknowledge
/// (other members) and Resolve.
///
/// Everything shown comes from the server. Who may resolve is decided by
/// the server (the member who raised it, the owner or an admin); the
/// button is only offered where that looks possible, and a `403` is shown
/// as returned. Also opened by a tapped SOS push or Notification Center
/// card that carries valid `family_id` / `sos_id`
/// (`resolveNotificationDestination`).
class SosAlertScreen extends ConsumerWidget {
  const SosAlertScreen({super.key, required this.familyId, required this.sosId});

  final String familyId;
  final String sosId;

  SosAlertKey get _key => (familyId: familyId, sosId: sosId);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sosAlertProvider(_key));
    final controller = ref.read(sosAlertProvider(_key).notifier);
    final alert = state.alert;

    final Widget body;
    if (alert == null && state.isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (alert == null) {
      body = _LoadError(
        message: state.loadError ?? 'Could not load this SOS alert.',
        onRetry: controller.load,
      );
    } else {
      body = RefreshIndicator(
        onRefresh: controller.load,
        child: _AlertDetails(alert: alert, state: state, controller: controller),
      );
    }
    return AppScaffold(title: 'SOS Alert', body: body);
  }
}

class _AlertDetails extends ConsumerWidget {
  const _AlertDetails({
    required this.alert,
    required this.state,
    required this.controller,
  });

  final SosAlert alert;
  final SosAlertState state;
  final SosAlertController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    final family = ref
        .watch(familyProvider)
        .groups
        .where((group) => group.id == alert.familyId)
        .firstOrNull;
    final raisedByMe = userId != null && '$userId' == alert.triggeredBy;
    final canResolve = alert.isActive &&
        (raisedByMe || family?.isOwner == true || family?.myPermission == 'admin');
    final canAcknowledge = alert.isActive && !raisedByMe;
    final triggeredAt = alert.triggeredAt;
    final resolvedAt = alert.resolvedAt;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        _StatusBanner(active: alert.isActive),
        const SizedBox(height: 16),
        AppCard(
          radius: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Row(label: 'Safe Circle', value: _familyName(family)),
              const SizedBox(height: 12),
              _Row(
                label: 'Raised by',
                value: raisedByMe ? 'You' : 'A member of this Safe Circle',
              ),
              if (triggeredAt != null) ...[
                const SizedBox(height: 12),
                _Row(
                  label: 'Raised',
                  value: formatNotificationTime(triggeredAt.toLocal()),
                ),
              ],
              const SizedBox(height: 12),
              _Row(label: 'Message', value: alert.message ?? 'No message'),
              const SizedBox(height: 12),
              _Row(
                label: 'Location',
                value: alert.hasLocation
                    ? '${alert.latitude!.toStringAsFixed(5)}, '
                          '${alert.longitude!.toStringAsFixed(5)}'
                    : 'Not shared',
              ),
              if (resolvedAt != null) ...[
                const SizedBox(height: 12),
                _Row(
                  label: 'Resolved',
                  value: formatNotificationTime(resolvedAt.toLocal()),
                ),
              ],
            ],
          ),
        ),
        if (state.actionError != null) ...[
          const SizedBox(height: 12),
          AppNotice(
            tone: AppCardTone.warning,
            icon: Icons.error_outline_rounded,
            message: state.actionError!,
          ),
        ],
        if (state.acknowledged) ...[
          const SizedBox(height: 12),
          const AppNotice(
            tone: AppCardTone.success,
            icon: Icons.check_circle_outline_rounded,
            message: 'You acknowledged this alert.',
          ),
        ],
        const SizedBox(height: 20),
        if (canAcknowledge && !state.acknowledged) ...[
          AppButton(
            label: 'Acknowledge',
            variant: AppButtonVariant.emergency,
            isLoading: state.busy == SosAlertAction.acknowledge,
            onPressed: state.busy == null ? controller.acknowledge : null,
          ),
          const SizedBox(height: 10),
        ],
        if (canResolve)
          AppButton(
            label: raisedByMe ? "I'm Safe — Resolve" : 'Mark as Resolved',
            variant: AppButtonVariant.outlined,
            isLoading: state.busy == SosAlertAction.resolve,
            onPressed: state.busy == null ? () => _resolve(context) : null,
          ),
      ],
    );
  }

  String _familyName(FamilyGroup? family) => family?.name ?? 'Safe Circle';

  Future<void> _resolve(BuildContext context) async {
    final note = await showDialog<String>(
      context: context,
      builder: (context) => const _ResolveDialog(),
    );
    if (note == null) return; // Cancelled.
    await controller.resolve(note: note.trim().isEmpty ? null : note);
  }
}

class _ResolveDialog extends StatefulWidget {
  const _ResolveDialog();

  @override
  State<_ResolveDialog> createState() => _ResolveDialogState();
}

class _ResolveDialogState extends State<_ResolveDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Resolve this SOS?'),
      content: TextField(
        controller: _note,
        maxLength: SosRemoteDataSourceImpl.maxResolutionNoteLength,
        minLines: 1,
        maxLines: 3,
        decoration: const InputDecoration(labelText: 'Note (optional)'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_note.text),
          child: const Text('Resolve'),
        ),
      ],
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    return AppNotice(
      tone: active ? AppCardTone.warning : AppCardTone.success,
      icon: active ? Icons.sos_rounded : Icons.check_circle_outline_rounded,
      message: active ? 'This SOS is active.' : 'This SOS has been resolved.',
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium,
            ),
            const SizedBox(height: 16),
            AppButton(label: 'Retry', onPressed: onRetry),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: AppTextStyles.labelSmall),
        const SizedBox(height: 3),
        Text(
          value,
          style: AppTextStyles.bodyLarge.copyWith(color: AppColors.textPrimary),
        ),
      ],
    );
  }
}
