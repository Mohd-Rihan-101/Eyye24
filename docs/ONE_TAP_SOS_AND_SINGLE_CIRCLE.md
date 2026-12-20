# One-tap SOS and one Safe Circle per user (2026-12-20)

Branch `feature/one-tap-sos-single-circle`. Not merged; to be tested on a physical phone first.

Labels: **[code]** checked in code, **[docs]** from the API docs, **[assumption]** not confirmed by the backend.

---

## 1. Old flow vs new flow

| Step | Before | Now |
|---|---|---|
| 1 | Home "Send Emergency Alert" | Home "Send Emergency Alert": **the only action needed** |
| 2 | Choose a Safe Circle (radio list) | — removed |
| 3 | Optional message (500 characters) | — removed; a fixed message is sent |
| 4 | "Review Alert" → "Review your alert" screen | — removed |
| 5 | "Send SOS Alert" | — removed |
| 6 | 3-second countdown with Cancel | 3-second countdown with a big **Cancel**, starting at once |
| 7 | Sent / failed screen | Sent / partly sent / failed screen, one row per circle when there are several |

The countdown is kept on purpose. It is the only protection against an accidental press, now that the SOS needs no second tap. Cancel (or Back) during the countdown sends nothing and returns to Home with "Cancelled. Nothing was sent."

The countdown screen always says: "Your Safe Circle will be alerted. This does not contact emergency services." With several circles it says "Your N Safe Circles will be alerted. …".

## 2. Decisions (for the team lead to confirm)

1. **Which circles get the alert.** Every circle the user belongs to, with one `POST /families/{id}/sos` per circle, sent at the same time. This covers circles the user owns and circles they were invited to. The rule is in one function: `sosTargetsFor` in `lib/features/sos/domain/sos_targets.dart`. A partial failure is shown ("Sent to 1 of 2 Safe Circles", with a row for each circle). **Retry** sends only to the failed circles, and only when the user taps it.
2. **"No other members."** A circle whose `members_count` is known and **≤ 1** is skipped and named on the sent screen ("Not sent to X: nobody else is in it yet"). If every circle is like that, nothing is sent, and the screen says "Add a family member first so someone can receive your alert", with **Invite a Family Member**. **[assumption]** `members_count` includes the user and counts only active members. This is not documented. An unknown count never stops a send.
3. **Default message.** `Need emergency help`, always (`sosDefaultMessage`). The API accepts an SOS without a message **[docs]** (FCM-apis.txt API 10: `message` optional), but a fixed text makes the receiver's alert screen clear. The push title and body are written by the backend and are unchanged.
4. **Location.** The search starts when the SOS screen opens. It never prompts and never delays the send. The fix that is ready when the countdown ends (at most 2 minutes old) goes with every circle's alert; if none is ready, the alert goes without it. The sent screen says honestly which happened:
   - "Location included"
   - "Sent without your location. Location permission is off for EYYE24." / "Location is turned off on this phone." / "Your phone could not find it in time."
   - "Location included in some of the alerts" (after a retry)

   If location is off, a small **Allow Location** / **Open Settings** / **Turn On Location** button appears **after** the send, never before it.
5. **Double sends.**
   - The countdown ends only once.
   - The send controller allows one send at a time.
   - A second SOS screen (for example a double tap on the Home card pushing `/sos` twice) cannot get the screen lock. It removes its own route and sends nothing.
   - Back is blocked while sending.
   - App resume never sends.
   - A failed send is never repeated automatically. After "may have been sent", Retry asks for confirmation first.
6. **App in the background during the countdown.** The countdown keeps running. It is not cancelled by leaving the app. Please confirm this is wanted.
7. **Owner unknown.** While the circle list is loading, after it fails, or when a circle has no `is_owner`, the app does **not** guess. It neither offers Create nor says "You already have a Safe Circle". It shows "EYYE24 could not check whether you already have a Safe Circle…" with **Try Again**.
8. **The development demo** (`SosScreen`, development builds with demo mode only) is unchanged. It sends nothing, and production can never show it.

## 3. States of the SOS screen (`/sos`, `SosLiveScreen`)

| State | When | What is sent | Actions |
|---|---|---|---|
| Getting your Safe Circle… | The circle list is still loading | Nothing (yet) | Cancel |
| Your alert was not sent | The circle list failed to load and there is no circle to use | Nothing | Try Again, Close |
| Create your Safe Circle first | The user is in no circle | Nothing | Create Safe Circle (→ `/family/create`), Close |
| Add a family member first… | Every circle has `members_count ≤ 1` | Nothing | Invite a Family Member (→ `/family/invite` for that circle), Close |
| Countdown 3-2-1 | Otherwise, at once | Nothing until 0 | **Cancel** (and Back) → Home |
| Sending… | At 0 | One request per target circle | Back is blocked |
| SOS alert sent | Every request confirmed | — | View Alert (one circle) or View per row (several), Done |
| Sent to N of M Safe Circles | Some confirmed, some failed | — | **Retry** (failed circles only), View per row, Done |
| Your alert was not sent / may not have been sent | All failed | — | Send Again (not after a 401), Close |
| 401 | The token was rejected | — | The session ends; the router opens Login |

Kept unchanged:
- `OwnActiveSos` is saved for every confirmed alert, at once, even if the screen is left.
- The Home "Your SOS is active" banner and the bell.
- The resume check.
- "View Alert" → SOS Alert screen with "I'm Safe — Resolve".
- Fixed error texts.
- Production always real.
- The receiver inbox and push handling, and notification settings.

## 4. One Safe Circle per user

Owner detection is `FamilyState.ownsCircle`, from the backend's `is_owner` only:
- **true** if any circle has `is_owner: true`;
- **false** if the list is loaded and every circle has `is_owner: false` (or there is no circle);
- **null** (unknown) otherwise.

