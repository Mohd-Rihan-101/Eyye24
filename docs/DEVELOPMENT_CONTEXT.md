# EYYE24 — Development Context (master reference)

Read this first in every new Claude Code chat. Last full audit: 2026-11-29 (`main` @ `e51e728` + uncommitted Razorpay work).
Details: `PROJECT_OVERVIEW.md`, `IMPLEMENTED_FEATURES.md`, `API_INTEGRATION_STATUS.md`, `TECHNICAL_ISSUES.md`, and the feature docs in `docs/`.

## What it is
EYYE24 is a family-safety Flutter app (Android first; iOS not yet buildable). Users sign in with mobile + OTP, then create or join a Safe Circle (family). Inside it: live location on Google Maps, SOS alerts, FCM push, Screen Time and plans. The backend is a separate Laravel API at `https://eyye24.com/api/v1` with Sanctum bearer tokens. Our job is the Flutter client and API integration.

## Stack (verified)
Flutter 3.44.4 / Dart 3.12 · Riverpod 3 (`Notifier`, no codegen) · go_router 18 · Dio 5 via `ApiClient` · flutter_secure_storage (token **and** local prefs; there is **no shared_preferences**) · sqflite (location queue) · geolocator 14 · google_maps_flutter · firebase_messaging + flutter_local_notifications · connectivity_plus · image_picker · razorpay_flutter 1.4.7 (uncommitted). url_launcher (Call/WhatsApp and Google Maps links). Not present: package_info, device_info, json codegen.

## Architecture rules (follow these)
- Feature-first: `lib/features/<f>/{data,domain,presentation/{providers,screens,widgets,utils}}`. Shared code is in `lib/core/`.
- **One HTTP client:** `authApiClientProvider`. Inject it into a `XRemoteDataSourceImpl` through a provider. Never create another Dio.
- **Every path goes in `ApiEndpoints`**, with a doc comment giving the source document and contract status.
- Data sources unwrap `{success, message, data}`. `success:false` or an unreadable body throws `ServerException`. **Never return guessed or empty data.** Hand-written `fromJson` in domain models.
- Errors: `AppException` subtypes. Show them with `describeAuthError(e, fallback: '…')`. On 401, call `authSessionProvider.notifier.expireSession()` (per feature, not global).
- Mutations are **never auto-retried** (SMS, SOS and payments must not duplicate). GET gets one connection-level retry inside `ApiClient`.
- Session safety: watch `authSessionProvider.select((s) => s.user?.id)`, and drop stale async results with a session object or generation counter. Use `UserScopedNotifier` for per-user local state. Use `logoutHooksProvider` for anything that needs the token at logout.
- Feature flags: `bool.fromEnvironment` in `AppConfig`, exposed through a provider (overridable in tests). New unverified/proposed backend contracts go **behind an off-by-default flag**.
- Demo mode (`demoModeProvider`) shows labelled demos only. It is always off in production. Never present demo data as real.
- UI building blocks are in `core/widgets` (`AppScaffold`, `AppButton`, `AppCard`, `AppErrorView`, `AppLoader`, `AppNotice`, `AppTextField`, `SettingsTile`, `DemoBadge`, `AppFeaturePlaceholder`). Theme is in `core/theme` (Epilogue font, light only).
- Tests: fakes and test doubles per feature in `test/features/<f>/*_test_doubles.dart` and `test/support/`. Fake-HTTP tests for data sources. Opt-in live GET tests in `test/live/`.

## Build flags (`lib/core/config/app_config.dart`)
`API_BASE_URL`, `APP_ENV` (production ⇒ no demo; payments only via Razorpay, test or live key from the backend), `EYYE24_DEMO`, `APP_VERSION`,
`EYYE24_LOCATION_API` (**on** by default), and off by default: `EYYE24_SOS_API` (development only; production is always real SOS), `EYYE24_NOTIFICATION_INBOX_API` (development only; production always uses the inbox since 2026-12-17), `EYYE24_NOTIFICATION_PREFERENCES_API`, `EYYE24_SAFETY_CHECK_API`, `EYYE24_DEVICE_LIST_API`, `EYYE24_RAZORPAY_TEST` (development only: Razorpay test checkout instead of the demo; ignored in production).
Presets: `dart_defines/live_sos.json`, `client_demo.json`, `production.json`. Flags are compile-time: a plain `flutter run` drops them.
Android Maps key: `MAPS_API_KEY` in `android/local.properties` (git-ignored).

