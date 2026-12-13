# EYYE24 — Technical Issues

Audit date: 2026-11-29. Severity: **High** = blocks release or risks user safety/data · **Medium** = wrong behaviour or significant gap · **Low** = hygiene.
Every item was verified in source or config unless it is marked [D] (from docs) or [A] (assumption).

`flutter analyze`: no issues. `flutter test`: 1392 passed, 22 skipped, 0 failed. There are **no failing tests and no analyzer warnings**. The issues below are design, completeness and platform gaps.

## 1. Repository / process
| # | Sev | Issue |
|---|---|---|
| 1.1 | Medium | **Uncommitted live-payment work.** The Razorpay test integration is merged (PR #1). Live payments for production builds are on branch `feature/razorpay-live`, uncommitted. They pass the full test suite (1460 passed) but have not been run with a live key. Commit after the first live test. |
| 1.6 | Resolved | **Unrelated formatting changes (2026-12-01).** A repo-wide `dart format` had reformatted ~83 unrelated files. All were checked to differ from HEAD only in whitespace or optional trailing commas, and were restored from git. `app_router.dart` was fixed by hand, keeping the developer's changes. Format only the files you edit. |
| 1.2 | Medium | **README is outdated.** It says location is "a placeholder… live tracking is not implemented" and that payments have "no payment SDK". Both are now false. It also omits the `EYYE24_LOCATION_API`, `EYYE24_DEVICE_LIST_API` and Razorpay flags. |
| 1.3 | Low | **Stale code comments that contradict the code:** `location_tracking_controller.dart` header ("No offline queue (Phase 2)"); `home_screen.dart` ("SOS has no backend yet"); `location_settings_screen.dart` ("Real location tracking is not built yet"); `notification_history_remote_data_source.dart` / `notification_providers.dart` ("SOS is out of scope"); `sos_live_screen.dart` ("no location source yet"); `FCM_BACKEND_CONTRACT.md §1.7` says SOS was never sent live, while README says it was live-verified. |
| 1.4 | Low | **Compile-time flags are silently lost** on a plain `flutter run` or rebuild. This once turned a live SOS test back into the demo [D: memory]. Use `dart_defines/*.json` or the VS Code launch configs. |
| 1.5 | Low | The location Postman collections (Phase 1, Phases 2&3) and the Family endpoint txt/xlsx are referenced but **not stored in `docs/`**. |

## 2. Incomplete implementations
| # | Sev | Issue |
|---|---|---|
| 2.1 | High | ~~SOS does not attach location.~~ **Fixed 2026-12-07 (branch `feature/sos-real`):** the trigger sends the device location when a fix (at most 2 min old) is ready by the end of the countdown, and never waits for it. SOS location APIs 5–7 are still not implemented (no response contract). See `SOS_AUDIT_V2.md`. |
| 2.2 | Medium | **Location history / trail is not implemented** (no endpoint known). |
| 2.3 | Medium | **Special Ring** uses sample data. **Lost Phone** Ring/Track are disabled. No device-action APIs exist. |
| 2.4 | Medium | **Safety Reminder** is in memory only: lost on restart, never scheduled. The safety-check API client has no UI. |
| 2.5 | Resolved in code | **Call/WhatsApp** always showed sample contacts, in production too, and could not open the dialer. Fixed 2026-12-13 on `feature/real-family-contacts`; phone test pending (`FAMILY_CONTACTS_AUDIT.md` §12). |
| 2.6 | Medium | **Subscription:** plans come from `GET /plans`. Production builds pay only through Razorpay (test or live key from the backend); the demo is unreachable there. The `/subscriptions/current` shape and the create-order 409 are confirmed and handled. Still open: the verify-payment success body and the payment status values after `pending` are **unknown**, parsed only in `domain/payment_backend_contract.dart`. Development builds without `EYYE24_RAZORPAY_TEST` still use the labelled on-device demo. |
| 2.7 | Medium | **Notification inbox** stays empty: the backend creates no records. Acknowledge (API 9) has no caller. Preferences sync is behind a flag. |
| 2.8 | Low | **Feedback** is stored locally and never sent. **Legal pages** are outlines. |
| 2.9 | Low | **Screen Time** has no backend. The iOS implementation is not in Xcode. No limit notifications on Android. |
| 2.10 | Resolved | The dead `/security/payment-success` route and screen, `PaymentRepository`, `payment_ui_preview.dart`, the `payNow` path and the old `PlanType`/`BillingCycle` models were removed on 2026-12-01, after the WIP snapshot commit (see `RAZORPAY_AUDIT.md §7`). |
| 2.11 | Medium | **Razorpay pending orders.** After a cancel or failure, the order is kept and reused (after a status check) only for the same plan. Choosing a different plan creates a new backend order and pending subscription; the old one is left to the backend. Whether the backend cleans up abandoned orders is unknown. |
| 2.12 | Resolved | **Fixed 2026-12-05: free demo plans in production.** Before this change, a production build **without** `EYYE24_RAZORPAY_TEST` silently selected the on-device demo gateway, so a plan could be "bought" for free and saved on the phone as active. Now production never selects the demo (resolver, gateway provider and status provider each guard it; tested in `razorpay_live_mode_test.dart`). |

## 3. Architecture issues
| # | Sev | Issue |
|---|---|---|
| 3.1 | Medium | **Two disconnected "location consent" models.** The onboarding screens (`/location/permission → tracking-mode → consent`) use in-memory mocks (`locationConsentProvider`, `trackingModeProvider`, `locationPermissionProvider`). Their own comments say "UI-only mock". The real `LocationTrackingController` has its own persisted consent. Consequences: (a) Home's "Complete Your Safety Setup" card reads the mock, so it resets on every launch and can say setup is incomplete while live sharing is running; (b) finishing onboarding does not start sharing; (c) the "Emergency only" tracking mode does nothing. Decide whether onboarding should drive the real controller. |
| 3.2 | Medium | **401 handling is not centralized.** Each feature calls `expireSession()` itself. Found in auth, profile setup, family, SOS (2026-12-07), location (tracking/sync/sharing/providers) and push. **Not found** in notification inbox, screen time or lost-phone controllers. (Subscription/Razorpay got it on 2026-12-01: plans, status, purchase.) There, an expired token shows an error message instead of returning to Login. A Dio `onError` hook in `AuthInterceptor` (or one shared helper) would make this consistent. |
| 3.3 | Low | `AuthInterceptor` reads the token from secure storage (Keystore) on **every request**. That adds a little latency during the 20 s map polling and location sync. An in-memory cache invalidated on save/clear would remove it. |
| 3.4 | Low | **Location depends on push registration.** `ensureDeviceRegisteredProvider` requires `PushNotificationController.tokenSync == registered`. If FCM cannot produce a token (no Play services, Firebase failure), location sharing cannot be enabled. This is a backend requirement (uploads need a registered device), but the coupling goes through the push controller. [A: behaviour without Play services not tested] |
| 3.5 | Low | Duplicate parallel UIs, selected by flag: SOS demo vs live, demo map vs live map, local vs live location settings. They are intentional, but they double the maintenance cost. Remove the demos once the live paths are the default. |
| 3.6 | Low | Large files: `live_family_map_view.dart` (1206 lines), `location_sync_controller.dart` (650), `location_tracking_controller.dart` (600). Readable, but candidates to split if they grow. |
| 3.7 | Low | The 4-tab navigation and the colour palette are documented as an unapproved **proposal** (`UI_UX_PLAN.md` §B/G4). |

## 4. Security concerns
| # | Sev | Issue |
|---|---|---|
| 4.1 | **High (release decision)** | **Google Play Billing / Apple IAP.** Production builds now take Razorpay payments (live when the backend returns `rzp_live_`). Google Play requires Google Play Billing for digital in-app purchases unless an exception applies or the app joins the India alternative / user-choice billing programme. Apple IAP rules apply similarly. The client must decide before the production .aab is published. See `RAZORPAY_TEST_INTEGRATION.md` "Distribution rules". |
| 4.2 | Low | Firebase client config (`google-services.json`, `firebase_options.dart`) is committed on purpose. Restrict the API keys in Google Cloud Console by package + SHA-1 (README). The Maps key is correctly kept out of git (`android/local.properties`, git-ignored). |
| 4.3 | Low | There is no refresh token, and the token lifetime is unknown. If tokens never expire server-side, a stolen token stays valid until logout. [A: backend policy] |
| 4.4 | Info | Good practice already in place: no bodies or headers logged; tokens in Keystore/Keychain; mock GPS rejected in release; per-user scoping of all local data and of the location queue; queue purged on Stop/logout; device delete before logout; release signing never falls back to the debug key. |
| 4.5 | Low | The backend does not enforce notification preferences, and must not let users mute SOS [D]. |
| 4.6 | Low | Access control for location and SOS (who can see whose location) is enforced by the backend only. The app trusts the response. Confirm the backend rules, especially for SOS APIs 5–7 [D: SOS audit P0]. |

## 5. Performance concerns
| # | Sev | Issue |
|---|---|---|
| 5.1 | Low | Map polls `GET /families/{id}/locations` every 20 s, plus member-detail calls while visible and foregrounded. Acceptable, but there is no push or socket channel for live updates. |
| 5.2 | Low | The GPS stream fires every 10 s with high accuracy whenever sharing is on, including while stationary (uploads are throttled, the fixes are not). That costs battery. An adaptive stream interval is not possible without restarting the foreground service (documented limitation). |
| 5.3 | Low | Secure storage read per request (3.3). |

## 6. Platform-specific issues

### Android
| # | Sev | Issue |
|---|---|---|
| A1 | Medium | No `ACCESS_BACKGROUND_LOCATION`, by design. Tracking relies on the foreground service started while the app is visible. After a reboot, force-stop or OEM kill, sharing stops until the app is opened again. Not tested on a physical phone or on OEM battery savers [D]. |
| A2 | Low | The Maps key must be in `android/local.properties` (`MAPS_API_KEY`) or an environment variable. Without it the map shows a notice. CI/release machines need it. |
| A3 | Low | Background/terminated SOS pushes use the `eyye24_general` channel until the backend sends `channel_id` [D]. |
| A4 | Info | `PACKAGE_USAGE_STATS` is declared (Screen Time). Play Console requires a declaration and justification for it. [A] |

### iOS — never built on this machine (Windows). Expect build/runtime failures.
| # | Sev | Issue |
|---|---|---|
| I1 | High | `Info.plist` has **no `NSLocationWhenInUseUsageDescription` / `NSLocationAlwaysAndWhenInUseUsageDescription`** and no `UIBackgroundModes` → location permission requests fail or crash. |
| I2 | High | **No Google Maps iOS key** (`GMSServices.provideAPIKey` is absent from `AppDelegate.swift`). The `device_info` channel is Android-only, so `hasMapsApiKey` returns false and the map shows a notice. |
| I3 | High | **No `NSPhotoLibraryUsageDescription` / `NSCameraUsageDescription`** → `image_picker` crashes on iOS when the user picks a profile photo. |
| I4 | High | **No `GoogleService-Info.plist`, no APNs / Push capability** → no FCM on iOS (`FCM_IOS_SETUP.md`). |
| I5 | Medium | `firebase_options.dart` iOS `iosBundleId` is `com.example.eyye24App`, but the Xcode `PRODUCT_BUNDLE_IDENTIFIER` is `com.eyye24.app`. Re-run `flutterfire configure` for iOS. |
| I6 | Medium | No battery level on iOS (channel missing). Uploads send `battery_level: null`. |
| I7 | Medium | Screen Time Swift sources are not added to the Xcode project, with no Family Controls entitlement. No Podfile is committed (generated on a Mac). Deployment target 13.0 (Screen Time needs 16). |
| I8 | Low | Razorpay iOS: `pod install` not run. `LSApplicationQueriesSchemes` is missing for UPI apps. |

## 7. Testing gaps
- No integration tests (`integration_test/`) and no golden tests.
- Live tests are opt-in (tokens in environment variables). Most mutations have never been run against the real backend.
- No physical-device verification recorded for location, push or Screen Time. Emulator only.
- No iOS test run at all.
