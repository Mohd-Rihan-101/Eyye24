# EYYE24

EYYE24 is a Family Safety & Security mobile application built with Flutter.
The app is **in active development and not yet released**. Mobile-number
OTP login, profile, Family Safe Circle and push notifications talk to the
EYYE24 backend. Some integrations whose backend contract is still a proposal
(SOS, notification inbox) exist behind build flags that are off by default.
Other features (location map, Special Ring, Lost Phone, payments) are UI
flows, local demos or placeholders with no backend connection yet. See
[Status](#status) for the per-feature breakdown.

## Requirements

- Flutter 3.44.4 (stable channel) or later
- Dart 3.12.2 (bundled with the above Flutter SDK)

## Getting started

```bash
flutter pub get
flutter run
```

To point the app at a backend during development, pass the API base URL at
run/build time — never hardcode it:

```bash
flutter run --dart-define=API_BASE_URL=https://api.example.com --dart-define=APP_ENV=development
```

## Architecture

Feature-first structure:

```
lib/
  core/           # Shared, cross-feature building blocks
    config/       # Build-time environment configuration (AppConfig)
    constants/    # Non-business constants (spacing, radii, app name)
    demo/         # Demo-mode resolution (see "Build configurations")
    error/        # Exception/Failure hierarchy
    network/      # Dio-based API client, endpoints, interceptors, retry policy
    router/       # go_router configuration and the tabbed app shell
    storage/      # Local and secure on-device storage helpers
    theme/        # Centralized colors, text styles, ThemeData
    utils/        # Small shared utilities (e.g. logger)
    widgets/      # Reusable themed widgets (AppButton, AppCard, ...)

  features/       # One folder per feature, each with data/domain/presentation
    auth/
    home/
    family/
    family_contact/
    location/
    notifications/
    sos/
    lost_phone/
    special_ring/
    safety_reminder/
    subscription/
    profile/
    settings/

  firebase_options.dart   # FlutterFire-generated Firebase client config
  main.dart
```

Features follow a `data` / `domain` / `presentation` split. UI-only features
may have only `domain` and `presentation`.

## State management

[Riverpod](https://riverpod.dev) (`flutter_riverpod`). Each feature keeps
its providers and controllers in `presentation/providers/`; app-level
providers include `goRouterProvider`. Data sources and repositories are
injected through providers so tests can substitute fakes.

## Routing

[go_router](https://pub.dev/packages/go_router), configured in
[`lib/core/router/app_router.dart`](lib/core/router/app_router.dart), with
paths in [`route_paths.dart`](lib/core/router/route_paths.dart). The app
starts at the splash route and goes through the auth flow (mobile number →
OTP → profile setup). A `redirect` guard, re-run when the session changes,
keeps signed-out users on the auth routes. The main tabs use a
`StatefulShellRoute` so each tab keeps its own navigation stack.

## Theming

Centralized in [`lib/core/theme/`](lib/core/theme/):

- `app_colors.dart` — brand palette (white background, pink/magenta accent,
  navy secondary) — an initial approximation pending final Figma approval
- `app_text_styles.dart` — text styles
- `app_theme.dart` — `ThemeData` (light theme only for now)

## Networking foundation

Centralized in [`lib/core/network/`](lib/core/network/):

- `api_client.dart` — Dio wrapper exposing `get`/`post`/`put`/`delete`
- `api_endpoints.dart` — endpoint paths for auth (OTP), profile, families,
  members, invitations, join codes/requests, SOS, devices and notifications
- `network_exceptions.dart` — maps Dio errors to the app's exception types
- `interceptors/` — `auth_interceptor.dart` attaches the stored access
  token; `logging_interceptor.dart` logs requests in debug builds only (no
  sensitive data logged)
- `retry_policy.dart` — bounded retry for background requests (e.g. push
  device registration)

The access token is kept in secure on-device storage
(`flutter_secure_storage`).

## Environment configuration

`lib/core/config/app_config.dart` reads values via `--dart-define` (or
`--dart-define-from-file`) at build time, so no secrets are ever committed.
`.gitignore` excludes:

- local env/secret files (`.env*`, `*.env`, `env.json`, `secrets.json`,
  `dart_defines/*.local.json`)
- signing material (`key.properties`, `*.jks`, `*.keystore`, `*.p12`,
  `*.p8`, `*.pem`)
- Firebase Admin SDK / service-account JSON files
- personal VS Code settings (the shared `.vscode/launch.json` and
  `.vscode/extensions.json` are kept)
- build output and caches (`build/`, `.dart_tool/`, `*.apk`, `*.aab`, …)

The shared files in `dart_defines/` (`client_demo.json`, `production.json`)
hold only build flags and are committed.

### Firebase configuration

`android/app/google-services.json` and `lib/firebase_options.dart` are
committed. They contain Firebase **client** configuration only — project
and app identifiers and client API keys, no service-account or Admin SDK
credentials — and the Android build needs `google-services.json` (the Gradle
`google-services` plugin fails without it), so a fresh clone builds without
extra setup.

These values are not secret in the way a password is — they are compiled
into every app build and can be extracted from any APK — but publishing them
in a public repository makes them trivially easy to find, so they still need
to be locked down:

- A Firebase / Google API key only identifies the project. It is **not** an
  authorization control and protects no data on its own. Access to user data
  must be enforced by the EYYE24 backend's own authentication, and by
  Firebase Security Rules if Firestore, Realtime Database or Cloud Storage
  are ever enabled.
- Restrict each key in Google Cloud Console → APIs & Services → Credentials:
  limit the Android key to package `com.eyye24.app` and the app's SHA-1
  signing-certificate fingerprints, and limit every key to only the APIs
  the app uses. This reduces abuse such as quota or billing misuse; it does
  not replace server-side checks.
- Monitor Firebase / Google Cloud usage for unexpected traffic, and rotate
  a key if it is misused.

Server credentials (service-account / Admin SDK keys) are real secrets and
must never be committed — `.gitignore` blocks the usual file names.

To regenerate the client config, run
`flutterfire configure --project=eyye24-48ce8` and review the diff of both
files before committing. iOS has no `GoogleService-Info.plist` yet — see
[`docs/FCM_IOS_SETUP.md`](docs/FCM_IOS_SETUP.md).

### Build configurations (demo mode)

Demo features (on-device SOS rehearsal, demo invitations, sample
notifications) are controlled by `EYYE24_DEMO` and `APP_ENV` — see
`resolveDemoMode` in `lib/core/config/app_config.dart`:

| Build | Demo features |
| --- | --- |
| `flutter run` (debug/profile), no flags | On |
| Release build, no flags | **Off** |
| `--dart-define-from-file=dart_defines/client_demo.json` | On (client demo build) |
| `--dart-define-from-file=dart_defines/production.json` | **Off — always**, `APP_ENV=production` overrides `EYYE24_DEMO` |

Production release:

```bash
flutter build appbundle --release --dart-define-from-file=dart_defines/production.json
```

Client demonstration build:

```bash
flutter build apk --release --dart-define-from-file=dart_defines/client_demo.json
```

Live SOS (development and team demos). `dart_defines/live_sos.json` turns on
`EYYE24_SOS_API` and `EYYE24_NOTIFICATION_INBOX_API`, so `/sos` sends **real
alerts** to the chosen Safe Circle and Notifications loads the server inbox.
Without these flags, `/sos` shows the local demo ("Demo mode: SOS alerts are
not connected yet"). They are compile-time flags, so any run without them
installs a demo build again. In VS Code, pick the launch configuration
**EYYE24 (LIVE SOS + inbox API)**.

```bash
flutter run --dart-define-from-file=dart_defines/live_sos.json
flutter build apk --profile --dart-define-from-file=dart_defines/live_sos.json
```

The live mode is on when the Home SOS card says "Alerts your Safe Circle" and
the SOS screen warns "This sends a REAL alert…". Only use it with a Safe
Circle whose members have agreed to receive test alerts.

Firebase Messaging is active in every configuration.

## Status

In active development; not yet released. No feature has been signed off as
production-ready. Current state per feature:

**Connected to the backend (default build)**

| Feature | State |
| --- | --- |
| Auth (mobile number + OTP) | Uses the backend OTP API (send/resend/verify OTP, `/me`, logout) |
| Profile | Uses the backend Profile API, including profile photo upload |
| Family Safe Circle | All 21 family endpoints (families, members, invitations, join codes, join requests) are wired to screens. The read endpoints have been checked against the live server; most write actions are not yet live-verified — see [`docs/FAMILY_API_STATUS.md`](docs/FAMILY_API_STATUS.md) |
| Push notifications | Firebase Cloud Messaging with local notifications and push-device registration on Android. The server notification inbox and preference sync are behind flags (below). iOS push is not set up — see [`docs/FCM_IOS_SETUP.md`](docs/FCM_IOS_SETUP.md) |

**Behind a build flag (off by default)**

| Feature | State |
| --- | --- |
| SOS | **Production builds (`dart_defines/production.json`): always the real SOS** — the demo cannot appear. Development builds: a labelled local demo (no alert is sent) unless built with `EYYE24_SOS_API=true`. The real SOS screen raises a real alert to the chosen Safe Circle and alerts can be viewed, acknowledged and resolved. Live-verified against `https://eyye24.com` on 2026-10-24 with consenting test accounts: trigger 201, details 200, acknowledge 200, resolve 200, and the alert reached the responder's server inbox. Push delivery was not independently verified. A real alert notifies real family members |
| Safety check | An API client for `POST /families/{id}/safety-check` exists behind `EYYE24_SAFETY_CHECK_API`; no screen uses it yet |

**UI only, demo data or placeholder (no backend yet)**

| Feature | State |
| --- | --- |
| Safety reminder | Reminder screen and Home card. Settings are held in memory only — not saved, not sent to a backend, and no real reminder notification is scheduled |
| Location | Consent, permission and tracking-mode screens. The family map is a placeholder — the app has no location source and live tracking is not implemented |
| Call / Message Family | Lists Safe Circle members that have a mobile number (from the Family API), or clearly labelled sample contacts if there are none. Calling and messaging are not connected yet — the app says so instead of placing a call |
| Special Ring, Lost Phone | Screens work on a fixed list of sample devices; no device API exists yet |
| Subscription & payment | UI flow only; Razorpay is the intended gateway but no payment SDK, keys or API calls are integrated |
| Settings | Preferences, permissions, help, about, feedback and legal pages. Feedback is kept on the device and not sent anywhere; legal pages show a labelled outline, not final legal text |

Build flags, all **off** by default:

| Flag (`--dart-define=…=true`) | Enables |
| --- | --- |
| `EYYE24_NOTIFICATION_INBOX_API` | Server notification inbox (`GET /notifications`, read/unread) |
| `EYYE24_NOTIFICATION_PREFERENCES_API` | Syncing notification settings with `/notifications/preferences` |
| `EYYE24_SAFETY_CHECK_API` | `POST /families/{id}/safety-check` client (unused by the UI) |
| `EYYE24_SOS_API` | The real SOS flow (`/families/{id}/sos…`) instead of the local demo |

Planning and integration notes are in [`docs/`](docs/).
