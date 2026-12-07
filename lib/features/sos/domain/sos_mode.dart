/// Which SOS flow a build runs.
enum SosMode {
  /// The real flow: `POST /families/{id}/sos` alerts the Safe Circle.
  live,

  /// The labelled on-device rehearsal (`SosScreen`). Sends nothing.
  /// Never in a production build.
  demo,

  /// Neither: `/sos` says SOS is not available in this build.
  unavailable,
}

/// Decides the SOS flow. Pure, so the release-safety rule is tested for
/// every combination of build values.
///
///  1. `APP_ENV=production` -> always [SosMode.live], whatever
///     `EYYE24_SOS_API` or demo mode say. A production build can never show
///     the demo or an "SOS is off" state because a define was left out.
///  2. Otherwise `EYYE24_SOS_API=true` -> [SosMode.live].
///  3. Otherwise demo mode on -> [SosMode.demo] (development only).
///  4. Otherwise [SosMode.unavailable].
SosMode resolveSosMode({
  required bool isProduction,
  required bool sosApiFlag,
  required bool demoMode,
}) {
  if (isProduction) return SosMode.live;
  if (sosApiFlag) return SosMode.live;
  if (demoMode) return SosMode.demo;
  return SosMode.unavailable;
}
