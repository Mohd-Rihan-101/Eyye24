# SOS API coverage in the EYYE24 app (2026-12-17)

Read-only report. Written on branch `fix/sos-delivery` (no code changes on it; `main` @ `ce79dd9` + the uncommitted generated plugin files, untouched). No API was called, the app was not run, nothing was sent.

**Update 2026-12-17 (F7):** the inbox rows N1–N4 are now **always on in production** (flag logic, `production.json` unchanged), and the inbox handles 401 → Login. SOS records come first with their status from S2 (Get SOS Details). See `SOS_DELIVERY_INVESTIGATION.md` §7.

**Update 2026-12-26 (live SOS location, branch `feature/sos-live-location`):** L14–L16 are now **integrated and used**: the sender's phone uploads (L14) and the SOS Alert screen reads (L15, L16). `GET /sos/active` (S5) is new since 2026-12-24. Rows S5 and L14–L16, §1.4, and the notes marked 2026-12-26 were checked in the app code and in the backend code (`eyye24-Backend` @ `ea58b32`). Everything else is still the 2026-12-17 report, including its line numbers. Card and states: `SOS_SENDER_ACTIVE_ALERT.md` §9.

Labels: **[code]** checked in code · **[docs]** from the project docs · **[assumption]** not proven by this repo.

"Production build" means `APP_ENV=production` via `dart_defines/production.json`, which contains only `APP_ENV=production` and `EYYE24_DEMO=false` **[code]**. Every other flag keeps its default value in that build.

## How the two Postman collections map to the repo

- **Collection A, "04 SOS"** matches `docs/FCM-apis.txt` APIs 10, 14, 15, 16 (Trigger, Details, Acknowledge, Resolve) **[docs]**. "01 Existing Device APIs" matches APIs 1–3, "02 Notification Inbox" APIs 4–7 and 9, "03 Preferences" APIs 8 and 13 **[docs]**.
- **Collection B, items 14/15/16** (Upload SOS location, Get SOS trail, Get SOS tracking status) are called "SOS location APIs 5–7" in the repo docs (`SOS_API_INTEGRATION_AUDIT.md`, `API_INTEGRATION_STATUS.md`). The match is **by name only [assumption]**. Collection B is not in the repo **[docs]**.
- Collection A 05 Special Ring and 06 Safety Check, and Collection B Phase 2 and items 08–13 (geofencing), are not SOS endpoints and are out of scope. One note: Safety Check has a data source behind `EYYE24_SAFETY_CHECK_API` (off) and no UI **[code: `api_endpoints.dart:105-109`]**.

---

## 1. Endpoint table

### 1.1 SOS (Collection A, 04 SOS)

