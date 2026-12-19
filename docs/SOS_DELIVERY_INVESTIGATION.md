# SOS delivery investigation: Phone A → Phone B (2026-12-17)

Branch `fix/sos-delivery` (from `main` @ `ce79dd9`). Phase 1, read-only: no code changed, no production API called, no SOS or notification sent.

Labels: **[code]** = checked in code (file named) · **[docs]** = from the project docs · **[assumption]** = platform knowledge or inference, not proven by this repo.

## 0. The test being explained

- Phone A (sender) raised an SOS in circle "my family". The server answered with a valid 2xx and an `active` alert, so A showed "SOS alert sent" and later the alert, raised by "You".
- Phone B (receiver, account "Rihan") is an **active** member of that same circle, permission level **View**, not pending. B got nothing. B's Notifications screen is empty. Whether B's app was in the foreground, in the background or killed at the time is unknown.
- A's result screen said: location "Not included. Your phone could not provide it in time."

"SOS alert sent" proves only that the server created the alert. The app never learns whether any push was sent or delivered **[code]** (`sos_live_screen.dart` `_buildSent`: "Delivery to their phones is not guaranteed").

---

## 1. Receiver side (Phone B)

### 1.1 FCM token lifecycle **[code]** (`push_notification_controller.dart`)

| Event | What the app does |
|---|---|
| App start | `main()` calls `PushNotificationController.start()` before the first frame. It is not awaited and never blocks startup. |
| Sign-in, or a session restored at app start | `_onSignedIn`: asks for notification permission, then `_syncToken`: `getToken()`, then `POST /devices/register` with `{device_id (installation id), device_name "Android device", platform, fcm_token, app_version}`. |
| Same token already registered for this user | **No call.** The app compares the token with the copy saved in secure storage (`eyye24_push_device_<userId>`, `DeviceRegistrationStore`) and skips the request if they match. It never asks the server whether that record still exists or is still active. |
| FCM token refresh | `onTokenRefresh` → register the new token; if the server returns a different record id, `DELETE /devices/{old id}`. |
| Register fails | Timeouts and 5xx are **not** retried (not idempotent). An unreachable server and 429 get up to 3 attempts (`RetryPolicy`). After that: state `failed`, error logged (no token in the log). It is tried again on the next app start, sign-in or token refresh. A 401 ends the session. |
| Permission denied | The token is registered anyway (comment: delivery resumes if the user enables notifications later). |
| Logout | Logout hook `DELETE /devices/{id}` (once, while the bearer token is still valid), then `deleteToken()`, so the next user gets a fresh token. |
| Session expired / account switch without logout | `deleteToken()`. The old user's server record can't be deleted without that user's token. It is deleted the next time that user signs in on this phone. |
| Reinstall / clear data | Secure storage is gone, so there is a new installation id, a new FCM token, no saved record, and a fresh register at sign-in. |

Where success is shown: **Settings → Notifications → "Delivery to this device"** (`notification_settings_screen.dart`): "This device is registered" / "Could not register this device — it will retry" / "Not set up yet". It is the only place in the app that shows it. Nothing on Home or in the SOS flow warns when registration failed. **[code]**

Locally stored proof of success: the per-user record `{device_id, token}` in secure storage. It is written only after a parsed 2xx with `data.id`. **[code]**

Could B's token be missing, stale or on the wrong user?
- **Missing**: yes, if register failed. B would see "Could not register…" in Settings. **[code]**
- **Stale on the server**: possible. Because of the "already registered, skip" rule, the app never re-sends a token that it believes is registered. If the backend deactivated or deleted that row (an FCM error clean-up, logout handling, or another account on the same phone re-registering the **same installation id**), the app will not notice and will not re-register until the token changes. **[code]** for the app side, **[assumption]** that the backend does any of these.
- **Wrong user**: the app deletes the FCM token on every sign-out and on every account switch it sees, so a new account normally gets a new token. Exception: if `deleteToken()` failed (for example offline), it is logged and the same token is reused for the next account. **[code]** Phone B had other accounts before. Every account on one installation sends the **same `device_id`**. How the backend treats one `device_id` across users (moves the row, adds a row, rejects with 422) is unknown (FCM_BACKEND_CONTRACT.md §1 "Still to confirm"). **[docs]**

