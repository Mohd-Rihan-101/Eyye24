# SOS acknowledgements: showing the sender who has seen their SOS

Branch `feature/sos-acknowledgement-visibility` (from `main` @ 43f0b53, brought
up to date with `main` @ 4267fc5 on 2026-12-31).

The backend serves the data: `SosController::show` returns `acknowledgements`
and `recipient_count`, and `SosNotifier` sends the sender a `sos_acknowledged`
push and inbox record (section 6).

## 1. Problem

Reproduced on two real phones. Member B receives A's SOS and taps
**Acknowledge**. B's screen changes to "You acknowledged this alert." A, the
sender, never learns this. A's SOS Alert screen and the Home "Your SOS is
active" banner show nothing about responses. The sender must know that help
is aware.

## 2. Audit findings (Phase 1)

As found before the backend work, kept for history. Section 6 has the current
state.

| Question | Finding |
|---|---|
| Does SOS Details (`GET /families/{f}/sos/{s}`) say who acknowledged? | **No.** The app parses `sos_id`, `family_id`, `triggered_by`, `status`, `message`, `latitude`/`longitude`, `triggered_at`, `resolved_at`. The live body today has exactly these (confirmed by the developer; coordinates come as strings). There is no `acknowledgements`, `acknowledged_by`, `ack_count`, `recipients`, `seen` or `delivered`. The proposed schema has a `sos_acknowledgements` table (`sos_alert_id, user_id, acknowledged_at`), so the server probably stores acknowledgements but does not return them. |
| Acknowledge request | `POST /families/{f}/sos/{s}/acknowledge` `{}` → `{sos_id, user_id, acknowledged: true}`, idempotent. **Unchanged.** "You acknowledged" was kept only for the session on B's phone. |
| Event to the sender? | **None** is documented. The backend sends a push and inbox record only on trigger (`type: "sos"`). The app had no `sos_acknowledged` type: it would have parsed as `unknown`. |
| Sender's data refresh | The alert screen reloaded only on open, after an action, and on pull to refresh: no timer and no resume refresh. The Home banner / bell (`OwnActiveSosController`) re-checked on start, sign-in, resume (30 s throttle) and alert load. |
| user_id → name | Possible: `familyMembersProvider(familyId)` (`GET /families/{id}/members`) gives each member's `userId` and `displayName`. |
| Verdict | **Partly buildable.** The UI, live refresh, name mapping and push/inbox hooks can be built now. The data (who acknowledged) needs the backend (section 6). |

## 3. What was built

All fields below are optional to the app. With an older backend that does not
send them, it says "Responses are not available yet". It never says "nobody",
and it never fails the alert.

| Piece | File |
|---|---|
| `SosResponses` / `SosResponder`: tolerant parser for `acknowledgements` `[{user_id, name?, acknowledged_at?}]` and `recipient_count`; summary texts | `lib/features/sos/domain/sos_responses.dart` |
| `SosAlert.responses` (null = not available) | `lib/features/sos/domain/sos_alert.dart` |
| Responses section (sender only), names, Retry | `lib/features/sos/presentation/widgets/sos_responses_section.dart`, `.../screens/sos_alert_screen.dart` |
| Live refresh: poll every 15 s, backoff on errors (30 s, 60 s, 2 min max), pause in the background, reload on return, stop on resolve, on lost access and when the provider is disposed (the last screen showing the alert closed); `refresh()` and `responsesError` | `lib/features/sos/presentation/providers/sos_live_controllers.dart` |
| Acknowledgement signal (`sos_acknowledged` push or unread inbox record → reload that alert and the banner) | `lib/features/sos/presentation/providers/sos_acknowledgement_events.dart`, `push_notification_controller.dart` (foreground), `own_sos_resume_checker.dart` (inbox) |
| `sos_acknowledged` type: "SOS update" category; a tap opens that alert; a data-only push shows fixed text on the general channel | `notification_payload.dart`, `app_notification.dart`, `notification_tap_router.dart`, `sos_push_fallback.dart` |
| Banner and Notifications summary (memory only, not saved to disk) | `own_active_sos.dart` (`responses`, `responseLine`), `own_active_sos_controller.dart`, `home_alert_banners.dart`, `notification_center_screen.dart` |

