# Push notifications — backend contract (needs confirmation)

Audience: the EYYE24 Laravel backend developer.

The Flutter app receives Firebase Cloud Messaging (FCM) pushes and
registers each installation's FCM token with the backend
(`POST /devices/register`, section 1). Section 1.1 covers the device list
(`GET /devices`); the remaining sections cover the proposed notification,
SOS and safety-check APIs.

- Base URL: `https://eyye24.com/api/v1`
- Firebase project: `eyye24-48ce8`
- Android package: `com.eyye24.app`

## 1. Device registration — implemented and wired (2026-10-19)

Contract used (EYYE24_FCM_All_18_APIs_Postman_Collection.json + response
fields confirmed by the team):

```
POST   /devices/register   {device_id, device_name, platform, fcm_token, app_version}
       -> data.id         (database id, user_devices.id — used for DELETE)
          data.device_id  (echo of the installation id the app sent)
DELETE /devices/{id}       id = data.id, NOT the installation id
GET    /devices            Lost Phone device list only, see 1.1 (never used
                           by registration or logout)
```

The app sends `device_id` = a random per-installation id
(`eyye24-android-<32 hex>`, kept in secure storage), `device_name` =
`Android device`, `platform` = `android`, `app_version` = build-time
`APP_VERSION` (default `1.0.0`). Registration runs after sign-in, session
restore and FCM token refresh; logout deletes `data.id` before
`POST /auth/logout`.

Verified 2026-10-19 on the Android **emulator** with the developer's own
account: on session restore the app called `POST /devices/register` against
https://eyye24.com and Settings showed "This device is registered" (the
response parsed and contained `data.id`). Not yet verified: logout delete
against the real backend, a physical phone, backend-sent pushes.

The questions below about the response shape are answered except where
noted in "Still to confirm".

### Still to confirm (device API)

- The exact response JSON of `POST /devices/register` (the app relies on
  `data.id`; `data.device_id`, if present, must equal the installation id).
- Same installation id re-registered by **another** user: is the row moved
  to the new user (expected), and does it keep the same `data.id`?
- `DELETE /devices/{id}` for a row owned by another user must be refused
  (`403`/`404`) — the app relies on the server for this.
- Does `POST /auth/logout` deactivate the device rows of the revoked token?
- Allowed `platform` values besides `android`; max lengths of `device_id`
  (the app sends 47 chars) and `device_name`.

### Please send one real request + response for each (Postman is fine)

1. `POST /devices/register`
   - Exact body field names (`token`? `fcm_token`?), required/optional.
   - `platform` values (`android` / `ios`?). Other fields (`device_name`,
     `app_version`)?
   - Success status (`200`/`201`) and body. **Where is the device id**
     (`data.id`? `data.device_id`?), and is it an integer?
   - Same token sent again by the same user: same record and id (upsert),
     or a new one?
   - Same token already stored for **another** user: is it moved to the
     authenticated user? (It must not stay on the previous user.)
2. `GET /devices` — response shape; only the authenticated user's devices?
   Does it include the token (masked)? The app only needs this if the
   register response does not return the id.
3. `DELETE /devices/{device_id}` — success status/body; response for an id
   that belongs to another user (must be `403`/`404`, never deleted); for an
   id already deleted (the app treats `404` as done).
