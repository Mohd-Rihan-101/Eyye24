# Safety Reminder: frontend (eyye24_app)

Branch `feature/safety-reminder-realtime`, 2026-12-21. This connects the Safety Reminder screen and Home card to the backend API in `eyye24-Backend/Api Docs/SAFETY-REMINDER-APIs.txt`. The design is in [SAFETY_REMINDER_DESIGN.md](SAFETY_REMINDER_DESIGN.md). Where this document differs from the design, the API doc wins: the notification types are `safety_reminder_due` and `safety_check_missed`, and the channel is `eyye24_general`.

## What changed

- The reminder is no longer kept only in memory. Everything shown comes from `GET/PUT /safety-reminder` and `POST /safety-reminder/check-in`.
- The notice "Your schedule is kept in the app for now. Reminder notifications are not sent yet." has been removed. A status line now says what will actually happen (a reminder push at the due time, and a Safe Circle alert after `grace_minutes`).
- Two new notification types are routed and shown in the inbox.
- There is **no new build flag**. A `404` from these endpoints means "not deployed yet", and the screen then says so (see below).
- Not touched: `EYYE24_SAFETY_CHECK_API`, `SafetyCheckRemoteDataSource` / `safety_check.dart` / `safety_check_providers.dart` (the old per-circle client), SOS, payments and plan code.

## Files

| File | Role |
|---|---|
| `lib/features/safety_reminder/domain/safety_reminder.dart` | `SafetyReminder` (server fields incl. optional `configured`, + `clockOffset`), `isConfigured`, `SafetyReminderStatus` (`off/ok/due/missed`), `ReminderInterval.fromHours`, strict `fromJson`, cache JSON, `statusAt()` |
| `lib/features/safety_reminder/data/safety_reminder_remote_data_source.dart` | HTTP calls and strict parsing; `SafetyCheckInResult` (`replayed`) |
| `lib/features/safety_reminder/data/safety_reminder_local_store.dart` | Per-user cache of the last server state, and the queued `PendingCheckIn`; `generateUuidV4()` (no new package) |
| `lib/features/safety_reminder/data/safety_reminder_repository.dart` | Remote + local store; check-in retry with the same uuid (`RetryPolicy`, idempotent) |
| `lib/features/safety_reminder/presentation/providers/safety_reminder_controller.dart` | `SafetyReminderController extends AsyncNotifier<SafetyReminderState>` (`safetyReminderProvider`), providers, outcomes |
| `lib/features/safety_reminder/presentation/screens/safety_reminder_screen.dart` | Screen states: loading, error + Retry, not available, data (stale / queued / due / missed notices) |
| `lib/features/home/presentation/widgets/safety_reminder_card.dart` | Card takes `AsyncValue<SafetyReminderState>` + `onRetry` |
| `lib/features/notifications/...` | `NotificationType.safetyReminderDue` / `safetyCheckMissed`, `AppNotificationCategory.safetyCheckMissed`, tap destinations, list item style, refresh on resume |
| `lib/core/router/*`, `family_dashboard_screen.dart` | `RoutePaths.familyDashboardFor(familyId, missedCheckInUserId:)`; the dashboard can be opened by URL and shows a missed check-in notice |
| `lib/core/network/api_endpoints.dart` | `safetyReminder`, `safetyReminderCheckIn` |

## Behaviour

### Loading

`build()` watches the signed-in user id and calls `GET /safety-reminder`. It rebuilds on login, logout and account switch, so one account never sees another account's reminder.

| Answer | State |
|---|---|
| 200 | `reminder` from the server. The copy is cached on the device per user id. |
| no connection / timeout / 429 / 5xx | The cached copy with `isStale: true` (Home shows "(offline)", the screen shows "Can't reach the server…"). With no cached copy, an error: Home shows "Couldn't load your reminder" + Retry, the screen shows `AppErrorView` + Retry. |
| 404 | `SafetyReminderState.unavailable()`. The screen shows "Safety Reminder isn't available yet" and has no controls. Home shows the same line with a disabled button. No data is invented. |
| 401 | `expireSession()`; the router goes back to Login. |

Riverpod's automatic retry is turned off for this provider (`retry: (_, _) => null`): a `401` must not repeat, and reloads already happen through Retry, on resume (throttled to 30 s, from `InboxResumeRefresher`, only if the provider already exists), when the screen opens, and after a reconnect.

**Home after a restart:** the card shows the server's `enabled`, `interval_hours` and `next_due_at` ("Every 12 hours · Next check-in Today, 10:00 PM"), or "Check-in due now" / "Missed check-in · Check in now". "Set your first reminder" appears only when the reminder was never set up (see "Configured" below).

