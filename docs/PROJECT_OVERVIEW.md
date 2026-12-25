# EYYE24 — Project Overview

## 0. Both codebases (read-only discovery, 2026-12-21)

| Folder | What | Notes |
|---|---|---|
| `eyye24_app/` | Flutter client (Android first). Branch `main` @ `77a8586`; only generated plugin files and `pubspec.yaml` differ from it | Detailed below (§1–6, from the 2026-11-29 audit, still accurate in structure) |
| `eyye24-Backend/` | Laravel 13.6 API (PHP ^8.3; `bootstrap/app.php` config, no HTTP Kernel), Sanctum bearer tokens, MySQL/MariaDB, `database` queue, Razorpay, FCM HTTP v1, Bulk9 WhatsApp/SMS, admin panel (Blade + Spatie permissions) and the marketing website | A **local copy**, git `main` @ `22599f3` (baseline commits of 2026-12-21, working tree clean). `.env` is git-ignored; `public/up.php` and `public/error_log` are tracked. Logs and `public/error_log` show the production server runs on cPanel shared hosting (`/home5/eyyecom/public_html`) |

Production API: `https://eyye24.com/api/v1` (Sanctum). The app talks only to the `v1` group in `routes/api.php`.

Companion documents (2026-12-21):
- [BACKEND_MAP.md](BACKEND_MAP.md): routes, controllers, services, jobs, config.
- [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md): the push/SOS/family tables, keys, row counts.
- [FLOWS_APP_TO_BACKEND.md](FLOWS_APP_TO_BACKEND.md): login + device token, create circle, SOS trigger/ack/resolve, payment.
- [PUSH_DIAGNOSIS.md](PUSH_DIAGNOSIS.md): why the SOS push does not reach the receiver.
- [ROADMAP.md](ROADMAP.md): fix plan and the security/consistency gaps.
- [BACKEND_CONVENTIONS.md](BACKEND_CONVENTIONS.md): how the existing API is written, and how to add an endpoint the same way.
- [SAFETY_REMINDER_DESIGN.md](SAFETY_REMINDER_DESIGN.md): Safety Reminder audit and production design (tables, API, scheduler, app plan).
- [SAFETY_REMINDER_DEVICE_TEST.md](SAFETY_REMINDER_DEVICE_TEST.md): device test of the Safety Reminder against a local backend.

### Production status (2026-12-22)

- **Safety Reminder backend: live on production.** The two migrations (`2026_12_21_000001_create_safety_reminders_table`, `2026_12_21_000002_add_reminder_fields_to_safety_checkins_table`) have been applied. A server cron entry runs `php artisan safety-reminders:process` **directly, once a minute**. The Laravel scheduler path (`schedule:run` → `routes/console.php`) is **bypassed**, so the `withoutOverlapping()` / `onOneServer()` guards in SAFETY_REMINDER_DESIGN.md §3.3 do not apply. Duplicate protection rests on the command's conditional claim updates alone.
- **FCM push: still broken.** The backend sends through Firebase project `eyye24-48ce8-9b19a`, but the app's device tokens belong to `eyye24-48ce8` ([PUSH_DIAGNOSIS.md](PUSH_DIAGNOSIS.md) §2). Every backend push (SOS, invitations, safety reminders, missed check-in alerts) is therefore rejected. Users only see the inbox records until the backend's FCM service account and `FCM_PROJECT_ID` are switched to `eyye24-48ce8`.

What the evidence on this machine can and cannot show:
- Backend **code** and the backend `.env` / service-account file are local copies (dated 2026-12-20). The production server's own `.env` may differ. Every finding that depends on configuration says so.
- The only database available locally is `eyye24_db` (XAMPP MariaDB 10.11). It is the backend developer's **development** snapshot (its `failed_jobs` paths point to `D:\laragon\www\local\eyee24`). It has **no** SOS, notification or delivery rows. Production rows (SOS 1, 2 and the later tests) are not on this machine.

---