4. Does `POST /auth/logout` delete the device rows tied to the revoked
   access token? (Safety net when the app's delete failed, e.g. offline.)

### 1.1 Device list (`GET /devices`) — Lost Phone, disabled

None of the three API documents gives a response for this route (the
Postman "List My Devices" request has no description or saved response).
The schema below is from one successful Postman response shared by the
team (2026-10-20); ids and timestamps there were examples:

```
GET /devices   (Bearer)  -> 200
{
  "success": true,
  "data": [
    {
      "id": <int>,                 user_devices.id (the DELETE id)
      "device_id": "<string>",     installation id sent at register
      "device_name": "<string>",
      "platform": "android" | "ios",
      "app_version": "<string>",
      "is_active": <bool>,
      "last_seen_at": "<ISO 8601 UTC>"
    }
  ]
}
```

Implemented 2026-10-24 as `DeviceListRemoteDataSource` /
`RegisteredDevice`, shown on the **Lost Phone** screen only, behind
`--dart-define=EYYE24_DEVICE_LIST_API=true` (**off by default**; with it off
Lost Phone keeps its sample preview). Special Ring is unchanged and still
uses sample devices. Unit- and widget-tested against fake HTTP, and
verified live once (below).

Live verification (2026-10-24, Android emulator, debug build run with
`--dart-define=EYYE24_DEVICE_LIST_API=true`, the developer's own signed-in
account):
- Opening Lost Phone made the authenticated `GET /devices` against
  https://eyye24.com and it succeeded: the response parsed and the app
  displayed two registered devices.
- The only action taken was opening the Lost Phone tile from Home. Ring
  Phone and Track Location were not tapped.
- The response contained two registered Android devices. The app rendered
  both with name, platform, app version (`1.0.0`), status **Active**
  (`is_active`) and a readable last-seen date/time, and labelled one
  "This device" (matched by installation id against `device_id`).
- Ring Phone and Track Location stayed disabled, with the "not available
  yet" notice shown.
- No write request was intentionally triggered during the manual
  verification (no SOS, ring or other action). Individual network requests
  were not visible in the captured Flutter logs, so the absence of all
  write requests (e.g. anything the app sends on its own at start-up) was
  not independently verified.

Observations from that run — open questions, not confirmed backend
defects:
1. **Older registration still listed as active.** One of the two devices
   is not this installation; it is probably an earlier install or a
   cleared-data run of the app on the same emulator, which gets a new
   installation id. It is still `is_active: true`. Should the backend
   deactivate older rows (e.g. same user, same physical device), or is
   this expected until that installation logs out?
2. **`last_seen_at` looked stale.** "This device" showed a last-seen time
   of 21 Oct, although the app had just been started on 24 Oct. The app
   only calls `POST /devices/register` when the FCM token is not yet
   registered for the user, so a normal app start sends nothing. What
   updates `last_seen_at` (see question 3 below)?
3. **Generic device names.** Both devices are named "Android device",
   which is the generic `device_name` the app sends at registration
   (`deviceNameFor`), so devices can't be told apart by name. Sending a
   more specific name would be an app-side registration change, not made
   here; is a backend-side default or rename planned?

What the app does:
- Requires `id` (positive int or non-empty string) and `device_id`
  (non-empty string) on every item. `device_name`, `platform`,
  `app_version`, `is_active` and `last_seen_at` may be null or absent
  (shown as unknown / "Not reported"); a wrong type, or an unparseable
  `last_seen_at`, rejects the whole response rather than showing part of
  it. A `last_seen_at` without a zone is read as UTC.
- Ignores any other field. An `fcm_token`, if ever returned, is not kept or
  shown — please don't return it.
- Shows `is_active` as Active / Inactive, never "Online": there is no
  online-status field. Inactive devices are listed.
- Marks "This device" by matching this installation's id against
  `device_id`, or the `data.id` this installation got from
  `POST /devices/register` (for the same user) against `id`. The two ids
  are never compared with each other.
- Ringing and location tracking stay disabled on the screen ("not
  available yet"); no device is contacted.

Still to confirm (device list):
1. Is the list paginated or capped? The app reads one response with no
   `meta`; more devices than one page would be silently missing.
2. Are deactivated devices (after `DELETE`) returned with
   `is_active: false`, or removed? Is a deactivated row reactivated when
   the same installation registers again?
3. When is `last_seen_at` updated (each register call, each authenticated
   request, each FCM send)? Can it be null for a new row?
4. Is `is_active` always a JSON boolean (a model cast), never `1`/`0`?
   The app rejects `1`/`0`.
5. Confirm the list never includes `fcm_token`, and contains only the
   authenticated user's devices.
6. Allowed `platform` values (only `android` / `ios`?).
7. For Special Ring (not implemented): this route lists only the caller's
   own devices. Ringing a family member's device needs a way to list that
   member's ringable `user_devices.id` values.

### App behaviour once wired

| Event | App call |
| --- | --- |
| Sign-in / restored session, token not yet registered for this user | `POST /devices/register`, store returned id for this user |
| Same token already registered for this user (e.g. app restart) | none |
| FCM rotates the token | `POST /devices/register` (new token); if the returned id differs, `DELETE /devices/{old id}` |
| Logout | `DELETE /devices/{stored id}` (once, before `/auth/logout`), then FCM token deleted |
| Session expired (401) / account switch | FCM token deleted; no backend call possible. The stored id is deleted with that user's own token next time they sign in on this device |

The app never deletes an id it did not receive from its own register call
for the same user, and never deletes "all devices".

Retries: unreachable server and `429` (honouring `retry_after` /
`Retry-After` up to 30 s) are retried, max 3 attempts. Timeouts and `5xx` on
`POST /devices/register` are **not** retried, as it may not be idempotent.
`401` signs the user out.

### 1.3 Server-side clean-up (no app call involved)

- `POST /auth/logout` should also delete device tokens tied to the access
  token being revoked, as a safety net if the app's unregister call failed
  (e.g. offline).
- When FCM answers a send with `UNREGISTERED` / `INVALID_ARGUMENT` for a
  token, delete that row. The app deletes its FCM token on logout, session
  expiry and account switch, so stale tokens will produce these errors.

### 1.4 Notification inbox (FCM-apis.txt APIs 4-9, 13) — proposed

The routes answer `401` without a token, but they are documented as a
proposed contract, not confirmed as implemented or tested. The app has a
data source that follows the documented responses
(`NotificationRemoteDataSourceImpl`), but it is **not enabled**. To enable,
please confirm each endpoint is deployed and matches the documentation, and
answer:

- Is `created_at` always present on list items? (API_EXAMPLES-FCM.txt omits
  it and `data`; the app requires `created_at`, treats `data` as optional.)
- Inbox type for SOS: settled as `"sos"` (the backend source uses it for
  pushes and inbox records); the app maps it to an SOS alert and still
  accepts `"sos_alert"` — see 1.7.
- Final preference keys. The documented keys (`family_invitation`,
  `join_request`, `safety_reminder`, `subscription_reminder`) do not match the
  app's Settings (`family_invitations`, `sos_alerts`, `safety_reminders`,
  `general`); Settings stays device-local until this is settled. Which keys
  are mandatory (cannot be switched off)?
- Does the FCM `data` block include the inbox notification id, so a tapped
  push can be marked read?

App behaviour added 2026-10-24 (inbox flag still **off** by default;
tested against fakes only, never run against the real backend):
- **Tapped system notification:** if its `data.notification_id` is a
  positive integer (as a decimal string, max 18 digits), the app sends
  `PATCH /notifications/{notification_id}/read` once the session checks
  pass (signed in, profile complete, `recipient_user_id` matches), even if
  that record isn't loaded in the Notification Center. Then it reloads the
  list and unread count. A missing or malformed id marks nothing. A failure
  isn't shown to the user; the list is still reloaded.
  **Please confirm `notification_id` is sent for every type that has an
  inbox record**; today it is only known for `sos` (backend source).
- **App returns to the foreground:** the list and unread count are
  reloaded, at most once every 30 seconds since the last load, so pushes
  that arrived in the background update the Home badge.

Open, needs the backend developer:
1. **`created_at` (contract conflict).** `FCM-apis.txt` API 4 includes
   `created_at` on every list item, but `API_EXAMPLES-FCM.txt` leaves out
   `created_at` and `data`. The app keeps `created_at` **required**: a
   page with any item missing it fails to load ("unexpected response")
   rather than showing items without a time. Please confirm every item of
   `GET /notifications` always includes `created_at` (ISO 8601).
2. **API 9 `POST /notifications/{id}/acknowledge` has no caller.** The data
   source exists (`NotificationAcknowledgeRemoteDataSource`), but nothing in
   the app calls it until its meaning is settled. The SOS alert screen
   acknowledges the SOS event itself through
   `POST /families/{f}/sos/{s}/acknowledge` (API 15). Please define:
   - which notification types are "actionable";
   - whether acknowledging the SOS (API 15) also updates the inbox record,
     and whether API 9 creates an SOS acknowledgement or only flags the
     inbox row;
   - whether a repeated call returns `409` or an idempotent `200`.
   Calling both, or only API 9, could double-count or miss the SOS
   acknowledgement, so the app won't guess.

### Production note

`GET https://eyye24.com/api/v1/<unknown route>` returns the exception class
in its JSON body, which suggests `APP_DEBUG=true` in production. Please
check.

### 1.5 Safety Check (FCM-apis.txt API 12) — data layer only, disabled

`POST /families/{id}/safety-check` with body `{"status": "safe" | "need_help"}`
(statuses from the Postman collection). Implemented 2026-10-19 as a data
layer only (`SafetyCheckRemoteDataSource`, `SafetyCheckIn`,
`SafetyCheckStatus`), behind `--dart-define=EYYE24_SAFETY_CHECK_API=true`
(**off by default**). No screen calls it: the Safety Reminder "I'm Safe —
Check In" button is still local only. Never sent to the real backend;
tested against fake HTTP only.

Assumptions isolated in code (provisional until confirmed):
- Response parsed from the illustrative `201`: `data.checkin_id`,
  `data.family_id`, `data.user_id`, `data.status`, `data.checked_in_at`
  (all required; ids int or string). A response whose `family_id` or
  `status` differs from the request is rejected.
- `200` is accepted as well as `201`.
- No automatic retry (POST; repeat safety not stated).

Unresolved (needed before any UI uses it):
1. What `need_help` triggers (family alert? SOS-like?). Nothing in the app
   sends it.
2. The real `201` JSON for each status, plus `403` / `422` examples.
3. Who may submit (any active member, or by permission level).
4. Implemented and tested on the backend, or still proposed?
5. Users in several families: one check-in per family? Which family(ies)?
6. Repeated check-ins: allowed, `409`, or rate-limited?
7. Is the reminder interval stored on the server, and is the reminder push
   sent by the server (type/payload)?
8. Any endpoint to read the last check-in back?

### 1.6 Notification preferences (APIs 8, 13) — Settings integration, disabled

`GET /notifications/preferences` and `PATCH /notifications/preferences`
(body `{"preferences": {key: bool}}`; the app sends only the one changed
key). Integrated into Settings → Notifications on 2026-10-19 behind its own
flag `--dart-define=EYYE24_NOTIFICATION_PREFERENCES_API=true` (**off by
default**; independent of the inbox flag). With the flag off, Settings is
unchanged: every category is saved on the device only.

Category mapping (`NotificationPreference.serverKey`), pending review:

| Settings category | Server key | Basis |
| --- | --- | --- |
| Family invitations | `family_invitation` | Same string as the documented family-invitation event/push type |
| Safety reminders | `safety_reminder` | Documented safety check-in reminders (API 12) |
| SOS alerts | — (device only) | No key; API 8 says emergency events must not be suppressible |
| General updates | — (device only) | No matching key |
| (none) | `join_request`, `subscription_reminder` | No Settings row; not shown |

Behaviour with the flag on:
- Mapped switches show only the server's value; a change is shown once the
  server confirms it (the full returned set replaces the old one). One save
  at a time; synced switches are disabled while saving.
- Load failure: synced switches disabled ("Not available from the server")
  with the error and a Retry. Save failure (e.g. `422` for a mandatory key):
  the server value stays and the backend's message is shown.
- A mapped key missing from the server's response is disabled, never
  guessed.
- SOS alerts and General updates stay on the device; the on-screen note says
  so.

Verification: `GET` passed the read-only live test (2026-10-19). `GET` and
`PATCH` passed a supervised **Postman** test with the test account
(2026-10-20, reported by the developer): HTTP 200, and all four
preferences were restored and verified as `true`. The app's own `PATCH`
path (Settings with the flag on) has not been run against the real backend;
it is tested against a fake server.

What the backend source says (`NotificationPreferenceController` in
Api-controller.zip, 2026-10-19 — **not confirmed to be what is deployed**):
- Keys are fixed: `family_invitation`, `join_request`, `safety_reminder`,
  `subscription_reminder`. A key with no saved row reads as `true`.
- `PATCH` needs at least one key (`preferences` `min:1`); each value must be
  a boolean. Each key is upserted into `notification_preferences`
  (`user_id`, `type`); keys not sent are unchanged. The response is the
  full four-key set. An unsupported key -> `422`, but keys before it in the
  same request may already be saved (no transaction); the app sends one
  key, so this does not affect it.
- No key is mandatory: nothing returns `422` for switching a key off.
- `NotificationService::notify()` does **not** read these preferences, so
  today they do not suppress any push or inbox record.

Live PATCH verification: done in Postman on 2026-10-20 (see above).

Unresolved:
1. Confirm the two mappings above.
2. Which keys are mandatory (cannot be switched off)? The source has none;
   the app would rely on the backend's `422`.
3. Should `join_request` / `subscription_reminder` get Settings rows?
4. Will the backend honour these preferences when sending pushes? (The
   source does not yet.)
5. Is a preference for SOS / general updates planned?

### 1.7 SOS (FCM-apis.txt APIs 10, 14-16) — integrated, disabled

Data layer 2026-10-20 (`SosRemoteDataSource`, `SosAlert`,
`SosAcknowledgement`, `SosStatus`); UI integrated the same day, all behind
`--dart-define=EYYE24_SOS_API=true` (**off by default**). **Never sent to
the real backend**; tested against fake HTTP and a fake data source only.

With the flag **off** nothing changes: `/sos` is the local demo, and the
Home card behaves as before (demo or "Not connected yet").

With the flag **on**:
- Home's SOS card opens `SosLiveScreen` (`/sos`): pick one Safe Circle
  (preselected if there is only one), optional message (max 500), review,
  3-second cancelable countdown, then one `POST /families/{id}/sos`.
  No category (the API has none) and no location (the app has no location
  source yet). A failed send is never repeated automatically; the result
  says "not sent" only when the failure proves it (no connection,
  `401/403`, `422`, other `4xx`), otherwise "may not have been sent".
- "View Alert" opens `SosAlertScreen` (`/sos/alerts/:familyId/:sosId`):
  `GET` details; **Acknowledge** for members other than the one who raised
  it; **Resolve** (optional note) for the raiser, and offered to the owner
  (`is_owner: true`) or an `admin` (`my_permission`) — the server decides
  (`403` is shown as returned). A `409` on acknowledge reloads the alert.
- A tapped SOS push (background, terminated, or a Notification Center
  card) opens Home with `SosAlertScreen` on top, using `data.family_id`
  and `data.sos_id` as sent by the backend. Each must be a positive
  decimal id (max 18 digits); if either is missing or malformed the tap
  opens Home only. With the flag off, SOS taps open Home as before.

```
POST /families/{id}/sos                  {message?, latitude?, longitude?}  -> 201
GET  /families/{id}/sos/{sos}                                               -> 200
POST /families/{id}/sos/{sos}/acknowledge {}                                -> 200
POST /families/{id}/sos/{sos}/resolve     {resolution_note?}                -> 200
```

What the app does:
- Trigger sends only the fields it has: `message` (trimmed, max 500),
  `latitude` + `longitude` together (ranges checked before sending). It
  accepts the response only if `family_id` matches and `status` is
  `active`.
- Details requires `sos_id`, `family_id`, `triggered_by`, `status`;
  `message`, location, `triggered_at`, `resolved_at` are optional.
  Coordinates may be numbers or numeric strings; timestamps without a zone
  are read as UTC.
- Acknowledge requires `acknowledged: true` and the same `sos_id`.
- Resolve sends `resolution_note` only if given (max 2000) and requires
  `status: "resolved"` and the same `sos_id`.
- Statuses: only `active` and `resolved`; any other value is rejected.
- POSTs are never retried automatically; the GET gets the shared client's
  single retry after a connection failure.

From the backend source (`SosController`, Api-controller.zip, not confirmed
deployed): only active family members may call any of the four (`403`);
an alert from another family is `404`; acknowledging a non-active alert is
`409`; acknowledging twice is an idempotent `200`; resolving is allowed for
the member who raised it or the family owner / an `admin` member, and
resolving an already-resolved alert returns `200`. Triggering creates an
inbox record **and an FCM push for every other active member**, with type
**`sos`** and data `{sos_id, family_id, notification_id}`.

Unresolved (needed before the SOS flag is turned on):
1. ~~Push/inbox type mismatch~~ — fixed 2026-10-20: the app now treats
   `sos` (what the backend sends) as an SOS alert, and still accepts
   `sos_alert` as an explicit alias. (a) Channel: the backend source's
   `FcmService` now sends `channel_id: "eyye24_sos_alerts_v2"` for `sos`
   and `eyye24_general` for every other type (read 2026-12-24; not yet
   verified on a device, see 2.1); (b) tap routing to the alert screen
   is done (see above).
2. The real responses (a sample of each, plus `403` / `404` / `409` /
   `422`), and whether the routes are deployed.
3. Abuse controls / rate limit on trigger (status code and `Retry-After`?).
4. Should the trigger push carry the alert's location, or must recipients
   always load it from `GET /families/{id}/sos/{sos}`?
5. Should acknowledgements be listed anywhere (who has seen the SOS)?
6. Is there an endpoint to list a family's active SOS alerts (needed to show
   one after a missed push)?
