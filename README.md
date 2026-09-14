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

## Status

Foundation only. Features are implemented one at a time in dedicated tasks,
in an order to be decided once the client's API documentation and final
scope are confirmed.