Parser rules:
* Missing or non-list `acknowledgements`, or any item that is not an object
  or has no readable `user_id`, makes responses **not available**. The
  alert itself still loads. A partly read list could under-count, so it is
  never used.
* One entry per `user_id`, newest first. An unreadable `acknowledged_at`
  means no time is shown. `name` is used only when non-empty.
* `recipient_count` must be a whole number ≥ 0 (a numeric string is
  accepted). Otherwise it is ignored. It is also not shown when it is
  smaller than the list, so the app never says "3 of 2".

Names: "You" (own id), otherwise the member's name from the loaded Safe
Circle, otherwise the `name` the server sent, otherwise "A member of this Safe
Circle". The member list is fetched only when there is someone to name.

Refresh rules:
* One lifecycle listener on the alert screen drives both this refresh (15 s)
  and `main`'s live location refresh (20 s).
* **Lost access** (403 / 404 on a refresh, as on a load): the alert, the names
  and the location leave the screen, the banner entry is removed and
  refreshing stops.
* **The provider owns the timer.** A closing screen does not stop it, because a
  tapped notification may already have opened the same alert again.
* **Late answers are discarded.** An answer to a request made before a confirmed
  resolve (or before a newer answer) never makes the alert active again.
* Each answer replaces the previous one, so the list and both numbers can go
  down when a member leaves the circle.

Not changed: the trigger and acknowledge requests, the receiver flow (inbox,
SOS pushes, their channel and text), payment and plan code. The own-SOS
persistence rules are unchanged; responses live in memory only.

## 4. States

Alert screen, **Responses** section (shown only to the member who raised the
SOS):

| Server says | Shown |
|---|---|
| no `acknowledgements` field (older backend) | "Responses are not available yet" + "Your Safe Circle was alerted. This app cannot show yet who has seen your SOS." |
| `acknowledgements: []` | "Nobody has acknowledged yet" (neutral grey, not green) |
| 2 items + `recipient_count: 3` | "2 of 3 members have acknowledged", then "Rihan acknowledged · 2 min ago" … |
| 1 item + `recipient_count: 2` | "1 of 2 members have acknowledged" |
| 2 items, no `recipient_count` | "2 members have acknowledged" (never estimated from the member list) |
| the last reload failed | "Could not check responses" + Retry; the list is hidden (it may be out of date), the alert stays |
| Retry in flight after a failure | "Checking responses…" |

Home banner (first line of its text, before "Your live location is being
shared") and Notifications "Your SOS" item:

| Own-SOS state | Response line |
|---|---|
| active, no data | "Responses not available yet" |
| active, `[]` | "No one has acknowledged yet" |
| active, 1 of 3 | "1 of 3 acknowledged" |
| active, 2 (no count) | "2 acknowledged" |
| checking / could not check | no response line (the title already says the state) |

Refresh triggers for the sender: opening the alert, every 15 s while it is
open and active (with backoff), returning to the app, pull to refresh, Retry,
and a `sos_acknowledged` push or inbox record (immediately, even for an SOS
raised seconds ago). The banner also follows every reload of the alert screen,
app start and resume.

## 5. What the sender sees

1. Raise an SOS → "Nobody has acknowledged yet".
2. B acknowledges → A's phone gets a push titled **"SOS acknowledged"** with the
   text "A Safe Circle member has seen your SOS alert." **The push carries no
   name.** The name comes only from SOS Details: the open alert reloads at once
   and shows "1 of 2 members have acknowledged" and "Rihan acknowledged · Just
   now". Without the push, the 15 s refresh shows it.
3. Home banner: "1 of 2 acknowledged". Notifications: "1 of 2 acknowledged.
   Tap to open it and mark yourself safe."
4. Resolve → refreshing stops, and the banner and item disappear as before.

With an older backend (no acknowledgement fields), the alert, the banner and
the Notifications item say that responses are not available yet.

## 6. Backend contract

Read from the backend repo's `main` (`SosController`, `SosAcknowledgement`,
`SosNotifier`, `Api Docs/FCM-apis.txt` API 14).