| # | Endpoint | Status in the app | Where | Sends / reads | Production today | Gaps / risks |
|---|---|---|---|---|---|---|
| S1 | `POST /families/{familyId}/sos` (`api_endpoints.dart:115-116`) | **Integrated and used** | Data source `sos_remote_data_source.dart:67-103`; controller `SosSendController.send` `sos_live_controllers.dart:74-117`; screen `SosLiveScreen` `sos_live_screen.dart` (compose → review → 3 s countdown → send); route `/sos` `app_router.dart:283-285`; mode `sos_api_providers.dart:12-44`, `sos_mode.dart` | **Sends:** `message` (optional, ≤500 characters), `latitude` + `longitude` (both or neither) **[code]**; the field names are **[docs]** (FCM-apis.txt API 10). **Reads:** `data.sos_id`, `family_id`, `triggered_by`, `status` (must be `active`), `triggered_at`; optional `message`, `latitude`, `longitude`, `resolved_at` (`sos_alert.dart:73-99`). The create response must have the requested `family_id` and `status=active`, or the send counts as unconfirmed (`sos_remote_data_source.dart:97-101`) **[code]**. The 201 status was **verified live** on 2026-10-24, without location (README, API_INTEGRATION_STATUS:102). The response field list is **[docs]**. Location is **never verified live**. | **Works.** Production is always the live SOS (`resolveSosMode`, `sos_mode.dart`). `EYYE24_SOS_API` only matters in development. | Not retried automatically (by design). Has an idempotency risk after a timeout (the user must confirm Send Again). 401 → `expireSession` (`sos_live_controllers.dart:104`). Error text is fixed app text, never server text (`sos_backend_contract.dart`). Location is sent only if a fix is ready within the ~3 s countdown and no more than 2 min old (`sos_location_reader.dart`). Error bodies and 429 behaviour are undocumented **[docs]**. The contract is still marked PROPOSED **[docs]**. |
| S2 | `GET /families/{familyId}/sos/{sosId}` (`api_endpoints.dart:119-120`) | **Integrated and used** | `sos_remote_data_source.dart:106-119`; `SosAlertController.load` `sos_live_controllers.dart:212-244`; `SosAlertScreen` (`sos_alert_screen.dart`); route `/sos/alerts/:familyId/:sosId` `app_router.dart:286-292` | **Reads:** the same `SosAlert` fields as S1 and must echo the requested `family_id` and `sos_id` **[code]**. 200 **verified live** 2026-10-24 **[docs]**. Fields **[docs]**. | **Works.** Opened from "View Alert" after sending, and from an SOS push tap (`notification_tap_router.dart:64-75`). | 401 → `expireSession` (`:242`). 403/404 get fixed texts. **There is no way to reach it without the push or the sender's own screen**: there is no list of active alerts. The response does not say who acknowledged. Coordinates are shown only if the server returns them; whether it stores them is unknown **[docs]**. |
| S3 | `POST /families/{familyId}/sos/{sosId}/acknowledge` (`api_endpoints.dart:123-124`) | **Integrated and used** | `sos_remote_data_source.dart:122-134`; `SosAlertController.acknowledge` `sos_live_controllers.dart:246-277`; Acknowledge button `sos_alert_screen.dart:87-99` (shown only to non-senders while the alert is active) | **Sends:** `{}`. **Reads:** `data.sos_id`, `data.user_id`, `data.acknowledged == true` (`sos_alert.dart:123-131`) **[code]**. 200 **verified live** 2026-10-24 **[docs]**. Fields **[docs]**. | **Works**, once the alert screen has been opened. | 409 → reload. 401 → session expires. "Acknowledged" is remembered only for this session on this device (`SosAlertState.acknowledged`). Does not update the inbox record **[docs: open question]**. The sender cannot see who acknowledged. |
| S4 | `POST /families/{familyId}/sos/{sosId}/resolve` (`api_endpoints.dart:127-128`) | **Integrated and used** | `sos_remote_data_source.dart:137-162`; `SosAlertController.resolve` `sos_live_controllers.dart:279-312`; button + note dialog `sos_alert_screen.dart:82-106, 195-260` | **Sends:** `resolution_note` (optional, ≤2000 characters). **Reads:** `data.sos_id`, `data.status == resolved` **[code]**. 200 **verified live** 2026-10-24 **[docs]**. | **Works.** | The button is shown only to the sender, the owner or an admin (`sos_alert_screen.dart:82-86`). That is an **app rule**; the server's real rule is unknown **[assumption]**. 409 → reload. No `resolved_at` in the response, so the alert is reloaded. |
| S5 | `GET /sos/active` (added 2026-12-24) | **Integrated and used** | `ActiveSosScreen` / `activeSosListProvider`, opened from Notifications | **Reads:** the active alerts of every circle the caller is an active member of, newest first, at most 50: `sos_id`, `family_id`, `family_name`, `triggered_by`, `triggered_by_name`, `raised_by_me`, `message`, `latitude`, `longitude`, `triggered_at`, `acknowledged_by_me`, `ack_count` **[code]** | **Works.** The way to an alert when the push was missed. Also lists the user's own alerts, so the sender can reach one again after a logout or on another phone. | The Home banner and "Your SOS" still come from the phone, not from this list. |

### 1.2 SOS location (Collection B, Phase 3 items 14/15/16)