### 1.2 Android notification permission (POST_NOTIFICATIONS) **[code]**

- Declared in the manifest. Requested through `FirebaseMessaging.requestPermission()` at **sign-in or session restore**, not on the first launch before sign-in.
- If it is denied, the app only records the state. The only visible sign is Settings → Notifications ("System permission: Not allowed", plus a warning card). Nothing appears on Home, Safe Circle or SOS.
- The status is read only at sign-in or app start. Returning from system settings does not refresh it.
- On Android 13+, after two denials the system stops showing the prompt **[assumption: platform behaviour]**. The app has no "Open settings" button for notifications.

### 1.3 Notification channels **[code]**

- `eyye24_general` (Importance.high) and `eyye24_sos_alerts_v2` (Importance.max, custom sound, SOS vibration) are created in `LocalNotificationPresenter.initialize()`, called from `start()` at **every app launch, before sign-in**. After the app has been opened once, both exist.
- Manifest default for OS-displayed pushes: `eyye24_general`. An SOS push without `android.notification.channel_id` is shown on **General** with the normal sound **[code + docs]**. It is still shown, so a missing channel id alone does **not** explain "nothing arrived".
- Before the first app launch after install, neither channel exists, and FCM falls back to its own "Miscellaneous" channel **[assumption: FCM SDK behaviour]**. B had logged in, so the app had been opened. This does not apply.
- If the user turned a channel off in system settings, that channel's notifications are silently dropped. The app never checks this. **[code]**

### 1.4 Message handling **[code]**

| App state | Message with a `notification` block | Data-only message |
|---|---|---|
| Foreground | `_onForegroundMessage` → added to the in-memory Notification Center and shown locally on the SOS channel when `data.type` is `sos`/`sos_alert`. **Dropped** if no user is signed in yet, or if `data.recipient_user_id` ≠ the signed-in user id. | **Dropped**: `if (!message.hasNotification) return;` |
| Background | Shown by Android itself (channel from the payload, else `eyye24_general`). | **Nothing shown.** The background handler only logs the type. |
| Killed | Same as background, provided the OS still delivers to the app. | Nothing shown. |

Tap handling: foreground local taps → `onDidReceiveNotificationResponse`, background → `onMessageOpenedApp`, killed → `getInitialMessage()` / `getLaunchPayload()`. `NotificationTapRouter` waits for an authenticated, onboarded session, then opens Home → `/sos/alerts/{family_id}/{sos_id}` when both ids are valid. Otherwise it opens Home only. **[code]**

**So: if the backend sends SOS as data-only, Phone B shows nothing in any state.** **[code]**

### 1.5 Every way a member can discover an active SOS today **[code]**

1. **The push**, and only the push.
2. The Notification Center lists pushes that arrived **while the app was in the foreground** in this run of the app (in memory only). That is the text B saw.
3. There is **no** active-SOS list, no polling, no Home or Safe Circle banner, and no `GET` that lists a family's alerts. The app has no such endpoint (`ApiEndpoints` has trigger/details/ack/resolve only), and the docs list it as missing (SOS_AUDIT_V2 §8.7).
4. The server notification inbox (`GET /notifications`) is implemented but behind `EYYE24_NOTIFICATION_INBOX_API`, which is **off in production** (`dart_defines/production.json`). README (2026-10-24) records that an SOS **did** reach the responder's server inbox in that test. **[docs]**
5. The local "SOS alerts" switch in Settings is saved on the device and does **not** suppress anything. Nothing reads it outside Settings. **[code]**

**Conclusion: in the production build, receiving an SOS depends 100% on the push reaching the phone.**

### 1.6 Pending members and permission level **[code]**

- The app sends only `familyId` (+ message, location). It never chooses recipients. The server does.
- The app has **no rule** linking permission level (View / Admin / Emergency Only) to receiving SOS. The only SOS-related text is "Every other member of the circle you choose is alerted." Whether the backend filters by permission level or status is unknown → backend questions.
- Your evidence rules out "pending" and "wrong circle" for B.

### 1.7 First launch on B **[code]**