7. A safe way to test trigger live (a test family with no real members, or a
   backend dry-run flag), since a real trigger notifies real people.

## 2. The message the backend must send

Send through the **FCM HTTP v1 API** using a service account for project
`eyye24-48ce8` (Firebase Console → Project settings → Service accounts). The
legacy server key API is shut down.

Send a `notification` block **and** a `data` block:

```json
{
  "message": {
    "token": "<device token>",
    "notification": {
      "title": "Family invitation",
      "body": "Asha invited you to join The Smiths"
    },
    "data": {
      "type": "family_invitation",
      "recipient_user_id": "42"
    },
    "android": {
      "priority": "HIGH",
      "notification": { "channel_id": "eyye24_general" }
    }
  }
}
```

Why both blocks: with a `notification` block the OS shows the notification
itself when the app is in the background or closed. A data-only message is
**not shown** in those states by this app.

### `data` fields

All `data` values must be **strings** (FCM requirement).

| Field | Required | Meaning |
| --- | --- | --- |
| `type` | yes | Event type, see below. Unknown types are accepted and open Home, so new types can be added before the app supports them. |
| `recipient_user_id` | recommended | The user id the push is for (same id as `/me` → `user.id`). The app drops the message if a different account is signed in on the device. |
| anything else | optional | Ignored for now. |