* `GET /families/{family}/sos/{sos}` returns
  `"acknowledgements": [{"user_id": 11, "name": "Rihan", "acknowledged_at": "2026-12-29T10:02:00.000000Z"}]`
  (newest first, always a list, `[]` when nobody has, `name` may be null) and
  `"recipient_count": 3` (integer).
* Both count only active circle members with a live account, never the sender.
  A member who joined after the SOS counts only once they acknowledge.
  `ack_count` in `GET /sos/active` uses the same rule, so it equals the length
  of the list.
* `recipient_count` is how many members the SOS is for, not proof that a push
  was delivered.
* The first acknowledgement by each member sends the sender one push and one
  inbox record: title "SOS acknowledged", body "A Safe Circle member has seen
  your SOS alert.", `data`: `type: "sos_acknowledged"`, `sos_id`, `family_id`,
  `notification_id`. No name and no user id of who acknowledged.

Postman check: A raises an SOS in a test circle, B acknowledges. With **A's**
token, `GET {{base_url}}/families/{{family_id}}/sos/{{sos_id}}` should contain
both fields, with B's `user_id`. Then `GET {{base_url}}/notifications?per_page=5`
should contain a `sos_acknowledged` record.

## 7. Tests

`test/features/sos/sos_acknowledgement_test.dart`, plus cases in
`own_active_sos_test.dart`, `sos_sharing_ui_test.dart`,
`active_sos_screen_test.dart`, `sos_delivery_fixes_test.dart` and
`notification_open_routing_test.dart`. Fakes only. No HTTP: the shared
API client records any request, and the tests assert there were none.

* Parser: the backend's body; an older backend's body (not available, alert
  parses); empty array; int and
  string ids, names, times, duplicates, newest first, `recipient_count` as
  int or string; malformed lists and items mean not available without
  failing the alert; bad counts are ignored; resolve keeps the responses.
* Summary text: none / some / all, singular, with and without
  `recipient_count`, a count below the list; short forms.
* Names: circle name, then server name, then the fallback; "You".
* Plumbing: `sos_acknowledged` is an "SOS update" and a tap opens the
  alert; inbox records signal once each (not read ones, not other types);
  invalid ids signal nothing.
* Push (foreground): data-only shows fixed text on the general channel and
  reloads; with the server's title it is shown and listed; another account's
  push is ignored; a receiver's data-only SOS is unchanged (SOS channel).
* Alert screen: not available / nobody / names, times and "2 of 3" / no
  estimate without a count / receivers see no section; polling every 15 s
  shows a new acknowledgement and stops when the screen closes and after a
  resolve; a receiver's alert is not polled; an error shows "Could not check
  responses" without the list, then backoff, and Retry recovers; a push for
  this alert reloads at once (another alert's does not); background pauses
  and returning reloads; the banner data follows the screen.
* Refresh rules: 403 / 404 on a refresh removes the alert, names, location and
  banner; tapping the notification while the alert is open keeps the refresh
  running; late answers after a resolve or lost access are discarded; fewer
  acknowledgements than before are shown as sent (alert, banner, Active SOS
  list); the 15 s and 20 s refreshes run side by side.
* Banner and Notifications: summary lines, with the live location notice; no claim while checking or after
  a failed check; the signal re-checks an SOS raised moments ago; responses
  are not saved to disk; the Notifications item shows the summary.

## 8. Remaining risks

* If the server the app talks to runs an older backend, the app keeps showing
  "not available yet".
* Polling costs one `GET` every 15 s, only while the sender has their own
  active alert open in the foreground.
* A data-only `sos_acknowledged` push that arrives while the app is in the
  background is shown by the background handler, which cannot check
  `recipient_user_id` (same as SOS). The app deletes its FCM token on every
  sign-out, which limits this.
* Relative times ("2 min ago") update on each reload, not every second.
* The receiver's own "You acknowledged" state is still per session.