Channels: created at the first launch, before sign-in. Permission prompt: at the first **sign-in** (or the first launch with a saved session), not before. Token registration: right after the prompt, at sign-in.

---

## 2. Sender side (Phone A)

### 2.1 Circle and fields **[code]** (`sos_live_screen.dart`, `sos_remote_data_source.dart`)

- There is no "All my circles". The user picks **one** circle by its id (radio list showing name, type, member count, role). With exactly one circle it is preselected. The Review step shows the circle name.
- `POST /families/{familyId}/sos` with `{message?}` and `latitude` + `longitude` only when a usable fix exists. Nothing else: no recipient list, no category.
- The response is accepted only if `data.family_id` equals the requested id and `status == "active"`, so the alert A saw is for the circle A picked. You confirmed it is the "my family" circle that B is in.

### 2.2 Why there was no location **[code]** (`sos_location_reader.dart`, `sos_live_controllers.dart`)

1. **The window is about 3 s, not 5 s.** `prepareLocation()` starts when the **countdown** starts, and `send()` calls `take()` when the countdown ends (3 × 1 s). `take()` closes the attempt, so the 5-second `getCurrentPosition` limit never matters. `checkAccess()` runs first and uses part of that time. A cold high-accuracy GPS fix, especially indoors, often takes longer than 3 s **[assumption: typical GPS behaviour]**.
2. **The cached fix is used only if it is 2 minutes old or less** (`maxFixAge`). If nothing on the phone had used location in the last 2 minutes, the cached fix is rejected. **[code]**
3. **One message covers every reason.** "Your phone could not provide it in time" is shown whenever no location was sent: permission denied, GPS off, no fix, a fix that was too old, or a mock location. So the text does not prove that timing was the cause. (On the compose screen, a denied permission or GPS-off state shows its own notice. Did A show one?) **[code]**
4. Release builds refuse mock locations (`allowMockLocationsProvider = kDebugMode`). Irrelevant unless A used a mock-location app. **[code]**
5. Accuracy `LocationAccuracy.high`, one-shot, permission "While in use" is enough. "Approximate only" still returns a fix. **[code]**
6. Side issue for any warm-up design: a fix's age is checked when it **arrives**, not again at `take()`. That is fine for 3 s, but not for a warm-up that starts minutes earlier. **[code]**

Warming up earlier (when the compose screen opens) would give the fix the time the user spends choosing a circle, writing the note and reviewing, which is usually well over 3 s. The send would still never wait.

---

## 3. Ranked likely root causes

### Phone B received nothing

| # | Cause | Evidence | Status |
|---|---|---|---|
| 1 | **The backend did not send a push for this SOS, or FCM rejected it.** For example: the push job was not created or not processed (queue worker), FCM credentials or project mismatch, recipient query excluded B. | The docs say **no backend-sent push has ever been received on any device** ("Backend sends pushes: Not started", "FCM delivery from backend events: Unverified", FCM_BACKEND_CONTRACT §3). The only device tests used hand-sent FCM HTTP v1. The app has no visibility into this. | [docs]; cause **unproven** |
| 2 | **B has no active, correct token row on the server for user Rihan.** Register failed, or the row was deactivated, moved or left on another account (several accounts used the same phone and installation id), and the app's "already registered, skip" rule never re-sends it. | App logic as in §1.1. Check B: Settings → Notifications → "Delivery to this device". | [code] for the app logic; server state unknown |
| 3 | **The SOS push is data-only** (no `notification` block). | The app shows nothing for data-only messages in any state (§1.4). | [code] for the app; payload unknown |
| 4 | **B cannot display notifications**: permission denied, a channel turned off, or an OEM "killed / battery-restricted" state where swiping the app away stops FCM delivery. | Permission state is shown only in Settings. Channels are never checked. OEM behaviour: [assumption]. | [code] + [assumption] |
| 5 | **The foreground message was dropped by the recipient filter**: `data.recipient_user_id` is not B's **user** id (for example a membership id). | `_onForegroundMessage` drops a mismatch. Only matters if B was in the foreground. | [code]; payload unknown |
| 6 | **The backend excludes permission level "View"** from SOS pushes. | The app has no such rule. Backend unknown. | backend question |
| — | Pending invitation / wrong circle | Ruled out by your evidence. | — |