## Feature status (one line each)
| Feature | Status |
|---|---|
| Auth OTP / session / logout | Done, API integrated, live-verified |
| Profile + photo | API integrated |
| Family / Safe Circle (21 APIs) | API integrated. GETs live-verified, most mutations not |
| Live location (status, upload, sharing, offline queue + batch) | API integrated, on by default, Android only |
| Family map (Google Maps, markers, freshness, 20 s poll, Directions to a member) | API integrated, Android only |
| Location onboarding screens (permission/mode/consent) | UI-only mocks, **not linked** to real tracking. Home safety card uses the mock |
| Location history/trail | Not implemented, no API |
| SOS trigger/details/ack/resolve | **Always real in production builds** (`resolveSosMode`; demo unreachable). Development: `EYYE24_SOS_API`, else the labelled demo. **One tap** since 2026-12-20: Home → 3 s countdown (Cancel) → sent to every circle the user belongs to, fixed message; no circle chooser, message or review (`ONE_TAP_SOS_AND_SINGLE_CIRCLE.md`). Sends the device location when ready (never waits). Fixed-text result states, 401 → Login. See `SOS_AUDIT_V2.md` |
| SOS live location | **Integrated** (2026-12-26, branch `feature/sos-live-location`), Android only. The sender's phone uploads while an own SOS is active, for up to 24 h from when it was raised; the sender can stop and resume. Members see a live map with Directions. Upload, normal sharing and the member map endpoints tested on phones. The sharing card and its Stop / Resume / "Share from this phone" flow were **phone-tested on 2026-12-27 on two phones** (step 3c; what was covered: `SOS_SENDER_ACTIVE_ALERT.md` §9.7). See `SOS_SENDER_ACTIVE_ALERT.md` §9, `SOS_API_COVERAGE.md` §1.2–1.5 |
| Active SOS list | `GET /sos/active` (2026-12-24), opened from Notifications. Includes the user's own alerts |
| FCM push (Android) + device register | Integrated. iOS push not set up |
| Safe Circle create | **One Safe Circle per user** (2026-12-20): every create entry point needs `is_owner` to say the user owns none; unknown is never guessed. App-side only until the backend enforces it (`ONE_TAP_SOS_AND_SINGLE_CIRCLE.md`) |
| Notification inbox / prefs | Inbox **always on in production** (2026-12-17, branch `fix/sos-delivery`): SOS records first with server status, 45 s refresh while open, SOS-red Home bell. Prefs behind a flag. See `SOS_DELIVERY_INVESTIGATION.md` §7 |
| Lost Phone | Device list behind flag. Track: a member's live location, with Directions in Google Maps. Ring missing |
| Special Ring | Sample data only |
| Safety Reminder | Uses the server (backend PR #1, app PR #13). Check-in ring and loud missed alerts: [SAFETY_CHECKIN_RING.md](SAFETY_CHECKIN_RING.md) (branch `feature/safety-checkin-ring`, server flags off by default). Safety-check client unused |
| Call/WhatsApp | Real active members of all circles (`GET /families/{id}/members`, 3 at a time, merged, 2-minute in-memory reuse). Opens the dialer / `wa.me` through `url_launcher`; never places a call. No sample data in any build. Branch `feature/real-family-contacts`, **not yet run on a phone**. See `FAMILY_CONTACTS_AUDIT.md` |
| Screen Time | Android local only. iOS not in Xcode. No backend |
| Subscription | Plans from `GET /plans`. **Production builds: Razorpay only** (backend key `rzp_test_` or `rzp_live_`; demo unreachable; test-mode texts only for a test key; 409 from create-order handled). Development: labelled demo by default, Razorpay test with `EYYE24_RAZORPAY_TEST`. `is_active` from `GET /subscriptions/current` is the only source of truth. Live work on branch `feature/razorpay-live`, uncommitted, **not yet run live**. See `RAZORPAY_TEST_INTEGRATION.md`, `RAZORPAY_AUDIT.md` |
| Settings/Help/Feedback/About/Legal | Local UI. Feedback not sent. Legal is an outline |

## Top open issues
1. Razorpay live: run the first live ₹1 test with a production build, get the verify-payment success shape and payment status values from the backend, and settle the Google Play Billing question (TECHNICAL_ISSUES 4.1).
2. SOS: push delivery still depends on the backend FCM fix (`ROADMAP.md` §1). The sharing card and its Stop / Resume / "Share from this phone" flow (step 3c) were phone-tested on 2026-12-27 on two phones (branch `feature/sos-live-location`). On the server, SOS positions are never deleted and a forgotten SOS never expires (`ROADMAP.md` §6).
3. Onboarding location consent is a mock and disconnected from the real `LocationTrackingController`.
4. 401 → logout is missing in inbox and screen time controllers (SOS fixed 2026-12-07) (subscription fixed 2026-12-01).
5. iOS: no location/photo usage strings, no Maps key, no GoogleService-Info.plist/APNs, wrong Firebase iOS bundle id, never built.
6. README and several code comments are stale (location, SOS, payments).

## Backend items to request (never invent these)
Location history API · SOS: delete old positions (also with "delete history"), end forgotten alerts, tests for the 3 location endpoints · Razorpay: verify-payment success body, payment status values, active subscription shape, idempotency, cleanup of abandoned orders, renewal/expiry · device ring/locate · safety reminder API · feedback · legal content · screen time sync · account deletion: DELETE success body, wrong-OTP status code, send-OTP cooldown · inbox record creation for invitations/SOS · `channel_id` on SOS pushes · response bodies of family mutations and location endpoints.

## Working agreement (from the developer)
Inspect before changing · preserve the architecture · reuse existing widgets/providers/clients · no unnecessary dependencies · don't touch unrelated files · never replace real APIs with hardcoded data unless asked · never invent endpoints/fields: ask for Postman/docs · handle loading/empty/error states · keep Android and iOS compatible · after changes run `flutter analyze` + relevant `flutter test`, add tests, report honestly what was and wasn't verified · step-by-step plan → implement → test → report modified files and remaining issues.

## Baseline (2026-11-29)
`flutter analyze`: no issues · `flutter test`: 1392 passed, 22 skipped (opt-in live), 0 failed.
Emulator tips: see `tool/*.bat` and the developer's memory notes (emulator DNS fix, `adb install --no-streaming`).

## Razorpay integration (2026-12-01)
`flutter analyze`: no issues. `flutter test`: 1432 passed, 22 skipped, 0 failed, after the dead-code removal (1454 before it; baseline before this work: 1383 passed, 9 failed in the pre-existing Choose Plan tests). WIP snapshot commit `1db7146` (local, not pushed). Unknown backend shapes live only in `lib/features/subscription/domain/payment_backend_contract.dart`.

## Razorpay live payments (2026-12-05, branch `feature/razorpay-live`)
Production builds (`--dart-define-from-file=dart_defines/production.json`) pay only through Razorpay with the backend's key. `rzp_test_` and `rzp_live_` are accepted; any other prefix is refused. Development builds still accept test keys only. This fixed a bug where a production build without the Razorpay flag used the free on-device demo. `flutter analyze`: no issues. `flutter test`: 1460 passed, 22 skipped, 0 failed.

## SOS live location (2026-12-26, branch `feature/sos-live-location`)
- **One GPS stream:** geolocator keeps one position stream per app. Normal sharing and SOS both listen through `SharedDeviceLocationService` (`deviceLocationServiceProvider`). Never call geolocator's stream directly.
- **Sender:** `SosLocationUploadController` is app-wide, started from `main()`, which also keeps a permanent listener (Riverpod pauses a provider nobody listens to). It follows `ownActiveSosProvider`, and never starts, stops or changes normal sharing.
- **Timing:** `sosUploadPolicyProvider`, 15 s moving and 55 s still. The server calls a position stale after 2 minutes, so don't make these longer without checking that.
- **Limits:** swiping the app away, a force stop or a reboot stops sharing until the app is reopened. Sharing can only start while the app is visible. iOS is not ready.
- `flutter analyze`: no issues. `flutter test`: 2163 passed, 22 skipped, 0 failed.