| `type` | Android `channel_id` | Opens (today) |
| --- | --- | --- |
| `family_invitation` | `eyye24_general` | Pending Invitations over the Safe Circle tab; a valid `invitation_id` highlights that invitation |
| `sos` (also accepted: `sos_alert`) | `eyye24_sos_alerts_v2` | Home; with `EYYE24_SOS_API` on and valid `family_id` + `sos_id`, that SOS alert over Home |
| `sos_resolved` | `eyye24_general` | Same as `sos`: with the SOS API on and valid `family_id` + `sos_id`, that SOS alert over Home; otherwise Home |
| `sos_acknowledged` | `eyye24_general` | Same as `sos_resolved` |
| anything else | `eyye24_general` | Home |

`sos` is the backend's type (`SosController`); its `data` carries
`sos_id`, `family_id` and `notification_id`. `sos_alert` was this
document's original name and remains accepted. Type matching is exact.

`sos_resolved` goes to every active member except the one who resolved the
SOS (so also to its sender, when someone else resolved it);
`sos_acknowledged` goes to the sender, once per acknowledging member
(`SosNotifier`). Both carry `sos_id`, `family_id`, `type` and
`notification_id`, all strings, and no `recipient_user_id`. The app lists
them under "Other notifications" as a non-urgent "SOS update": never an
active SOS and no status check. In the inbox, a card with a missing or
invalid id is marked read and stays on the list. App side fake-tested
(2026-12-24); no such push has been received yet.

