# Sender's own active SOS: always reachable until resolved

Branch `fix/sender-active-sos` (from `main` @ 80df654).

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
* If the app is killed in the exact moment between the trigger response and
  the local write, nothing is saved. The window is very small.
* Who may resolve is unchanged: the server decides. A 403 on Details removes
  the record, because the alert is no longer reachable for this user.
