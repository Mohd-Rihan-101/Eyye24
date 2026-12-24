import 'dart:async';

import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_loader.dart';
import '../providers/location_providers.dart';
import '../providers/location_tracking_controller.dart';
import 'member_marker.dart';

/// One person's pin on Google Maps, following their position on each
/// refresh. Used by Lost Phone → Track and the SOS alert screen. Without a
/// Maps key in this build, a plain panel instead.
class LiveLocationMap extends ConsumerStatefulWidget {
  const LiveLocationMap({
    super.key,
    required this.latitude,
    required this.longitude,
    required this.title,
    required this.style,
    required this.height,
    this.accuracy,
    this.dimmed = false,
  });

  final double latitude;
  final double longitude;

  /// Metres; draws a circle around the pin when known.
  final double? accuracy;

  /// Shown when the pin is tapped.
  final String title;
  final MemberMarkerStyle style;
  final double height;

  /// The position is not current: the pin is faded.
  final bool dimmed;

  @override
  ConsumerState<LiveLocationMap> createState() => _LiveLocationMapState();
}

class _LiveLocationMapState extends ConsumerState<LiveLocationMap> {
  static const _zoom = 16.0;

  final _markers = MemberMarkerFactory();
  GoogleMapController? _map;
  bool _drawing = false;

  LatLng get _point => LatLng(widget.latitude, widget.longitude);

  // The camera starts on the member (initialCameraPosition) and otherwise
  // moves only when the user taps Re-center: a refresh moves the pin but
  // never the camera, so looking around or zooming is not undone.
  void _recenter() {
    unawaited(
      _map?.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: _point, zoom: _zoom),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _map?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasKey = ref.watch(mapsApiKeyConfiguredProvider);
    final child = switch (hasKey) {
      AsyncData(value: true) => _googleMap(context),
      AsyncData() || AsyncError() => _NoMap(
        latitude: widget.latitude,
        longitude: widget.longitude,
      ),
      _ => const AppLoader(),
    };
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(height: widget.height, child: child),
    );
  }

  Widget _googleMap(BuildContext context) {
    final style = widget.style;
    final icon = _markers.cached(style);
    if (icon == null && !_drawing) {
      _drawing = true;
      final ratio = MediaQuery.devicePixelRatioOf(context);
      _markers
          .build(style, devicePixelRatio: ratio)
          .then(
            (_) {
              if (mounted) setState(() => _drawing = false);
            },
            onError: (Object _) {
              if (mounted) setState(() => _drawing = false);
            },
          );
    }
    final accuracy = widget.accuracy;
    // The same read as the Map tab; no permission is requested here.
    final locationGranted = ref.watch(
      locationTrackingControllerProvider.select((s) => s.access.isGranted),
    );
    return Stack(
      children: [
        GoogleMap(
          // The map sits in the screen's scrolling list: without this the
          // list wins every drag and the map ignores pans and pinches.
          gestureRecognizers: {
            Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
          },
          initialCameraPosition: CameraPosition(target: _point, zoom: _zoom),
          markers: {
            Marker(
              markerId: const MarkerId('member'),
              position: _point,
              icon: icon ?? BitmapDescriptor.defaultMarker,
              alpha: widget.dimmed ? 0.6 : 1,
              infoWindow: InfoWindow(title: widget.title),
            ),
          },
          circles: {
            if (accuracy != null)
              Circle(
                circleId: const CircleId('member-accuracy'),
                center: _point,
                radius: accuracy,
                strokeWidth: 1,
                strokeColor: style.color.withValues(alpha: 0.7),
                fillColor: style.color.withValues(alpha: 0.12),
              ),
          },
          scrollGesturesEnabled: true,
          zoomGesturesEnabled: true,
          rotateGesturesEnabled: true,
          tiltGesturesEnabled: true,
          zoomControlsEnabled: true,
          myLocationEnabled: locationGranted,
          myLocationButtonEnabled: locationGranted,
          mapToolbarEnabled: false,
          compassEnabled: true,
          onMapCreated: (controller) => _map = controller,
        ),
        Positioned(
          left: 12,
          bottom: 36,
          child: FloatingActionButton.small(
            heroTag: null,
            tooltip: 'Re-center',
            backgroundColor: AppColors.surface,
            foregroundColor: AppColors.navy,
            onPressed: _recenter,
            child: const Icon(Icons.center_focus_strong_rounded),
          ),
        ),
      ],
    );
  }
}

/// No Google Maps key in this build: the position as text, never a fake map.
class _NoMap extends StatelessWidget {
  const _NoMap({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.surfaceAlt,
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.map_outlined,
              size: 40,
              color: AppColors.textSecondary,
            ),
            const SizedBox(height: 10),
            Text(
              '${latitude.toStringAsFixed(5)}, '
              '${longitude.toStringAsFixed(5)}',
              style: AppTextStyles.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'The map is not set up in this build.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}
