import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../family/domain/family_group.dart';
import '../../../family/domain/family_member.dart';
import '../../../family/presentation/providers/family_controller.dart';
import '../../../family/presentation/providers/family_providers.dart';
import '../../../lost_phone/presentation/providers/member_track_controller.dart'
    show isLocationNotShared;
import '../../domain/location_access.dart';
import '../../domain/member_location.dart';
import '../providers/location_providers.dart';
import '../providers/location_sharing_controller.dart';
import '../providers/location_tracking_controller.dart';
import '../utils/location_freshness.dart';
import '../utils/location_time.dart';
import '../utils/map_camera_planner.dart';
import '../widgets/directions_action.dart';
import '../widgets/map_status_panel.dart';
import '../widgets/member_marker.dart';
import '../widgets/tracking_status_card.dart';

/// One person on the map: a family member the backend returned a location
/// for, or the signed-in user.
class _MapEntry {
  const _MapEntry({
    required this.key,
    required this.name,
    required this.initials,
    required this.color,
    required this.location,
    required this.freshness,
    this.userId,
    this.relationship,
    this.photoUrl,
    this.isYou = false,
  });

  /// Stable id: `you`, the account id, or `#` + list position.
  final String key;
  final String? userId;

  /// "You" for the signed-in user — never also their relationship.
  final String name;
  final String initials;
  final String? relationship;
  final String? photoUrl;
  final Color color;
  final bool isYou;
  final MemberLocation location;
  final LocationFreshness freshness;

  GeoPoint get point => (lat: location.latitude!, lng: location.longitude!);

  bool get dimmed =>
      freshness == LocationFreshness.outdated ||
      freshness == LocationFreshness.unavailable;

  /// Directions are only for another, identified member.
  bool get canHaveDirections => !isYou && userId != null;
}

/// Map tab, live: the selected Safe Circle on Google Maps.
///
/// Layout: a compact family selector, the map as the main element (about
/// half the available height, never less than [_minMapHeight]), and below
/// it a scrolling panel with this phone's sharing status, the selected
/// member's details and the member list.
///
/// Data: `GET /families/{family}/locations` (only what the backend lets
/// this user see) and `GET /locations/me`; a selected member also loads
/// `.../members/{member}/location` and `.../tracking-status`. Coordinates
/// are shown exactly as received — never moved, never invented.
///
/// Camera ([MapCameraPlanner]): opens once per family on the user (else
/// the selected / first member) and fits only members in the same region;
/// "Fit all" and "My location" are explicit buttons; refreshes never move
/// the camera.
class LiveFamilyMapView extends ConsumerStatefulWidget {
  const LiveFamilyMapView({super.key});

  @override
  ConsumerState<LiveFamilyMapView> createState() => _LiveFamilyMapViewState();
}

class _LiveFamilyMapViewState extends ConsumerState<LiveFamilyMapView> {
  static const _refreshEvery = Duration(seconds: 20);
  static const _minMapHeight = 200.0;
  static const _maxMapHeight = 560.0;

  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  bool _foreground = true;
  bool _visible = true;
  bool _refreshing = false;

  String? _familyId;
  String? _selectedKey;
  GoogleMapController? _map;

  /// The family the opening camera was applied for — it runs once per
  /// family, not on every rebuild or refresh.
  String? _cameraDoneFor;