### Location missing on A

| # | Cause | Status |
|---|---|---|
| 1 | No fix in the effective ~3 s window and no cached fix ≤ 2 min old. | [code] for the window; the actual GPS state is [assumption] |
| 2 | Permission or GPS was off. The same text is shown in that case. | [code]; ask what A's compose screen showed |

---

## 4. App-side fix proposal (Phase 2, only what you approve)

**F1. Token registration robustness** (`push_notification_controller.dart`).
- (a) Re-register even when the cached token matches, at most once per 24 h per user, on app start or resume. This needs the backend to confirm that the same `device_id` + token for the same user is an **upsert** (same row, no duplicate pushes). Until confirmed, I'd keep it off or ask first.
- (b) Add "Register again" to Settings → Notifications (forces one register, never auto-repeated).
- (c) Remember the time of the last successful registration (no token) so the status can show it.

**F2. Honest permission and delivery warning.** A small notification-owned card: "Notifications are off: you will not receive SOS alerts from your Safe Circle", with "Open settings". Triggers: permission denied, the SOS channel blocked, or registration `failed`. Re-checked on app resume. **Placement needs your OK:** putting it on Home touches `home_screen.dart` (outside the stated scope). Otherwise it goes only in Settings → Notifications.

**F3. Data-only SOS fallback.** If a `type: sos` message arrives without a `notification` block, show it locally on the SOS channel with fixed app text ("Emergency alert from your Safe Circle. Tap to open."). Foreground: in the controller. Background/killed: in `firebaseMessagingBackgroundHandler`, which would initialise `flutter_local_notifications` in that isolate. Never uses data values as display text, and dedupes by message id. This only helps if the backend actually sends data-only, and it does no harm if it doesn't.

**F4. Foreground SOS while signed in but not yet ready.** Keep the `recipient_user_id` safety filter. For an SOS that arrives before the user id is known, hold it until the session resolves instead of dropping it. Small.

**F5. Location.**
- (a) Start the location attempt when the SOS **compose** screen opens. Keep it running (with `currentPosition` and a longer limit, for example 20 s, renewed while the screen stays open) and take the best fix at send time. The send never waits.
- (b) Check the fix's age again at `take()`.
- (c) Replace "could not provide it in time" with the real reason: permission off / location off / no fix yet.
- Optional: a fast coarse (`LocationAccuracy.medium`) request in parallel. Same rules: never prompt during the countdown, never delay the send.

**F6. Diagnostic: "Notification status"** (your extra check 4). Labelled, available in release, in Settings → Notifications, read-only, **never shows the token**:
- system permission (re-read on open and resume)
- app notifications enabled (`areNotificationsEnabled`)
- the SOS channel exists and is not blocked (importance)
- token present yes/no
- registered with the server: yes/no/failed, plus the time of the last successful registration on this device
- signed-in user id (number only)

Plus "Show a test SOS notification" — a **local** notification on the SOS channel (no server, no FCM) to check the sound, heads-up display and tapping on that phone.

**F7. Server inbox as a non-push fallback** (optional, needs your decision). Turning on `EYYE24_NOTIFICATION_INBOX_API` in production would show server records, which exist for SOS (README 2026-10-24). Its mark-read and read-all calls are unverified, so I'd propose it only after the backend confirms SOS inbox records today.

Not proposed: an active-SOS list or polling. That needs a backend endpoint that does not exist.

You can check now, with the current build, no new code: on Phone B open **Settings → Notifications** and read "System permission" and "Delivery to this device". Also check Android **App info → Notifications** for EYYE24: app allowed, and the "SOS alerts" and "General" categories on.

---

## 5. Questions / evidence needed from the backend developer

For **this SOS** (A's test on 2026-12-17; sender = A's account, circle "my family"; please look up the `sos_id` by sender, circle and time):