| # | Endpoint | Status | Where | Sends / reads | Production | Gaps |
|---|---|---|---|---|---|---|
| L14 | Upload SOS location: `POST /families/{f}/sos/{s}/locations` (`ApiEndpoints.familySosLocations`) | **Integrated and used** (2026-12-26) by the **sender's phone** | `SosLocationRemoteDataSource.uploadPoint`; `SosLocationUploadController` (`sosLocationUploadProvider`), started from `main()` | **Sends:** `device_id`, `event_uuid`, `latitude`, `longitude`, `accuracy`, `recorded_at`. The server also accepts `speed`, `heading` and `battery_level` but does not store them. **Reads:** the envelope only (the server returns `data.sos_location_id`) **[code]** | **Works** where SOS is live. One request per active alert, each with its own `event_uuid`. At most one per 15 s while moving and one per 55 s while still. GPS fixes arrive about every 10 s, so in practice about every 20 s and 60 s. | Server rules **[code]**: active member, else 403; only the member who raised it, else 403; phone registered and active, else 403; alert active, else 409; `recorded_at` at most 2 min ahead and 7 days old, else 422; a repeated `event_uuid` is ignored. No offline queue: a position that can't be sent is dropped and the next one is sent. |
| L15 | Get SOS trail: `GET /families/{f}/sos/{s}/locations?page=` (`familySosLocations`) | **Integrated and used** (2026-12-24) by the **live map** on the SOS Alert screen | `fetchTrailPage`; `SosLiveLocationController`; `SosLiveLocationSection` | **Reads:** Laravel paginator, oldest first, 100 per page: `data.data[]{latitude, longitude, accuracy, recorded_at}`, `data.last_page` **[code]** | **Works.** Only the newest position is used (last row of the last page), and only fetched when L16 reports a newer one. | Members can read it only while the alert is active. After the resolve only the sender can; others get 403. The app draws no trail line. |
| L16 | Get SOS tracking status: `GET /families/{f}/sos/{s}/tracking-status` (`familySosTrackingStatus`) | **Integrated and used** (2026-12-24) by the **live map** on the SOS Alert screen | `fetchTrackingStatus`; `SosLiveLocationController`. Not the **member** `tracking-status` endpoint, which is unrelated. | **Reads:** `data.sos_id` (must echo), `status`, `last_recorded_at`, `is_stale` **[code]** | **Works.** Asked every 20 s while the alert is active and the screen is visible, on return to the app, and on pull to refresh. | `is_stale` is true when nothing was received or the last position is over 2 minutes old. Same access rule as L15. |

The SOS Alert screen shows the same map to the sender, so the sender's phone also calls L15 and L16 while the alert is open. Directions is offered to the other members only.

### 1.3 Delivery prerequisites (decide whether a member receives an SOS)