| Create entry point | File | Behaviour now |
|---|---|---|
| Safe Circle tab, pinned "Create Family Group" bar | `safe_circle_screen.dart` | Only when `ownsCircle == false`. Otherwise the end of the list shows "You already have a Safe Circle. You can add members to it." with **Open My Safe Circle** (→ that circle's dashboard), or the "could not check" notice. |
| Safe Circle tab, empty state "Create Family Group" | `safe_circle_screen.dart` | Shown only with no circle (so the user owns none). Unchanged. |
| Home Safe Circle card, empty state "Create Safe Circle" | `safe_circle_summary_card.dart` | Shown only with no circle. Unchanged. |
| Plan Status, "No Safe Circle yet" → "Create Safe Circle" | `plan_status_screen.dart` | Shown only with no circle. Unchanged. |
| Onboarding "Create or Join", "Create Family" | `family_setup_screen.dart` | Only when `ownsCircle == false`, otherwise the notice. **Join Family stays.** (No screen navigates here today; it is reachable only by route.) |
| `/family/create` form (also a deep link) | `create_family_screen.dart` | The form only when `ownsCircle == false` (or a create is in flight); a spinner while loading; otherwise the notice. |
| `/family/setup/create` form (also a deep link) | `family_setup_create_screen.dart` | Same. |
| SOS "Create your Safe Circle first" | `sos_live_screen.dart` | Shown only with no circle. |
| `FamilyController.createGroup` | `family_controller.dart` | An owner never sends `POST /families`; it shows the one-circle message. |

Also:
- **Not limited:** Pending invitations, accepting an invitation, Join with a code.
- **Existing accounts with several owned circles** keep and see all of them. Nothing is deleted or merged. They just cannot create another.
- **Backend refusal of a create (409 / 403 / 422).** The server's own message is shown when it sends one. Otherwise the app shows "You already have a Safe Circle. You can add members to it." (409) or "You can't create a Safe Circle right now." (403). Nothing is added locally. After a 403 or 409 the circle list is read again, so every entry point picks up the change.
- **The app-side limit is only a convenience.** Another client, an old app version or a direct API call can still create more circles until the **backend enforces it**.
- The form keeps showing while its screen animates away after a successful create (`oneCircleFormAllowed`). This is a defensive guard: the tests show no flash with or without it.

## 5. Tests

`flutter analyze`: no issues. `flutter test`: **1781 passed, 22 skipped, 0 failed.**

New:
- `test/features/sos/sos_live_flow_test.dart`, group "one-tap sending" (16 tests):
  - tap → countdown → one send with the default message; Cancel and Back send nothing and return Home
  - a double tap on the Home card makes one screen and one send; Back while sending and app resume send nothing more
  - `OwnActiveSos` is remembered
  - no circle → "Create your Safe Circle first"; alone in the circle → the add-member screen; the list fails to load → not sent
  - several circles (with a skipped alone circle); partial failure with Retry of only the failed circle
  - 422 / timeout / 500 texts; View Alert
- `test/features/sos/sos_ui_test.dart`, group "one-tap screens: layout": countdown, partial-sent, no-circle and alone screens on 320×560 with 2× text.
- `test/features/family/one_circle_limit_test.dart` (28 tests):
  - owner detection (loading / error / null = unknown)
  - an owner never calls create
  - 409 / 422 / 403 refusals are shown, with nothing added locally
  - every entry point for owner, legacy multi-owner, invited-only, unknown and no circle; deep links to both create forms
  - joining is not limited; no flash after a create

Changed (each marked `CHANGED 2026-12-20` in the file):
- `sos_live_flow_test.dart`: the two "flag on" route tests now expect the countdown screen. The old "sending" group (compose → review → Send SOS Alert, circle choice, message) was replaced by the group above.
- `sos_real_mode_test.dart`: the send helper no longer taps Review / Send SOS Alert. The texts "Included in the alert" / "Not included" became "Location included" / "Sent without your location…". The location prompts are checked **after** the send instead of on the removed compose step. The production route tests cancel the countdown at the end.
- `sos_ui_test.dart`: the 5 compose-step tests (circle radio list, message field, Review Alert with the keyboard) were removed with the UI they tested.
- `own_active_sos_test.dart` and `sos_delivery_fixes_test.dart`: `send(familyId:)` → `sendToCircles([...])`. The F5 warm-up test no longer taps Review / Send SOS Alert.
- `home_screen_test.dart`: the SOS-card test now expects the one-tap screen ("Create your Safe Circle first" for an account without a circle).
- `safe_circle_screen_test.dart` and `family_navigation_test.dart`: test circles now say `isOwner: false`, because Create is offered only when the user is known not to own a circle.

## 6. Remaining risks

- `members_count` meaning is unconfirmed (decision 2). If it does **not** include the user, a circle with exactly one other member would be skipped. Please confirm with the backend before release.
- Sending to every circle alerts invited circles too (for example a member of a friend's circle). Please confirm decision 1.
- The countdown keeps running in the background (decision 6).
- The one-circle limit is app-side only until the backend enforces it.
- A user with circles but no `is_owner` in the response can never create from the app (the safe side).
- Not tested on a physical phone yet.

## 7. Message for the backend developer

"Please enforce on the server that a user can create only ONE Safe Circle (family): POST /families must return a clear error (422 or 409 with a readable message such as 'You already have a Safe Circle') if the user already owns one. Existing users who already own several circles must keep them. Invitations to join other circles are not limited."

Two more questions:
1. Does `members_count` in `GET /families` include the user themselves? Does it count pending (not yet accepted) members?
2. Is `is_owner` always present in `GET /families`?
