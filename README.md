# EYYE24

EYYE24 is a Family Safety & Security mobile application. This repository
currently contains the **project foundation only** — a clean, scalable
Flutter app shell ready for feature development once backend APIs and final
UI are confirmed by the client. No feature (auth, location, SOS, payments,
etc.) has been implemented yet.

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
    error/        # Exception/Failure hierarchy
    network/      # Dio-based API client foundation
    router/       # go_router configuration
    theme/        # Centralized colors, text styles, ThemeData
    utils/        # Small shared utilities (e.g. logger)
    widgets/      # Reusable themed widgets (AppButton, AppCard, ...)

  features/       # One folder per feature, each with data/domain/presentation
    auth/
    home/
    family/
    location/
    sos/
    lost_phone/
    special_ring/
    safety_reminder/
    subscription/
    profile/
    settings/

  main.dart
```

Each feature folder is structured to support a `data` / `domain` /
`presentation` split as it is built out; only `home` currently has content
(a placeholder screen used to validate the app shell).

## State management

[Riverpod](https://riverpod.dev) (`flutter_riverpod`). No feature providers
exist yet — only the app-level `goRouterProvider`.

## Routing

[go_router](https://pub.dev/packages/go_router), configured in
[`lib/core/router/app_router.dart`](lib/core/router/app_router.dart). Only
the initial route (`/`, `HomeScreen`) is defined. Authentication-based route
protection will be added once the auth feature is implemented.

## Theming

Centralized in [`lib/core/theme/`](lib/core/theme/):

- `app_colors.dart` — brand palette (white background, pink/magenta accent,
  navy secondary) — an initial approximation pending final Figma approval
- `app_text_styles.dart` — text styles
- `app_theme.dart` — `ThemeData` (light theme only for now)

## Networking foundation

Centralized in [`lib/core/network/`](lib/core/network/):

- `api_client.dart` — Dio wrapper exposing `get`/`post`/`put`/`delete`
- `api_endpoints.dart` — intentionally empty; populate once the client
  provides official API documentation
- `network_exceptions.dart` — maps Dio errors to the app's exception types
- `interceptors/` — debug-only request logging (no sensitive data logged)

No endpoints, request/response models, or auth token handling have been
implemented — these depend on the client's API documentation.

## Environment configuration

`lib/core/config/app_config.dart` reads values via `--dart-define` (or
`--dart-define-from-file`) at build time, so no secrets are ever committed.
`.gitignore` excludes local env/secret files (`.env*`, `secrets.json`,
`google-services.json`, `GoogleService-Info.plist`, etc.).

### Firebase config files on a fresh clone

`android/app/google-services.json` is git-ignored on purpose, so a fresh
clone will not build for Android until it is added (the Gradle
`google-services` plugin fails without it). A developer with access to the
Firebase project `eyye24-48ce8` gets it from Firebase Console → Project
settings → General → Android app `com.eyye24.app` → download
`google-services.json`, and saves it as `android/app/google-services.json`.
Running `flutterfire configure --project=eyye24-48ce8` also writes it, but
regenerates `lib/firebase_options.dart` too — review that diff before
committing. Never commit or share the file outside the team.

`lib/firebase_options.dart` IS committed: it holds only client identifiers
(not secrets) that every build needs.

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

Firebase Messaging is active in every configuration.

## Status

Foundation only. Features are implemented one at a time in dedicated tasks,
in an order to be decided once the client's API documentation and final
scope are confirmed.