| # | Endpoint | Status | Where | Sends / reads | Production | Gaps / risks |
|---|---|---|---|---|---|---|
| D1 | `POST /devices/register` (`api_endpoints.dart:135`) | **Integrated and used** | `device_token_remote_data_source.dart` (`register`); `PushNotificationController._syncToken` (`push_notification_controller.dart`, called on sign-in, session restore and token refresh); store `device_registration_store.dart`; status shown in `notification_settings_screen.dart` ("Delivery to this device") | **Sends:** `device_id` (per-installation id), `device_name`, `platform`, `fcm_token`, `app_version` **[docs: Postman + FCM_BACKEND_CONTRACT §1]**. **Reads:** `data.id` (required), `data.device_id` (must echo, if present) **[code]**. **Verified live** once on the emulator (2026-10-19: "This device is registered") **[docs]**. Not verified on a physical phone. | **Works** (no flag). | Skipped when the token is unchanged and cached locally, so the server row is never re-checked. Failure is visible only in Settings → Notifications. Timeouts and 5xx are not retried until the next app start, sign-in or token refresh. 401 → session expires. Several accounts on one phone share the same `device_id`; the backend behaviour for that is unknown **[docs]**. |
| D2 | `DELETE /devices/{id}` (`api_endpoints.dart:141-142`) | **Integrated and used** (logout hook, old-record cleanup) | `device_token_remote_data_source.dart` (`unregister`); `PushNotificationController.unregisterBeforeLogout` | **Sends:** path id = `data.id` from D1. **Reads:** envelope only; 404 = already gone **[code]**. **Not verified live [docs]**. | Runs on logout | Tried once at logout. If it fails, the record stays until that user signs in on this phone again. Then the FCM token is deleted anyway. |
| D3 | `GET /devices` (`api_endpoints.dart:138`) | **Code exists, disabled by flag** `EYYE24_DEVICE_LIST_API` (production: **off**) | `device_list_remote_data_source.dart`; Lost Phone screen | Reads `id, device_id, device_name, platform, app_version, is_active, last_seen_at`. **Verified live** once (emulator, flag on) **[docs]**. | Off | Not part of SOS delivery; listed for completeness. |
| N1 | `GET /notifications?per_page&page&unread_only` (`api_endpoints.dart:194`) | **Code exists, disabled by flag** `EYYE24_NOTIFICATION_INBOX_API` (production: **off**) | `notification_history_remote_data_source.dart:75-109`; `NotificationCenterController.load/loadMore` (`notification_center_controller.dart:149, 224`); `NotificationCenterScreen`; provider `notification_providers.dart` (`_notificationRemoteDataSourceProvider`) | **Sends:** `per_page`, `page`, `unread_only`. **Reads:** `data[]{id, type, title, body, data, read_at, created_at}`, `meta{current_page, per_page, total, last_page}` (`:90-102, 227-233`). The GET was **verified live** with an empty list (2026-10-19) **[docs]**. An SOS record reached a responder's server inbox on 2026-10-24 (README) **[docs]**. The app has never parsed a real record. | **Off.** The production Notification Center shows only pushes received while the app was open, in memory. | The only server-side fallback for a missed SOS push, and it is switched off. No 401 → `expireSession` in the inbox controller (DEVELOPMENT_CONTEXT open issue 4; no `expireSession` in `notification_center_controller.dart`) **[code]**. `describeAuthError` can show server text for 429 and other 4xx **[code: `auth_error_mapper.dart:29-43`]**. |
| N2 | `GET /notifications/unread-count` (`:195`) | Disabled by the same flag (off) | `notification_history_remote_data_source.dart:112-123` | Reads `data.unread_count`. **Verified live** (GET) **[docs]** | Off | — |
| N3 | `PATCH /notifications/{id}/read` (`:202-203`) | Disabled by the same flag (off) | `:126-135`; called from SOS push taps with `data.notification_id` (`notification_tap_router.dart` `_markInboxRecordRead`, `notification_center_controller.dart:344`) | Reads `data.read_at`. **Not verified live [docs]** | Off; does nothing | — |
| N4 | `POST /notifications/read-all` (`:196`) | Disabled by the same flag (off) | `:138-149`; `notification_center_controller.dart:367` | Reads `data.updated_count`. **Not verified live** | Off | — |
| N5 | `POST /notifications/{id}/acknowledge` (`:205-207`) | **Partly integrated**: data source only, **no caller** (also behind the inbox flag) | `notification_history_remote_data_source.dart:173-180` | Reads `data.acknowledged`. **Not verified** | Off and unused | How it relates to S3 (SOS acknowledge) is unknown **[docs]**. |
| P1 | `GET /notifications/preferences` (`:199`) | **Code exists, disabled by flag** `EYYE24_NOTIFICATION_PREFERENCES_API` (production: **off**) | `notification_history_remote_data_source.dart:152-159`; `server_notification_preferences_controller.dart:71`; `notification_settings_screen.dart` | Reads the preference map. GET **verified live** in Postman **[docs]** | Off: SOS / Invitations / Reminders switches are saved on the device only | The SOS switch has **no server key on purpose**; the backend must not let users silence SOS (`app_preferences_controller.dart:25-33`) **[code + docs]**. The local SOS switch suppresses nothing **[code]**. |
| P2 | `PATCH /notifications/preferences` (`:199`) | Disabled by the same flag (off) | `:161-170`; `server_notification_preferences_controller.dart:94` | Sends `{preferences: {key: bool}}` for `family_invitation`, `safety_reminder` only. PATCH **verified in Postman** (not by the app) **[docs]** | Off | Whether the server's preferences can suppress SOS pushes is unknown **[docs]**. |

### 1.4 Rate limits on the backend (2026-12-26)

A plain Laravel `throttle:N,M` shares **one** counter per user across every route that uses it, so other calls could use up the SOS allowance. Three SOS routes therefore have their own counter prefix (`routes/api.php`) **[code]**. They are deployed to production since 2026-12-24 and verified there:

| Prefix | Route | Limit per user |
|---|---|---|
| `sos-create` | S1 `POST /families/{f}/sos` | 10 per minute, across all circles |
| `sos-active` | S5 `GET /sos/active` | 60 per minute |
| `sos-location` | L14 `POST /families/{f}/sos/{s}/locations` | 120 per minute, across all of the user's active alerts |

S2–S4, L15 and L16 have no throttle of their own. On a 429 the upload waits for the server's `retry_after`, or 60 s without one. `tests/Feature/Api/SosThrottleTest.php` covers the counters. The access, validation, duplicate and 409 rules of L14–L16 have **no backend tests**.

### 1.5 Limits of live SOS location (2026-12-26)

