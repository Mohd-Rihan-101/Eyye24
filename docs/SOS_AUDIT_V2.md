# EYYE24 — SOS Audit v2 (production readiness)

**Date:** 2026-12-07 · **Branch:** `feature/sos-real` (from `main` @ `ec95011`) · Sections 0–7 are the Phase 1 audit (read-only, state before any change). Phase 2 changes: §10. Manual test plan: §11.

No SOS was triggered, acknowledged or resolved while writing this audit. No request was sent to the production API. No tokens, coordinates or personal data appear here.

**Labels used on every finding**

| Label | Meaning |
|---|---|
| **checked in code** | Read in the current source on this branch |
| **from docs** | Taken from a doc in `docs/` or the README, not re-proved in code |
| **assumption** | Inferred; not proven by code, docs or a device run |

---

## 0. Summary

1. **A production build is not in demo mode. It has SOS switched off.** `production.json` does not set `EYYE24_SOS_API`, so in a production build the Home card says **"Not connected yet"** and tapping it only shows a snackbar. The text "Demo — no real alert is sent" appears only in **non-production** builds, for example a plain `flutter run` or VS Code's "EYYE24 (defaults)" configuration, where `APP_ENV` defaults to `development` and demo mode is on for debug builds. *(checked in code)*
2. **Why it "keeps falling back to demo".** Live SOS is a compile-time flag. Any build that is not compiled with `dart_defines/live_sos.json` goes back to demo, including every plain `flutter run`. Nothing at runtime switches between demo and real. Errors, restarts, missing permission and a missing token never switch a build into demo. *(checked in code)*
3. **The receiver side is also off in production.** With the flag off, tapping an SOS push opens Home only, never the alert. So in today's production build, a family member who taps an SOS notification cannot see the alert, and cannot acknowledge or resolve it. *(checked in code)*
4. **The real flow (APIs 1–4) is well built**: a 3-second cancelable countdown, one POST with no auto-retry, a guard against double sends, and honest "not sent" / "may have been sent" results. It has four gaps:
   - It never sends a location.
   - A 401 shows an error instead of going to Login.
   - Some error texts show the backend's raw `message`.
   - "Offline" is not a separate state.

   *(checked in code)*
5. **Background and killed-app SOS pushes ring with the normal sound.** The app creates the SOS channel `eyye24_sos_alerts_v2`, but the backend does not name it in the push, so Android uses the General channel. Only the backend can fix this. *(checked in code for the app side; from docs for the backend)*
6. **SOS location APIs 5–7** (upload, trail, tracking status) still have **no response contract** and no code. They must not be built from guesses. *(checked in code; from docs)*

---

## 1. Why SOS is in demo mode

### 1.1 Flags and resolution

