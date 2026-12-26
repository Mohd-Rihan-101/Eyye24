import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../location/domain/location_access.dart';
import '../../../location/presentation/providers/location_providers.dart';
import '../../../location/presentation/providers/location_tracking_controller.dart';
import '../../../notifications/presentation/providers/push_notification_controller.dart';
import '../../domain/sos_alert.dart';
import '../../domain/sos_location_sharing.dart';
import '../providers/own_active_sos_controller.dart';
import '../providers/sos_live_controllers.dart' show SosAlertKey;
import '../providers/sos_location_upload_controller.dart';

/// Said wherever the sender is told that their location is being shared.
const sosKeepRunningText =
    'Keep EYYE24 running: swiping it away stops sharing.';

/// The button that fixes [status], or null when the user can't fix it here.
String? sosLocationFixLabel(LocationAccessStatus? status) => switch (status) {
  LocationAccessStatus.denied => 'Allow Location',
  LocationAccessStatus.deniedForever => 'Open Settings',
  LocationAccessStatus.serviceDisabled => 'Turn On Location',
  LocationAccessStatus.settingsBlocked => 'Open Location Settings',
  _ => null,
};

/// What [sosLocationFixLabel] offers, then lets an active SOS start sharing.
/// Returns the access after a permission prompt, null when a settings page
/// was opened instead.
Future<LocationAccess?> fixSosLocation(
  WidgetRef ref,
  LocationAccessStatus status,
) async {
  final service = ref.read(deviceLocationServiceProvider);
  final uploads = ref.read(sosLocationUploadProvider.notifier);
  LocationAccess? access;
  switch (status) {
    case LocationAccessStatus.denied:
      access = await service.requestAccess();
    case LocationAccessStatus.deniedForever:
      await service.openAppSettings();
    case LocationAccessStatus.serviceDisabled:
    case LocationAccessStatus.settingsBlocked:
      await service.openLocationSettings();
    case LocationAccessStatus.granted:
    case LocationAccessStatus.unavailable:
      return null;
  }
  await uploads.recheckAccess();
  return access;
}

/// On the sender's own active alert: whether their location is reaching the
/// Safe Circle, and Stop / Resume or the fix for what is in the way.
///
/// An alert this phone did not raise in this sign-in (raised on another
/// phone, or before a logout or reinstall) is never shared by itself: the
/// card then only offers "Share from this phone".
class SosSharingCard extends ConsumerStatefulWidget {
  const SosSharingCard({super.key, required this.alert, this.circleName});

  final SosAlert alert;
  final String? circleName;

  @override
  ConsumerState<SosSharingCard> createState() => _SosSharingCardState();
}

class _SosSharingCardState extends ConsumerState<SosSharingCard> {
  /// The permission prompt answered "never": Android reports that only as
  /// the prompt's own answer, later checks just say "denied".
  bool _promptBlocked = false;

  SosAlertKey get _key =>
      (familyId: widget.alert.familyId, sosId: widget.alert.sosId);

  SosLocationUploadController get _controller =>
      ref.read(sosLocationUploadProvider.notifier);

