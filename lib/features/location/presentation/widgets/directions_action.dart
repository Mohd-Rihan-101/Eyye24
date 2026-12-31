import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/maps_launcher.dart';
import '../../domain/member_location.dart';
import '../utils/location_freshness.dart';

/// "Directions" to a position the screen already shows, always with how old
/// that position is. Nothing leaves the app until the user taps, and then
/// only the coordinates go, to Google Maps.
///
/// Shows nothing for a position that is not valid. Whether the user may see
/// the position at all is decided by the screen (and the backend).
class DirectionsAction extends ConsumerWidget {
  const DirectionsAction({
    super.key,
    required this.latitude,
    required this.longitude,
    required this.age,
    required this.mayHaveMoved,
  });

  /// Directions to a member's last known position.
  DirectionsAction.toMember({
    super.key,
    required MemberLocation location,
    required LocationFreshness freshness,
    required DateTime now,
  }) : latitude = location.latitude,
       longitude = location.longitude,
       age = lastSeenLabel(location, now) ?? 'Last seen time unknown',
       mayHaveMoved = freshness == LocationFreshness.outdated;

  final double? latitude;
  final double? longitude;

  /// How old the position is, e.g. "Last seen 8 min ago".
  final String age;

  /// The position is not current: says so next to the button.
  final bool mayHaveMoved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lat = latitude;
    final lng = longitude;
    final uri = lat == null || lng == null ? null : directionsUri(lat, lng);
    if (uri == null) return const SizedBox.shrink();
    // The button moves below the text when both don't fit on one line.
    final content = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Text(
          mayHaveMoved ? '$age. They may have moved since.' : age,
          style: mayHaveMoved
              ? AppTextStyles.bodySmall.copyWith(color: AppColors.warning)
              : AppTextStyles.bodySmall,
        ),
        FilledButton.icon(
          onPressed: () => _open(context, ref, uri),
          icon: const Icon(Icons.directions_rounded, size: 18),
          label: const Text('Directions'),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.navy,
            foregroundColor: AppColors.textOnPrimary,
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            textStyle: AppTextStyles.buttonText.copyWith(fontSize: 13.5),
          ),
        ),
      ],
    );
    return SizedBox(width: double.infinity, child: content);
  }

  Future<void> _open(BuildContext context, WidgetRef ref, Uri uri) async {
    final opened = await ref.read(mapsLauncherProvider)(uri);
    if (opened || !context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Could not open the map on this phone.')),
      );
  }
}
