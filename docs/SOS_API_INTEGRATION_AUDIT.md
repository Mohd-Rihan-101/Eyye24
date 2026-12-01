# EYYE24 — SOS API Integration Audit

**Date:** 2026-11-22 · **Branch:** `main` @ `e51e728` (clean working tree) · **Type:** audit only, no source changes

No SOS was triggered, acknowledged, resolved or located during this audit. No live API test was run. No tokens, coordinates, phone numbers or personal data appear in this report.

### How each finding was established

| Label | Meaning |
|---|---|
| **Code-reviewed** | Read in the source during this audit |
| **Test-verified** | Covered by an automated test that passed during this audit (fakes only, no HTTP to the backend) |
| **Contract-verified** | Compared against a Postman collection or API document |
| **Live-verified** | Exercised against the real backend. This audit ran **no** live calls; the one live run cited below comes from the README and was **not** repeated |
| **Device-verified** | Checked on a physical phone. **Nothing** in this audit is device-verified |

---

## Section A — Executive Summary

The SOS feature has **two halves at very different stages**:

1. **SOS Management (APIs 1–4: trigger, details, acknowledge, resolve).** These are integrated end to end: data source, models, Riverpod controllers, screens, routing and push-tap routing. The work is careful: strict response validation, no automatic retry of POSTs, a cancelable countdown, and an honest "may have been sent" state. All of it is behind the compile-time flag `EYYE24_SOS_API`, which is **off by default**. A default build shows a local demo that sends nothing. The README records one successful live run on 2026-10-24 (trigger 201, details 200, acknowledge 200, resolve 200).
   - **Main gap:** Trigger SOS **never sends a location**, even though the data source supports it and the app now has a working location service.

2. **SOS Location Tracking (APIs 5–7: upload SOS location, SOS trail, SOS tracking status).** **Not integrated at all.** There is no endpoint constant, data-source method, model, provider, controller or UI for them anywhere in `lib/` or `test/`. Their only contract is three requests in the *Location Tracking — Phases 2 & 3* Postman collection. That collection is outside the repo and has **no example responses**.

**Production readiness: not production-ready.**
- The live flag is off.
- No location is attached to alerts.
- There is no emergency location tracking.
- No active-SOS state survives leaving the screen.
- Background push sound and delivery are not verified on a device.

**Verdict (Section I): 3 — Partially integrated, significant work remaining.**

---

## Section B — API Integration Matrix

| # | API | Flutter Integration | UI Connected | Request/Response Verified | Status |
|---|---|---|---|---|---|
| 1 | Trigger SOS — `POST /families/{f}/sos` | **Partial**: method supports `message`, `latitude`, `longitude`, but the controller sends `message` only | Yes (`SosLiveScreen`, flag on) | Request matches Postman; response matches the illustrative doc; live run 2026-10-24 per README | Working without location; behind flag |
| 2 | Get SOS Details — `GET /families/{f}/sos/{s}` | Yes | Yes (`SosAlertScreen`) | Yes: doc + live run per README | Working; behind flag |
| 3 | Acknowledge SOS — `POST …/acknowledge` `{}` | Yes | Yes (Acknowledge button) | Yes: doc + live run per README | Working; behind flag |
| 4 | Resolve SOS — `POST …/resolve` `{resolution_note?}` | Yes | Yes (Resolve button + note dialog) | Yes: doc + live run per README | Working; behind flag |
| 5 | Upload SOS Location — `POST /families/{f}/sos/{s}/locations` | **No** | No | Request body known from Postman; **no response contract** | Missing |
| 6 | Get SOS Trail — `GET /families/{f}/sos/{s}/locations` | **No** | No | **No response contract** | Missing |
| 7 | Get SOS Tracking Status — `GET /families/{f}/sos/{s}/tracking-status` | **No** | No | **No response contract** | Missing |

