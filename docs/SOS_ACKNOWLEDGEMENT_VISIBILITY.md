# SOS acknowledgements: showing the sender who has seen their SOS

Branch `feature/sos-acknowledgement-visibility` (from `main` @ 43f0b53).

## 1. Problem

Reproduced on two real phones. Member B receives A's SOS and taps
**Acknowledge**. B's screen changes to "You acknowledged this alert." A, the
sender, never learns this. A's SOS Alert screen and the Home "Your SOS is
active" banner show nothing about responses. The sender must know that help
is aware.

## 2. Audit findings (Phase 1)

| Question | Finding |
|---|---|
| Does SOS Details (`GET /families/{f}/sos/{s}`) say who acknowledged? | **No.** The app parses `sos_id`, `family_id`, `triggered_by`, `status`, `message`, `latitude`/`longitude`, `triggered_at`, `resolved_at`. The live body today has exactly these (confirmed by the developer; coordinates come as strings). There is no `acknowledgements`, `acknowledged_by`, `ack_count`, `recipients`, `seen` or `delivered`. The proposed schema has a `sos_acknowledgements` table (`sos_alert_id, user_id, acknowledged_at`), so the server probably stores acknowledgements but does not return them. |
| Acknowledge request | `POST /families/{f}/sos/{s}/acknowledge` `{}` → `{sos_id, user_id, acknowledged: true}`, idempotent. **Unchanged.** "You acknowledged" was kept only for the session on B's phone. |
| Event to the sender? | **None** is documented. The backend sends a push and inbox record only on trigger (`type: "sos"`). The app had no `sos_acknowledged` type: it would have parsed as `unknown`. |
| Sender's data refresh | The alert screen reloaded only on open, after an action, and on pull to refresh: no timer and no resume refresh. The Home banner / bell (`OwnActiveSosController`) re-checked on start, sign-in, resume (30 s throttle) and alert load. |
| user_id → name | Possible: `familyMembersProvider(familyId)` (`GET /families/{id}/members`) gives each member's `userId` and `displayName`. |
| Verdict | **Partly buildable.** The UI, live refresh, name mapping and push/inbox hooks can be built now. The data (who acknowledged) needs the backend (section 6). |

## 3. What was built

All fields below are **expected** and optional. Until the backend sends them,
the app says "Responses are not available yet". It never says "nobody", and it
never fails the alert.

| Piece | File |
|---|---|
| `SosResponses` / `SosResponder`: tolerant parser for `acknowledgements` `[{user_id, name?, acknowledged_at?}]` and `recipient_count`; summary texts | `lib/features/sos/domain/sos_responses.dart` |
| `SosAlert.responses` (null = not available) | `lib/features/sos/domain/sos_alert.dart` |
| Responses section (sender only), names, Retry | `lib/features/sos/presentation/widgets/sos_responses_section.dart`, `.../screens/sos_alert_screen.dart` |
| Live refresh: poll every 15 s, backoff on errors (30 s, 60 s, 2 min max), pause in the background, reload on return, stop on close or resolve; `refresh()` and `responsesError` | `lib/features/sos/presentation/providers/sos_live_controllers.dart` |
| Acknowledgement signal (`sos_acknowledged` push or unread inbox record → reload that alert and the banner) | `lib/features/sos/presentation/providers/sos_acknowledgement_events.dart`, `push_notification_controller.dart` (foreground), `own_sos_resume_checker.dart` (inbox) |
| `sos_acknowledged` type: general category; a tap opens that alert; a data-only push shows fixed text on the general channel | `notification_payload.dart`, `app_notification.dart`, `notification_tap_router.dart`, `sos_push_fallback.dart` |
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

Not changed: the trigger and acknowledge requests, the receiver flow (inbox,
SOS pushes, their channel and text), payment and plan code. The own-SOS
persistence rules are unchanged; responses live in memory only.

## 4. States

Alert screen, **Responses** section (shown only to the member who raised the
SOS):

| Server says | Shown |
|---|---|
| no `acknowledgements` field (today) | "Responses are not available yet" + "Your Safe Circle was alerted. This app cannot show yet who has seen your SOS." |
| `acknowledgements: []` | "Nobody has acknowledged yet" (neutral grey, not green) |
| 2 items + `recipient_count: 3` | "2 of 3 members have acknowledged", then "Rihan acknowledged · 2 min ago" … |
| 2 items, no `recipient_count` | "2 members have acknowledged" (never estimated from the member list) |
| the last reload failed | "Could not check responses" + Retry; the list is hidden (it may be out of date), the alert stays |
| Retry in flight after a failure | "Checking responses…" |