`family_invitation` should carry `invitation_id` (string). The app opens
Pending Invitations, which loads `GET /family-invitations` with the user's
token; the id only picks which card to highlight, and a missing or malformed
id opens the list without one. For `sos`, `family_id` and `sos_id` are required
to open the alert; they are only a hint — the alert is loaded with the
user's token and the server must refuse (`403`/`404`) one they may not see.

### 2.1 SOS sound and vibration (app side done 2026-10-25; backend change needed)

Loud safety check-in alerts (2026-12-27) use two more channels,
`eyye24_checkin_ring_v1` and `eyye24_missed_checkin_v1`: see
[SAFETY_CHECKIN_RING.md](SAFETY_CHECKIN_RING.md).

The app creates channel `eyye24_sos_alerts_v2` with its own sound
(`res/raw/eyye24_sos_alert.wav`, ~1.3 s, played once) and an "SOS" Morse
vibration (~3.3 s, once). Android fixes a channel's sound and vibration when
it is created, so the earlier `eyye24_sos_alerts` channel could not be
changed; it is no longer created or used, and on devices that already have
it, it is left as is.

- **Foreground:** the app shows SOS pushes itself on the new channel —
  nothing needed from the backend.
- **Background / closed:** Android shows the push itself, on the channel the
  message names. Without one it uses the manifest default `eyye24_general`
  (normal sound, normal vibration). **Required backend change**, for
  `type: sos` only:

  ```json
  "android": {
    "priority": "HIGH",
    "notification": { "channel_id": "eyye24_sos_alerts_v2" }
  }
  ```

  Keep the `notification` block (title/body) and the `data` block as today.
  Do not add a `sound` field: on Android 8+ the channel's sound is used
  regardless. Other types keep `eyye24_general` (or no `channel_id`).
