import 'dart:math';

import '../../domain/upload_policy.dart';

typedef GeoPoint = ({double lat, double lng});

/// Where the camera should go. Plain data so the rules are unit-tested
/// without a map; the screen converts it to a `CameraUpdate`.
sealed class CameraPlan {
  const CameraPlan();
}

class CenterOn extends CameraPlan {
  const CenterOn(this.point, this.zoom);

  final GeoPoint point;
  final double zoom;

  @override
  bool operator ==(Object other) =>
      other is CenterOn && other.point == point && other.zoom == zoom;

  @override
  int get hashCode => Object.hash(point, zoom);

  @override
  String toString() => 'CenterOn($point, $zoom)';
}

class FitBounds extends CameraPlan {
  const FitBounds(this.southwest, this.northeast);

  final GeoPoint southwest;
  final GeoPoint northeast;

  @override
  bool operator ==(Object other) =>
      other is FitBounds &&
      other.southwest == southwest &&
      other.northeast == northeast;

  @override
  int get hashCode => Object.hash(southwest, northeast);

  @override
  String toString() => 'FitBounds($southwest, $northeast)';
}

/// Camera rules for the family map. Coordinates are only read, never
/// adjusted.
///
///  * Opening: centre on the user's own location, else the selected member,
///    else the first valid one. Only members within [regionalRadiusMeters]
///    of that focus are fitted alongside it — members in another city or
///    country never zoom the map out to the whole world.
///  * Fit all (button): every valid marker, whatever the distance.
abstract final class MapCameraPlanner {
  /// Members farther than this from the focus are left out of the opening
  /// view (≈ a metro region). They stay on the map; "Fit all" shows them.
  static const regionalRadiusMeters = 50000.0;

  /// Street-level zoom for a single person.
  static const memberZoom = 15.0;

  /// Points closer than this (≈ 50 m) are one spot: centre, don't fit.
  static const _samePlaceDegrees = 0.0005;

  static CameraPlan? opening({
    required List<GeoPoint> points,
    GeoPoint? me,
    GeoPoint? selected,
  }) {
    final focus = me ?? selected ?? points.firstOrNull;
    if (focus == null) return null;
    final nearby = [
      focus,
      for (final p in points)
        if (p != focus && _distance(focus, p) <= regionalRadiusMeters) p,
    ];
    return _fit(nearby);
  }

  static CameraPlan? fitAll(List<GeoPoint> points) => _fit(points);

  static CameraPlan focusOn(GeoPoint point) => CenterOn(point, memberZoom);

  /// Whether any valid marker lies outside the opening view's region —
  /// then the screen says so next to "Fit all".
  static bool hasDistantMembers(List<GeoPoint> points, GeoPoint? focus) {
    if (focus == null) return false;
    return points.any((p) => _distance(focus, p) > regionalRadiusMeters);
  }

  static CameraPlan? _fit(List<GeoPoint> points) {
    if (points.isEmpty) return null;
    var south = points.first.lat, north = south;
    var west = points.first.lng, east = west;
    for (final p in points) {
      south = min(south, p.lat);
      north = max(north, p.lat);
      west = min(west, p.lng);
      east = max(east, p.lng);
    }
    if (north - south < _samePlaceDegrees && east - west < _samePlaceDegrees) {
      return CenterOn(
        ((south + north) / 2, (west + east) / 2).asPoint,
        memberZoom,
      );
    }
    return FitBounds((lat: south, lng: west), (lat: north, lng: east));
  }

  static double _distance(GeoPoint a, GeoPoint b) =>
      distanceMeters(a.lat, a.lng, b.lat, b.lng);
}

extension on (double, double) {
  GeoPoint get asPoint => (lat: $1, lng: $2);
}
