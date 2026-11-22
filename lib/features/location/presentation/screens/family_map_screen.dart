import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/demo/demo_mode.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/demo_badge.dart';
import '../../../../core/widgets/settings_tile.dart';
import '../../../family/presentation/providers/demo_family_controller.dart';
import '../../../family_contact/presentation/providers/family_contacts_provider.dart';
import '../providers/location_consent_controller.dart';
import '../providers/location_providers.dart';
import 'live_family_map_view.dart';

/// A person shown on the demo map.
class _MapPerson {
  const _MapPerson({
    required this.id,
    required this.name,
    required this.place,
    required this.anchor,
    required this.battery,
    this.isYou = false,
  });

  final String id;
  final String name;

  /// Invented place label for the demo ("Near Home").
  final String place;

  /// Resting position as a fraction of the map area.
  final Offset anchor;
  final int battery;
  final bool isYou;
}

const _places = ['Near Home', 'Near School', 'Near Office', 'Near Market'];
const _anchors = [
  Offset(0.50, 0.52),
  Offset(0.24, 0.30),
  Offset(0.76, 0.34),
  Offset(0.30, 0.76),
  Offset(0.72, 0.74),
];
const _batteries = [82, 64, 47, 91, 35];

/// Map tab.
///
/// With live location on ([locationApiEnabledProvider], the default) this is
/// [LiveFamilyMapView]: real Google Maps with the backend's family
/// locations. The rest of this class is the fallback for builds with
/// `EYYE24_LOCATION_API=false`: in demo mode this
/// is a SIMULATED map: a drawn schematic (not real map tiles) with invented
/// positions for "You" and the Safe Circle's demo members — or labelled
/// sample people when there are none. "Simulate movement" nudges the pins on
/// a timer. No device location is read, no OS permission is requested and
/// nobody is tracked; the screen says so. With demo mode off it is the
/// honest "coming next" placeholder.
class FamilyMapScreen extends ConsumerStatefulWidget {
  const FamilyMapScreen({super.key});

  @override
  ConsumerState<FamilyMapScreen> createState() => _FamilyMapScreenState();
}

class _FamilyMapScreenState extends ConsumerState<FamilyMapScreen> {
  Timer? _timer;
  int _tick = 0;
  String _selectedId = 'you';

  bool get _moving => _timer != null;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _setMoving(bool moving) {
    _timer?.cancel();
    setState(() {
      _timer = moving
          ? Timer.periodic(const Duration(seconds: 2), (_) {
              if (mounted) setState(() => _tick++);
            })
          : null;
    });
  }

  List<_MapPerson> _people() {
    final demoMembers = [
      for (final invitation in ref.watch(demoFamilyProvider))
        if (invitation.status == DemoInvitationStatus.accepted)
          (id: invitation.memberId, name: invitation.displayName),
    ];
    final others = demoMembers.isNotEmpty
        ? demoMembers
        : [
            for (final contact in ref.watch(familyContactsProvider).contacts)
              (id: contact.id, name: contact.name),
          ];
    return [
      _MapPerson(
        id: 'you',
        name: 'You',
        place: _places.first,
        anchor: _anchors.first,
        battery: _batteries.first,
        isYou: true,
      ),
      for (var i = 0; i < others.length && i < _anchors.length - 1; i++)
        _MapPerson(
          id: others[i].id,
          name: others[i].name,
          place: _places[(i + 1) % _places.length],
          anchor: _anchors[i + 1],
          battery: _batteries[i + 1],
        ),
    ];
  }