- The channel exists only once the updated app has been opened at least
  once (it is created at startup). Before that, a `channel_id` the device
  doesn't know falls back to `eyye24_general`.

**Not yet verified:** no backend-sent SOS push has been received; the
background/terminated SOS sound is unverified until the backend sends the
field above and it is checked on a device.

### Security expectations

- The app uses the payload **only to choose which screen to open**. It never
  treats a payload as proof of access and never displays private data taken
  from `data`. Every screen loads its content from the authenticated API.
- Therefore **every endpoint a notification leads to must authorize the
  bearer token as usual** (e.g. an invitation can only be read/accepted by
  the invited user). Do not rely on ids in a push being secret.
- Do not put sensitive content (exact location, phone numbers, OTPs) in
  `title`, `body` or `data`: notifications can be visible on a locked screen.

## 3. Status

| Item | Status |
| --- | --- |
| App obtains an FCM token (Android emulator, debug build, 2026-10-12 and 2026-10-14) | Verified |
| Production release build starts with no Firebase errors and prints no token (emulator, 2026-10-14) | Verified |
| App handles FCM messages (foreground / background / terminated tap) | Implemented and covered by automated tests. Manually verified on the Android emulator with FCM HTTP v1 messages (2026-10-15): `family_invitation` opens Safe Circle from foreground, background and terminated; `sos_alert` opens Home |
| App registers token with backend | Implemented and wired (2026-10-19). Real `POST /devices/register` from the app verified on the emulator (Settings: "This device is registered"). Logout delete not yet verified against the real backend |
| Notification inbox `GET /notifications` | The earlier 500 (`App\Model\UserNotification` not found) is gone: now 200, but `data: []`, `total: 0` even after a family invitation was created — backend developer investigating. Inbox stays behind `EYYE24_NOTIFICATION_INBOX_API` until real records appear |
| Read-only live tests (2026-10-19, test account, run by the developer) | PASS: `GET /notifications` (documented shape incl. `meta`, empty list), `GET /notifications/unread-count`, `GET /notifications/preferences`. Not run: `unread_only=1`, invalid-token check, any mutation test |
| Notification inbox / unread count / read / read-all / acknowledge | Implemented to the documented (proposed) contract, behind `--dart-define=EYYE24_NOTIFICATION_INBOX_API=true` (off by default). Unit-tested against fakes. Real backend: the read-only GETs above pass; mark-read, read-all and acknowledge are **unverified**. 2026-10-24 (fake-tested): a tapped push's `notification_id` marks that record read; foreground resume reloads the list and unread count (30 s throttle). Acknowledge (API 9) has **no caller** pending backend clarification; the `created_at` conflict is open (see 1.4) |
| Notification preferences in Settings | Integrated behind `--dart-define=EYYE24_NOTIFICATION_PREFERENCES_API=true` (off by default) — see 1.6. GET and PATCH verified live in Postman (2026-10-20, test account, values restored to `true`). The app's own PATCH path is fake-tested only |
| Notification record creation / FCM delivery from backend events | **Unverified** — inbox empty; no backend-sent push received yet |
| Device list `GET /devices` (Lost Phone) | Implemented behind `--dart-define=EYYE24_DEVICE_LIST_API=true` (off by default, 2026-10-24) — see 1.1. Schema from one team-shared Postman response. Fake-tested, and **verified live once** (2026-10-24, Android emulator, flag on): two Android devices listed with status, version, last seen and "This device"; Ring/Track stayed disabled and were not tapped; no write request intentionally triggered (requests not visible in logs, so not independently verified). Open questions from that run in 1.1 |
| `DELETE /devices/{id}` and device clean-up on `/auth/logout` | **Unverified** against the real backend (needs an approved logout test) |
| Safety Check `POST /families/{id}/safety-check` | Data layer implemented behind `EYYE24_SAFETY_CHECK_API` (off), fake-HTTP tested, **not wired to UI, never called live** — see 1.5 |
| SOS trigger / details / acknowledge / resolve | Data layer + UI (SOS screen, alert screen) behind `EYYE24_SOS_API` (off, 2026-10-20). Fake-tested only, **never called live** — see 1.7. Push type `sos` handled as SOS (2026-10-20, fake-tested; not yet seen from the real backend). Tapped SOS pushes open the alert screen (flag on, valid ids; fake-tested); the backend source now sends the SOS `channel_id` (read 2026-12-24, not verified on a device) |
| Backend sends pushes | Not started (backend) |
| End-to-end delivery verified on a device | Android emulator only, using FCM HTTP v1 sent by hand. Not yet: a physical Android device, backend-sent messages, iOS. Note: Firebase Console test messages did not carry custom `data` in our tests — use HTTP v1 for data-bearing tests |
| iOS | Not set up — see `docs/FCM_IOS_SETUP.md` |