| Input | Source | Default | `production.json` |
|---|---|---|---|
| `APP_ENV` | `AppConfig.environment` ([app_config.dart:19](../lib/core/config/app_config.dart#L19)) | `development` | `production` |
| `EYYE24_DEMO` | `AppConfig._demoFlag` | unset | `false` |
| `EYYE24_SOS_API` | `AppConfig.sosApiEnabled` ([app_config.dart:87](../lib/core/config/app_config.dart#L87)) | **false** | **unset → false** |
| Debug/release | `kReleaseMode` | — | release |

- `demoModeProvider` → `resolveDemoMode()` ([app_config.dart:139-146](../lib/core/config/app_config.dart#L139-L146)):
  - production → off;
  - otherwise an explicit `EYYE24_DEMO` wins;
  - otherwise on in debug/profile builds and off in release builds.

  *(checked in code)*
- `sosApiEnabledProvider` = `AppConfig.sosApiEnabled`, the flag only. It does **not** consider `APP_ENV` ([sos_api_providers.dart:9-11](../lib/features/sos/presentation/providers/sos_api_providers.dart#L9-L11)). *(checked in code)*
- `sosRemoteDataSourceProvider` is `null` when the flag is off ([sos_api_providers.dart:16-19](../lib/features/sos/presentation/providers/sos_api_providers.dart#L16-L19)). Every action in `SosSendController` and `SosAlertController` is then a no-op. *(checked in code)*

### 1.2 Places that choose between demo and real

| # | Place | Rule | Label |
|---|---|---|---|
| D1 | Home SOS card ([home_screen.dart:99-110](../lib/features/home/presentation/screens/home_screen.dart#L99-L110)) | flag → "Alerts your Safe Circle" and opens `/sos`; else demo mode → **"Demo — no real alert is sent"** and opens `/sos`; else "Not connected yet" and a snackbar | checked in code |
| D2 | `/sos` → `SosRouteScreen` ([sos_live_screen.dart:28-36](../lib/features/sos/presentation/screens/sos_live_screen.dart#L28-L36)) | flag → `SosLiveScreen`; **else always the demo `SosScreen`, even when demo mode is off**. In production the route is reachable only by URL, because Home doesn't link to it there, but if it is reached it renders the demo. | checked in code |
| D3 | `SosAlertController.build` | flag off → "SOS alerts are not available in this build." | checked in code |
| D4 | Push / Notification Center tap ([notification_tap_router.dart:64](../lib/features/notifications/presentation/notification_tap_router.dart#L64), [notification_center_screen.dart:63](../lib/features/notifications/presentation/screens/notification_center_screen.dart#L63)) | flag off → SOS tap opens **Home only** | checked in code |
| D5 | Demo SOS screen notice ([sos_screen.dart:469-487](../lib/features/sos/presentation/screens/sos_screen.dart#L469-L487)) | debug builds add "compiled without EYYE24_SOS_API=true…" | checked in code |

### 1.3 What each build resolves to today

| Build | Demo mode | SOS flag | Home card | `/sos` | SOS push tap |
|---|---|---|---|---|---|
| `flutter run` (no defines) / VS Code "defaults" or "inbox API" | on | off | **Demo — no real alert is sent** | demo | Home only |
| `--dart-define-from-file=dart_defines/live_sos.json` | on (debug) | on | Alerts your Safe Circle | real | alert screen |
| `client_demo.json` | on | off | Demo | demo | Home only |
| **`production.json` (release)** | **off** | **off** | **Not connected yet** (snackbar) | demo if reached by URL (D2) | **Home only** |
| release, no defines | off | off | Not connected yet | demo if reached by URL | Home only |

*(checked in code)*

### 1.4 Runtime fallback to demo

| Trigger | Falls back to demo? | Label |
|---|---|---|
| After an error (timeout, 5xx, 401…) | **No.** It shows the failed state of the real flow | checked in code |
| App restart | **No.** The flag is a compile-time constant | checked in code |
| Location permission missing | **No.** SOS never reads location today | checked in code |
| Token missing | **No.** The router sends an unauthenticated session to Login ([app_router.dart:109-116](../lib/core/router/app_router.dart#L109-L116)). An *invalid* token gives a 401 error state (see §4) | checked in code |
| Rebuild without the define | **Yes**: the whole build is demo (or "not connected" in release) | checked in code |

The only "fallback" is at build time. The README and `.vscode/launch.json` already warn about it. *(checked in code)*

---

## 2. End-to-end flow (real mode, flag on)

### 2.1 Sender

| Step | What happens | Where | Label |
|---|---|---|---|
| Home card | `context.push('/sos')` | home_screen.dart:107-109 | checked in code |
| Compose | Pick one Safe Circle (preselected if there is only one), optional message (500 characters), "REAL alert" notice | `SosLiveScreen._buildCompose` | checked in code |
| Review | Summary; **Send SOS Alert** / Edit | `_buildReview` | checked in code |
| Countdown | 3 s, Cancel says "Cancelled. Nothing was sent."; a second tap on Send is ignored | `_startCountdown` (L81-99) | checked in code |
| Sending | Spinner "Sending…". Back is blocked | `_buildSending`, `PopScope` | checked in code |
| Controller | `SosSendController.send(familyId, message)`; ignored while `isSending`; drops a stale result after a user switch; **no coordinates** | sos_live_controllers.dart:66-87 | checked in code |
| Data source | `POST /families/{id}/sos` with JSON `{message?, latitude?, longitude?}` and `Accept: application/json`; bearer from `AuthInterceptor`; never retried | sos_remote_data_source.dart:66-103 | checked in code |
| Parse | Envelope `data` → `SosAlert.fromJson` (requires `sos_id`, `family_id`, `triggered_by`, `status`); rejects another family or a status other than `active` | sos_remote_data_source.dart, sos_alert.dart | checked in code |
| Sent | "SOS alert sent" + "The server accepted your alert… Delivery … is not guaranteed" + View Alert / Done. **Shown only after a validated 2xx** | `_buildSent` | checked in code |
| Failed | "was not sent" vs "may not have been sent" + error text + Try Again (back to **review**, then a new countdown) / Close | `_buildFailed` | checked in code |

Contract source: `docs/FCM-apis.txt` API 10 (marked "PROPOSED … illustrative"). The README records one live run on 2026-10-24 (201). The response must hold `success`, `message` and `data: {sos_id, family_id, triggered_by, status:"active", triggered_at}`. *(from docs)*

### 2.2 Outcomes shown to the user today

| Outcome | Classification (`_mayHaveBeenSent`) | Text source | Label |
|---|---|---|---|
| 2xx, valid | sent | fixed text | checked in code |
| 2xx, invalid or `success:false` | **may have been sent** | fixed text or **backend `message`** | checked in code |
| No connection (`NetworkException`) | not sent | fixed "Unable to connect…" | checked in code |
| Timeout (30 s connect / 30 s receive) | may have been sent | fixed text | checked in code |
| 401 / 403 | not sent | **backend `message`**, no Login redirect | checked in code |
| 422 | not sent | **backend `message`** | checked in code |
| 429 / other 4xx | not sent | **backend `message`** (+ retry-after) | checked in code |
| 5xx | may have been sent | fixed text | checked in code |

Gap: `describeAuthError` passes the backend's `message` through for 4xx, 401/403, 422 and `success:false`. Rule 4 says no raw server text, so SOS needs its own fixed texts. *(checked in code)*

### 2.3 Receiver

`SosAlertScreen` (`/sos/alerts/:familyId/:sosId`):
- Loads `GET` details and shows status, message, time and coordinates **as text**. There is no map and no "open in Maps", because `url_launcher` is not in the app.
- **Acknowledge** is shown to everyone except the person who raised the alert. **Resolve** is shown to the raiser, the owner or an admin.
- A 409 reloads the alert.
- `loadError` and `actionError` also use `describeAuthError`, so the same raw-message and missing-401 issues apply.

*(checked in code)*

---

## 3. Location

| Question | Finding | Label |
|---|---|---|
| Is a location attached? | **No.** `send()` never passes `latitude`/`longitude`, although the data source and API support them | checked in code |
| Does the API accept a missing location? | Yes: "nullable if location unavailable" | from docs (API 10) |
| Is there a "location missing" field? | **None** in the contract. Missing simply means the keys are omitted | from docs |
| Accuracy or time of the fix? | **No field** in the trigger contract | from docs |
| What the app can read today | `DeviceLocationService.checkAccess()` (no prompt), `requestAccess()` (prompts), `lastKnownPosition()` (cached fix that may be old or null), `watchPositions()` (the single app-wide foreground-service stream; "listen once"). **There is no one-shot "current position" method** | checked in code |
| Live tracking's latest fix | Private to `LocationTrackingController` (`_pending`) and not in its state | checked in code |
| Permission / GPS-off handling in SOS | None. SOS doesn't touch location | checked in code |
| iOS | No `NSLocation*UsageDescription` keys, so location is never available on iOS | from docs (previous audit) |
| SOS location APIs 5–7 | Not implemented, and no response contract exists | checked in code (absent); from docs |

---

## 4. Auth and isolation

| Question | Finding | Label |
|---|---|---|
| 401 on trigger, details, acknowledge or resolve | Shown as an error message. **`expireSession()` is not called**, so the user stays on a broken session in an emergency. Other features call `expireSession()` on 401, and the router then goes to Login (e.g. `family_errors.dart:10-23`) | checked in code |
| 403 | Same exception type (`UnauthorizedException(statusCode: 403)`). It must **not** sign the user out | checked in code |
| Missing token | Unauthenticated sessions are redirected to Login by the router before `/sos` can open | checked in code |
| Per-user isolation | Both controllers rebuild on a user-id change and drop stale results (session object). `sosSendProvider` and `sosAlertProvider` are autoDispose. Live mode stores nothing on the device. Demo records are per user | checked in code |
| Push for another account | The foreground handler drops a push whose `recipient_user_id` differs. **SOS pushes carry no `recipient_user_id`** (data is `{sos_id, family_id, notification_id}`), so that check doesn't apply. The FCM token is deleted on logout, and the alert is always reloaded with the current user's token, so the server's 403/404 is the real guard | checked in code; from docs |

---

## 5. Offline, failure and duplicates

| Case | Behaviour today | Label |
|---|---|---|
| No internet | Dio `connectionError` → `NetworkException` → "not sent". There is no dedicated "offline" state and no connectivity pre-check | checked in code |
| Connection reset after the request was written | Also reported as "not sent". The server *might* have created the alert (rare) | assumption |
| Timeout | "may have been sent" + duplicate warning | checked in code |
| 5xx | "may have been sent" | checked in code |
| Double tap on Send | Ignored (step guard); test exists | checked in code |
| Double send while one is in flight | Ignored (`isSending`); test exists | checked in code |
| Auto-retry | Never (POST) | checked in code |
| Retry after failure | "Try Again" goes to review, then a new 3 s countdown and a new POST. Usable | checked in code |
| A second SOS after success | Allowed. The app does not remember the active SOS (autoDispose, not persisted). The backend's behaviour for a second active SOS is unknown | checked in code; backend unknown |
| App killed mid-send | The result is lost. The server may or may not have the alert. Nothing is persisted | assumption |
| App backgrounded during countdown | The Dart timer keeps running in the background on Android, so the send goes ahead | assumption (not device-verified) |

---

## 6. Receiving side (FCM)

| Item | Finding | Label |
|---|---|---|
| Push type | `sos` (alias `sos_alert`) → `NotificationType.sosAlert` | checked in code |
| SOS channel | `eyye24_sos_alerts_v2`: `Importance.max`, custom sound `res/raw/eyye24_sos_alert.wav` (kept by `keep.xml`), SOS Morse vibration. Created at app start by `FlutterLocalNotificationPresenter.initialize` | checked in code |
| Channel exists before first launch? | **No.** It is created at startup, so a newly installed or updated app must be opened once | checked in code |
| Foreground SOS push | Shown by the app on the SOS channel with `Priority.max` and `category: alarm` | checked in code |
| Background / killed SOS push | Shown by **Android** on the channel the push names. The backend sends none, so the manifest default `eyye24_general` (normal sound) is used | checked in code (manifest L54-63); from docs (backend) |
| Full-screen intent | Not used. There is no `USE_FULL_SCREEN_INTENT` permission. Heads-up comes from `Importance.max`. Since Android 14, Google Play restricts full-screen intents to calling and alarm apps, so I don't recommend adding it | checked in code; Play policy from my knowledge (assumption) |
| Do Not Disturb | The channel does not bypass DND | checked in code |
| Data-only pushes in background | Not shown (the background handler only logs `type`). The push must keep its `notification` block | checked in code |
| Tap while running or in background | `onMessageOpenedApp` → `NotificationTapRouter` → `go(home)` + `push(/sos/alerts/f/s)` **only if the SOS flag is on** | checked in code |
| Tap when the app was killed | `getInitialMessage()` (OS-shown) or `getLaunchPayload()` (app-shown). The tap is held until the session is restored and the router has left `/auth/*`, then routed as above | checked in code |
| Ids required | `data.family_id` and `data.sos_id` as positive decimal strings (at most 18 digits). Otherwise Home only | checked in code |
| Inbox | `data.notification_id` is marked read when the inbox flag is on. The inbox is off in production, and the backend inbox has been reported always empty | checked in code; from docs |

**What the backend must set** for `type: sos`:
- `notification {title, body}`;
- `data {type:"sos", family_id, sos_id, notification_id}`, all as strings;
- `android.priority: "HIGH"`;
- `android.notification.channel_id: "eyye24_sos_alerts_v2"`.

No `sound` field is needed on Android 8+. *(from docs, FCM_BACKEND_CONTRACT §2.1)*

---

## 7. Tests

| File | Cases | Covers | Label |
|---|---|---|---|
| `test/features/sos/sos_remote_data_source_test.dart` | ~30 | request body (incl. lat/long), validation, parsing, error mapping, no POST retry, flag default | checked in code |
| `test/features/sos/sos_live_flow_test.dart` | 25 | route selection by flag, countdown/cancel, double tap, 422 not sent, timeout/5xx may have been sent, alert screen actions, 409, 403 | checked in code |
| `test/features/sos/sos_ui_test.dart` | 12 | compose / alert-screen layout states | checked in code |
| `test/features/sos/sos_screen_test.dart` | 6 | demo flow, demo sends no HTTP | checked in code |
| `test/features/home/home_screen_test.dart` | 3 SOS cases | the three card labels | checked in code |
| `test/features/notifications/*` | many | SOS type, channel, tap routing with and without the flag, killed-app launch | checked in code |
| `test/core/config/live_flags_config_test.dart` | 3+ | flag defaults and `live_sos.json` contents | checked in code |

**Baseline on this branch (2026-12-07, before any change):** `flutter analyze` reports no issues. `flutter test` reports 1489 passed, 22 skipped (opt-in live tests), 0 failed.

**After Phase 2:** `flutter analyze` reports no issues. `flutter test` reports **1545 passed**, 22 skipped, 0 failed (+56 new tests; 4 existing tests updated, see §10.2).

**Gaps:**
- Nothing proves the demo is unreachable in production. No test combines `APP_ENV=production` with SOS.
- No location tests (present, absent, slow, permission denied).
- No 401 → Login test.
- No offline-specific state test.
- No test that raw server text is never shown.
- No test of SOS-tap routing in a production configuration.

---

## 8. Questions for the backend developer

The app works without any of these answers: unknown shapes are handled defensively in `lib/features/sos/domain/sos_backend_contract.dart`, and no server text is shown. The answers decide what we can promise users.

1. **SOS endpoint contract and response.**
   - Please send one real `POST /families/{id}/sos` 201 body, and real 401, 403, 404, 422 and 429 bodies.
   - Is `success` always present on 2xx responses?
   - Is `data.status` always `"active"` on creation, and is `data.family_id` always the requested family? (The app rejects anything else as unconfirmed.)
   - Are the four SOS routes deployed on production exactly as in `FCM-apis.txt` APIs 10 and 14–16?
2. **Location handling.**
   - The app now sends `latitude` and `longitude` (decimal degrees) when the phone has a fix no more than 2 minutes old. Otherwise it **omits both keys**. Is the omitted form accepted? Is `null` accepted?
   - Are the coordinates stored, returned in `GET` details, and included in the push?
   - Would you add `accuracy` (metres), `recorded_at` or `location_unavailable`? The app can't send these today because the contract has no such fields.
   - APIs 5–7 (SOS location upload, trail, tracking status): please send the response contracts, auth rules, `event_uuid` deduplication, the upload-after-resolve behaviour and the retention period. **They are not implemented until then.**
3. **Push payload. This is required for the sound when the app is in the background or killed.** For `type: sos`, every FCM HTTP v1 message must contain:

   ```json
   "notification": { "title": "...", "body": "..." },
   "data": { "type": "sos", "family_id": "<id>", "sos_id": "<id>", "notification_id": "<id>", "recipient_user_id": "<id>" },
   "android": {
     "priority": "HIGH",
     "notification": { "channel_id": "eyye24_sos_alerts_v2" }
   }
   ```

   - All `data` values must be strings.
   - Don't add a `sound` field: Android 8+ uses the channel's own sound (`eyye24_sos_alert`) and its maximum importance.
   - Without `channel_id`, Android uses `eyye24_general`, so the SOS rings with the normal notification sound.
   - Does the title or body contain the message or the location? These show on the lock screen, which is a privacy question.
4. **Who gets notified.**
   - Is it every *other active* member of that Safe Circle? Is the sender excluded? Are pending, removed and blocked members excluded?
   - Are members with several devices notified on all of them?
   - Are emergency contacts **outside** the circle notified (SMS or call)? The app currently tells users it does not contact emergency services.
5. **Rate limits.**
   - Is there a limit on trigger? Which status does it return (429?), and is there a `retry_after` field or `Retry-After` header?
   - Is a second trigger allowed while the user's earlier SOS is still active?
   - Is there an idempotency key, so a retry after a timeout can't create a second alert? Today the app warns the user and asks them to confirm instead.
6. **Test mode.**
   - Is there a test family, a dry-run flag or a staging server, so testing doesn't alert real people?
   - Is there a way to delete test alerts?
7. **Also open:**
   - an endpoint listing a family's active SOS alerts (needed after a missed push or a restart);
   - whether SOS acknowledge updates the inbox record;
   - whether the sender can see who acknowledged.

---

## 9. Remaining risks

- Background and killed pushes are not loud until the backend sets `channel_id` (§8.3). This has never been verified on a device.
- The SOS channel is created when the app starts. A receiver who installed or updated the app and has not opened it since gets SOS pushes on the default channel.
- Delivery is best-effort (FCM, Doze, OEM battery savers, Do Not Disturb; the channel does not bypass DND). "Alert sent" means *the server confirmed it*, not that phones rang.
- The app does not remember an active SOS after leaving the screen or restarting. A second SOS can be raised; what the backend does then is unknown (§8.5).
- A connection reset after the request was written is reported as "offline / not sent", although in rare cases the server may have created the alert.
- If the app is killed while sending, the outcome is lost.
- iOS has no push and no location configuration (no usage strings). On iOS the alert would always be sent without a location.
- The SOS contract is still marked "PROPOSED" in `FCM-apis.txt`. It was live-verified once (2026-10-24), without location.
- `getCurrentPosition` running at the same time as the live-tracking foreground stream is assumed not to interfere (separate one-shot request). Not device-verified.

---

## 10. Phase 2 — implemented (2026-12-07, branch `feature/sos-real`, not committed)

### 10.1 What changed

| Area | Change |
|---|---|
| Production = real | New `resolveSosMode()` (`lib/features/sos/domain/sos_mode.dart`): **production → live, always**. In development: `EYYE24_SOS_API` → live; otherwise demo mode → demo; otherwise "not available". `sosApiEnabledProvider` now derives from it (`sos_api_providers.dart`), so Home's card, `/sos`, the alert screen and SOS notification taps are real in every production build. **`dart_defines/production.json` is unchanged.** |
| `/sos` route | `SosRouteScreen` never shows the demo unless the mode is `demo`. If no mode applies, it shows an honest "SOS alerts are not available in this build" screen instead of the demo. |
| Location | One new method, `DeviceLocationService.currentPosition({timeLimit})`. It is a one-shot `getCurrentPosition`, never prompts, returns null without permission or with GPS off, and doesn't touch `watchPositions` or the foreground service. Live tracking is unchanged. `SosLocationReader` (`lib/features/sos/data/sos_location_reader.dart`) starts when the countdown starts, reads a fresh fix (5 s limit) and the cached fix in parallel, and at send time uses the fresh fix, else a cached fix no more than 2 minutes old, else none. **It never waits.** A fix that arrives after the send is ignored. Mock locations are refused in release builds. Coordinates are never logged. |
| Compose screen | A location notice, checked without prompting. If location is off or denied, it shows a button the user taps ("Allow Location", "Open Settings" or "Turn On Location"), on the compose step only, never during the countdown. The notice re-checks when the user returns to the app. |
| Result states | Sending (spinner) · **sent, only after a validated 2xx** (shows whether the location was included) · not sent · offline · rate-limited · forbidden (403) · session expired (401) · may have been sent. All texts are fixed app text (`sos_backend_contract.dart`). Server `message`s, stack traces and paths are never shown. |
| Retry | "Send Again" sends **immediately** after not sent, offline, rate-limited or forbidden. After "may have been sent" it first shows a confirm dialog ("Send the alert again? … can alert them twice"). Double taps send once (in-flight guard). "Edit Alert" returns to compose. |
| 401 | The send, details, acknowledge and resolve calls all call `expireSession()` on a 401, so the router opens Login (same mechanism as Family and Location). A 403 keeps the session. |
| Receiving | No app code change was needed. In production builds, an SOS tap now opens the alert (it used to open Home only). Killed-app taps already wait for session restore. The backend payload is still required for sound (§8.3). |
| Not done (by decision) | APIs 5–7, a call button, a full-screen alert, persisting the active SOS. |

Files outside `lib/features/sos`:
- `lib/features/location/data/device_location_service.dart`: the one method;
- `test/features/location/location_test_doubles.dart`: the matching fake;
- docs.

No change to Home, notifications, the router, auth, family, location tracking, subscription or Choose Plan.

### 10.2 Tests

**New:**
- `test/features/sos/sos_real_mode_test.dart`:
  - production is live for every combination of flags (pure function and providers), and the tap routing in production;
  - `production.json` is unchanged;
  - `/sos` is real in production for every flag/demo combination;
  - the development "not available" screen;
  - location present, denied, GPS off, slow (late fix ignored), cached fresh, cached old, mock;
  - Allow Location is tapped only on compose;
  - offline + Send Again;
  - a late fix is used only by the next retry;
  - a double tap on Send Again;
  - the may-have-been-sent confirm (cancel and confirm);
  - 500, unreadable, 403, 429 and 404 never show raw text;
  - the 429 wait time;
  - "sent" only after confirmation;
  - 401 → session cleared on send, details and acknowledge;
  - 403 keeps the session.
- `test/features/sos/sos_backend_contract_test.dart`:
  - the error → outcome table;
  - `retry_after` sanitising;
  - no server text in any outcome;
  - 401 vs 403;
  - `SosLocationReader` (time limit, no prompt, stale, mocked and out-of-range fixes, late fix ignored).
- `test/features/home/home_screen_test.dart`: a production build shows "Alerts your Safe Circle", never the demo label, with demo mode on or off.

**Changed (why):**
- `sos_live_flow_test.dart` "a refused request (422)…": it expected the backend's raw message and "Try Again returns to review". By decision, the text is now fixed and Send Again sends immediately. It still asserts that nothing is resent without a tap.
- `sos_live_flow_test.dart`, the two 409 tests and the 403 resolve test: they expected the backend's raw message on screen. They now expect the fixed text and assert that the raw text is **absent**.
- `sos_live_flow_test.dart` `_app`: added a fake location service, so no platform plugin is touched.
- `sos_test_doubles.dart`: the fake records the coordinates of each trigger (`triggerLocations`); the existing `triggers` shape is unchanged.
- `home_screen_test.dart` `_wrap`: a new optional `production` parameter. Existing calls are unchanged.
- `location_test_doubles.dart`: a `currentPosition` stub.

No safety assertion was removed or weakened.

### 10.3 Production build

```bash
flutter build appbundle --release --dart-define-from-file=dart_defines/production.json
```
(For a sideloaded test APK: `flutter build apk --release --dart-define-from-file=dart_defines/production.json`.)

---

## 11. Two-phone manual test plan (production build)

**Setup**
- Phone **A** is the sender and phone **B** is the receiver. Two real accounts, both **active members of the same Safe Circle**. Use a circle that contains **only these two test accounts**: every other active member would be alerted too. Ask the backend developer whether a test mode exists (§8.6).
- Install the build from §10.3 on both phones. **Open the app once on B after installing**, so the SOS channel is created.
- On B, check Settings → Apps → EYYE24 → Notifications: notifications are allowed and an "SOS alerts" channel exists.
- Both phones signed in, with internet. Location on, A's permission "While using the app".

| # | Test | Steps | Expected |
|---|---|---|---|
| 1 | Production is real | Open Home on A | The SOS card says "Alerts your Safe Circle". No "Demo" text anywhere. `/sos` warns "This sends a REAL alert…" |
| 2 | Success with location | A: SOS → Review → Send → wait for the countdown | "Sending…", then "SOS alert sent" with "Your location: Included in the alert". B gets a notification |
| 3 | Receiver: app in foreground | B has the app open during test 2 | Heads-up notification with the SOS sound and the SOS vibration (· · · — — — · · ·). Tapping it opens the SOS Alert screen with the location coordinates |
| 4 | Receiver: background | B: press Home, then repeat test 2 from A | Notification appears. **Sound**: the SOS sound only if the backend sends `channel_id` (§8.3). Otherwise the normal sound; record which one. Tapping it opens the SOS Alert screen |
| 5 | Receiver: app killed | B: swipe the app away from Recents, then repeat test 2 | The notification appears (same sound rule as test 4). Tapping it starts the app, shows Splash, then the SOS Alert screen for that alert (not just Home) |
| 6 | Acknowledge / resolve | B: Acknowledge. A: open the alert → "I'm Safe — Resolve" | B sees "You acknowledged this alert." After A resolves, the alert shows as resolved on both phones (pull to refresh on B) |
| 7 | Location off | A: turn off device Location → open SOS | Compose says "Location is turned off…" with "Turn On Location". Send without turning it on: it is sent at once, and "Your location: Not included". B's alert shows no coordinates |
| 8 | Permission denied | A: App info → Permissions → Location → Don't allow → open SOS | Notice + "Allow Location". Nothing prompts during the countdown. Sent without location |
| 9 | No internet | A: Airplane mode on → send | "You're offline. Your alert was not sent", "Nobody was alerted". B gets **nothing**. Airplane mode off → **Send Again** sends immediately (no countdown) → "SOS alert sent". B gets exactly **one** notification |
| 10 | Double tap | A: tap "Send SOS Alert" twice quickly; then in test 9 tap "Send Again" twice quickly | Exactly one countdown and one alert. B gets one notification per real send |
| 11 | Cancel | A: start the countdown, tap Cancel | "Cancelled. Nothing was sent." B gets nothing |
| 12 | Slow network (optional) | A: on a very weak network, send | Either "sent", or "may not have been sent". If the latter, Send Again first asks "Send the alert again?" with the double-alert warning |
| 13 | Session expired (optional) | Ask the backend to revoke A's token, or sign A in on another device if that revokes it. Then send | "Your session has expired…", then the app goes to Login. No Send Again button |

After testing, resolve every test alert (test 6) and ask the backend developer to delete the test alerts if needed.