  @override
  Widget build(BuildContext context) {
    final uploads = ref.watch(sosLocationUploadProvider);
    final remembered = ref.watch(
      ownActiveSosProvider.select(
        (own) => own.any((entry) => entry.record.key == _key),
      ),
    );
    final status = uploads.alerts[_key];
    // Remembered without a status: the server just said this SOS is over.
    if (status == null && remembered) return const SizedBox.shrink();

    final circle = widget.circleName ?? 'your Safe Circle';
    final approximate = uploads.access.isGranted && !uploads.access.precise
        ? ' Only your approximate location is shared.'
        : '';
    final stop = Align(
      alignment: Alignment.centerRight,
      child: TextButton(
        key: const ValueKey('sos-stop-sharing'),
        onPressed: _confirmStop,
        child: const Text('Stop sharing'),
      ),
    );
    final resume = _action(
      'Resume sharing',
      () => _controller.resumeSharing(_key),
    );

    final (icon, tone, message, action) = switch (status) {
      null => (
        Icons.phonelink_ring_outlined,
        AppCardTone.surface,
        'This phone is not sharing your location with this SOS. Share only '
            'from the phone you have with you.',
        _action('Share from this phone', _shareFromThisPhone),
      ),
      SosSharingStatus.waiting || SosSharingStatus.starting => (
        Icons.location_searching_rounded,
        AppCardTone.surface,
        'Finding your location… It will be shared with $circle. '
            '$sosKeepRunningText$approximate',
        stop,
      ),
      SosSharingStatus.sharing => (
        Icons.share_location_rounded,
        AppCardTone.success,
        'Your live location is being shared with $circle until you resolve '
            'this SOS, for up to 24 hours. $sosKeepRunningText$approximate',
        stop,
      ),
      SosSharingStatus.stoppedByUser => (
        Icons.location_disabled_rounded,
        AppCardTone.surface,
        'You stopped sharing your location with this SOS. The SOS is still '
            'active, and $circle can still see the last location sent.',
        resume,
      ),
      SosSharingStatus.windowEnded => (
        Icons.timer_off_outlined,
        AppCardTone.warning,
        'Location sharing stopped after 24 hours. Your SOS is still active.',
        resume,
      ),
      SosSharingStatus.permissionDenied => (
        Icons.location_disabled_rounded,
        AppCardTone.warning,
        "Location permission is off, so $circle can't see where you are now.",
        _fix(uploads.access.status),
      ),
      SosSharingStatus.locationOff => (
        Icons.location_disabled_rounded,
        AppCardTone.warning,
        "Location is turned off on this phone, so $circle can't see where "
            'you are now.',
        _fix(LocationAccessStatus.serviceDisabled),
      ),
      SosSharingStatus.settingsBlocked => (
        Icons.location_disabled_rounded,
        AppCardTone.warning,
        "This phone's location settings are blocking updates. Turn on "
            '"Google Location Accuracy".',
        _fix(LocationAccessStatus.settingsBlocked),
      ),
      SosSharingStatus.cannotSend => (
        Icons.sync_problem_rounded,
        AppCardTone.warning,
        "Your location isn't reaching the server. Trying again "
            'automatically.',
        stop,
      ),
      SosSharingStatus.deviceNotRegistered => (
        Icons.phonelink_erase_rounded,
        AppCardTone.warning,
        "This phone isn't registered with EYYE24, so your location can't be "
            'shared.',
        _registerAgainButton(),
      ),
      SosSharingStatus.checkClock => (
        Icons.schedule_rounded,
        AppCardTone.warning,
        "Your location is not being accepted. Check your phone's date and "
            'time.',
        stop,
      ),
    };

    return Padding(
      key: const ValueKey('sos-sharing-card'),
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: AppNotice(tone: tone, icon: icon, message: message),
          ),
          const SizedBox(height: 8),
          action,
        ],
      ),
    );
  }

  Widget _action(String label, VoidCallback onPressed) => AppButton(
    label: label,
    variant: AppButtonVariant.outlined,
    onPressed: onPressed,
  );

  Widget _fix(LocationAccessStatus reported) {
    final status = reported == LocationAccessStatus.denied && _promptBlocked
        ? LocationAccessStatus.deniedForever
        : reported;
    final label = sosLocationFixLabel(status);
    if (label == null) return const SizedBox.shrink();
    return _action(label, () async {
      final access = await fixSosLocation(ref, status);
      if (!mounted || access == null) return;
      setState(
        () => _promptBlocked =
            access.status == LocationAccessStatus.deniedForever,
      );
    });
  }

  Widget _registerAgainButton() => AppButton(
    label: 'Register again',
    variant: AppButtonVariant.outlined,
    isLoading: ref.watch(
      pushNotificationControllerProvider.select((s) => s.isRegistering),
    ),
    onPressed: () async {
      final uploads = _controller;
      await ref
          .read(pushNotificationControllerProvider.notifier)
          .registerAgain();
      await uploads.recheckAccess();
    },
  );

  void _shareFromThisPhone() => _controller.shareFromThisPhone(
    widget.alert,
    circleName: widget.circleName,
  );

  Future<void> _confirmStop() async {
    final key = _key;
    final controller = _controller;
    final circle = widget.circleName ?? 'Your Safe Circle';
    final others = [
      for (final MapEntry(key: other, value: status)
          in ref.read(sosLocationUploadProvider).alerts.entries)
        if (other != key && status.isRunning) other.familyId,
    ];
    final sameCircle = others.contains(key.familyId);
    final otherCircles = others.toSet().difference({key.familyId}).length;
    final normalSharing = ref
        .read(locationTrackingControllerProvider)
        .isSharingLive;

    final stop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stop sharing your location?'),
        content: SingleChildScrollView(
          child: Text(
            [
              if (sameCircle)
                'This SOS will stop sharing, but another active SOS of yours '
                    'still shares your live location with $circle.'
              else
                '$circle will no longer get your live location from this '
                    'SOS. They can still see the last location sent.',
              'The SOS stays active until it is resolved.',
              if (otherCircles == 1)
                '1 other Safe Circle still receives your live location.'
              else if (otherCircles > 1)
                '$otherCircles other Safe Circles still receive your live '
                    'location.',
              if (normalSharing)
                'Normal location sharing is separate and stays on.',
            ].join('\n\n'),
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Keep sharing'),
          ),
          TextButton(
            key: const ValueKey('sos-stop-sharing-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Stop sharing'),
          ),
        ],
      ),
    );
    if (stop == true) controller.stopSharing(key);
  }
}

/// On the SOS sent screen: that the location is now being shared live. Says
/// nothing until sharing has started; what is in the way of it (permission,
/// location off) is shown there with the location result.
class SosSentSharingNotice extends ConsumerWidget {
  const SosSentSharingNotice({super.key, required this.alerts});

  /// The alerts just sent.
  final List<SosAlertKey> alerts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statuses = ref.watch(
      sosLocationUploadProvider.select((s) => s.alerts),
    );
    final running = [
      for (final key in alerts)
        if (statuses[key] case final status? when status.isRunning) status,
    ];
    if (running.isEmpty) return const SizedBox.shrink();
    final circle = running.length == 1 ? 'Safe Circle' : 'Safe Circles';
    final all = running.every((s) => s == SosSharingStatus.sharing);
    final problem = running.any(
      (s) => s != SosSharingStatus.sharing && s != SosSharingStatus.starting,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AppNotice(
        key: const ValueKey('sos-sent-sharing-notice'),
        tone: problem
            ? AppCardTone.warning
            : all
            ? AppCardTone.success
            : AppCardTone.surface,
        icon: problem
            ? Icons.sync_problem_rounded
            : all
            ? Icons.share_location_rounded
            : Icons.location_searching_rounded,
        message: problem
            ? "Your live location isn't reaching your $circle yet. Open the "
                  'alert to see why.'
            : all
            ? 'Your live location is being shared with your $circle until '
                  'you resolve the SOS, for up to 24 hours. You can stop '
                  'sharing in the alert. $sosKeepRunningText'
            : 'Finding your location… It will be shared live with your '
                  '$circle until you resolve the SOS, for up to 24 hours. '
                  'You can stop sharing in the alert. $sosKeepRunningText',
      ),
    );
  }
}