## 4. Family invitation push — backend dependencies (2026-10-20)

The app side is implemented and fake-tested: `POST /families/{id}/invitations`
from both "Send Invite" buttons, Pending Invitations (`GET /family-invitations`,
accept, reject) and `family_invitation` tap routing. Delivery of the push itself
is **unverified**. Of the backend, only `NotificationService`, `FcmService`,
`DeliverFcm`, `NotificationPreferenceController` and five unrelated controllers
were available; the invitation controller was not. Open questions for the
backend developer:

1. Does `POST /families/{id}/invitations` resolve the invitee's E.164 mobile to
   a registered user and call `NotificationService::notify($userId,
   'family_invitation', …, ['invitation_id' => …, 'family_id' => …])`? Not
   visible in the code supplied. If the invitee has no account yet, only the
   SMS can reach them.
2. `notify()` dispatches `DeliverFcm` with `afterCommit()`, so the call must be
   inside/after the invitation transaction. A production queue worker must be
   running (`QUEUE_CONNECTION` not `sync`, worker supervised) and
   `services.fcm.credentials` / `services.fcm.project_id` must be set and
   readable — not verifiable from the app.
3. `notify()` does not read `notification_preferences`, so turning "Family
   invitations" off does not stop the push server-side.
4. `FcmService` sends no `android.notification.channel_id`; Android falls back
   to the app's default channel. Recommend `eyye24_general` for this type.