Audit date: 2026-11-29 · Branch `main` @ `e51e728` plus uncommitted Razorpay work (see TECHNICAL_ISSUES.md §1).
Method: read-only inspection of source, config, tests and `docs/`. `flutter analyze` and `flutter test` were run, and no source file was changed.

Legend: **[V]** = verified in source/config/tests during this audit · **[D]** = taken from existing project docs, not re-verified · **[A]** = assumption, needs confirmation.

---

## 1. Purpose

EYYE24 is a family safety and location-sharing app. Users sign in with a mobile number and OTP, then create or join a family group (a "Safe Circle"). Inside a Safe Circle they can share live location, see members on a map, and raise SOS alerts. The app also has push notifications, Screen Time and a subscription/plan flow. The client owns the website (https://eyye24.com) and the Laravel backend. This repo is the Flutter mobile client only.

The app is **in development and not released**. No feature has been signed off as production-ready **[D: README]**.

## 2. Technology stack [V: pubspec.yaml / pubspec.lock]

| Area | Package / tool | Notes |
|---|---|---|
| SDK | Flutter 3.44.4 stable, Dart ^3.12.2 | `flutter --version` on this machine |
| State | `flutter_riverpod` ^3.4.3 | Riverpod 3 `Notifier` / `NotifierProvider` / `FutureProvider` API. No code generation |
| Routing | `go_router` ^18.0.1 | `StatefulShellRoute.indexedStack` for 4 tabs |
| HTTP | `dio` ^5.11.1 | Wrapped by `ApiClient` |
| Secure storage | `flutter_secure_storage` ^11.2.0 | Token **and** all local prefs (`LocalStore`). **No `shared_preferences` in the project** |
| Local DB | `sqflite` ^2.4.6 (+ `path`) | Offline location queue only |
| Connectivity | `connectivity_plus` ^7.3.1 | Triggers location sync |
| GPS | `geolocator` ^14.0.1 | Android foreground service for background updates |
| Maps | `google_maps_flutter` ^2.18.1 | Key injected at build time (Android only) |
| Firebase | `firebase_core` ^4.15.0, `firebase_messaging` ^16.7.0 | FCM only. No Firestore/Auth/Crashlytics |
| Notifications | `flutter_local_notifications` ^22.3.2 | Foreground display, SOS channel |
| Images | `image_picker` ^1.2.3 | Profile photo |
| Payments | `razorpay_flutter` 1.4.7 (pinned) | **Uncommitted**, test mode only, behind a flag |
| Dev | `flutter_lints` ^6, `flutter_launcher_icons`, `sqflite_common_ffi` (tests) | |

`url_launcher` is used by the Call / WhatsApp screens and for Google Maps links (`maps_launcher.dart`). Not present (don't assume they exist): `package_info_plus`, `device_info_plus`, `shared_preferences`, `freezed`/`json_serializable`, `intl`. JSON parsing is hand-written in each domain model.

Native code:
- `android/.../MainActivity.kt`: channel `com.eyye24.app/device_info` (battery level, has-Maps-key).
- `ScreenTimeChannel.kt`: Usage Access.
- iOS Screen Time Swift files exist in `ios/ScreenTime/` but are **not** in the Xcode project.

## 3. Architecture [V]

**Feature-first, with a `data / domain / presentation` split per feature.**

```
lib/
  main.dart                 Firebase init → ProviderContainer → start push + location controllers → runApp
  firebase_options.dart     FlutterFire client config (committed on purpose)
  core/
    config/app_config.dart  ALL build-time flags (--dart-define); base URL
    demo/demo_mode.dart     demoModeProvider
    error/                  AppException (data) → Failure (presentation) sealed hierarchies
    network/                ApiClient (Dio), ApiEndpoints (every path), AuthInterceptor,
                            LoggingInterceptor (debug, no bodies), mapDioException, RetryPolicy
    router/                 app_router.dart (goRouterProvider + auth redirect), app_shell.dart, route_paths.dart
    storage/                LocalStore (secure-storage KV), UserScopedNotifier<T> (per-user persisted state)
    theme/                  AppColors, AppTextStyles, AppTheme (light only; Epilogue font)
    widgets/                AppButton, AppCard, AppScaffold, AppErrorView, AppLoader, AppNotice,
                            AppTextField, AppOtpInput, SettingsTile, DemoBadge, AppFeaturePlaceholder …
  features/<name>/
    data/                   *RemoteDataSource (abstract + Impl), repositories, native/local stores
    domain/                 plain Dart models with fromJson / validation
    presentation/providers  Riverpod Notifiers + state classes + DI providers
    presentation/screens    screens
    presentation/widgets|utils
```

### Layering conventions to follow
1. **One authenticated client.** `authApiClientProvider` (in `features/auth/presentation/providers/auth_providers.dart`) is the only `ApiClient`. Every feature's data source receives it through a provider. Never build a second Dio.
2. **All paths live in `ApiEndpoints`**, each with a doc comment naming its source document and contract status.
3. **Data sources** are an abstract class plus an `…Impl`. They unwrap the Laravel envelope `{success, message, data}`. `success:false`, or an unreadable body, throws `ServerException('The server returned an unexpected response.')`. They never return an invented or empty value.
4. **Errors.** `ApiClient` converts `DioException` → `AppException` (`ServerException`, `NetworkException`, `RequestTimeoutException`, `ValidationException` with `fieldErrors`, `UnauthorizedException` for 401/403, `UnknownException`). Controllers turn them into user text with `describeAuthError(e, fallback: …)` (`auth_error_mapper.dart`).
5. **Retry rules.** A GET gets one automatic retry, and only on a connection-level failure. POST/PUT/PATCH/DELETE are **never** retried automatically. `RetryPolicy` is reserved for background work such as device registration.
6. **Session scoping.** Controllers watch `authSessionProvider.select((s) => s.user?.id)`. They use a session `Object` or generation counter to drop stale async results after logout or an account switch. Per-user local data uses `UserScopedNotifier` (key `eyye24_local_<name>_<userId>`).
7. **401 handling** is done per feature: `authSessionProvider.notifier.expireSession()`, e.g. `expireFamilySessionIfUnauthenticated`. There is no global interceptor (see TECHNICAL_ISSUES).
8. **Logout hooks.** Features that need the token during logout register with `logoutHooksProvider` (push unregister, stop location, purge the queue).
9. **Feature flags** are compile-time `bool.fromEnvironment` values in `AppConfig`, read through providers so tests can override them.
10. **Demo mode** (`demoModeProvider`): features with no backend show labelled on-device demos in debug/profile builds. Demo mode is off in release builds and always off with `APP_ENV=production`.

### Build flags [V: app_config.dart]

| Define | Default | Effect |
|---|---|---|
| `API_BASE_URL` | `https://eyye24.com/api/v1` | Backend base |
| `APP_ENV` | `development` | `production` forces demo off and disables Razorpay |
| `EYYE24_DEMO` | debug/profile on, release off | Demo features |
| `APP_VERSION` | `1.0.0` | Sent on device register |
| `EYYE24_LOCATION_API` | **true** | Live location (kill switch) |
| `EYYE24_SOS_API` | false | Real SOS alerts |
| `EYYE24_NOTIFICATION_INBOX_API` | false | Server inbox / unread count |
| `EYYE24_NOTIFICATION_PREFERENCES_API` | false | Server notification prefs |
| `EYYE24_SAFETY_CHECK_API` | false | Safety-check client (no UI) |
| `EYYE24_DEVICE_LIST_API` | false | Lost Phone device list |
| `EYYE24_RAZORPAY_TEST` (+ `_TRIAL_PLAN_ID`, `_FAMILY2_PLAN_ID`) | false | Razorpay test checkout (uncommitted) |

Preset files: `dart_defines/client_demo.json`, `production.json`, `live_sos.json` (SOS + inbox). VS Code launch configs are in `.vscode/launch.json`.

## 4. Main modules (features/)

| Module | Responsibility |
|---|---|
| `auth` | Splash/session restore, mobile-number login, OTP, profile setup, logout, logout hooks |
| `profile` | Profile view/edit, photo picker, `POST /profile` |
| `family` | Safe Circle: families, members, invitations, join codes, join requests, onboarding create/join |
| `family_contact` | Call / WhatsApp screens: the real active members of all circles, opened in the dialer or WhatsApp |
| `home` | Dashboard tab (SOS card, safety status, Safe Circle summary, quick actions, reminder card) |
| `location` | Live tracking controller, offline queue + sync, Google Map tab, sharing settings, onboarding permission/mode/consent screens |
| `sos` | Live SOS (flagged) and local SOS demo; alert details/ack/resolve |
| `notifications` | FCM, local notifications, device registration, tap routing, inbox (flagged), prefs (flagged) |
| `lost_phone` | Registered device list (flagged) + sample preview |
| `special_ring` | Sample devices only |
| `safety_reminder` | In-memory reminder UI; safety-check API client (flagged, unused) |
| `screen_time` | Android Usage Access dashboard; iOS scaffolding; no backend |
| `subscription` | Uninstall protection → plans → payment → success; local demo / Razorpay test |
| `settings` | Settings hub, notification/location/privacy/permissions, help, feedback (local), about, legal |

## 5. Application flow [V: app_router.dart, splash/otp/profile screens]

```
Splash (/auth/splash) ── AuthSessionController.restore(): token? → GET /me
   ├─ no token / 401/403 → Login (/auth/mobile) → OTP (/auth/otp) → verify-otp (token saved)
   │                          └─ profile incomplete → Profile Setup (/auth/profile-setup) → POST /profile → GET /me
   ├─ network error → Splash retry (token kept)
   └─ authenticated → PlanPromptController.landingRoute():
          no active plan (once per launch) → Choose Plan (/security/plans), closable
          else → Home (/)
Onboarding (from profile setup / family screens): /family/setup → create | join → members/add/invite
                                                 → /location/permission → tracking-mode → consent (local UI only)
Shell tabs (StatefulShellRoute): Home "/" · Safe Circle "/safe-circle" · Map "/map" · Profile "/profile"
Pushed routes: /family/*, /sos, /sos/alerts/:familyId/:sosId, /notifications, /special-ring, /lost-phone,
               /contact/call|whatsapp, /safety-reminder, /screen-time, /security/*, /settings/*, /profile/edit
```

- Router guard: an unauthenticated session on any non-`/auth/*` route redirects to `/auth/mobile`. It re-runs whenever the session status changes.
- Subscriptions are **not** a route guard. No feature is locked behind a plan.
- Startup (`main.dart`): `pushNotificationControllerProvider.start()` and, when the location API is on, `locationTrackingControllerProvider.start()`. Both follow the auth session app-wide.
- Push taps: `NotificationTapRouter` maps payload `type` to a route (family invitation → invitations, SOS → alert screen when the flag is on).
- The 4-tab IA and the palette are a **proposal**, not client-approved **[D: UI_UX_PLAN.md §B/G4]**.

## 6. Repository facts [V]

- `lib/`: 255 Dart files. `test/`: 105 files (unit, widget, fake-HTTP, plus opt-in live tests in `test/live/`).
- `flutter analyze`: **No issues found** (2026-11-29).
- `flutter test`: **1392 passed, 22 skipped, 0 failed** (2026-11-29, including the uncommitted Razorpay tests). The skips are opt-in tests, e.g. `test/live/*` needs tokens in environment variables.
- Existing docs: `FAMILY_API_STATUS.md`, `FCM_BACKEND_CONTRACT.md`, `FCM_IOS_SETUP.md`, `SOS_API_INTEGRATION_AUDIT.md`, `SCREEN_TIME.md`, `RAZORPAY_TEST_INTEGRATION.md`, `UI_UX_PLAN.md`, `AUTH_REDESIGN_REPORT.md`, `FCM-apis.txt`, `API_EXAMPLES-FCM.txt`, and an FCM Postman collection.
- `.scratch/` (screenshots, logs, backups) is git-ignored. `tool/` has emulator helper `.bat` files and an SOS sound generator.
