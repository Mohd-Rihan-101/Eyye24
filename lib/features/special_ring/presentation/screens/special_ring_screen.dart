import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/app_screen_intro.dart';
import '../../domain/safety_device.dart';
import '../providers/devices_provider.dart';
import '../widgets/device_widgets.dart';

/// Local ring lifecycle: Idle → (Starting) → Ringing → Stopped.
enum _RingPhase { idle, starting, ringing, stopped }

/// Special Ring: pick a device and ring it.
///
/// UI/local state only — no ring API exists yet. The device list is sample
/// data ([devicesProvider]) and "ringing" is a state on this screen; no
/// remote device is contacted, and the copy says so. To connect the
/// backend, call it from [_ring]/[_stop] and keep the phases as they are.
class SpecialRingScreen extends ConsumerStatefulWidget {
  const SpecialRingScreen({super.key});

  @override
  ConsumerState<SpecialRingScreen> createState() => _SpecialRingScreenState();
}

class _SpecialRingScreenState extends ConsumerState<SpecialRingScreen> {
  String? _selectedId;
  _RingPhase _phase = _RingPhase.idle;
  Timer? _startTimer;

  bool get _busy =>
      _phase == _RingPhase.starting || _phase == _RingPhase.ringing;

  @override
  void dispose() {
    _startTimer?.cancel();
    super.dispose();
  }

  void _select(SafetyDevice device) => setState(() {
    _selectedId = device.id;
    _phase = _RingPhase.idle;
  });

  void _ring() {
    setState(() => _phase = _RingPhase.starting);
    // Short local transition only — no network call is made.
    _startTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _phase = _RingPhase.ringing);
    });
  }

  void _stop() => setState(() => _phase = _RingPhase.stopped);

  @override
  Widget build(BuildContext context) {
    final devices = ref.watch(devicesProvider);

    if (devices.isEmpty) {
      return const AppScaffold(
        title: 'Special Ring',
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: AppFeaturePlaceholder(
              icon: Icons.devices_other_rounded,
              title: 'No devices available',
              message:
                  'Devices linked to your Safe Circle will appear here so '
                  'you can ring them.',
              badgeLabel: null,
            ),
          ),
        ),
      );
    }

    final selected = devices.where((d) => d.id == _selectedId).firstOrNull;

    return AppScaffold(
      title: 'Special Ring',
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              children: [
                const AppScreenIntro(
                  icon: Icons.campaign_rounded,
                  message:
                      'Play a loud ring on a device to find it — even when '
                      'it is on silent.',
                ),
                const SizedBox(height: 16),
                const AppNotice(
                  message:
                      'Preview with sample devices. Ringing is shown on this '
                      'screen only — no device is contacted yet.',
                ),
                const SizedBox(height: 24),
                Text('Choose a device', style: AppTextStyles.titleMedium),
                const SizedBox(height: 12),
                for (final device in devices) ...[
                  DeviceCard(
                    device: device,
                    selected: device.id == _selectedId,
                    onTap: _busy ? null : () => _select(device),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
          _RingActionBar(
            device: selected,
            phase: _phase,
            onRing: _ring,
            onStop: _stop,
          ),
        ],
      ),
    );
  }
}

/// Fixed bottom area: current ring status plus the Ring / Stop action.
class _RingActionBar extends StatelessWidget {
  const _RingActionBar({
    required this.device,
    required this.phase,
    required this.onRing,
    required this.onStop,
  });

  final SafetyDevice? device;
  final _RingPhase phase;
  final VoidCallback onRing;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final device = this.device;
    final ringing = phase == _RingPhase.ringing;
    final canRing = device != null && device.isOnline;

    final Widget status;
    if (device == null) {
      status = const _Hint('Select a device to ring.');
    } else if (!device.isOnline) {
      status = AppNotice(
        tone: AppCardTone.warning,
        icon: Icons.wifi_off_rounded,
        message:
            '${device.name} is offline. It can be rung once it is back '
            'online.',
      );
    } else if (ringing) {
      status = AppNotice(
        tone: AppCardTone.blush,
        leading: const RingingPulse(),
        message: 'Ringing ${device.name} (preview)',
      );
    } else if (phase == _RingPhase.stopped) {
      status = AppNotice(
        tone: AppCardTone.success,
        icon: Icons.check_circle_rounded,
        message: 'Ringing stopped for ${device.name}.',
      );
    } else {
      status = _Hint('Ready to ring ${device.name}.');
    }

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            status,
            const SizedBox(height: 12),
            if (ringing)
              AppButton(
                label: 'Stop Ringing',
                icon: Icons.notifications_off_rounded,
                variant: AppButtonVariant.outlined,
                onPressed: onStop,
              )
            else
              AppButton(
                label: phase == _RingPhase.stopped
                    ? 'Ring Again'
                    : 'Ring Device',
                icon: Icons.campaign_rounded,
                isLoading: phase == _RingPhase.starting,
                onPressed: canRing ? onRing : null,
              ),
          ],
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.center,
    style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w600),
  );
}