5. The response bodies of the invitation endpoints are not documented. The app
   accepts `data` as the invitation or `data.invitation`, with `id` (or
   `invitation_id`), `family {id, name}` (or `family_id`/`family_name`),
   `invited_by {name}`, `relationship`, `permission`, `status`, `expires_at`.
   Please confirm the real shape.

### 4.1 Evidence, 2026-10-21 (emulator, invitee test account, read-only)

- App built with `--dart-define=EYYE24_NOTIFICATION_INBOX_API=true`. Earlier
  VS Code runs had silently dropped the flag (no launch config); the
  Notifications screen then shows only foreground pushes. `.vscode/launch.json`
  now has an "EYYE24 (inbox API)" configuration that passes it.
- Same signed-in invitee, same token, same app session:
  - `GET /family-invitations` -> one **pending** invitation (Chauhan Family,
    relationship brother, permission view, expires 2026-10-28, so created
    2026-10-21).
  - `GET /notifications` -> success, documented shape, **zero items** (no error
    state; a malformed item would have shown one).
- Conclusion: the backend did **not** create a `user_notifications` record for
  the invitee when this invitation was created. The Flutter inbox request,
  parsing and refresh-on-open work; there is nothing for it to show.
- Android usage stats show two app notifications on channel `eyye24_general`
  at 06:00:51 and 06:01:50 IST that day. Their content and target account are
  not recorded, so they are not evidence of an invitation push.

Backend fix needed: in the invitation-create flow, after the invitation is
committed, resolve the invitee by verified E.164 mobile and call
`NotificationService::notify($inviteeUserId, 'family_invitation', $title,
$body, ['invitation_id' => (string) $invitation->id, 'family_id' => (string)
$family->id])`. `notify()` already writes the inbox record and queues
`DeliverFcm` after commit. Please share the invitation controller code or the
`user_notifications` row for this invitation to confirm.