### Configured ("never set up" vs "turned off")

`SafetyReminder.isConfigured` reads the server's `configured` boolean (in `GET`, `PUT` and check-in responses):

| `configured` | Home card | Screen |
|---|---|---|
| `false` | "Set your first reminder", button "Set Reminder" | First setup: switch starts on, status "Not set", Save enabled |
| `true`, `enabled: false` | "Reminder is turned off", button "Edit Reminder" | Switch **off**, the saved interval selected, status "Off", nothing to save |
| `true`, `enabled: true` | Interval + next check-in (or due / missed), badge "Active" | Switch on, status from the server |
| missing (older backend) | as before: configured when `enabled` or any history (`last_check_in_at`, `missed_alert_sent_at`) | as before |

- Parsing is strict: a missing field is `null` (the fallback above), anything other than a bool is a `ServerException`.
- A `PUT` reply with `configured: false` is not a confirmation of the save (the server always answers `true` there).
- The optimistic save sets `configured: true` (when the backend sends the field), and a failed save rolls back to the previous value.
- The device cache stores the field; a copy cached before the field existed loads with it missing.

### Save (`PUT`)

The save is optimistic. The screen pops at once and Home shows the new settings. The optimistic state follows the server rules: enabling or changing the interval starts a new cycle now (using the server clock), sending the same settings again changes nothing, and turning it off clears `next_due_at`. The server reply then replaces the state, and the response must echo the settings that were sent.

