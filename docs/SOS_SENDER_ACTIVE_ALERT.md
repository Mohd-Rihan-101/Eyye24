# Sender's own active SOS: always reachable until resolved

Branch `fix/sender-active-sos` (from `main` @ 80df654).

**Update 2026-12-26** (branch `feature/sos-live-location`): the sender's phone
now shares its live location while the SOS is active, and the SOS Alert screen
shows a sharing card. See section 9. Sections 6 and 8 have notes on what
changed since.

## 1. Problem

Reproduced on a real device. The sender raises an SOS, and the SOS Alert screen
opens ("This SOS is active", Safe Circle, Raised by You, Message, Location,
**I'm Safe – Resolve**). If they press Back without resolving, there is no way
back to that alert: nothing on Home, nothing in the bell or Notifications. The
SOS stays active on the server but can no longer be resolved from the app.

## 2. Root cause

The sender's `sos_id` / `family_id` existed only in memory, on the screens that
were just left:

| Step | Where the ids lived | What happened to them |
|---|---|---|
| Trigger (`POST /families/{id}/sos`) | `sosSendProvider` (autoDispose) and the SOS screen's local result | — |
| "View Alert" | `context.pushReplacement(sosAlertFor(...))` | The SOS screen and `sosSendProvider` are disposed: **ids dropped** |
| SOS Alert screen | `sosAlertProvider(key)` (autoDispose family) | Back disposes it: **ids gone** |
| Home banner / red bell | `unreadActiveSosProvider`: **inbox records only** | The sender gets no inbox record of their own SOS, so nothing shows |

Nothing was saved to the device, and the backend has no "list my active SOS"
endpoint (section 6), so nothing could rebuild it.

## 3. Fix

Feature-first, Riverpod `Notifier`, no new packages. It uses the existing
`LocalStore` (secure storage), logout hooks, Home banner widget and
notification list item.

| Piece | File |
|---|---|
| Saved record `OwnActiveSos {sos_id, family_id, user_id, triggered_at, circle_name}` and check states | `lib/features/sos/domain/own_active_sos.dart` |
| `OwnActiveSosController` / `ownActiveSosProvider`: remember, restore, re-check, forget, per user | `lib/features/sos/presentation/providers/own_active_sos_controller.dart` |
| Re-check on app resume (`AppLifecycleListener`, mounted on Home) | `lib/features/sos/presentation/widgets/own_sos_resume_checker.dart` |
| Remember after a **confirmed** trigger (the request itself is unchanged); the alert screen reports load / resolve results | `lib/features/sos/presentation/providers/sos_live_controllers.dart` |
| Back always lands on Home (even if the alert screen is the only page) | `lib/features/sos/presentation/screens/sos_alert_screen.dart` |
| Home red banner "Your SOS is active", shown first, opens the alert | `lib/features/notifications/presentation/widgets/home_alert_banners.dart` |
| Bell stays red while an own SOS is remembered; resume checker | `lib/features/home/presentation/screens/home_screen.dart` |
| Notifications: "Your SOS" section, "You raised an SOS in <circle>", with status and time, tappable | `lib/features/notifications/presentation/screens/notification_center_screen.dart` |

Rules:

* **Saved** only when `POST /families/{id}/sos` returns an alert, before
  anything else, under `eyye24_local_own_active_sos_<userId>`. If the account
  changed while the request was running, it is saved for the account that
  raised it, not the current one.
* **Re-checked** with SOS Details (`GET /families/{f}/sos/{s}`) on app start
  and sign-in (restore), on app resume (at most once per 30 s), when a newer
  SOS is raised (older ones only), and every time the SOS Alert screen loads
  it. An alert the trigger confirmed under 30 s ago is not re-checked.
* **Removed** only when the server says the alert is over: a confirmed
  resolve, `status` resolved/closed (not active), 404, or 403.
* **Kept** on network errors, timeouts, 5xx and unreadable answers. It shows
  "could not check" and is never guessed as resolved. On 401 the session ends
  as everywhere else, but the record stays saved for that account.
* **Removed on logout** (logout hook, before the logout request).
* **Several open:** all are kept, newest first. The banner opens the newest
  and says how many may still be open; Notifications lists each one.
* Receiver logic (inbox, FCM, the receiver banner) is unchanged. The banner
  widget is shared: own SOS first, then the receiver's "Active emergency
  alert".

## 4. States

| State | When | Home banner (red) | Notifications item | Bell |
|---|---|---|---|---|
| none | nothing saved, or the server said it is over | — | — | normal |
| `checking` | restored on app start / sign-in, or re-checking | "Your SOS — checking status…" | status "checking" | red |
| `active` | trigger confirmed, or Details says active | "Your SOS is active" | status "active" | red |
| `couldNotCheck` | offline, timeout, 5xx, 401 | "Your SOS — could not check status" | status "unavailable" | red |
| removed | resolve OK; Details says resolved/closed; 404; 403; logout | — | — | normal |

The banner text says "In <circle>. Tap to open it and mark yourself safe." In
every state, tapping it opens the SOS Alert screen, which loads the alert
itself and offers Resolve.

## 5. What the sender sees

1. Raise an SOS, then **View Alert**: the SOS Alert screen is active.
2. **Back** without resolving: Home, with the red **"Your SOS is active"**
   banner at the top and a red bell. Notifications lists **"You raised an SOS
   in <circle>"** under "Your SOS".
3. Tap the banner (or the item): the SOS Alert screen opens, and **I'm Safe –
   Resolve** works.
4. After the resolve succeeds: the banner, the item and the red bell are gone,
   and the record is deleted from the device.
5. Kill the app and open it again: the banner shows "checking status…", then
   "Your SOS is active" (or disappears if it was resolved elsewhere).
6. Resolved on another device, or in a circle you left (404/403): it
   disappears at the next check (app start, resume, or opening it).
7. Offline: "could not check status"; it is still tappable and never dropped.

## 6. Backend gap

Only four SOS endpoints exist: trigger, Details, acknowledge and resolve
(`docs/FCM-apis.txt`, the Postman collection, `api_endpoints.dart`). There is
**no endpoint that lists a user's active SOS alerts**. So the record is
device-local: it is lost if the app is reinstalled, the data is cleared, the
user signs in on another phone, or the user logs out (logout deletes it, as
specified).

Message for the backend developer:

> We need a way for the app to find a user's own open SOS alerts without
> knowing their ids. Today the app can only remember the id on the phone
> that sent the SOS, so a reinstall, a second phone or a logout leaves an
> active SOS that the sender cannot resolve from the app.
>
> Please add one of:
> * `GET /sos/active` — active SOS alerts the signed-in user raised (all
>   circles), or
> * `GET /families/{family_id}/sos?status=active&triggered_by=me`
>
> Each item should match the SOS Details shape (`sos_id`, `family_id`,
> `triggered_by`, `status`, `message`, `triggered_at`, location fields), newest
> first. An empty list (200) is returned when there are none. 403 is returned
> when the user is not a member. With this, the app will rebuild the
> "Your SOS is active" banner from the server on every start.

**Update 2026-12-26:** the backend now has `GET /sos/active` (2026-12-24), and
the app shows it in the **Active SOS** list (Notifications → Active SOS). It
includes the sender's own alerts, so an SOS can be opened and resolved after a
logout, a reinstall or on another phone. The Home banner and the "Your SOS"
section are still built only from the record on the phone; rebuilding them from
the server is open (`ROADMAP.md` §6).

## 7. Tests

`test/features/sos/own_active_sos_test.dart` (26 tests) and one test in
`test/features/home/home_screen_test.dart`. Fakes only. No HTTP: each test
asserts the shared API client saw no request.

* Save on trigger (ids, user, time, circle name; no extra Details call); a
  failed trigger saves nothing.
* Per-user isolation; saved for the raising account after a session switch;
  removed on logout, and nothing restores after signing in again.
* Cold start: "checking", then active; removed on resolved / 404 / 403; kept
  as "could not check" on offline / timeout / 500; 401 ends the session but
  keeps the record.
* Resume re-check: throttled, then asks the server again; resolved elsewhere
  clears the banner.
* Multiple SOS: newest first, the older one is kept while offline and dropped
  only once the server says resolved.
* SOS Alert screen: resolve clears it; loaded as resolved clears it; an
  offline load keeps it.
* Home: Back lands on Home with the banner, which reopens the alert; Resolve
  clears it. Cold start opens the alert from the saved record. Both banners
  show, own first. Several open shows the count and opens the newest. The bell
  is red while an own SOS is remembered.
* Notifications: "You raised an SOS in The Smiths" opens the alert; no section
  when there is none.

## 8. Remaining risks

* The record is device-local until the backend list endpoint exists
  (section 6).
* Logout deletes it (as specified). An SOS still active at logout cannot be
  reached after logging in again; it has to be resolved from the server side,
  or by another circle admin if the backend allows that.
  **Update 2026-12-26:** it can now be reached through the Active SOS list
  (section 6).
* If the app is killed in the exact moment between the trigger response and
  the local write, nothing is saved. The window is very small.
* Who may resolve is unchanged: the server decides. A 403 on Details removes
  the record, because the alert is no longer reachable for this user.

## 9. Sharing the live location (2026-12-26)

Sharing starts by itself with the sender's own active SOS, even if normal
location sharing is off. It never changes normal sharing, and it never asks for
permission by itself: the SOS is always sent first.

| Piece | File |
|---|---|
| Upload to every own active alert, the sender's choices, statuses | `lib/features/sos/presentation/providers/sos_location_upload_controller.dart` |
| `SosSharingStatus`, `SosSharingChoice`, the 24-hour window | `lib/features/sos/domain/sos_location_sharing.dart` |
| `SosSharingCard`, Stop confirmation, sent-screen notice | `lib/features/sos/presentation/widgets/sos_sharing_card.dart` |
| One GPS stream for normal sharing and SOS | `lib/features/location/data/shared_device_location_service.dart` |

### 9.1 The card

Shown above the map on the sender's own alert while it is active.

| State | When | Card says | Button |
|---|---|---|---|
| `waiting`, `starting` | the alert is being checked, or no position accepted yet | "Finding your location…" | Stop sharing |
| `sharing` | the server accepted a position | shared with the circle until resolved, for up to 24 hours | Stop sharing |
| `stoppedByUser` | the sender stopped it | stopped; the SOS is still active and the last location stays visible | Resume sharing |
| `windowEnded` | 24 hours are over | "Location sharing stopped after 24 hours. Your SOS is still active." | Resume sharing |
| `permissionDenied` | no location permission | the circle can't see where you are now | Allow Location, or Open Settings once Android no longer asks |
| `locationOff` | location is off on the phone | same | Turn On Location |
| `settingsBlocked` | the phone's settings refuse updates | turn on "Google Location Accuracy" | Open Location Settings |
| `cannotSend` | offline or a server problem | not reaching the server, trying again | Stop sharing |
| `deviceNotRegistered` | the server does not know this phone | this phone isn't registered | Register again |
| `checkClock` | positions refused 3 times in a row | check the phone's date and time | Stop sharing |
| not remembered | this phone did not raise the SOS in this sign-in | this phone is not sharing | Share from this phone |

With only approximate location allowed, the card also says "Only your
approximate location is shared."

### 9.2 Stop, Resume and Share from this phone

* **Stop sharing** applies to one alert and asks first. The confirmation says
  that the SOS stays active, how many other Safe Circles still receive the
  location, and that normal sharing (if on) stays on. It stays stopped after a
  restart, until Resume.
* **Resume sharing** goes on in the same 24-hour window, or starts a new one if
  the last one ended.
* **Share from this phone** is for an own active SOS that this phone does not
  remember: raised on another phone, or before a logout or reinstall. It is
  never automatic, because the other phone may be the one the sender carries.
* **24 hours** count from when the SOS was **raised**. Opening the alert after
  they ended starts a new 24 hours, unless the sender had stopped sharing.
* Sharing also ends when the SOS is resolved and on logout.

### 9.3 Where else it shows

* **SOS sent screen:** a notice that the location is being found or shared, and
  that it can be stopped in the alert. Allow Location there starts sharing.
* **Home banner:** adds "Your live location is being shared.", only while the
  status is `sharing`.
* **Settings → Location sharing:** a notice with "Open your SOS" while an SOS is
  sharing.
* **Privacy Policy:** section "Location during an SOS". It states no deletion
  time, because the server has none.

### 9.4 How often

At most one position per 15 s while moving and one per 55 s while still, also in
the background. GPS fixes arrive about every 10 s, so in practice about every
20 s and 60 s. There is no offline queue: a position that can't be sent is
dropped and the next one is sent.

### 9.5 What the other members see

On the same SOS Alert screen (`SosLiveLocationSection`), refreshed every 20 s
while it is open and the SOS is active:

* **Live map** with the newest position, its age and its accuracy. Until one
  arrives, the map shows where the SOS started, labelled as such.
* **"This location may be outdated."** once the last position is about 2 minutes
  old (the server's `is_stale`), for example after the sender stopped sharing.
* **"Location when raised"** in the details: the position sent with the SOS, or
  "Not shared". It never changes.
* **One Directions button**, to the newest live position with its age, or, until
  one arrives, to where the SOS was raised, labelled as such. Never on the
  sender's own alert, and gone once the SOS is resolved.
* After the resolve, members can no longer load positions. A screen that was
  already open keeps the last one as "Last known location".

### 9.6 Limits

* Swiping the app away, a force stop or a reboot stops sharing until the app is
  opened again (Android limit). The card says so for swiping away.
* Android only lets the app start sharing while it is visible. Once started, it
  goes on in the background.
* `sharing` means the last upload worked. If the GPS then goes silent (for
  example indoors), the card still says it; the map shows "may be outdated".
* The server never deletes SOS positions, and a forgotten SOS never expires.
* iOS is not ready.
* Members hear about the SOS by push only once the backend FCM fix is live
  (`ROADMAP.md` §1).

### 9.7 Tests

`sos_location_upload_controller_test.dart`, `sos_sharing_ui_test.dart` (every
card state, also at 320 px with double-size text), `sos_live_location_test.dart`
and `sos_location_remote_data_source_test.dart` in `test/features/sos/`; the
shared GPS stream in `test/features/location/`. Fakes only.

Tested on phones by the developer: the upload (step 3b), normal sharing on the
shared GPS stream (step 3a) and the member map endpoints.

The sharing card (step 3c) was **phone-tested on 2026-12-27 on two phones**
(sender on one, member on the other), and these passed: the sent-screen notice,
the sharing card, the Home banner line, the Settings notice, Stop and Resume
sharing, the member side going stale and recovering, GPS off and on, "Share
from this phone" after logout and login, and resolve.

Not part of that phone test: the permission-denied run, approximate location,
larger font sizes, the privacy text, and the `settingsBlocked`, `cannotSend`,
`deviceNotRegistered`, `checkClock` and `windowEnded` states.
