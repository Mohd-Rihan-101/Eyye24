# EYYE24 — SOS Feature Audit: "Not connected yet" in the Play Internal Testing build

**Date:** 2026-12-07 · **Code audited:** `main` @ `eaccdb1` (includes PR #5, `feature/sos-real`) · **Type:** investigation only. No source code was changed. No SOS was sent and no API was called.

Details of the SOS implementation itself (flow, error handling, location, push channel, backend questions, two-phone test plan) are in `docs/SOS_AUDIT_V2.md`. This report answers one question: **why does the Play-installed app show "Not connected yet"?**

---

## Root cause (short answer)

**The AAB uploaded to Play was not built as a production build.** The app decides at **compile time** whether SOS is real. Your last two AAB builds were:

```
flutter build appbundle --release
```

That command has **no** `--dart-define-from-file=dart_defines/production.json`. (Source: your PowerShell history, lines 7087 and 7093, the last two `flutter build` commands. The only AAB on disk, `build/app/outputs/bundle/release/app-release.aab`, is from 15:52, six minutes after PR #5 was merged at 15:46.)

Without that file, the build resolves like this:

| Value | Without `production.json` | With `production.json` |
|---|---|---|
| `APP_ENV` (`AppConfig.environment`) | `development` (the default) | `production` |
| `EYYE24_SOS_API` (`AppConfig.sosApiEnabled`) | `false` | ignored |
| Demo mode (`resolveDemoMode`, release build) | `false` | `false` |
| `resolveSosMode()` | **`SosMode.unavailable`** | **`SosMode.live`** |
| Home SOS card | **"Not connected yet"** + snackbar | "Alerts your Safe Circle" |

This is a **code-level proof**, not a guess. On the current `main`, the Home card can show "Not connected yet" **only** when all three of these hold: the build is not production, `EYYE24_SOS_API` is off, and demo mode is off. A production build can never reach that branch. The `resolveSosMode` tests in `test/features/sos/sos_real_mode_test.dart` check every flag combination.

**One other explanation gives the same screen:** an AAB built from code **before** PR #5 was merged. Before PR #5, even a `production.json` build showed "Not connected yet". This matters because `pubspec.yaml` is still `version: 1.0.0+1`, the version code since 2026-09-14. Play rejects a second upload with the same version code. So if a build with version code 1 was uploaded earlier, the new AAB could not have replaced it. I can't see Play Console from here. Either way, the fix is the same (below).

---

## 1. Current SOS implementation status

| Part | Status | Where |
|---|---|---|
| Trigger, details, acknowledge, resolve (APIs 10, 14–16) | Implemented. Live in **production builds only** (or with `EYYE24_SOS_API=true`) | `lib/features/sos/data/sos_remote_data_source.dart` (`SosRemoteDataSourceImpl`) |
| Production / demo / unavailable decision | Compile-time | `lib/features/sos/domain/sos_mode.dart` (`resolveSosMode`) |
| Location on trigger | Implemented (sent when ready, never waits) | `lib/features/sos/data/sos_location_reader.dart` (`SosLocationReader`) |
| Receiving (FCM push → alert screen) | Implemented. Needs the backend `channel_id` for sound when the app is in the background or killed | `lib/features/notifications/presentation/notification_tap_router.dart` |
| SOS location tracking APIs 5–7 | **Not implemented** (no backend contract) | — |
| List of active SOS alerts | **No endpoint exists** in the docs; not implemented | — |
| Socket.IO / real-time | **Not used.** No socket package in `pubspec.yaml` | — |

## 2. Complete SOS flow (production build)

1. **Home card.** `HomeScreen.build` (`lib/features/home/presentation/screens/home_screen.dart`, lines 103–110) reads `sosApiEnabledProvider`. If true, it shows "Alerts your Safe Circle" and pushes `/sos`.
2. **Route.** `/sos` → `SosRouteScreen` (`lib/features/sos/presentation/screens/sos_live_screen.dart`) → `SosLiveScreen`. The steps are compose → review → 3 s countdown → sending → sent or failed.
3. **Controller.** `SosSendController.send` / `.retry` (`lib/features/sos/presentation/providers/sos_live_controllers.dart`). It allows one request at a time and never retries by itself. On a 401 it calls `authSessionProvider.notifier.expireSession()`.
4. **Data source.** `SosRemoteDataSourceImpl.trigger` sends `POST {API_BASE_URL}/families/{familyId}/sos` with `{message?, latitude?, longitude?}`. The bearer token is added by `AuthInterceptor` (`lib/core/network/interceptors/auth_interceptor.dart`).
5. **Response.** The `{success, message, data}` envelope → `SosAlert.fromJson` (`lib/features/sos/domain/sos_alert.dart`). Anything other than `status:"active"` for the same family is not treated as confirmed. Errors become outcomes in `classifySosSendFailure` (`lib/features/sos/domain/sos_backend_contract.dart`).
6. **Receiver.** The backend sends an FCM push with `type:"sos"` and data `{family_id, sos_id, notification_id}`. It is handled in `PushNotificationController` (`lib/features/notifications/presentation/providers/push_notification_controller.dart`). A tap goes through `NotificationTapRouter` → `SosAlertScreen`, which calls `SosAlertController` (details, acknowledge, resolve).

## 3. Files and classes involved

- **Configuration:** `lib/core/config/app_config.dart` (`AppConfig.environment`, `AppConfig.sosApiEnabled`, `AppConfig.isProduction`, `resolveDemoMode`), `lib/core/demo/demo_mode.dart` (`demoModeProvider`), `dart_defines/production.json`, `dart_defines/live_sos.json`, `dart_defines/client_demo.json`.
- **SOS providers:** `lib/features/sos/presentation/providers/sos_api_providers.dart` (`sosIsProductionBuildProvider`, `sosApiFlagProvider`, `sosModeProvider`, `sosApiEnabledProvider`, `sosRemoteDataSourceProvider`, `sosLocationReaderProvider`, `sosLocationAccessProvider`).
- **SOS screens:** `sos_live_screen.dart` (`SosRouteScreen`, `SosLiveScreen`), `sos_alert_screen.dart` (`SosAlertScreen`), `sos_screen.dart` (`SosScreen`, the development demo), `sos_layout.dart`.
- **Data and domain:** `sos_remote_data_source.dart`, `sos_location_reader.dart`, `sos_alert.dart`, `sos_mode.dart`, `sos_backend_contract.dart`.
- **Endpoints:** `lib/core/network/api_endpoints.dart` (`familySos`, `familySosAlert`, `familySosAcknowledge`, `familySosResolve`, lines 111–128).
- **Location:** `lib/features/location/data/device_location_service.dart` (`currentPosition`, `lastKnownPosition`, `checkAccess`).
- **Push:** `local_notification_presenter.dart` (creates channel `eyye24_sos_alerts_v2`), `push_message.dart` (`AppNotificationChannel`), `notification_tap_router.dart` (`resolveNotificationDestination`), `android/app/src/main/AndroidManifest.xml` (default channel `eyye24_general`).

## 4. Exact reason for "Not connected yet"

- **Card label:** `HomeScreen.build`, `home_screen.dart` lines 103–107:
  `statusLabel: sosLive ? 'Alerts your Safe Circle' : demoMode ? 'Demo — no real alert is sent' : 'Not connected yet'`
- **Snackbar:** `home_screen.dart` line 110 → `_showComingNext(context, 'SOS alerts')` (line 53), which shows `'$feature is coming next — not connected yet.'` (line 57).
- **Both happen because** `sosApiEnabledProvider` is `false` and `demoModeProvider` is `false`.
  - `sosApiEnabledProvider` = `sosModeProvider == SosMode.live`.
  - `resolveSosMode` (`sos_mode.dart` lines 23–31) returns `unavailable` because `AppConfig.isProduction` is false: `APP_ENV` was not passed to the build.

What I checked and **ruled out**:

| Hypothesis | Verdict | Evidence |
|---|---|---|
| SOS hard-disabled in the UI | No | The label depends only on the two providers above |
| The backend reports SOS as unavailable | No | The app never asks the backend whether SOS is available. The decision is compile-time only |
| A missing or wrong endpoint | No | The card is decided before any request. No SOS request is made in this state |
| A failing API request or auth | No | Same reason. Auth failures show inside the SOS screen, never as "Not connected yet" |
| The release build uses a different config from debug | **Yes** | It is built without `production.json` (see §8) |
| Play serves an older AAB | **Possible** | The version code is still 1 (`pubspec.yaml` `1.0.0+1`). It can't be verified without Play Console |
| SOS is only partly implemented | Partly | APIs 5–7 and an active-SOS list are missing, but they don't cause this message |

## 5. Missing frontend implementation

None of these cause the bug:
- the SOS location APIs 5–7 (upload, trail, tracking status);
- remembering an active SOS across restarts;
- a map on the alert screen;
- a call button (`url_launcher` is not in the app).

**Stale text:** the Help screen still says "Sending real alerts is not connected yet" (`lib/features/settings/presentation/screens/help_support_screen.dart` line 31). That is wrong in a production build and should be updated.

## 6. Missing backend integration

From `docs/SOS_AUDIT_V2.md` §8:
- The SOS push must set `android.notification.channel_id: "eyye24_sos_alerts_v2"` and `priority: HIGH`. Without it, there is no SOS sound when the app is in the background or killed.
- The SOS endpoint contract still needs confirmation (it is marked PROPOSED and was live-verified once, 2026-10-24).
- APIs 5–7 have no contract.
- There is no active-SOS list endpoint.
- Rate limits, recipients and a test mode need answers.

## 7. API failures or configuration problems

- **Configuration:** the AAB was built without `production.json`. **This is the cause.**
- **Version code:** never increased (`1.0.0+1`). Every Play upload needs a higher version code.
- **No API failure is involved.** In this build no SOS request is ever sent.
- **API base URL:** `API_BASE_URL` defaults to `https://eyye24.com/api/v1` in every build. `production.json` doesn't override it, so the URL is not the difference.

## 8. Debug versus release differences

| Build | `APP_ENV` | Demo mode | SOS on Home | Payments |
|---|---|---|---|---|
| `flutter run` (debug, no defines) | development | **on** | "Demo — no real alert is sent" | labelled local demo |
| `flutter run --release --dart-define-from-file=dart_defines/production.json` (history line 7085) | production | off | **real** | Razorpay |
| **`flutter build appbundle --release` (no defines). This is the Play build** | development | off (release) | **"Not connected yet"** | **local demo** (`resolvePaymentProvider` → `localDemo`) |
| `flutter build appbundle --release --dart-define-from-file=dart_defines/production.json` | production | off | **real** | Razorpay |

This explains "it worked before": the `flutter run --release … production.json` run on your phone was a production build, but the AAB was not.

**⚠ Serious side effect, outside SOS:** the same Play build is **not production** for payments either. `resolvePaymentProvider` (`lib/features/subscription/domain/payment_provider.dart`) returns `PaymentProvider.localDemo` when the build is not production and Razorpay test mode is off. So testers of this AAB get the **labelled on-device demo** in Choose Plan, not real Razorpay checkout. Rebuilding with `production.json` fixes this too.

## 9. Recommended fixes

**A. Fix the Play build. No code change; do this now.**
1. On `main` (currently `eaccdb1`, which includes PR #5), raise the version code in `pubspec.yaml`, e.g. `version: 1.0.0+2`. It must be higher than any upload so far; check Play Console → App bundle explorer.
2. Build:
   ```bash
   flutter build appbundle --release --dart-define-from-file=dart_defines/production.json
   ```
3. Upload to Internal Testing. On the test phone, update from Play (or uninstall and reinstall), then confirm the Home card says **"Alerts your Safe Circle"**.

**B. Prevent this happening again. Code change; needs your approval (it touches core config).**
1. **A release build without `APP_ENV` should count as production.** In `AppConfig`, treat `APP_ENV` as `production` when `kReleaseMode` is true and `APP_ENV` was not passed. `client_demo.json` sets `APP_ENV=demo` explicitly, so client demo builds are unchanged. A forgotten define then gives a production build, not a broken one. This affects SOS, payments and demo mode together. It needs tests for every combination, the same way SOS has them.
2. Optional: add a `tool/build_release.bat` that always passes `production.json`, plus a short "release checklist" section in the README.

**C. Small SOS clean-up.** Update the stale Help-screen text (`help_support_screen.dart` line 31). It's in the Settings feature, so it needs your OK.

**D. Backend.** The items in §6, above all the SOS `channel_id`.

## 10. Testing checklist (no real alerts to real people)

**Before uploading** (no alert is sent by any of these):
- [ ] `git log -1` shows `main` at or after `eaccdb1`.
- [ ] `pubspec.yaml` version code is higher than the last upload.
- [ ] The build command contains `--dart-define-from-file=dart_defines/production.json`.
- [ ] Optional pre-check: `flutter build apk --release --dart-define-from-file=dart_defines/production.json`, install it, and confirm Home shows "Alerts your Safe Circle" and Choose Plan shows Razorpay, not the demo. **Do not send an SOS.**

**After installing from Play Internal Testing:**
- [ ] Settings → Apps → EYYE24 shows the new version.
- [ ] Home SOS card: "Alerts your Safe Circle". No "Not connected yet" and no "Demo".
- [ ] Opening SOS shows "This sends a REAL alert…". Stop here unless you're running the live test.

**Live SOS test.** Follow `docs/SOS_AUDIT_V2.md` §11, with **two test accounts alone in a dedicated test Safe Circle**. Every other active member of that circle would be alerted, and no backend test mode is confirmed to exist. Ask the backend developer for one first (`SOS_AUDIT_V2.md` §8.6).

**Safety notes for this audit:** no SOS was triggered, no endpoint was called, and no token, OTP or personal data was read or written. The shell history was searched only for `flutter build` / `flutter run` lines.
