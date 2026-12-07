# EYYE24 — Production Release Build Report (Google Play Internal Testing)

**Date:** 2026-12-07 · **Code:** `main` @ `eaccdb1` (includes PR #5, live SOS) · **Package:** `com.eyye24.app`

**Status: ✅ the production AAB is built and verified.** Path: `build/app/outputs/bundle/release/app-release.aab` (61,087,547 bytes, 58.3 MB). Package `com.eyye24.app`, version `1.0.0` (code 2), production configuration, signed with the upload key. **Not uploaded.** Nothing was deployed or published. No SOS was sent and no payment was started.

---

## 1. Original root cause

The AAB on Internal Testing was built with `flutter build appbundle --release`, **without** `--dart-define-from-file=dart_defines/production.json`. Without that file:
- `APP_ENV` defaulted to `development`;
- `resolveSosMode()` returned `SosMode.unavailable`, so Home showed "Not connected yet" and the "SOS alerts is coming next" snackbar;
- `resolvePaymentProvider()` returned `localDemo`, so Choose Plan used the on-device demo.

Details: `docs/SOS_FEATURE_AUDIT.md`.

## 2. Production configuration verification

`dart_defines/production.json` = `{"APP_ENV": "production", "EYYE24_DEMO": "false"}`. It is unchanged.

| Check | Result | Evidence |
|---|---|---|
| `APP_ENV` resolves to production | ✅ | `AppConfig.environment` / `isProduction` (`lib/core/config/app_config.dart`). Verified by a test compiled with `production.json` |
| API base URL | ✅ `https://eyye24.com/api/v1` | `production.json` doesn't override `API_BASE_URL`; this is the default in `AppConfig.apiBaseUrl`, the documented base URL. Verified in the compiled test binary |
| SOS resolves to live | ✅ | `resolveSosMode` (`lib/features/sos/domain/sos_mode.dart`): production → `SosMode.live` |
| Payment mode | ✅ Razorpay with the backend's key; demo unreachable | `resolvePaymentProvider` (`lib/features/subscription/domain/payment_provider.dart`); `planPaymentGatewayProvider` also refuses the demo in production (`payment_providers.dart`) |
| Demo mode off | ✅ | `resolveDemoMode`: production → always off |
| No development-only flags | ✅ | No `EYYE24_SOS_API`, `EYYE24_RAZORPAY_TEST`, `API_BASE_URL` override or inbox flags in `production.json` |
| Firebase (Android) | ✅ | `android/app/google-services.json` (project `eyye24-48ce8`) has a client for `com.eyye24.app`. `lib/firebase_options.dart` has the Android options. A leftover `com.example.eyye24_app` client is harmless. iOS options still use `com.example.eyye24App` (iOS is not part of this release) |
| Google Maps key | ✅ set | `MAPS_API_KEY` is present in git-ignored `android/local.properties` (value not printed) |

**Needs your confirmation (not a blocker for the build):**
- The production build accepts a Razorpay key starting with `rzp_test_` **or** `rzp_live_`, whichever the **backend** returns from create-order.
- Which one the backend returns is backend configuration. I didn't check, because doing so would start a create-order call.
- A test key shows the app's "test mode" texts. A live key takes **real money**.
- Decide which you want for Internal Testing, and confirm it with the backend developer.

## 3. Version name and version code

- Before: `version: 1.0.0+1` (`pubspec.yaml`), unchanged since 2026-09-14.
- The highest version code uploaded to Play is **1**. You confirmed this in Play Console → App bundle explorer.
- **Now: `version: 1.0.0+2`**, so the version name is `1.0.0` and the version code is `2`. Inside the built AAB's manifest: `versionCode 2`, `versionName 1.0.0`.

## 4. Files changed

| File | Change |
|---|---|
| `test/core/config/production_release_config_test.dart` | **New** test. It reads the real `production.json` and checks production, demo off, SOS live, Razorpay (demo unreachable), and no development flags. It also checks that a build *without* the file gives SOS unavailable and the payment demo, which documents the earlier mistake. When compiled with `production.json`, it checks the compiled constants (`APP_ENV`, demo off, API URL) |
| `docs/PRODUCTION_RELEASE_BUILD_REPORT.md` | This report |
| `docs/SOS_FEATURE_AUDIT.md` | Previous audit, still uncommitted |
| `pubspec.yaml` | `version: 1.0.0+1` → `version: 1.0.0+2` (only this line) |

There are no source code changes. `AppConfig`, SOS, payments, signing and the application ID are untouched.

## 5. Commands executed

```
flutter clean
flutter pub get
flutter analyze
flutter test
flutter test test/core/config/production_release_config_test.dart test/features/sos/sos_real_mode_test.dart test/core/config/demo_mode_config_test.dart --dart-define-from-file=dart_defines/production.json
```

Then, after `pubspec.yaml` was set to `1.0.0+2`:
```
flutter build appbundle --release --dart-define-from-file=dart_defines/production.json
```
Verification of the result used read-only tools: `aapt2`, `jarsigner -verify`, `keytool -printcert`, and `unzip` into a scratch folder.

`flutter clean` also deleted the previous, wrongly configured `build/app/outputs/bundle/release/app-release.aab`, so it can't be uploaded again by mistake.

## 6. `flutter analyze`

No issues found.

## 7. `flutter test`

- Full suite: **1551 passed, 22 skipped (opt-in live tests), 0 failed**. The earlier figure was 1545; the difference is the 6 new production-config tests.
- With `--dart-define-from-file=dart_defines/production.json`: the production-config, SOS real-mode and demo-mode config tests, **44 passed, 0 failed**.

## 8–9. AAB build result, path and size

**✅ Built.** Gradle `bundleRelease` took 267.7 s. There were only deprecation warnings from plugins, and no errors.

| Item | Value |
|---|---|
| Path | `build/app/outputs/bundle/release/app-release.aab` |
| Size | 61,087,547 bytes (58.3 MB) |
| Built | 2026-12-07 18:40 IST, from `main` @ `eaccdb1` + `pubspec.yaml` 1.0.0+2 |
| SHA-256 (file) | `8a402630974f2749ec92aee9e3c98677fbb973d0cec8cb33693c58970b6ae9e8` |

**Checked inside the AAB itself** (`base/manifest/AndroidManifest.xml`):
- package **`com.eyye24.app`**;
- versionCode **2**;
- versionName **1.0.0**.

**Production configuration, checked inside the AAB's compiled Dart code** (`base/lib/arm64-v8a/libapp.so`):
- The string `development` occurs **0** times. That is `APP_ENV`'s default; it only survives in a build made without `production.json`, because `AppConfig.isDevelopment` is never used and is compiled away.
- `production` occurs 3 times.
- Together with the exact build command and the tests compiled with `production.json` (§7), this confirms the bundle is a production build.

## 10. Release signing verification

- `android/app/build.gradle.kts`: the release build type uses `signingConfigs.release`, whose values come from `android/key.properties`.
- `android/key.properties` is git-ignored (`android/.gitignore`) and has all four entries (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`; values not printed).
- `validateReleaseSigning` runs before every release build. It fails the build if the file, any value or the keystore is missing. **There is no fallback to the debug key.**
- `applicationId` and `namespace` are both `com.eyye24.app` (unchanged).
- The keystore was not touched or regenerated.

**Checked on the built AAB:**
- `jarsigner -verify` → **"jar verified."**
- The signature files are `META-INF/UPLOAD.SF` / `UPLOAD.RSA`, the upload key entry. The debug certificate does not appear (0 matches for "Android Debug").
- The certificate is valid from 2026-11-19 to 2054-04-06 (RSA 2048).
- Upload certificate SHA-256: `83:F9:11:80:00:55:F1:3E:CC:21:37:1A:29:3D:9D:B0:9A:83:6D:86:96:EE:C4:E2:50:DD:52:BF:E8:DE:54:94`. Compare it with Play Console → Test and release → App integrity → **Upload key certificate**: they must match, or Play rejects the upload.

## 11. SOS production mode verification

Checked in code and by tests; no alert was sent.
- `sosApiEnabledProvider` = `sosModeProvider == SosMode.live`, and it is true in every production build (`lib/features/sos/presentation/providers/sos_api_providers.dart`).
- Home (`lib/features/home/presentation/screens/home_screen.dart`, lines 103–110): when `sosLive` is true the card reads **"Alerts your Safe Circle"** and opens `/sos`. The "Not connected yet" branch and the snackbar need `sosLive == false` and `demoMode == false`, which can't happen in production.
- `/sos` → `SosLiveScreen` warns "This sends a REAL alert…".
- The SOS API integration is unchanged since PR #5:
  - `POST /families/{id}/sos`;
  - the bearer token through `AuthInterceptor`;
  - fixed-text error states;
  - 401 → Login;
  - no automatic retry.
- Tests: `test/features/sos/sos_real_mode_test.dart` (production for every flag combination) and the new config test, both passing with and without the production defines.

## 12. Payment configuration verification

Checked in code; no payment was made.
- Production → `PaymentProvider.razorpay`. `EYYE24_RAZORPAY_TEST` is ignored in production.
- The demo gateway is never returned in production: if `localDemo` were somehow selected, `planPaymentGatewayProvider` returns `UnavailablePaymentGateway`.
- Accepted key prefixes in production: `rzp_test_`, `rzp_live_`. Anything else is refused.
- **Confirm the backend key mode** (§2).
- Existing tests: `test/features/subscription/razorpay_live_mode_test.dart` and others. They passed in the full run.

## 13. Remaining backend requirements

- **SOS push channel: unverified.** The requirement is documented in `docs/FCM_BACKEND_CONTRACT.md` §2.1 and `docs/SOS_AUDIT_V2.md` §8.3. For `type: sos` the backend must send `android.notification.channel_id: "eyye24_sos_alerts_v2"` and `android.priority: "HIGH"`. Nothing in the repository shows the backend has done this. Until it does, an SOS plays the normal notification sound when the receiver's app is in the background or killed.
- **Other backend questions** are in `docs/SOS_AUDIT_V2.md` §8: contract confirmation, recipients, rate limits, and a test mode so tests don't alert real people.
- **Razorpay key mode** for Internal Testing (§2).

## 14. Uploading to Google Play Console Internal Testing (you do this)

1. Play Console → **EYYE24** → **Test and release → Testing → Internal testing**.
2. **Create new release.**
3. **Upload** `build/app/outputs/bundle/release/app-release.aab`. Play shows the version code; it must be higher than every earlier upload.
4. Release name, e.g. `1.0.0 (2) – live SOS`. Release notes, e.g. "SOS now live; production configuration".
5. **Next → Save → Start rollout to Internal testing.** This is the internal track only, not production.
6. On the test phone, open the Play Store, get the update, and check:
   - Settings → Apps → EYYE24 → version **1.0.0** (code 2);
   - Home SOS card says **"Alerts your Safe Circle"**, not "Not connected yet" and no "Demo";
   - Choose Plan opens Razorpay checkout, not the demo. **Don't pay unless you mean to.**
7. Live SOS test: only with two test accounts alone in a test Safe Circle (`docs/SOS_AUDIT_V2.md` §11).

## Preventing this mistake (recommendation; not implemented)

Build releases with a fixed, documented command or a small script, e.g. `tool/build_release.bat`:

```bat
flutter build appbundle --release --dart-define-from-file=dart_defines/production.json
```

After the upload, check the Home SOS card before sharing the build with testers. If you want the script added, I'll add it as a tool file only, with no app code change. As requested, the `AppConfig` fallback (suggestion B) was **not** changed.