1. Was a push job / `notification_deliveries` row created for this SOS? Was it processed (is the queue worker running in production), and when?
2. Which **user ids** were targeted? Was Rihan's user id among them? Is the sender excluded?
3. Recipient rules: are members with permission **`view`** excluded? Are only `admin` / `emergency_only` notified? Are pending, removed and blocked members excluded?
4. For Rihan's user: which `user_devices` rows existed at that time (id, `device_id` prefix, platform, `is_active`, created/updated time, **never the token**)? Was any row active with a token?
5. The **FCM HTTP v1 response** for each of Rihan's tokens: success (message name), `UNREGISTERED`/`NotRegistered`, `INVALID_ARGUMENT`/`InvalidRegistration`, `SENDER_ID_MISMATCH`, or auth error. Does the backend deactivate or delete a row after an error?
6. The **exact payload** sent: is there a `notification` block (title/body)? `data` keys (`type`, `family_id`, `sos_id`, `notification_id`, `recipient_user_id`) and whether every value is a string? Is `recipient_user_id` the **user** id (not the membership id)? `android.priority`? `android.notification.channel_id` (should be `eyye24_sos_alerts_v2`)?
7. Which Firebase project and service account the backend sends with. It must be `eyye24-48ce8`, the app's project.
8. `POST /devices/register` with the **same `device_id`** from a different user: is the row moved, duplicated, or rejected? With the same user and token again: is it an upsert to the same row? Does `/auth/logout` deactivate rows?
9. Was an inbox record (`GET /notifications`) created for Rihan for this SOS?
10. Has the backend **ever** delivered any push (invitation, SOS) to a real device? The app's records say no.

---

## 6. What was not done

No code was changed and no test was run in Phase 1. Nothing was sent to the production API. Device state on A and B (permission, channels, registration, battery restrictions) is unknown until you check it on the phones.

---

## 7. F7: server inbox as the SOS fallback (implemented 2026-12-17, not committed)