  final _markers = MemberMarkerFactory();
  final Set<String> _drawing = {};

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        final foreground = state == AppLifecycleState.resumed;
        if (foreground && !_foreground) unawaited(_refresh());
        _foreground = foreground;
      },
    );
    _timer = Timer.periodic(_refreshEvery, (_) {
      if (_foreground && _visible) unawaited(_refresh());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle?.dispose();
    _map?.dispose();
    super.dispose();
  }

  /// Re-fetches the selected family's locations (and the user's own, the
  /// selected member's details and the sharing settings). One at a time:
  /// a tap during a refresh is ignored, and the timer skips a beat.
  Future<void> _refresh({bool includeSettings = false}) async {
    final familyId = _familyId;
    if (!mounted || familyId == null || _refreshing) return;
    setState(() => _refreshing = true);
    final key = _selectedMemberKey;
    try {
      await Future.wait<Object?>([
        ref.refresh(familyLocationsProvider(familyId).future),
        ref.refresh(myLocationProvider.future),
        if (key != null) ref.refresh(memberLocationProvider(key).future),
        if (key != null) ref.refresh(memberTrackingStatusProvider(key).future),
        if (includeSettings)
          ref.read(locationSharingControllerProvider.notifier).load(),
      ]);
    } catch (_) {
      // Each provider keeps its own error; the screen shows it.
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  FamilyMemberKey? get _selectedMemberKey {
    final familyId = _familyId;
    final selected = _selectedKey;
    if (familyId == null ||
        selected == null ||
        selected == 'you' ||
        selected.startsWith('#')) {
      return null;
    }
    return (familyId: familyId, userId: selected);
  }

  @override
  Widget build(BuildContext context) {
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) Future.microtask(_refresh);
    _visible = visible;

    final family = ref.watch(familyProvider);
    if (family.isListLoading) {
      return const AppScaffold(title: 'Map', body: AppLoader());
    }
    if (family.groups.isEmpty) {
      return AppScaffold(
        title: 'Map',
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const TrackingStatusCard(),
            const SizedBox(height: 24),
            if (family.listError case final error?)
              AppErrorView(
                message: error,
                onRetry: () => ref.read(familyProvider.notifier).loadFamilies(),
              )
            else
              const AppFeaturePlaceholder(
                icon: Icons.groups_outlined,
                title: 'No Safe Circle yet',
                message:
                    'Create or join a Safe Circle to see your family on the '
                    'map.',
              ),
          ],
        ),
      );
    }

    final group = family.groupById(_familyId ?? '') ?? family.primaryGroup!;
    if (_familyId != group.id) {
      _familyId = group.id;
      _selectedKey = null;
      _cameraDoneFor = null;
    }

    return AppScaffold(
      title: 'Map',
      actions: [
        IconButton(
          tooltip: 'Refresh locations',
          onPressed: _refreshing ? null : () => _refresh(includeSettings: true),
          icon: _refreshing
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh_rounded),
        ),
      ],
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: _FamilySelector(
              groups: family.groups,
              selectedId: group.id,
              onSelected: (id) => setState(() {
                _familyId = id;
                _selectedKey = null;
                _cameraDoneFor = null;
              }),
            ),
          ),
          SizedBox(
            height: 2,
            child: _refreshing
                ? const LinearProgressIndicator(minHeight: 2)
                : null,
          ),
          Expanded(child: _body(group)),
        ],
      ),
    );
  }

  Widget _body(FamilyGroup group) {
    final locations = ref.watch(familyLocationsProvider(group.id));
    final members =
        ref.watch(familyMembersProvider(group.id)).value ?? const [];
    final mine = ref.watch(myLocationProvider).value;
    final myUserId = ref
        .watch(authSessionProvider.select((s) => s.user?.id))
        ?.toString();
    final myName = ref.watch(authSessionProvider.select((s) => s.user?.name));
    final now = ref.watch(locationClockProvider)();
    ref.watch(locationTickerProvider); // Ages ("4 min ago") stay current.

    final value = locations.value;
    final entries = value == null
        ? const <_MapEntry>[]
        : _entries(value, members, mine, myUserId, myName, now);
    final placed = _sorted(entries.where((e) => e.location.hasCoordinates));
    final selected = entries.where((e) => e.key == _selectedKey).firstOrNull;
    if (value != null && _selectedKey != null && selected == null) {
      // The selected member is no longer visible after a refresh.
      _selectedKey = null;
    }
    final unavailable = [
      for (final member in members)
        if (member.isActive &&
            member.userId != myUserId &&
            !placed.any((e) => e.userId == member.userId))
          member,
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final mapHeight = (constraints.maxHeight * 0.55)
            .clamp(_minMapHeight, _maxMapHeight)
            .toDouble();
        final effectiveMap = math.min(mapHeight, constraints.maxHeight * 0.7);
        return Column(
          children: [
            SizedBox(
              height: effectiveMap,
              child: _mapArea(group, locations, placed, selected),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => _refresh(includeSettings: true),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: [
                    MapStatusPanel(familyId: group.id, familyName: group.name),
                    const SizedBox(height: 14),
                    ..._listContent(
                      group,
                      locations,
                      placed,
                      unavailable,
                      selected,
                      now,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _listContent(
    FamilyGroup group,
    AsyncValue<List<MemberLocation>> locations,
    List<_MapEntry> placed,
    List<FamilyMember> unavailable,
    _MapEntry? selected,
    DateTime now,
  ) {
    if (locations.value == null) {
      if (locations.hasError) {
        return [
          AppErrorView(
            message: describeAuthError(
              locations.error!,
              fallback: 'Could not load family locations.',
            ),
            onRetry: _refresh,
          ),
        ];
      }
      return const [SizedBox(height: 96, child: AppLoader())];
    }
    // A failed refresh keeps the last positions on screen; once the circle
    // refuses access they are no longer somewhere to send the user.
    final accessLost = isLocationNotShared(locations.error);
    return [
      if (locations.hasError) ...[
        AppNotice(
          tone: AppCardTone.warning,
          icon: Icons.cloud_off_rounded,
          message:
              'Showing the last loaded locations — refreshing failed. '
                      '${describeAuthError(locations.error!, fallback: '')}'
                  .trim(),
        ),
        const SizedBox(height: 12),
      ],
      if (selected != null) ...[
        _SelectedPanel(
          entry: selected,
          memberKey: _selectedMemberKey,
          accessLost: accessLost,
          onClose: () => setState(() => _selectedKey = null),
        ),
        const SizedBox(height: 14),
      ],
      Text('Family members', style: AppTextStyles.titleMedium),
      const SizedBox(height: 8),
      if (placed.isEmpty && unavailable.isEmpty)
        Text(
          'No locations yet. Members appear once they share their location '
          'with this circle.',
          style: AppTextStyles.bodySmall,
        ),
      for (final entry in placed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _MemberCard(
            entry: entry,
            now: now,
            selected: entry.key == _selectedKey,
            // The selected member's are in the panel above.
            showDirections:
                entry.canHaveDirections &&
                entry.key != _selectedKey &&
                !accessLost,
            onTap: () => _select(entry),
          ),
        ),
      for (final member in unavailable)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _UnavailableCard(member: member),
        ),
      if (unavailable.isNotEmpty)
        Text(
          'Location unavailable: not sharing with you, sharing is off, or no '
          'location has been received yet.',
          style: AppTextStyles.bodySmall,
        ),
      const SizedBox(height: 4),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => context.push(RoutePaths.settingsLocation),
          icon: const Icon(Icons.tune_rounded),
          label: const Text('Location sharing settings'),
        ),
      ),
    ];
  }

  Widget _mapArea(
    FamilyGroup group,
    AsyncValue<List<MemberLocation>> locations,
    List<_MapEntry> placed,
    _MapEntry? selected,
  ) {
    final mapsKey = ref.watch(mapsApiKeyConfiguredProvider);
    final you = placed.where((e) => e.isYou).firstOrNull;
    final focus = you?.point ?? selected?.point ?? placed.firstOrNull?.point;
    final distant = MapCameraPlanner.hasDistantMembers([
      for (final e in placed) e.point,
    ], focus);
    return switch (mapsKey) {
      AsyncData(value: true) => Stack(
        children: [
          Positioned.fill(child: _buildMap(group, placed, selected)),
          if (locations.value == null && !locations.hasError)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(minHeight: 3),
            ),
          if (locations.value != null && placed.isEmpty)
            const Positioned(
              left: 12,
              right: 64,
              top: 12,
              child: AppNotice(
                message:
                    'Nobody in this circle is sharing a location with you '
                    'right now.',
              ),
            ),
          Positioned(
            right: 12,
            top: 12,
            child: Column(
              children: [
                _MapButton(
                  tooltip: 'My location',
                  icon: Icons.my_location_rounded,
                  onPressed: () => _goToMe(you),
                ),
                if (placed.length > 1) ...[
                  const SizedBox(height: 8),
                  _MapButton(
                    tooltip: 'Fit all members',
                    icon: Icons.zoom_out_map_rounded,
                    onPressed: () => _moveCamera(
                      MapCameraPlanner.fitAll([
                        for (final e in placed) e.point,
                      ]),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (distant)
            Positioned(
              left: 12,
              bottom: 12,
              child: ActionChip(
                avatar: const Icon(Icons.travel_explore_rounded, size: 18),
                label: const Text('Some members are far away · Fit all'),
                onPressed: () => _moveCamera(
                  MapCameraPlanner.fitAll([for (final e in placed) e.point]),
                ),
              ),
            ),
        ],
      ),
      AsyncData() => const _MapUnavailable(
        message:
            'The map is not set up in this build (no Google Maps API key). '
            'Locations are listed below.',
      ),
      _ => const ColoredBox(color: AppColors.surfaceAlt, child: AppLoader()),
    };
  }

  /// The backend's family entries (named from the members list when
  /// possible) plus "You" from `GET /locations/me` when the family list
  /// doesn't already contain the signed-in user.
  List<_MapEntry> _entries(
    List<MemberLocation> locations,
    List<FamilyMember> members,
    MemberLocation? mine,
    String? myUserId,
    String? myName,
    DateTime now,
  ) {
    FamilyMember? memberFor(String? userId) => userId == null
        ? null
        : members.where((m) => m.userId == userId).firstOrNull;
    String? absoluteUrl(String? raw) {
      final uri = Uri.tryParse(raw?.trim() ?? '');
      return uri != null &&
              uri.host.isNotEmpty &&
              (uri.isScheme('https') || uri.isScheme('http'))
          ? uri.toString()
          : null;
    }

    _MapEntry you(MemberLocation location) {
      final member = memberFor(myUserId);
      return _MapEntry(
        key: 'you',
        userId: myUserId,
        name: 'You',
        initials: initialsOf(myName ?? member?.displayName ?? 'You'),
        color: memberColor('you', isYou: true),
        photoUrl: member?.profilePhotoUrl ?? absoluteUrl(location.profilePhoto),
        isYou: true,
        location: location,
        freshness: freshnessOf(location, now),
      );
    }

    final result = <_MapEntry>[];
    for (final (index, location) in locations.indexed) {
      if (myUserId != null && location.userId == myUserId) {
        result.add(you(location));
        continue;
      }
      final member = memberFor(location.userId);
      final key = location.userId ?? '#$index';
      final name = member?.displayName ?? location.name ?? 'Family member';
      result.add(
        _MapEntry(
          key: key,
          userId: location.userId,
          name: name,
          initials: initialsOf(name),
          relationship: member?.relationshipLabel,
          color: memberColor(key, isYou: false),
          photoUrl:
              member?.profilePhotoUrl ?? absoluteUrl(location.profilePhoto),
          location: location,
          freshness: freshnessOf(location, now),
        ),
      );
    }
    if (mine != null && !result.any((e) => e.isYou)) {
      result.insert(0, you(mine));
    }
    return result;
  }

  /// You first, then the freshest, then by name.
  static List<_MapEntry> _sorted(Iterable<_MapEntry> entries) =>
      entries.toList()..sort((a, b) {
        if (a.isYou != b.isYou) return a.isYou ? -1 : 1;
        final byFreshness = a.freshness.index.compareTo(b.freshness.index);
        if (byFreshness != 0) return byFreshness;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

  Widget _buildMap(
    FamilyGroup group,
    List<_MapEntry> placed,
    _MapEntry? selected,
  ) {
    final access = ref.watch(
      locationTrackingControllerProvider.select((s) => s.access),
    );
    final now = ref.read(locationClockProvider)();
    final ratio = MediaQuery.devicePixelRatioOf(context);
    _drawMarkers(placed, ratio);

    final markers = <Marker>{
      for (final entry in placed)
        Marker(
          markerId: MarkerId(entry.key),
          position: LatLng(entry.point.lat, entry.point.lng),
          icon:
              _markers.cached(_style(entry)) ??
              BitmapDescriptor.defaultMarkerWithHue(
                HSVColor.fromColor(entry.color).hue,
              ),
          anchor: const Offset(0.5, 1),
          alpha: entry.dimmed ? 0.6 : 1,
          zIndexInt: entry.key == _selectedKey ? 3 : (entry.isYou ? 2 : 1),
          infoWindow: InfoWindow(
            title: entry.name,
            snippet: [
              freshnessLabel(entry.freshness, entry.location, now),
              if (entry.location.accuracy case final accuracy?)
                formatAccuracy(accuracy),
            ].join(' · '),
          ),
          onTap: () => _select(entry),
        ),
    };
    final accuracy = selected?.location.accuracy;
    final circles = <Circle>{
      if (selected != null &&
          selected.location.hasCoordinates &&
          accuracy != null)
        Circle(
          circleId: const CircleId('selected-accuracy'),
          center: LatLng(selected.point.lat, selected.point.lng),
          radius: accuracy,
          strokeWidth: 1,
          strokeColor: selected.color.withValues(alpha: 0.7),
          fillColor: selected.color.withValues(alpha: 0.12),
        ),
    };

    // Once the map exists and this family's data is in, open the camera —
    // exactly once per family.
    if (_map != null && _cameraDoneFor != group.id && placed.isNotEmpty) {
      _cameraDoneFor = group.id;
      Future.microtask(() => _openingCamera(placed));
    }

    return GoogleMap(
      // Neutral world view until the opening camera moves it — no
      // invented "home" position.
      initialCameraPosition: const CameraPosition(target: LatLng(0, 0)),
      markers: markers,
      circles: circles,
      myLocationEnabled: access.isGranted,
      myLocationButtonEnabled: false,
      mapToolbarEnabled: false,
      zoomControlsEnabled: false,
      compassEnabled: true,
      onMapCreated: (controller) {
        _map = controller;
        if (placed.isNotEmpty) {
          _cameraDoneFor = group.id;
          _openingCamera(placed);
        }
      },
    );
  }

  MemberMarkerStyle _style(_MapEntry entry) => MemberMarkerStyle(
    label: entry.initials,
    color: entry.color,
    isYou: entry.isYou,
    selected: entry.key == _selectedKey,
    photoUrl: entry.photoUrl,
  );

  /// Draws missing pins in the background; the map shows a coloured
  /// default pin until each is ready.
  void _drawMarkers(List<_MapEntry> placed, double ratio) {
    for (final entry in placed) {
      final style = _style(entry);
      if (_markers.cached(style) != null || !_drawing.add(style.key)) continue;
      unawaited(
        _markers
            .build(style, devicePixelRatio: ratio)
            .then((_) {
              if (mounted) setState(() {});
            })
            .catchError((Object _) {})
            .whenComplete(() => _drawing.remove(style.key)),
      );
    }
  }

  Future<void> _openingCamera(List<_MapEntry> placed) async {
    final you = placed.where((e) => e.isYou).firstOrNull;
    final selected = placed.where((e) => e.key == _selectedKey).firstOrNull;
    final device = await _deviceFocus();
    final plan = MapCameraPlanner.opening(
      points: [for (final e in placed) e.point],
      me: device ?? you?.point,
      selected: selected?.point,
    );
    await _moveCamera(plan, animate: false);
  }

  /// The phone's actual position, when location access allows it.
  Future<GeoPoint?> _deviceFocus() async {
    final access = ref.read(locationTrackingControllerProvider).access;
    if (!access.isGranted) return null;
    final fix = await ref
        .read(deviceLocationServiceProvider)
        .lastKnownPosition();
    return fix == null ? null : (lat: fix.latitude, lng: fix.longitude);
  }

  /// "My location": the phone's actual position, else the user's last
  /// saved one, else a message — never a guess.
  Future<void> _goToMe(_MapEntry? you) async {
    final device = await _deviceFocus();
    final target = device ?? you?.point;
    if (!mounted) return;
    if (target == null) {
      final access = ref.read(locationTrackingControllerProvider).access;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              access.status == LocationAccessStatus.granted
                  ? 'Your location is not available yet.'
                  : 'Allow location access to centre the map on you.',
            ),
          ),
        );
      return;
    }
    await _moveCamera(MapCameraPlanner.focusOn(target));
  }

  void _select(_MapEntry entry) {
    setState(() => _selectedKey = entry.key);
    if (entry.location.hasCoordinates) {
      unawaited(_moveCamera(MapCameraPlanner.focusOn(entry.point)));
    }
  }

  Future<void> _moveCamera(CameraPlan? plan, {bool animate = true}) async {
    final map = _map;
    if (map == null || plan == null) return;
    final update = switch (plan) {
      CenterOn(:final point, :final zoom) => CameraUpdate.newLatLngZoom(
        LatLng(point.lat, point.lng),
        zoom,
      ),
      FitBounds(:final southwest, :final northeast) =>
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(southwest.lat, southwest.lng),
            northeast: LatLng(northeast.lat, northeast.lng),
          ),
          64,
        ),
    };
    try {
      animate ? await map.animateCamera(update) : await map.moveCamera(update);
    } catch (_) {
      // Not laid out yet (bounds need a size): the buttons still work.
    }
  }
}

class _FamilySelector extends StatelessWidget {
  const _FamilySelector({
    required this.groups,
    required this.selectedId,
    required this.onSelected,
  });

  final List<FamilyGroup> groups;
  final String selectedId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final names = <String, int>{};
    for (final g in groups) {
      names[g.name] = (names[g.name] ?? 0) + 1;
    }
    // Several circles can share a name: tell them apart by id.
    String label(FamilyGroup g) =>
        (names[g.name] ?? 0) > 1 ? '${g.name} · #${g.id}' : g.name;

    return Container(
      padding: const EdgeInsets.only(left: 12, right: 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          const Icon(Icons.groups_rounded, size: 20, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: groups.length == 1
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: Text(
                      groups.single.name,
                      style: AppTextStyles.titleMedium.copyWith(fontSize: 15),
                      overflow: TextOverflow.ellipsis,
                    ),
                  )
                : DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      key: const ValueKey('family-selector'),
                      value: selectedId,
                      isExpanded: true,
                      borderRadius: BorderRadius.circular(14),
                      menuMaxHeight: 420,
                      style: AppTextStyles.titleMedium.copyWith(
                        fontSize: 15,
                        color: AppColors.textPrimary,
                      ),
                      items: [
                        for (final g in groups)
                          DropdownMenuItem(
                            value: g.id,
                            child: Text(
                              label(g),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (id) {
                        if (id != null && id != selectedId) onSelected(id);
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: const CircleBorder(),
      elevation: 3,
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon, color: AppColors.navy),
        onPressed: onPressed,
      ),
    );
  }
}

class _MapUnavailable extends StatelessWidget {
  const _MapUnavailable({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.surfaceAlt,
      child: Center(
        // Scrolls rather than overflowing a short map area at large text.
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
                message,
                textAlign: TextAlign.center,
                style: AppTextStyles.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fresh / outdated / unavailable, as a small coloured label.
class _FreshnessPill extends StatelessWidget {
  const _FreshnessPill({
    required this.freshness,
    required this.location,
    required this.now,
  });

  final LocationFreshness freshness;
  final MemberLocation? location;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final (fg, bg, icon) = switch (freshness) {
      LocationFreshness.justUpdated || LocationFreshness.recent => (
        AppColors.success,
        AppColors.successSoft,
        Icons.circle,
      ),
      LocationFreshness.outdated => (
        AppColors.warning,
        AppColors.warningSoft,
        Icons.history_rounded,
      ),
      LocationFreshness.unavailable => (
        AppColors.textSecondary,
        AppColors.surfaceAlt,
        Icons.location_off_outlined,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size:
                freshness == LocationFreshness.justUpdated ||
                    freshness == LocationFreshness.recent
                ? 8
                : 13,
            color: fg,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              freshnessLabel(freshness, location, now),
              style: AppTextStyles.bodySmall.copyWith(
                color: fg,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _MemberCard extends StatelessWidget {
  const _MemberCard({
    required this.entry,
    required this.now,
    required this.selected,
    required this.showDirections,
    required this.onTap,
  });

  final _MapEntry entry;
  final DateTime now;
  final bool selected;
  final bool showDirections;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final location = entry.location;
    final details = [
      // Directions say it themselves.
      if (entry.freshness == LocationFreshness.outdated && !showDirections)
        ?lastSeenLabel(location, now),
      if (location.accuracy case final accuracy?) formatAccuracy(accuracy),
      if (location.batteryLevel case final battery?) 'Battery $battery%',
    ];
    return Semantics(
      selected: selected,
      button: true,
      child: AppCard(
        radius: 18,
        tone: selected ? AppCardTone.blush : AppCardTone.surface,
        padding: const EdgeInsets.all(12),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? AppColors.accentYellow
                          : Colors.transparent,
                      width: 2.5,
                    ),
                  ),
                  child: MemberAvatar(
                    label: entry.initials,
                    color: entry.color,
                    photoUrl: entry.photoUrl,
                    dimmed: entry.dimmed,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.relationship == null
                            ? entry.name
                            : '${entry.name} · ${entry.relationship}',
                        style: AppTextStyles.titleMedium.copyWith(fontSize: 15),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      _FreshnessPill(
                        freshness: entry.freshness,
                        location: location,
                        now: now,
                      ),
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          details.join(' · '),
                          style: AppTextStyles.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
            if (showDirections) ...[
              const SizedBox(height: 10),
              DirectionsAction.toMember(
                location: location,
                freshness: entry.freshness,
                now: now,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A member with no position this user may see. Not tappable: no
/// per-member request is made for someone the backend did not list.
class _UnavailableCard extends StatelessWidget {
  const _UnavailableCard({required this.member});

  final FamilyMember member;

  @override
  Widget build(BuildContext context) {
    final key = member.userId ?? member.id;
    return AppCard(
      radius: 18,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          MemberAvatar(
            label: initialsOf(member.displayName),
            color: memberColor(key, isYou: false),
            photoUrl: member.profilePhotoUrl,
            dimmed: true,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  member.relationshipLabel == null
                      ? member.displayName
                      : '${member.displayName} · ${member.relationshipLabel}',
                  style: AppTextStyles.titleMedium.copyWith(fontSize: 15),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                _FreshnessPill(
                  freshness: LocationFreshness.unavailable,
                  location: null,
                  now: DateTime.now(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact details of the selected person. For a member, the individual
/// `.../members/{member}/location` and `.../tracking-status` endpoints are
/// loaded (the freshest data); the family-list entry is shown meanwhile.
class _SelectedPanel extends ConsumerWidget {
  const _SelectedPanel({
    required this.entry,
    required this.memberKey,
    required this.accessLost,
    required this.onClose,
  });

  final _MapEntry entry;
  final FamilyMemberKey? memberKey;

  /// The backend no longer lets the user see this circle's locations.
  final bool accessLost;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(locationClockProvider)();
    final key = memberKey;
    final detail = key == null ? null : ref.watch(memberLocationProvider(key));
    final status = key == null
        ? null
        : ref.watch(memberTrackingStatusProvider(key));
    final location = detail?.value ?? entry.location;
    final freshness = freshnessOf(location, now);
    final tracking = status?.value;
    final error = detail?.error ?? status?.error;
    // A refusal (sharing turned off) keeps the last position on screen until
    // the list refreshes, but never offers directions to it.
    final showDirections =
        entry.canHaveDirections &&
        location.hasCoordinates &&
        !accessLost &&
        !isLocationNotShared(detail?.error) &&
        !isLocationNotShared(status?.error);

    final rows = <(IconData, String)>[
      if (location.recordedAt case final at?)
        (Icons.schedule_rounded, 'Recorded ${formatUpdatedAgo(at, now: now)}'),
      if (location.accuracy case final accuracy?)
        (Icons.gps_fixed_rounded, 'Accuracy ${formatAccuracy(accuracy)}'),
      if (location.batteryLevel case final battery?)
        (Icons.battery_std_rounded, 'Battery $battery%'),
      if (tracking?.trackingEnabled case final enabled?)
        (
          enabled ? Icons.share_location_rounded : Icons.location_off_rounded,
          enabled ? 'Tracking is on' : 'Tracking is off',
        ),
    ];

    return AppCard(
      radius: 20,
      tone: AppCardTone.blush,
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MemberAvatar(
                label: entry.initials,
                color: entry.color,
                photoUrl: entry.photoUrl,
                radius: 18,
                dimmed: entry.dimmed,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.relationship == null
                          ? entry.name
                          : '${entry.name} · ${entry.relationship}',
                      style: AppTextStyles.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    _FreshnessPill(
                      freshness: freshness,
                      location: location,
                      now: now,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close details',
                icon: const Icon(Icons.close_rounded),
                onPressed: onClose,
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final (icon, text) in rows)
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 10),
              child: Row(
                children: [
                  Icon(icon, size: 18, color: AppColors.textSecondary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(text, style: AppTextStyles.bodyMedium)),
                ],
              ),
            ),
          if (showDirections)
            Padding(
              padding: const EdgeInsets.only(top: 10, right: 10),
              child: DirectionsAction.toMember(
                location: location,
                freshness: freshness,
                now: now,
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 10),
              child: Text(
                describeAuthError(
                  error,
                  fallback: 'Some details could not be loaded.',
                ),
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.warning,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