Home banner (second line) and Notifications "Your SOS" item:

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

**Today (backend unchanged)**
1. Raise an SOS → alert screen: "This SOS is active", then **Responses:
   "Responses are not available yet"**. Nothing claims that nobody has
   seen it.
2. B acknowledges: A's screen still says "not available yet". The data does
   not exist.
3. Home banner: "Your SOS is active / Responses not available yet / In
   <circle>. Tap to open…". The Notifications item says the same.

**After the backend ships section 6**
1. Raise an SOS → "Nobody has acknowledged yet".
2. B acknowledges → A's phone shows "Rihan acknowledged your SOS" (the
   server's text; with a data-only push, "Your SOS was acknowledged"). The open
   alert reloads at once: "1 of 3 members have acknowledged" and "Rihan
   acknowledged · Just now". Without the push, the 15 s poll shows it.
3. Home banner: "1 of 3 acknowledged". Notifications: "1 of 3 acknowledged.
   Tap to open it and mark yourself safe."
4. Resolve → polling stops, and the banner and item disappear as before.

## 6. Backend gaps and the message for the backend developer

> The SOS sender currently cannot see that anyone has seen or acknowledged
> their SOS. The app is ready for the following; please add:
>
> 1. In `GET /families/{family}/sos/{sos}` (`data`):
>    `"acknowledgements": [{"user_id": 11, "name": "Rihan", "acknowledged_at": "2026-12-19T10:02:00Z"}]`
>    — always present, an empty array when nobody has acknowledged (never
>    omitted, never null) — and `"recipient_count": 3` (how many members were
>    alerted). Return them to the member who raised the SOS and anyone else
>    already allowed to view the alert. No location or phone numbers needed in
>    the entries.
> 2. When a member acknowledges, send an FCM push to the member who raised it
>    only, with `data: {"type": "sos_acknowledged", "sos_id", "family_id",
>    "acknowledged_by": "<user id>", "recipient_user_id": "<sender id>"}` and a
>    title/body such as "Rihan acknowledged your SOS", on Android channel
>    `eyye24_general`. Also create a matching inbox record with
>    `type: "sos_acknowledged"` and the same `data`.
> 3. Keep acknowledge idempotent (acknowledging twice gives one entry).
>
> Until then the app shows "Responses are not available yet".

Postman check once deployed: A raises an SOS in a test circle, B acknowledges.
With **A's** token, `GET {{base_url}}/families/{{family_id}}/sos/{{sos_id}}`.
The body should contain both fields, with B's `user_id`. Then
`GET {{base_url}}/notifications?per_page=5` should contain a
`sos_acknowledged` record.

## 7. Tests

`test/features/sos/sos_acknowledgement_test.dart` (36 tests) and an updated
banner text in `own_active_sos_test.dart`. Fakes only. No HTTP: the shared
API client records any request, and the tests assert there were none.

* Parser: today's body (not available, alert parses); empty array; int and
  string ids, names, times, duplicates, newest first, `recipient_count` as
  int or string; malformed lists and items mean not available without
  failing the alert; bad counts are ignored; resolve keeps the responses.
* Summary text: none / some / all, singular, with and without
  `recipient_count`, a count below the list; short forms.
* Names: circle name, then server name, then the fallback; "You".
* Plumbing: `sos_acknowledged` is a general category and a tap opens the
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
* Banner and Notifications: summary lines; no claim while checking or after
  a failed check; the signal re-checks an SOS raised moments ago; responses
  are not saved to disk; the Notifications item shows the summary.

## 8. Remaining risks

* **No real data until the backend ships section 6.** Field names are the
  ones requested. If the backend picks other names, the app keeps showing
  "not available yet" until the parser is updated.
* Polling costs one `GET` every 15 s, only while the sender has their own
  active alert open in the foreground.
* A data-only `sos_acknowledged` push that arrives while the app is in the
  background is shown by the background handler, which cannot check
  `recipient_user_id` (same as SOS). The app deletes its FCM token on every
  sign-out, which limits this.
* Relative times ("2 min ago") update on each reload, not every second.
* The receiver's own "You acknowledged" state is still per session.