Backend evidence given by the developer (verified live with Phone B's account): `GET /notifications` returns SOS records `{id, user_id, type:"sos", title, body, data:{type, sos_id, family_id, notification_id}, read_at, acknowledged_at, created_at, updated_at}` + `meta`; `GET /notifications/unread-count` returns `{data:{unread_count}}`; an inbox record is created for every member on every SOS, including "View".

### What changed **[code]**

| Area | Change |
|---|---|
| Flag logic | `resolveNotificationInboxEnabled` (`app_config.dart`): production builds **always** use the inbox; development still needs `EYYE24_NOTIFICATION_INBOX_API`. `notificationInboxApiEnabledProvider` uses it. **`dart_defines/production.json` is unchanged.** The preferences flag stays off; the inbox acknowledge API still has no caller. |
| SOS status | New `InboxSosStatusController` (`inbox_sos_status_controller.dart`): checks the alert behind each inbox SOS record with the existing `GET /families/{f}/sos/{s}`. At most the 5 newest SOS records, one request at a time, each alert at most once per 60 s, resolved alerts never again. Runs only when the inbox list changes or on pull-to-refresh. 401 → Login; 403/404/offline → "Status unavailable" (never shown as active). Read only. |
| Notifications screen | SOS records under **Emergency alerts** at the top, then **Other notifications** (no headings when there is no SOS). Each SOS shows Active / Resolved / Checking status… / Status unavailable; a resolved SOS loses the red URGENT styling. Tap → marks that record read (user tap) and opens the existing alert screen `/sos/alerts/{family_id}/{sos_id}`; acknowledge stays a button on that screen. |
| Refresh | App open (first Home build), resume (existing, ≥30 s apart), pull-to-refresh (also re-checks SOS status), and every **45 s while the Notifications screen is open and the app is in the foreground** (still ≥30 s after any load). |
| Home bell | Existing unread badge. If an **unread** SOS is confirmed **active** by the server: bell icon and badge in the emergency colour, label "…including an active emergency alert", never a zero badge. (Home banner added later: see §8.) |
| 401 | Inbox load, load more, mark read, mark all read and push-tap mark read now end the session (→ Login). |

### Known issues
- Many old test SOS alerts are still `active` on the server, so they show as **Active** and can light the bell until they are resolved. The app does not guess an age cut-off.
- Mark read (`PATCH /notifications/{id}/read`) and read-all have not been verified live; they run only on a user tap.
- Inbox error text still uses `describeAuthError`, which can show the server's message for 429/4xx.
- A status changed elsewhere (e.g. resolved on the alert screen) appears in the list after at most 60 s or on pull-to-refresh.

### Added backend questions
11. **Rate limits** on `GET /notifications`, `/notifications/unread-count` and `GET /families/{f}/sos/{s}`: what limit, which status (429?), `Retry-After`? The app polls the inbox at most every 30–45 s and checks ≤5 alerts per refresh.
12. Can old test SOS alerts be resolved or deleted so they stop showing as active?
13. Confirm `PATCH /notifications/{id}/read` and `POST /notifications/read-all` response shapes.

---

## 8. F1–F6 and the Home banners (implemented 2026-12-18, not committed)

| Fix | Status | What was built **[code]** |
|---|---|---|
| F1 | Built (b, c) · **(a) not built** | Settings › Notifications › **Register again** forces one `POST /devices/register`, even when the token is cached. It runs only on a tap. If the server returns a new device id, the old row is unregistered. The time of the last successful registration is stored per user on the phone (`registered_at`, never the token) and shown as "Last registered with the server". The automatic daily re-register (a) waits for backend Q8 (is a repeat register an upsert?). |
| F2 | Built | Home banner **"You may miss SOS alerts"** appears when permission is denied, EYYE24 notifications are off, the SOS channel is blocked, or registration failed. A tap opens Settings › Notifications. It is re-checked on app resume and when Settings › Notifications opens, and it never prompts. |
| F3 | Built | A `type: sos` message with **no** notification block is shown locally on the SOS channel with fixed text ("Emergency alert" / "A Safe Circle member needs help. Tap to open."), in the foreground (controller) and in the background or killed state (background handler). Data values are never used as text. Foreground handling keeps the recipient check and the dedupe by message id. |
| F4 | Built | A foreground SOS that arrives while the session is still being restored is held (at most 5) and shown once the user is known, after the same recipient check. It is dropped if the session ends signed out. |
| F5 | Built | The location search starts when the SOS screen opens, and the countdown reuses it instead of restarting. Up to 4 position requests (5 s each), one at a time, stopping at a usable fix. The fix's age (≤ 2 min) is re-checked at send. The send never waits. The sent screen now gives the reason: permission off, location off on the phone, or no fix in time. |
| F6 | Built | Settings › Notifications shows: Android notifications for EYYE24, SOS alert sound (channel), Notification token (Present / Missing, **never the value**), Last registered with the server, plus **Show a test SOS notification** (local only, SOS channel, "Nobody was alerted") and **Open app settings** when there is a problem. These are re-read on open and resume. |
| Home SOS banner | Built | A red **"Active emergency alert"** banner sits under the Home header. It is shown only when an **unread** inbox SOS is confirmed **active** by `GET /families/{f}/sos/{s}`, which is the same check as the bell. It disappears once resolved or read. A tap marks that record read and opens `/sos/alerts/{f}/{s}`. It never acknowledges, and it is an inline widget that never blocks Home. `home_screen.dart` changed only to place `HomeAlertBanners`. |

### Known issues (added)
- The background or killed fallback (F3) cannot check `recipient_user_id`, because no session is available in that isolate. It shows only fixed text, never data.
- A banner tap marks that inbox record read, because the tap is the user's action. That matches tapping the item in Notifications.
- Old active test SOS alerts also light the Home banner until they are resolved (see Q12).

### Added backend questions
12 (expanded). **Old active test SOS:** should they be resolved now by the backend (or by the sender in the app), and does the backend **auto-expire** an active SOS after some time? If so, after how long, and what status does it get? The app does not guess an age cut-off.
14. **Rate limits**, confirmed per endpoint: `GET /notifications`, `GET /notifications/unread-count`, `GET /families/{f}/sos/{s}` and `POST /devices/register` (now also sent by "Register again"). For each: the limit, the status code when exceeded (429?), and whether `Retry-After` is sent. App behaviour: the inbox refreshes every ≥30 s, at most every 45 s while Notifications is open, with ≤5 SOS detail checks per refresh, each alert at most once per 60 s.