- **Android only.** iOS is not ready.
- **The app must keep running.** Swiping it away, a force stop or a reboot stops sharing until the app is opened again. Android also lets the app start location sharing only while it is visible; once started, it goes on in the background.
- **24 hours.** The window counts from when the SOS was **raised**, not from the first position. Opening the alert after it ended starts a new 24 hours.
- **Stored positions are never deleted** by the server: there is no purge job, and deleting the location history clears only normal location, not `sos_locations`.
- **A forgotten SOS never expires.** It stays active, and its positions stay readable to the circle, until someone resolves it.
- **Push still depends on the backend FCM fix** (`ROADMAP.md` §1). Until then a member may only find the SOS by opening the app.

---

## 2. The SOS flow, step by step

| Step | What happens | API | Status |
|---|---|---|---|
| 1. Compose | The sender picks one Safe Circle by id and adds an optional note. Location access is checked without prompting. | `GET /families` (Safe Circle list, family feature) | Integrated **[code]** |
| 2. Countdown | 3 s, can be cancelled. The location lookup starts here. | — (device GPS only) | **[code]** |
| 3. Send | One request, never retried automatically | **S1** `POST /families/{f}/sos` | **Integrated and used** **[code]**, 201 verified live **[docs]** |
| 4. Server notifies members | Recipient selection, FCM send, inbox record | Backend-internal | **Nothing the app can see.** No backend-sent push has ever been confirmed on a device **[docs: FCM_BACKEND_CONTRACT §3]** |
| 5. Receiver gets the push | Push token registered in advance. Foreground: shown locally. Background/killed: shown by Android. | **D1** beforehand; FCM | D1 integrated **[code]**. Delivery **unverified** **[docs]** |
| 5b. Receiver missed the push | Inbox, active-alert list or polling | **N1** (flag **off**); active-alert list: **no API exists** | **No working path in production [code]** |
| 5c. Active SOS list (2026-12-24) | Notifications → Active SOS → the alert | **S5** `GET /sos/active` | **Integrated and used [code]** |
| 6. Open alert | Tap the push → Home → alert screen (killed state included) | **S2** `GET …/sos/{s}` | Integrated **[code]**; tap from a real backend push **unverified** **[docs]** |
| 6b. Mark the inbox record read | On tap, if `data.notification_id` is present | **N3** | Off in production |
| 7. Live SOS location | The sender's phone uploads its position while the SOS is active; members see it on a map (2026-12-26) | **L14** (sender), **L15/L16** (map) | **Integrated and used [code]**. The upload and the member map endpoints were tested on phones by the developer. The sharing card and its Stop / Resume / "Share from this phone" flow were **phone-tested on 2026-12-27 on two phones** (step 3c; what was covered: `SOS_SENDER_ACTIVE_ALERT.md` §9.7) |
| 8. Acknowledge | Receiver taps Acknowledge | **S3** | Integrated **[code]**, 200 verified live **[docs]** |
| 9. Sender sees who acknowledged | — | **No API** (S2 has no acknowledger list) **[docs]** | Not possible |
| 10. Resolve | Sender, owner or admin | **S4** | Integrated **[code]**, 200 verified live **[docs]** |

---

## 3. Push delivery

### 3.1 Token registration **[code]**
Sign-in or a restored session → ask for notification permission (Android 13+ prompt) → `getToken()` → **D1**, unless the same token is already cached for this user → the record id is saved in secure storage. A token refresh → D1 again, and the old record is deleted if the id changed. Logout → **D2**, then the FCM token is deleted. An account switch or expired session → the FCM token is deleted. The token is never logged. Status is shown in Settings → Notifications.