Evidence for 5–7:
- A search of `lib/` and `test/` for `sos/…/locations`, `trail` and `sos…tracking-status` finds nothing SOS-related.
- [api_endpoints.dart:98-115](../lib/core/network/api_endpoints.dart#L98-L115) defines only the four management endpoints.
- The `tracking-status` hits in `lib/` are the unrelated member endpoint `/families/{f}/members/{m}/tracking-status`.

---

## Section C — Existing Implementation

### C.1 Configuration and wiring

| Item | Location | Notes |
|---|---|---|
| Feature flag | [app_config.dart:87](../lib/core/config/app_config.dart#L87) `AppConfig.sosApiEnabled = bool.fromEnvironment('EYYE24_SOS_API')` | Compile-time and off by default. A rebuild without the define silently returns to demo mode |
| Live define file | `dart_defines/live_sos.json` | Turns on `EYYE24_SOS_API` and `EYYE24_NOTIFICATION_INBOX_API` |
| Flag provider | [sos_api_providers.dart:9-11](../lib/features/sos/presentation/providers/sos_api_providers.dart#L9-L11) `sosApiEnabledProvider` | Can be overridden in tests |
| Data-source provider | [sos_api_providers.dart:16-19](../lib/features/sos/presentation/providers/sos_api_providers.dart#L16-L19) `sosRemoteDataSourceProvider` | `null` when the flag is off; uses the shared authenticated `ApiClient` |
| Endpoints | [api_endpoints.dart:98-115](../lib/core/network/api_endpoints.dart#L98-L115) `familySos`, `familySosAlert`, `familySosAcknowledge`, `familySosResolve` | Path segments are URI-encoded |
| Routes | [route_paths.dart:93-100](../lib/core/router/route_paths.dart#L93-L100), [app_router.dart:281-288](../lib/core/router/app_router.dart#L281-L288) | `/sos` → `SosRouteScreen`; `/sos/alerts/:familyId/:sosId` → `SosAlertScreen` |
| Home entry | [home_screen.dart:68-110](../lib/features/home/presentation/screens/home_screen.dart#L68-L110), `HomeSosCard` | Card label shows live or demo mode |

### C.2 Data layer: `SosRemoteDataSource` / `SosRemoteDataSourceImpl`

File: [sos_remote_data_source.dart](../lib/features/sos/data/sos_remote_data_source.dart)

| Method | Lines | Request | Response validation |
|---|---|---|---|
| `trigger` | [66-103](../lib/features/sos/data/sos_remote_data_source.dart#L66-L103) | `POST`, JSON `{message?, latitude?, longitude?}`. Message is trimmed, at most 500 characters, omitted when empty. Coordinates must be sent together, finite and in range | Reads `data` → `SosAlert`. Rejects a response whose `family_id` differs or whose `status` is not `active` |
| `fetchDetails` | [105-119](../lib/features/sos/data/sos_remote_data_source.dart#L105-L119) | `GET` | Rejects a response whose `family_id` or `sos_id` differs from the request |
| `acknowledge` | [121-134](../lib/features/sos/data/sos_remote_data_source.dart#L121-L134) | `POST` with `{}` | Requires `acknowledged: true` and the same `sos_id` |
| `resolve` | [136-161](../lib/features/sos/data/sos_remote_data_source.dart#L136-L161) | `POST` with `{resolution_note?}` (at most 2000 characters, omitted when empty) | Requires the same `sos_id` and `status: "resolved"` |
| `_data` | [173-186](../lib/features/sos/data/sos_remote_data_source.dart#L173-L186) | — | Reads the `{success, message, data}` envelope. `success:false` becomes a `ServerException` with the backend message |

**Headers:**
- `Accept: application/json` is set per request.
- Dio sets `Content-Type: application/json` for map bodies.
- `Authorization: <token_type> <token>` comes from [auth_interceptor.dart](../lib/core/network/interceptors/auth_interceptor.dart). It is added to every non-OTP request and never logged.

**Retry:**
- POSTs are never retried.
- GET gets one retry after a connection-level failure only ([api_client.dart](../lib/core/network/api_client.dart) `_requestWithConnectionRetry`).
- Timeouts are 30 s for connect and 30 s for receive.

### C.3 Models

File: [sos_alert.dart](../lib/features/sos/domain/sos_alert.dart)

- `SosStatus` has only two values, `active` and `resolved`. Any other value is rejected.
- `SosAlert.fromJson` requires `sos_id`, `family_id`, `triggered_by` and `status`.
- Optional fields: `message`, `latitude`/`longitude` (both or neither; numeric strings are accepted and range-checked), `triggered_at`, `resolved_at`.
- `parseSosTime` reads a timestamp without a time zone as UTC.
- `SosAcknowledgement` has `sos_id` and `user_id`.
- `parseSosId` accepts a positive int or a non-empty string.
- There is no model for SOS location points, the SOS trail or SOS tracking status.

### C.4 State management

File: [sos_live_controllers.dart](../lib/features/sos/presentation/providers/sos_live_controllers.dart)

**`SosSendController`** (`sosSendProvider`, autoDispose), [33-92](../lib/features/sos/presentation/providers/sos_live_controllers.dart#L33-L92):
- Only one request can be in flight (`isSending` guard).
- It never retries.
- The session token is reset when the user changes, so a stale result is dropped.
- `_mayHaveBeenSent` ([74-86](../lib/features/sos/presentation/providers/sos_live_controllers.dart#L74-L86)) decides whether the alert counts as "not sent":
  - "Not sent" only for `NetworkException` (connection error), `UnauthorizedException` (401/403), `ValidationException` (422), `ArgumentError` and 4xx `ServerException`.
  - Timeouts, 5xx and unreadable responses count as "may have been sent".
- **`send()` passes only `familyId` and `message`; it never passes coordinates** ([53-56](../lib/features/sos/presentation/providers/sos_live_controllers.dart#L53-L56)).

**`SosAlertController`** (`sosAlertProvider`, autoDispose family keyed by `(familyId, sosId)`), [146-275](../lib/features/sos/presentation/providers/sos_live_controllers.dart#L146-L275):
- Loads the details automatically.
- `acknowledge()`: skipped if the alert is not active or was already acknowledged in this session. A 409 reloads the alert. On success it reloads the details.
- `resolve(note)`: on success it marks the alert resolved locally (`asResolved`), then reloads to get `resolved_at`. A 409 reloads the alert.
- Only one action runs at a time (`busy`).

**`SosDemoController`** (`sosDemoProvider`): local demo records only, per user, at most 20. `SosCategory` (Medical, Accident, Personal safety, Fire, Other) exists **only in the demo**. The API has no category field ([sos_demo_controller.dart:6-24](../lib/features/sos/presentation/providers/sos_demo_controller.dart#L6-L24)).

### C.5 UI

**`SosRouteScreen`** ([sos_live_screen.dart:28-36](../lib/features/sos/presentation/screens/sos_live_screen.dart#L28-L36)) shows `SosLiveScreen` when the flag is on and `SosScreen` (the demo) when it is off.

**`SosLiveScreen`** steps: compose → review → countdown (3 s, cancelable) → sending → sent / failed.
- The user picks exactly one Safe Circle. It is preselected when there is only one.
- The message is optional (500-character counter).
- There is no category.
- There is no audience choice beyond the Safe Circle, because the API alerts every other active member.
- Back is blocked while sending.
- The countdown guards against double-taps ([81-99](../lib/features/sos/presentation/screens/sos_live_screen.dart#L81-L99)).
- "Try Again" goes back to review. It does not resend on its own.
- The sent screen links to "View Alert".

**`SosAlertScreen`** ([sos_alert_screen.dart](../lib/features/sos/presentation/screens/sos_alert_screen.dart)):
- Status banner, details card and pull-to-refresh.
- **Acknowledge** is shown to anyone except the person who raised the alert.
- **Resolve** is shown to the raiser, the owner or an admin ([82-87](../lib/features/sos/presentation/screens/sos_alert_screen.dart#L82-L87)). The server makes the final decision.
- Location is shown as **text coordinates only**, with no map ([161-168](../lib/features/sos/presentation/screens/sos_alert_screen.dart#L161-L168)).
- "Raised by" shows "You" or "A member of this Safe Circle". The name is not resolved.

**`SosScreen`** (demo): category chips, message (200 characters), "All my Safe Circles" or a named circle as audience, countdown, local record only.

**`sos_layout.dart`**: shared step header, details card and bottom-actions widgets.

### C.6 Notifications (FCM)

- **Push type:** `sos` (alias `sos_alert`) → `NotificationType.sosAlert` ([notification_payload.dart:12-16](../lib/features/notifications/domain/notification_payload.dart#L12-L16)).
- **Foreground:** the app shows the push itself on channel `eyye24_sos_alerts_v2`, with a custom sound, the SOS Morse vibration, `Priority.max` and the `alarm` category ([local_notification_presenter.dart](../lib/features/notifications/data/local_notification_presenter.dart), [push_notification_controller.dart:375](../lib/features/notifications/presentation/providers/push_notification_controller.dart#L375)).
- **Background or terminated:** Android shows the push on whatever channel the backend names. The backend currently sets none, so it falls back to `eyye24_general` ([FCM_BACKEND_CONTRACT.md §2.1](FCM_BACKEND_CONTRACT.md)).
- **Tap:** opens Home with `SosAlertScreen` on top, using `data.family_id` and `data.sos_id`. Each must be a positive decimal id of at most 18 digits, otherwise the tap opens Home only. With the flag off, the tap opens Home only. If `data.notification_id` is present, the inbox record is marked read ([notification_tap_router.dart:46-76](../lib/features/notifications/presentation/notification_tap_router.dart#L46-L76), [169-190](../lib/features/notifications/presentation/notification_tap_router.dart#L169-L190)).
- **Notification Center** SOS cards route the same way.

### C.7 Related location infrastructure (reusable for APIs 5–7, not used by SOS today)

| Item | Location | Relevance |
|---|---|---|
| `DeviceLocationService` / `GeolocatorLocationService` | [device_location_service.dart](../lib/features/location/data/device_location_service.dart) | One app-wide position stream with the Android foreground service. Its doc says "Listen once". Stream interval is fixed at 10 s ([line 52](../lib/features/location/data/device_location_service.dart#L52)). `lastKnownPosition()` is available. Timestamps are converted to UTC |
| `LocationTrackingController` | [location_tracking_controller.dart](../lib/features/location/presentation/providers/location_tracking_controller.dart) | Owns the single subscription. Requires consent and server `tracking_enabled`. Stops on logout through `LogoutHooks` |
| `LocationUpdate` | [location_update.dart:62-70](../lib/features/location/domain/location_update.dart#L62-L70) | Serialises `device_id, event_uuid, latitude, longitude, accuracy, speed?, heading?, battery_level?, recorded_at (UTC ISO-8601)`. These are **exactly the fields** of the Postman *Upload SOS location* body |
| `UploadPolicy` | [upload_policy.dart](../lib/features/location/domain/upload_policy.dart) | About 12 s in the foreground, 45 s in the background, 3 min when stationary. Intervals are constructor parameters, so they can be configured in code |
| `LocationQueueStore` / `LocationSyncController` | `location_queue_store.dart`, `location_sync_controller.dart` | Offline queue with stable `event_uuid` for idempotent retry |
| `DeviceInfoChannel.batteryLevel()` | [device_info_channel.dart](../lib/features/location/data/device_info_channel.dart) | Battery level for `battery_level` |
| Google Maps | `google_maps_flutter` in `live_family_map_view.dart` | Available for an SOS trail map; not used by SOS |
| `TrackingMode.emergencyOnly` | [tracking_mode_controller.dart](../lib/features/location/presentation/providers/tracking_mode_controller.dart) | **UI-only mock**, held in memory. Selecting "Emergency Only" starts nothing and is not tied to SOS |

### C.8 Tests

| File | Test cases | What it covers |
|---|---|---|
| `test/features/sos/sos_remote_data_source_test.dart` | 23 | Request shape and validation, response parsing and rejection, error mapping (fake HTTP) |
| `test/features/sos/sos_live_flow_test.dart` | 25 | Live flow with a **fake** `SosRemoteDataSource`: send, countdown, failure states, acknowledge, resolve, 409 |
| `test/features/sos/sos_ui_test.dart` | 12 | Alert-screen UI states |
| `test/features/sos/sos_screen_test.dart` | 6 | Demo flow |
| `test/features/notifications/*` | many | SOS push type, channel, tap routing, Notification Center SOS cards |
| `test/core/config/live_flags_config_test.dart` | — | Flag defaults |

No test touches SOS location tracking, because none exists. `test/live/*` contains no SOS calls.

### C.9 Duplicate, dead or placeholder code

- **Two SOS UIs.** The demo (`SosScreen`, `SosDemoController`, `SosCategory`) and the live flow (`SosLiveScreen`) are deliberate parallels selected by the flag. This is not accidental duplication. Keep the demo out of release builds, or remove it once live is the default.
- **Stale comment** at [sos_live_screen.dart:42-46](../lib/features/sos/presentation/screens/sos_live_screen.dart#L42-L46) and in [FCM_BACKEND_CONTRACT.md §1.7](FCM_BACKEND_CONTRACT.md): "the app has no location source yet". It has one now (commit `e51e728`).
- **Contradictory docs.** FCM_BACKEND_CONTRACT.md §1.7 says the SOS API was "Never sent to the real backend". README line 229 says it was live-verified on 2026-10-24.
- **Stale notes.** [notification_providers.dart:116](../lib/features/notifications/presentation/providers/notification_providers.dart#L116) and [notification_history_remote_data_source.dart:53](../lib/features/notifications/data/notification_history_remote_data_source.dart#L53) still say "SOS is out of scope".
- **No SOS code** in chat, explore or play screens. Home only links to `/sos`.

---

## Section D — Missing Functionality

### D.1 Trigger flow (spec steps 1–10)

| Step | Status | Evidence |
|---|---|---|
| 1. Open SOS | ✅ Implemented | Home card → `/sos` |
| 2. Select emergency category | ❌ Live: none (the API has no field). Demo only | `SosCategory` is demo-only |
| 3. Optional message | ✅ Implemented | 500-character limit, trimmed |
| 4. Select audience | ⚠️ Partial: one Safe Circle; all other active members are alerted. No per-member choice | The API alerts the whole circle |
| 5. Confirm | ✅ Implemented | Review step plus a 3 s cancelable countdown |
| 6. Send trigger request | ⚠️ Partial: **no latitude/longitude sent** | `SosSendController.send` |
| 7. Parse response | ✅ Implemented | Strict validation |
| 8. Store SOS ID for later operations | ❌ **Kept only in an autoDispose provider and a route parameter.** Lost on leaving the screen or restarting the app. Not persisted, not available to a tracking service | `sosSendProvider` is autoDispose |
| 9. Show active SOS state | ⚠️ Only on the sent and alert screens. **No persistent "SOS active" state on Home**, and nothing stops a second trigger while one is active | — |
| 10. Members receive and view | ✅ Push → tap → `SosAlertScreen` (live-verified for the inbox per README; **background push sound not verified**). ❌ No way to find an active SOS after a missed push (no list endpoint) | — |

### D.2 Acknowledge and resolve

- **Implemented:** details, acknowledge, resolve, 409 reload, server-side authorization surfaced as returned.
- **Missing:**
  - No list of who has acknowledged; the backend does not expose one.
  - The "acknowledged" flag is per session only. After a restart, Acknowledge is offered again. This is harmless if the server stays idempotent, as the backend source suggests.
  - The alert does not refresh by itself (no polling or real-time). The owner does not see acknowledgements arrive.
  - The relationship between SOS acknowledge (API 3) and inbox acknowledge (`POST /notifications/{id}/acknowledge`) is undefined, which risks double-counting ([FCM_BACKEND_CONTRACT.md](FCM_BACKEND_CONTRACT.md), around line 257).
  - Resolved alerts can be reopened only from a push or inbox entry. There is no SOS history screen.

### D.3 Emergency location tracking (APIs 5–7): entirely missing

- No endpoints, data-source methods or models (location point, trail, tracking status).
- Nothing starts tracking when an SOS is raised, and nothing stops it on resolve.
- No SOS-specific upload interval or policy.
- No trail map or tracking-status display on `SosAlertScreen`.
- No offline queueing for SOS points. The existing queue serves `/locations/batch` only.
- No handling of GPS off, permission denied or network loss during an SOS.
- No Socket.IO or real-time channel exists in the app (`pubspec.yaml` has no socket package).

### D.4 Platform

- **iOS:** `ios/Runner/Info.plist` has **no `NSLocation*UsageDescription` keys** (0 matches) and no `UIBackgroundModes` location entry. Location permission, and therefore any SOS location, cannot work on iOS as configured.
- **Android:** fine and coarse location, `FOREGROUND_SERVICE` and `FOREGROUND_SERVICE_LOCATION` are declared. `ACCESS_BACKGROUND_LOCATION` is deliberately not requested ([AndroidManifest.xml:14-25](../android/app/src/main/AndroidManifest.xml#L14-L25)). Background tracking depends on a foreground service **started while the app is visible**. An SOS raised from the app satisfies this. An SOS raised any other way (a widget, a hardware button) would not.

---

## Section E — Backend Dependencies (need backend developer confirmation)

### E.1 Contract sources found

| Source | Location | Covers |
|---|---|---|
| `docs/FCM-apis.txt` (APIs 10, 14–16) | repo | Trigger, details, acknowledge and resolve, with **illustrative** responses. Headed "PROPOSED … NOT YET CONFIRMED" |
| `docs/EYYE24_FCM_All_18_APIs_Postman_Collection.json` → "04 - SOS" | repo; identical to the copy in Downloads | The same four requests. **No saved responses** |
| `EYYE24_Location_Tracking_Phases_2_3.postman_collection.json` → requests 14, 15, 16 | **outside the repo** (`~/Downloads`) | Upload SOS location, SOS trail, SOS tracking status. Request only, **no responses**, no error codes |

Postman request bodies:
- **Upload SOS location:** `{device_id, event_uuid, latitude, longitude, accuracy, speed, heading, battery_level, recorded_at}` with `Accept` and `Content-Type: application/json`. The bearer token is set at collection level.
- **SOS trail and SOS tracking status:** GET with no body and no query parameters.

### E.2 Contract comparison (APIs 1–4)

| Aspect | Postman / doc | Flutter | Match |
|---|---|---|---|
| Methods and paths | As in §B | Same | ✅ |
| Headers | `Accept`, `Content-Type`, Bearer | Same | ✅ |
| Trigger body | `message, latitude, longitude` | `message` only | ⚠️ Location omitted |
| Acknowledge body | `{}` | `{}` | ✅ |
| Resolve body | `{resolution_note}` | `{resolution_note?}` | ✅ |
| Success codes | 201 / 200 / 200 / 200 | Any 2xx; body validated | ✅ |
| Error codes | 401 / 403 / 404 / 409 / 422 / 429 / 500 (doc list) | Mapped through `mapDioException`; 409 reloads | ✅ (see F.4 on 401 vs 403) |

### E.3 Questions for the backend

**APIs 5–7 (blocking):**
1. **Upload SOS location.** What is the success code and body? Is `event_uuid` deduplicated (idempotent replay)? Which fields are required? Is `device_id` the registered device id? Is upload allowed after the SOS is resolved (expected 409)? Who may upload: only the person who raised it? Is a batch variant planned for offline points? What is the rate limit?
2. **Get SOS trail.** What is the response shape (array of points? which fields? ordering)? Is it paginated? Is there a `since` or `after` parameter for incremental polling? Who may view it: active family members only? Is the trail still visible after resolve, and for how long (retention)?
3. **Get SOS tracking status.** Which fields (`last_recorded_at`, `is_stale`, `is_tracking`, battery)? How does it relate to `/families/{f}/members/{m}/tracking-status`?
4. What upload interval does the backend expect during an SOS, and what makes a point "stale"?
5. Does SOS tracking require the user's general location-sharing consent (`tracking_enabled`) to be on, or does raising an SOS imply consent? This is also a **product and privacy decision**.

**APIs 1–4 (still open):**

6. Is there an endpoint to **list a family's active SOS alerts**? It is needed after a missed push or a restart.
7. Abuse controls on trigger: rate-limit status and `Retry-After`? Is a second trigger while one is active rejected or allowed?
8. Should details include acknowledgements (who has seen it, and when)?
9. Does SOS acknowledge (API 3) update the inbox record, or the other way round?
10. Will the backend send `android.notification.channel_id: "eyye24_sos_alerts_v2"` and `priority: HIGH` for `type: sos`?
11. What does the push body contain? Does it include the message or location (a lock-screen privacy concern)?
12. Is there a safe way to test (a test family, or a dry-run flag)?
13. Should the API accept an emergency category?

---

## Section F — Security and Reliability Issues

| # | Severity | Issue | Evidence |
|---|---|---|---|
| F.1 | Reliability (P1) | **The SOS id is not persisted.** Once the user leaves the sent or alert screen, the app has no record of their own active SOS. A future tracking service would have nothing to upload against, and Home cannot show "SOS active". | `sosSendProvider` is `autoDispose`; no store |
| F.2 | Data integrity (P1) | **Alerts carry no location**, although the API and data source support it and a location service exists. | [sos_live_controllers.dart:53-56](../lib/features/sos/presentation/providers/sos_live_controllers.dart#L53-L56) |
| F.3 | Duplicate SOS (P2) | Within one attempt the client guards well: countdown, single in-flight request, no auto-retry, and a "may have been sent" warning before Try Again. Nothing prevents raising a **new** SOS while one is active, because the app cannot know about the existing one (see F.1 and E.3 Q6). | — |
| F.4 | Session expiry (P2) | 401 and 403 both map to `UnauthorizedException` ([network_exceptions.dart:36-40](../lib/core/network/network_exceptions.dart#L36-L40)). SOS screens show the backend message but **do not route to sign-in** on 401. An expired session during an emergency shows an error, not a re-login path. | — |
| F.5 | Reliability (P2) | A connection error is reported as "**not sent**". In rare cases (connection reset after the request was written) the server may still have created the alert. Low risk; worth noting. | `_mayHaveBeenSent` |
| F.6 | Privacy (Confirm) | The client enforces family authorization only by hiding buttons. It correctly relies on the server (`403`/`404`). Push ids are treated as hints, and the alert is re-fetched with the user's token. **Server-side checks are not verified by this audit.** They are described only from the backend source in `FCM_BACKEND_CONTRACT.md`. | [notification_tap_router.dart:40-45](../lib/features/notifications/presentation/notification_tap_router.dart#L40-L45) |
| F.7 | Privacy (OK) | Logging is debug-only (`kDebugMode`) and limited to method, URI and status. Bodies, headers and tokens are never logged. SOS URIs contain only family and SOS ids; coordinates are in the body and are not logged. The future trail GET carries no coordinates in the URI. | [logging_interceptor.dart](../lib/core/network/interceptors/logging_interceptor.dart) |
| F.8 | Privacy (OK) | SOS messages are not stored on the device in live mode. Demo records (local only, per user) are rehearsal data. | — |
| F.9 | Logout (OK) | Both SOS controllers rebuild when the user id changes and drop in-flight results for the old session. Location tracking stops through `LogoutHooks` before the token is revoked. A **future SOS tracker must register a logout hook too**. | [sos_live_controllers.dart:37-44](../lib/features/sos/presentation/providers/sos_live_controllers.dart#L37-L44) |
| F.10 | Push privacy (Confirm) | Push title and body are set by the backend. If they include the message or coordinates, these show on the lock screen. Needs confirmation (E.3 Q11). | — |
| F.11 | Reliability (P2) | Background SOS pushes use the general channel (normal sound) until the backend sends `channel_id`. This is a backend change and is **not device-verified**. | FCM_BACKEND_CONTRACT.md §2.1 |
| F.12 | Configuration (P2) | The compile-time flag can be dropped silently by a default rebuild, which turns the live flow back into the demo. The UI labels this clearly (demo notice and debug hint), but a release pipeline must pin the define. | README; `_DemoNotice.debugBuildHint` |
| F.13 | Future conflict risk (P1 design) | `DeviceLocationService.watchPositions` is meant to be listened to **once**, and geolocator on Android runs one foreground service. A separate SOS position stream would conflict with normal tracking. SOS tracking must **share** the existing stream. | [device_location_service.dart:22-28](../lib/features/location/data/device_location_service.dart#L22-L28) |

No P0 defect was found in the existing client SOS code. The P0 items are backend authorization guarantees for the new trail endpoint (Section H).

---

## Section G — Testing Results

All runs on 2026-11-22, Windows, against the clean `main` working tree.

| Check | Command | Result |
|---|---|---|
| Static analysis | `flutter analyze` | **No issues found** (66.8 s) |
| SOS and related suites | `flutter test test/features/sos test/features/notifications test/features/home test/core/config/live_flags_config_test.dart test/features/location` | **+500, all passed** |
| Full suite (live tests excluded) | `flutter test test/core test/features test/support test/widget_test.dart` | **+1248, all passed** |
| Debug APK (default flags; SOS API off) | `flutter build apk --debug` | **Built** `build/app/outputs/flutter-apk/app-debug.apk` (177.2 s). 3 Gradle/Java deprecation warnings, no errors |
| Live API tests | — | **Not run.** `EYYE24_LIVE_*` variables were confirmed unset. `test/live/*` contains no SOS calls |
| Device testing | — | **Not performed** |

**What each type of verification covers:**

| Verification | APIs 1–4 | APIs 5–7 |
|---|---|---|
| Code-reviewed | ✅ | ✅ (confirmed absent) |
| Automated-test-verified (fakes) | ✅ | — |
| Contract-verified | ✅ against illustrative doc and Postman requests; ⚠️ the trigger omits location | ⚠️ Request bodies only; no response contract exists |
| Live-verified | ⚠️ Once, 2026-10-24, per README; not repeated here | ❌ |
| Physical-device-verified | ❌ (background push sound/channel, lock-screen behaviour) | ❌ |

The debug build compiles with the SOS API **off**. A successful build does not show the live SOS flow works.

---

## Section H — Recommended Implementation Plan

Every step keeps `EYYE24_SOS_API` gating and leaves normal location tracking untouched until a step explicitly integrates with it.

### P0: critical security / data integrity (backend confirmation before shipping tracking)

1. **Backend confirms authorization for APIs 5–7.**
   - Only the person who raised the alert, on their registered device, may upload.
   - Only active members of that family may read the trail or status.
   - Uploads are rejected after resolve.
   - A retention policy exists for trail data.
   - A trail is a movement history, so leaking it is a serious privacy failure.
2. **Backend confirms `event_uuid` deduplication**, so client retries cannot duplicate points.

### P1: core SOS functionality

3. **Get the response contracts** for APIs 5–7: a sample 2xx body for each, plus 401, 403, 404, 409, 422 and 429. Add the Phases 2 & 3 collection, or a markdown extract of it, to `docs/` so the contract lives with the code.
4. **Data layer only.** Add `familySosLocations` and `familySosTrackingStatus` to `ApiEndpoints`, and add `uploadSosLocation`, `fetchSosTrail` and `fetchSosTrackingStatus` to `SosRemoteDataSource`.
   - Reuse `LocationUpdate.toJson()` for the upload body.
   - Add strict models (`SosLocationPoint`, `SosTrackingStatus`).
   - Write fake-HTTP tests like `sos_remote_data_source_test.dart`.
   - No UI and no tracking yet.
5. **Attach a location to Trigger SOS.**
   - In `SosSendController.send`, take a recent fix from the existing `DeviceLocationService`: `lastKnownPosition()` or a short bounded wait.
   - Send `latitude` and `longitude` when available.
   - **Never delay or block the trigger** on GPS. Send without location after a short timeout.
   - Do not prompt for permission inside the countdown. Read access only.
   - Fix the stale comment.
6. **Persist the active SOS** (`familyId`, `sosId`, `triggeredAt`) for each user with the existing `UserScopedNotifier` / `LocalStore` pattern.
   - Clear it on a confirmed resolve, a 409 or 404, or logout.
   - Show an "SOS active" banner on Home that opens `SosAlertScreen`.
7. **SOS tracking controller.**
   - Subscribe to the **same** fix stream that `LocationTrackingController` owns. Do not open a second geolocator stream. If normal sharing is off, start the shared stream under SOS rules (after the decision in E.3 Q5).
   - Use its own `UploadPolicy` instance with a configurable interval. A suggested default is every 10–15 s regardless of being stationary; confirm with the backend.
   - Serialise uploads.
   - Retry the same `event_uuid` on network failure, with a small bounded queue.
   - Stop on resolve, a 409 or 403 from upload, or logout (register in `LogoutHooks`).
   - Surface GPS off or permission denied on the SOS screen.
8. **Trail and status UI on `SosAlertScreen`.**
   - A `GoogleMap` polyline from `fetchSosTrail`.
   - A last-updated time and stale state from `fetchSosTrackingStatus`.
   - Periodic refresh only while the screen is visible and the alert is active.
9. **iOS location configuration**, if iOS is a target: add `NSLocationWhenInUseUsageDescription` and decide on background location for SOS.

### P2: reliability and UX

10. Route 401 on SOS screens to re-authentication. Keep a 403 message as it is.
11. Refresh the alert while it is open: poll details and tracking status, or add real-time later.
12. Before a new trigger, warn when a persisted active SOS exists (needs step 6), or use a backend list endpoint (E.3 Q6).
13. Backend sends `channel_id: eyye24_sos_alerts_v2` and HIGH priority for `sos`. Verify on a device (F.11).
14. Resolve the "Raised by" member name from the family member list.
15. Reconcile the docs: FCM_BACKEND_CONTRACT.md §1.7 versus the README live-verification note, the "no location source yet" comments, and the "SOS is out of scope" notes.
16. Pin `--dart-define-from-file=dart_defines/live_sos.json` in any release or profile pipeline that should ship live SOS.

### P3: optional

17. Emergency category, if the backend adds a field.
18. An acknowledgers list, if the backend exposes one.
19. SOS history screen.
20. Socket or real-time updates for the trail.

---

## Section I — Final Verdict

**3. Partially integrated, significant work remaining.**

Evidence:

**Integrated:** 4 of 7 APIs, with complete data → state → UI → routing → push-tap chains.
- `SosRemoteDataSourceImpl` ([sos_remote_data_source.dart](../lib/features/sos/data/sos_remote_data_source.dart))
- `SosSendController` and `SosAlertController` ([sos_live_controllers.dart](../lib/features/sos/presentation/providers/sos_live_controllers.dart))
- `SosLiveScreen` and `SosAlertScreen`
- `resolveNotificationDestination`
- 66 SOS test cases plus notification tests, all passing
- One recorded live run (README)

**Missing:** 3 of 7 APIs, the entire emergency-location-tracking half.
- Zero code references to `/sos/{id}/locations` or `/sos/{id}/tracking-status`.

**Incomplete:**
- The trigger omits location ([sos_live_controllers.dart:53-56](../lib/features/sos/presentation/providers/sos_live_controllers.dart#L53-L56)).
- The active SOS id is not persisted.
- iOS has no location usage keys.
- The whole feature is behind a compile-time flag that is off by default.

---

## 12. Summary

### What already works in the Flutter code (code-reviewed and test-verified)
- Raising an SOS to one chosen Safe Circle with an optional message: review, a 3 s cancelable countdown, one non-retried POST, and honest "not sent" or "may have been sent" results.
- Viewing an alert, Acknowledge (non-raisers) and Resolve (raiser, owner or admin, with an optional note), with 409 handling and refresh.
- SOS pushes on a dedicated foreground channel with sound and vibration. Taps on pushes or Notification Center cards open the alert safely.
- Strict response validation, no token or body logging, and session-scoped state.

### What is missing
- APIs 5–7 entirely: upload, trail and tracking status, plus their models, controller and UI.
- Location on trigger.
- A persisted active SOS and a Home "SOS active" state.
- A trail map.
- Re-authentication on 401.
- iOS location configuration.
- Category (not supported by the API).

### What needs backend confirmation
- Response and error contracts and authorization for APIs 5–7.
- `event_uuid` deduplication, upload after resolve, upload interval and staleness rules.
- Whether SOS tracking needs general sharing consent.
- An active-SOS list endpoint, trigger rate limits, acknowledgement visibility, SOS versus inbox acknowledge, the SOS push `channel_id`, and push body privacy.

### What requires physical-device testing
- Background and terminated SOS push sound, vibration and channel (after the backend change).
- Lock-screen notification content.
- Future SOS tracking continuing with the screen locked or the app in the background (foreground service), under OEM battery savers, and after swipe-away.
- GPS off, permission revoked and network loss mid-SOS.
- Accuracy of the first fix attached at trigger.
- Any iOS behaviour.

### Safest next implementation step
**Step H.3 → H.4.** Get sample responses for APIs 5–7 from the backend developer. Then add **only the data-layer methods and models** for them to `SosRemoteDataSource`, behind the existing `EYYE24_SOS_API` flag and covered by fake-HTTP tests. This touches no UI, no `LocationTrackingController` and no live backend, so working location tracking cannot be affected. Integrating with the shared location stream (H.7) should come only after the data layer and the consent decision (E.3 Q5) are settled.

*Audit complete. No fixes have been started; awaiting review and approval.*