  /// Where [person] is drawn now: the anchor, plus a small orbit once
  /// movement has been simulated.
  Offset _position(_MapPerson person, int index) {
    if (_tick == 0) return person.anchor;
    final angle = _tick * 0.7 + index * 1.9;
    return person.anchor +
        Offset(math.cos(angle) * 0.07, math.sin(angle) * 0.06);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(locationApiEnabledProvider)) {
      return const LiveFamilyMapView();
    }
    if (!ref.watch(demoModeProvider)) {
      return const AppScaffold(
        title: 'Map',
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(AppConstants.spacingLg),
            child: AppFeaturePlaceholder(
              icon: Icons.map_outlined,
              title: 'Map',
              message:
                  "Family members' locations will appear here once "
                  'location tracking is enabled. This feature is coming next.',
            ),
          ),
        ),
      );
    }

    final people = _people();
    final selected =
        people.where((p) => p.id == _selectedId).firstOrNull ?? people.first;
    final sharing =
        ref.watch(locationConsentProvider) == LocationConsentState.consented;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    return AppScaffold(
      title: 'Map',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          const AppNotice(
            tone: AppCardTone.warning,
            icon: Icons.science_outlined,
            message:
                'Demo map with simulated positions. Live location is not '
                'connected yet — no real person or device is being tracked.',
          ),
          const SizedBox(height: 12),
          AspectRatio(
            aspectRatio: 1.15,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppConstants.radiusCard),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = constraints.biggest;
                  return Stack(
                    children: [
                      const Positioned.fill(
                        child: CustomPaint(painter: _SchematicMapPainter()),
                      ),
                      const Positioned(
                        top: 10,
                        left: 10,
                        child: DemoBadge(label: 'DEMO MAP'),
                      ),
                      for (var i = 0; i < people.length; i++)
                        _buildPin(
                          people[i],
                          _position(people[i], i),
                          size,
                          selected: people[i].id == selected.id,
                          animate: !reduceMotion,
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          SettingsSection(
            children: [
              SettingsSwitchTile(
                icon: Icons.directions_walk_rounded,
                title: 'Simulate movement',
                subtitle: _moving
                    ? 'Pins move every 2 seconds (demo)'
                    : 'Pins are still',
                value: _moving,
                onChanged: _setMoving,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text('On the map', style: AppTextStyles.titleMedium),
              ),
              const DemoBadge(),
            ],
          ),
          const SizedBox(height: 10),
          for (final person in people)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _PersonTile(
                person: person,
                selected: person.id == selected.id,
                updated: _tick == 0 ? 'Demo position' : 'Moved just now (demo)',
                onTap: () => setState(() => _selectedId = person.id),
              ),
            ),
          const SizedBox(height: 8),
          SettingsSection(
            children: [
              SettingsTile(
                icon: Icons.share_location_rounded,
                title: 'Location sharing',
                subtitle: sharing
                    ? 'Your sharing choice is on'
                    : 'Your sharing choice is off',
                onTap: () => context.push(RoutePaths.settingsLocation),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPin(
    _MapPerson person,
    Offset position,
    Size mapSize, {
    required bool selected,
    required bool animate,
  }) {
    const pinSize = 44.0;
    final left = (position.dx * mapSize.width - pinSize / 2).clamp(
      0.0,
      mapSize.width - pinSize,
    );
    final top = (position.dy * mapSize.height - pinSize / 2).clamp(
      0.0,
      mapSize.height - pinSize,
    );
    return AnimatedPositioned(
      key: ValueKey('map-pin-${person.id}'),
      duration: animate ? const Duration(milliseconds: 900) : Duration.zero,
      curve: Curves.easeInOut,
      left: left,
      top: top,
      width: pinSize,
      height: pinSize,
      child: Semantics(
        button: true,
        selected: selected,
        label: '${person.name}, ${person.place}, demo position',
        excludeSemantics: true,
        onTap: () => setState(() => _selectedId = person.id),
        child: GestureDetector(
          onTap: () => setState(() => _selectedId = person.id),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: person.isYou ? AppColors.primary : AppColors.navy,
              border: Border.all(
                color: selected ? AppColors.accentYellow : AppColors.surface,
                width: 3,
              ),
            ),
            child: Text(
              person.name.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: AppTextStyles.titleMedium.copyWith(
                color: AppColors.textOnPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({
    required this.person,
    required this.selected,
    required this.updated,
    required this.onTap,
  });

  final _MapPerson person;
  final bool selected;
  final String updated;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: 18,
      tone: selected ? AppCardTone.blush : AppCardTone.surface,
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: person.isYou ? AppColors.primary : AppColors.navy,
            child: Text(
              person.name.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: AppTextStyles.titleMedium.copyWith(
                fontSize: 14,
                color: AppColors.textOnPrimary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person.name,
                  style: AppTextStyles.titleMedium.copyWith(fontSize: 15),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${person.place} · $updated',
                  style: AppTextStyles.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            person.battery <= 40
                ? Icons.battery_3_bar_rounded
                : Icons.battery_std_rounded,
            size: 18,
            color: AppColors.textSecondary,
          ),
          Text('${person.battery}%', style: AppTextStyles.bodySmall),
        ],
      ),
    );
  }
}

/// A drawn stand-in for map tiles: blocks, a park and a few roads. It is
/// deliberately abstract so it cannot be mistaken for a real place.
class _SchematicMapPainter extends CustomPainter {
  const _SchematicMapPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.surfaceAlt);

    final block = Paint()..color = AppColors.cream;
    final park = Paint()..color = AppColors.successSoft;
    RRect area(double l, double t, double r, double b) => RRect.fromLTRBR(
      l * w,
      t * h,
      r * w,
      b * h,
      const Radius.circular(10),
    );
    canvas
      ..drawRRect(area(0.06, 0.10, 0.36, 0.40), block)
      ..drawRRect(area(0.62, 0.12, 0.94, 0.42), block)
      ..drawRRect(area(0.60, 0.62, 0.94, 0.92), block)
      ..drawRRect(area(0.06, 0.60, 0.40, 0.92), park);

    final road = Paint()
      ..color = AppColors.surface
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;
    final roadEdge = Paint()
      ..color = AppColors.border
      ..strokeWidth = 17
      ..strokeCap = StrokeCap.round;
    final roads = [
      (Offset(0, 0.50 * h), Offset(w, 0.52 * h)),
      (Offset(0.49 * w, 0), Offset(0.51 * w, h)),
      (Offset(0, 0.05 * h), Offset(w, 0.04 * h)),
    ];
    for (final (from, to) in roads) {
      canvas.drawLine(from, to, roadEdge);
    }
    for (final (from, to) in roads) {
      canvas.drawLine(from, to, road);
    }
  }

  @override
  bool shouldRepaint(_SchematicMapPainter oldDelegate) => false;
}
