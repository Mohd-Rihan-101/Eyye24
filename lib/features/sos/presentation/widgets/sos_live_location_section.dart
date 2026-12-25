import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../location/presentation/providers/location_providers.dart';
import '../../../location/presentation/utils/location_time.dart';
import '../../../location/presentation/widgets/directions_action.dart';
import '../../../location/presentation/widgets/live_location_map.dart';
import '../../../location/presentation/widgets/member_marker.dart';
import '../../../notifications/presentation/utils/notification_time.dart';
import '../../domain/sos_alert.dart';
import '../../domain/sos_live_location.dart';
import '../providers/sos_live_location_controller.dart';

/// A position older than this is "may be outdated": the server's own limit
/// for an SOS (`LocationAdvancedController::sosStatus`).
const sosLocationStaleAfter = Duration(minutes: 2);

/// The SOS map's height: smaller than Lost Phone's, so there is always
/// room beside it to scroll the alert.
double sosMapHeight(double screenHeight) =>
    (screenHeight * 0.4).clamp(220.0, 440.0);

/// Where the sender is, on a map: their live position while the SOS is
/// active, the last one received once it is resolved, or the place where
/// the SOS started when nothing has been received. Presentation only: the
/// SOS alert screen refreshes [live].
class SosLiveLocationSection extends ConsumerWidget {
  const SosLiveLocationSection({
    super.key,
    required this.alert,
    required this.live,
    required this.showDirections,
    required this.onRetry,
  });

  final SosAlert alert;
  final SosLiveLocationState live;

  /// Offer Directions: to the live position once there is one, until then
  /// to where the SOS was raised (labelled as such, also while loading).
  final bool showDirections;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = alert.isActive;
    final location = live.location;
    final error = live.refreshError;
    final height = sosMapHeight(MediaQuery.sizeOf(context).height);
    // Not asked yet, or the first answer is on its way.
    final loading =
        active && location == null && !live.hasLoaded && error == null;
    if (!active && location == null && !alert.hasLocation) {
      return const SizedBox.shrink(); // The details say "Not shared".
    }

    // Keeps "Last updated 4 min ago" true between refreshes.
    ref.watch(locationTickerProvider);
    final now = ref.watch(locationClockProvider)();
    // The server decides; the phone's clock only when it can't be asked.
    final stale =
        active &&
        location != null &&
        (live.serverSaysStale ||
            (error != null &&
                now.difference(location.recordedAt) > sosLocationStaleAfter));
    final updated = location == null
        ? null
        : 'Last updated ${formatUpdatedAgo(location.recordedAt, now: now)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (active && error != null) ...[
          AppNotice(
            tone: AppCardTone.warning,
            icon: Icons.sync_problem_rounded,
            message: describeSosLiveLocationError(
              error,
              hasLocation: location != null,
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: live.isRefreshing ? null : onRetry,
              child: const Text('Retry'),
            ),
          ),
        ],
        if (loading)
          SizedBox(height: height, child: const AppLoader())
        else ...[
          if (active && location == null && error == null) ...[
            AppNotice(
              tone: AppCardTone.surface,
              icon: Icons.location_searching_rounded,
              message: alert.hasLocation
                  ? 'No live location received yet. The map shows where the '
                        'SOS started.'
                  : 'No live location received yet, and no location was '
                        'shared when the SOS started.',
            ),
            const SizedBox(height: 12),
          ],
          if (stale) ...[
            const AppNotice(
              tone: AppCardTone.warning,
              icon: Icons.history_rounded,
              message: 'This location may be outdated.',
            ),
            const SizedBox(height: 12),
          ],
          if (location != null)
            ..._map(
              // A new key when the first live position arrives, so the map
              // opens there instead of staying on the starting point.
              key: const ValueKey('sos-map-live'),
              label: active ? 'Live location' : 'Last known location',
              latitude: location.latitude,
              longitude: location.longitude,
              accuracy: location.accuracy,
              detail: [
                updated!,
                if (location.accuracy case final accuracy?)
                  'Accuracy ${formatAccuracy(accuracy)}',
              ].join(' · '),
              dimmed: stale || !active,
              height: height,
            )
          else if (alert.hasLocation)
            ..._map(
              key: const ValueKey('sos-map-start'),
              label: 'Where the SOS started',
              latitude: alert.latitude!,
              longitude: alert.longitude!,
              dimmed: true,
              height: height,
            ),
        ],
        if (showDirections && (location != null || alert.hasLocation)) ...[
          const SizedBox(height: 12),
          _directions(location, now, stale: stale),
        ],
        const SizedBox(height: 16),
      ],
    );
  }

  /// One button, for the position on the map above it. The starting
  /// position is never presented as where the sender is now.
  Widget _directions(
    SosLocationPoint? location,
    DateTime now, {
    required bool stale,
  }) {
    if (location != null) {
      return DirectionsAction(
        latitude: location.latitude,
        longitude: location.longitude,
        age: 'Last seen ${formatUpdatedAgo(location.recordedAt, now: now)}',
        mayHaveMoved: stale,
      );
    }
    final at = alert.triggeredAt;
    return DirectionsAction(
      latitude: alert.latitude,
      longitude: alert.longitude,
      age: [
        'Where the SOS was raised',
        if (at != null) formatNotificationTime(at.toLocal(), now: now),
      ].join(', '),
      mayHaveMoved: true,
    );
  }

  List<Widget> _map({
    required Key key,
    required String label,
    required double latitude,
    required double longitude,
    required bool dimmed,
    required double height,
    double? accuracy,
    String? detail,
  }) => [
    Text(label, style: AppTextStyles.titleMedium),
    if (detail != null) ...[
      const SizedBox(height: 2),
      Text(detail, style: AppTextStyles.bodyMedium),
    ],
    const SizedBox(height: 10),
    LiveLocationMap(
      key: key,
      latitude: latitude,
      longitude: longitude,
      accuracy: accuracy,
      title: label,
      style: const MemberMarkerStyle(
        label: 'SOS',
        color: AppColors.sosEmergency,
        isYou: false,
        selected: true,
      ),
      dimmed: dimmed,
      height: height,
    ),
  ];
}