### 3.2 What the app does with an SOS push **[code]**
- `data.type`: `sos` (the backend's value per the docs) or the alias `sos_alert` (`notification_payload.dart:16`).
- Foreground: the message needs a `notification` block, otherwise it is dropped. It is also dropped when `data.recipient_user_id` is present and differs from the signed-in **user** id. Otherwise it is shown on channel `eyye24_sos_alerts_v2` (max importance, SOS sound and vibration) and added to the in-memory Notification Center (`push_notification_controller.dart` `_onForegroundMessage`).
- Background/killed: Android shows it only if there is a `notification` block. The app's background handler shows nothing (`firebase_background_handler.dart`).
- Tap: valid `data.family_id` + `data.sos_id` (positive integer strings) open the alert screen; otherwise Home (`notification_tap_router.dart:56-82`).

### 3.3 What the backend must send for the SOS to be shown

| Payload part | Needed for | Status |
|---|---|---|
| `notification: {title, body}` | **Any display** in background/killed, and in foreground | Required by app code **[code]**; whether the backend sends it is **unverified** |
| `data.type = "sos"` | SOS channel in foreground, SOS tap routing | **[code]**; the backend value `sos` is **[docs]** |
| `data.family_id`, `data.sos_id` (strings) | Opening the alert screen on tap | **[code]**; backend **[docs]**, unverified |
| `data.notification_id` (string) | Marking the inbox record read (flag off) | **[code]**; backend **[docs]** |
| `data.recipient_user_id` (string, the **user** id) | Optional; if present it must equal the receiver's user id, or the foreground message is dropped | **[code]**; the backend's meaning is **unverified** |
| `android.notification.channel_id = "eyye24_sos_alerts_v2"` | SOS sound and importance in background/killed. Without it: General channel, normal sound (still shown) | **[code + docs]**. The docs say the backend did **not** send it **[docs]** |
| `android.priority = "HIGH"` | Timely delivery in Doze **[assumption: FCM behaviour]** | Requested in the docs **[docs]**, unverified |
| All `data` values as strings | FCM requirement | **[docs]** |
| Firebase project `eyye24-48ce8` | Token validity | **[docs]** |

The channel exists only after the app has been opened once. It is created at every launch, before sign-in **[code]**.

---

## 4. Gaps to close, ranked for a real emergency

1. **End-to-end push delivery has never been verified.** No backend-sent push has been confirmed on any device **[docs]**. Everything a receiver gets depends on it.
2. **There is no in-app fallback when a push is missed.** The inbox (N1) is off in production, and there is no active-SOS list API or polling **[code]**. **Update 2026-12-26:** closed. The inbox is on in production, and S5 lists active alerts.
3. **Data-only pushes are invisible** in every app state **[code]**. The payload must be confirmed.
4. **Token registration is not re-confirmed with the server**, and a failure is visible only in Settings **[code]**.
5. ~~**SOS location APIs L14/L15/L16 are not integrated.**~~ **Done 2026-12-26.** Remaining limits are in §1.5.
6. **The trigger location is often missing** because of the ~3 s window **[code]**.
7. **The SOS channel id is missing from backend pushes**, so the SOS sound does not play in background/killed **[docs]**.
8. The sender **cannot see who acknowledged**; there is no API **[docs]**.
9. The inbox controller has **no 401 handling** **[code]**. Only relevant once N1 is turned on.
10. **Resolve permission is an app-side guess** (sender/owner/admin) **[assumption]**.

---

## 5. Questions for the backend developer

1. Collection A "04 SOS": please send real request and response examples for all four, plus 401/403/404/409/422/429 bodies. Are they deployed exactly as `FCM-apis.txt` APIs 10 and 14–16 describe?
2. Collection B items 14/15/16: exact paths (are they `/families/{f}/sos/{s}/locations` and `/tracking-status`?), request bodies, response examples, auth rules (who may upload or read), `event_uuid` dedup, behaviour after resolve, retention. **Answered from the backend code (2026-12-26):** see L14–L16. Retention is still open: nothing is ever deleted.
3. Is the trigger's `latitude`/`longitude` stored and returned by `GET …/sos/{s}`, and is it included in the push? Is omitting both keys accepted?
4. Recipients: every **other active** member? Is permission level `view` included? Are pending, removed and blocked members excluded? Are all devices of a member notified?
5. The exact FCM HTTP v1 message for `type: sos`: `notification` block? `data` keys and string values? Is `recipient_user_id` the user id? `android.priority`? `android.notification.channel_id`?
6. Which Firebase project and service account are used to send? Is a queue worker running in production? Are FCM responses logged per device (`notification_deliveries`)? Are rows deactivated after `UNREGISTERED`?
7. `POST /devices/register`: is the same `device_id` from a different user moved, duplicated or rejected? Is the same user + same token an upsert? Does `/auth/logout` deactivate devices?
8. Is an inbox record created for every SOS recipient today, and is `GET /notifications` ready to be turned on in production? Do server preferences ever suppress SOS?
9. Is there, or will there be, an endpoint listing a family's **active** SOS alerts? **Answered:** yes, `GET /sos/active` (S5).
10. Does S3 (SOS acknowledge) also mark the inbox record or N5? Can the sender get the list of who acknowledged?
11. Who may resolve on the server: sender, owner, admin, anyone?
12. Is there a test mode or test family, so SOS testing doesn't alert real people?
