import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../core/theme/app_colors.dart';

/// Member colours: distinct from each other and from [AppColors.primary],
/// which is reserved for the signed-in user.
const memberPalette = <Color>[
  Color(0xFF1E6FD9), // blue
  Color(0xFF15803D), // green
  Color(0xFFE07A00), // orange
  Color(0xFF7C3AED), // violet
  Color(0xFF0E7490), // teal
  Color(0xFFB4530A), // brown
  Color(0xFFBE185D), // magenta
  Color(0xFF475569), // slate
];

/// A member's colour, stable across refreshes (keyed by account id, not by
/// list position). The signed-in user is always [AppColors.primary].
Color memberColor(String key, {required bool isYou}) {
  if (isYou) return AppColors.primary;
  var hash = 0;
  for (final unit in key.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return memberPalette[hash % memberPalette.length];
}

/// "Asha Verma" → "AV", "ravi" → "R".
String initialsOf(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  final letters = words.take(2).map((w) => w.characters.first.toUpperCase());
  return letters.isEmpty ? '?' : letters.join();
}

/// Draws member map pins (photo or initials in a circle, with a tail) and
/// caches them, so markers are not redrawn on every refresh. Photos are
/// loaded once per URL; a photo that fails or is slow falls back to
/// initials.
class MemberMarkerFactory {
  MemberMarkerFactory({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<String, BitmapDescriptor> _icons = {};
  final Map<String, Future<ui.Image?>> _photos = {};

  /// Icons drawn with initials because their photo failed or was slow:
  /// kept until this time, then dropped so the photo is tried again — at
  /// most once per [photoRetryAfter], never in a redraw loop.
  final Map<String, DateTime> _retryAt = {};

  static const photoRetryAfter = Duration(minutes: 2);

  /// The cached icon, or null until [build] has drawn it (or a failed
  /// photo is due for another try).
  BitmapDescriptor? cached(MemberMarkerStyle style) {
    final key = style.key;
    final retryAt = _retryAt[key];
    if (retryAt != null && !_clock().isBefore(retryAt)) {
      _retryAt.remove(key);
      _icons.remove(key);
      _photos.remove(style.photoUrl);
    }
    return _icons[key];
  }

  Future<BitmapDescriptor> build(
    MemberMarkerStyle style, {
    required double devicePixelRatio,
  }) async {
    final existing = cached(style);
    if (existing != null) return existing;
    final url = style.photoUrl;
    final photo = url == null ? null : await (_photos[url] ??= _loadPhoto(url));
    final icon = await _draw(style, photo, devicePixelRatio);
    _icons[style.key] = icon;
    if (url != null && photo == null) {
      _retryAt[style.key] = _clock().add(photoRetryAfter);
    }
    return icon;
  }

  static Future<ui.Image?> _loadPhoto(String url) {
    final completer = Completer<ui.Image?>();
    final stream = NetworkImage(url).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!completer.isCompleted) completer.complete(info.image.clone());
        stream.removeListener(listener);
      },
      onError: (_, _) {
        if (!completer.isCompleted) completer.complete(null);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return completer.future.timeout(
      const Duration(seconds: 6),
      onTimeout: () => null,
    );
  }

  static Future<BitmapDescriptor> _draw(
    MemberMarkerStyle style,
    ui.Image? photo,
    double ratio,
  ) async {
    final diameter = style.selected ? 54.0 : 44.0;
    const tail = 9.0;
    const ring = 3.0;
    final width = diameter;
    final height = diameter + tail;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    final center = Offset(diameter / 2, diameter / 2);
    final radius = diameter / 2;

    final ringColor = style.selected
        ? AppColors.accentYellow
        : style.isYou
        ? AppColors.navy
        : Colors.white;

    // Tail pointing at the exact position (the marker's anchor).
    final tailPath = Path()
      ..moveTo(center.dx - 7, diameter - 4)
      ..lineTo(center.dx, height)
      ..lineTo(center.dx + 7, diameter - 4)
      ..close();
    canvas
      ..drawPath(tailPath, Paint()..color = ringColor)
      ..drawCircle(
        center.translate(0, 1.5),
        radius,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.25)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      )
      ..drawCircle(center, radius, Paint()..color = ringColor);

    final inner = radius - ring;
    if (photo != null) {
      canvas
        ..save()
        ..clipPath(
          Path()..addOval(Rect.fromCircle(center: center, radius: inner)),
        );
      paintImage(
        canvas: canvas,
        rect: Rect.fromCircle(center: center, radius: inner),
        image: photo,
        fit: BoxFit.cover,
      );
      canvas.restore();
    } else {
      canvas.drawCircle(center, inner, Paint()..color = style.color);
      final text = TextPainter(
        text: TextSpan(
          text: style.label,
          style: TextStyle(
            color: Colors.white,
            fontSize: style.label.length > 2 ? inner * 0.62 : inner * 0.8,
            fontWeight: FontWeight.w700,
            fontFamily: 'Epilogue',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, center - Offset(text.width / 2, text.height / 2));
    }

    final image = await recorder.endRecording().toImage(
      (width * ratio).ceil(),
      (height * ratio).ceil(),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.bytes(
      bytes!.buffer.asUint8List(),
      width: width,
      height: height,
    );
  }
}

/// What a pin looks like; also its cache key.
class MemberMarkerStyle {
  const MemberMarkerStyle({
    required this.label,
    required this.color,
    required this.isYou,
    required this.selected,
    this.photoUrl,
  });

  final String label;
  final Color color;
  final bool isYou;
  final bool selected;
  final String? photoUrl;

  String get key =>
      '$label|${color.toARGB32()}|$isYou|$selected|${photoUrl ?? ''}';
}

/// List avatar matching the map pin: the photo when it loads, else the
/// initials on the member's colour.
class MemberAvatar extends StatelessWidget {
  const MemberAvatar({
    super.key,
    required this.label,
    required this.color,
    this.photoUrl,
    this.radius = 20,
    this.dimmed = false,
  });

  final String label;
  final Color color;
  final String? photoUrl;
  final double radius;

  /// Outdated / unavailable: shown faded, like the map pin.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final url = photoUrl;
    return Opacity(
      opacity: dimmed ? 0.55 : 1,
      child: CircleAvatar(
        radius: radius,
        backgroundColor: color,
        foregroundImage: url == null ? null : NetworkImage(url),
        onForegroundImageError: url == null ? null : (_, _) {},
        child: Text(
          label,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: label.length > 2 ? radius * 0.6 : radius * 0.75,
          ),
        ),
      ),
    );
  }
}