When the save fails, the previous state comes back and a SnackBar explains why: offline, `422` (the server's message), `404` (switches to not available), `401` (signed out), or another error. After a timeout or a 5xx the app also reloads quietly, because the save might have been applied. **Settings are never queued offline.**

### Check-in (`POST`)

- **One `check_in_uuid` per button press**, a v4 uuid from `Random.secure()`. It is **written to the device before the request**, so a press survives a dropped connection or the app being killed.
- The check-in is optimistic: last = server-now and next = server-now + interval while the request runs.
- `RetryPolicy` (3 attempts, 2 s / 4 s backoff) retries a connection failure, a timeout, a `429` or a `502`/`503`/`504` **with the same uuid**. This is safe because the endpoint is idempotent per uuid.
- `201` or `200` with `replayed: true`: the server state replaces the local one and the queued copy is deleted. A replay shows "Check-in already recorded."
- Still failing (offline / timeout / 429 / 5xx / unreadable reply): **queued**. The optimistic values roll back (nothing is recorded yet) and the screen says "Your check-in from … hasn't been sent yet". The button becomes "Send Check-In Again", and pressing it re-sends **the same uuid**. A queued check-in is also sent on reconnect (`connectivitySignalProvider`), on resume, and after every load, including the next app start.
- `409` (reminder off): the check-in is dropped, the reminder shows as off, and the app reloads.
- `422` / other 4xx: rolled back and dropped.
- `404`: switches to not available.
- `401`: the session expires. The queued copy stays on the device for that account and is sent after it signs in again.
- The server sets `checked_in_at` when the request arrives, so a queued check-in is recorded at send time, not at press time.
- No location is sent with a check-in, and a check-in never asks for location permission.

### Server clock

`clockOffset = server_time − device time when the reply arrived`. The optimistic times use it, and so does `statusAt(now)`: this moves `ok` to `due` to `missed` on the server's clock between reloads and never goes back below the status the server reported.

## Notifications

| `type` | Inbox | Tap |
|---|---|---|
| `safety_reminder_due` | category "Safety reminder" (alarm icon) | `go('/')` then `push('/safety-reminder')`. The screen reloads when it opens. |
| `safety_check_missed` | new category "Missed check-in" (red person icon). It is **not** styled as SOS: no URGENT tag, no SOS status lookups. | `go('/safe-circle')` then `push('/family/dashboard?family_id=<id>&missed_user_id=<subject>')`. The dashboard loads the circle and members with the user's token, and the notice names the member **from that list** ("Rahul missed a safety check-in…"). An invalid `family_id` opens Safe Circle alone; an invalid `subject_user_id` drops only the pointer. The payload's `latitude`/`longitude` are never used. |

Both types use the existing `recipient_user_id` wrong-account guard and `notification_id` mark-read in `NotificationTapRouter`. Matching is exact: `safety_reminder` and `safety_checkin_missed` (the design's names) are `unknown`.

**Channel `eyye24_general`, verified:** it is created at start-up (`local_notification_presenter.dart`, loop over `AppNotificationChannel.values`), it is the manifest default (`AndroidManifest.xml`, `default_notification_channel_id`), and backend `FcmService` sends every non-SOS push on it. Foreground pushes of these types are shown on it.

## Pointing the app at a local backend (physical phone)

The app already has a dart-define for this, `API_BASE_URL` (`lib/core/config/app_config.dart`; default `https://eyye24.com/api/v1`). Nothing needs to be hard-coded.

1. Create `dart_defines/local_backend.local.json`. `dart_defines/*.local.json` is already in `.gitignore`, so the file stays on your machine. Use your PC's LAN IP and include `/api/v1`:
   ```json
   {
     "API_BASE_URL": "http://192.168.1.50:8000/api/v1",
     "EYYE24_NOTIFICATION_INBOX_API": "true"
   }
   ```
2. Start the backend so the phone can reach it (same Wi-Fi network, and allow port 8000 through the Windows firewall):
   `cd eyye24-Backend && DB_URL="mysql://root:@127.0.0.1:3306/eyye24_db" /c/xampp/php/php.exe artisan serve --host=0.0.0.0 --port=8000`
3. Run: `flutter run --dart-define-from-file=dart_defines/local_backend.local.json`
4. **Cleartext HTTP is blocked by Android by default** (the app sets no `usesCleartextTraffic` and has no network security config), so step 3 fails with `http://`. Two options:
   - **No code change (recommended):** put an HTTPS tunnel in front of `artisan serve`, for example `cloudflared tunnel --url http://localhost:8000`, and use the `https://…/api/v1` URL it prints.
   - **Smallest code change (proposed, not applied):** add `android:usesCleartextTraffic="true"` to an `<application>` element in `android/app/src/debug/AndroidManifest.xml`. That manifest is merged into **debug builds only**; release and profile builds keep cleartext blocked.
5. Pushes and the scheduler on a local backend: run `php artisan queue:work`, then either `php artisan schedule:work` or `php artisan safety-reminders:process` by hand. A push only reaches the phone after the FCM project mismatch in [PUSH_DIAGNOSIS.md](PUSH_DIAGNOSIS.md) is fixed. Without that fix you will still see inbox records (enable `EYYE24_NOTIFICATION_INBOX_API` as above).

To test a reminder quickly, set `next_due_at` in the **local** `safety_reminders` row to a time in the past, then run the command.

## Known limits

- Against an **older backend without `configured`**, "off and no history" still looks like "never set up" (Home shows "Set your first reminder"). The current backend sends the field, so this only affects a server that has not been updated.
- The screen does not tick: `statusAt` is evaluated on each rebuild (reload, resume, interaction), not on a timer.
- No local-notification fallback, as the design recommends.
- The missed alert opens the circle, not a member's location screen: `MemberDetailScreen` needs a `FamilyMember` object in `extra`, and a URL cannot carry one.

## Tests

| File | Covers |
|---|---|
| `test/features/safety_reminder/safety_reminder_remote_data_source_test.dart` | GET / PUT / POST bodies and parsing, defaults with no row, `configured` (false / true + disabled / true + enabled / missing / not a bool; PUT turning off; PUT answering `false`; check-in response), malformed data, the 404/401/409/422 mapping, replay, a uuid mismatch, uuid generation |
| `test/features/safety_reminder/safety_reminder_test.dart` | Domain (`statusAt` with clock offset, cache round trip, `configured` in the cache and an older cache without it, `isConfigured` fallback); notifier (load, configured + disabled incl. from cache after a restart, optimistic first save → configured and turning off keeps it, failed first save rolls back, field missing stays missing, stale cache after a restart, error + Retry, 404, 401, optimistic save + rollback ×3, optimistic check-in, offline queue with the same uuid, flush on reconnect, a lost response that comes back as a replay, the queue surviving a restart, 409, 422, 404, resume throttle); screen (the four `configured` cases: switch, selected interval, status, Save; small screen, no old notice, not available, Retry, check-in, missed, queued, save failure); Home card states incl. the four `configured` cases |
| `test/features/safety_reminder/safety_reminder_notifications_test.dart` | Exact type parsing, categories, tap destinations (valid and invalid ids), the inbox row, the dashboard notice |
| `test/features/safety_reminder/safety_check_remote_data_source_test.dart` | Unchanged for the old client. Its UI test now asserts that the check-in uses the reminder API and makes no request through the shared client (old flag off and on). |
| `test/features/home/home_screen_test.dart` | Uses `safetyReminderOverrides(FakeSafetyReminderRemote())`; the save → Home card flow now goes through the fake API |

Results on 2026-12-21: `flutter analyze`: no issues. `flutter test`: 1842 passed, 22 skipped, 0 failed (before the change: 1784 passed, 22 skipped).
