# Safety Reminder: audit and production design

Read-only audit of `eyye24_app` and `eyye24-Backend` (`main` @ `22599f3`), 2026-12-21. No code was changed in either repo. Backend paths are relative to `eyye24-Backend/`; app paths are relative to `eyye24_app/`. Backend style follows [BACKEND_CONVENTIONS.md](BACKEND_CONVENTIONS.md) (Style B, "compact").

> **Update 2026-12-27:** the ring before a missed check-in, loud circle alerts, quiet hours and the removal of coordinates from the push are in [SAFETY_CHECKIN_RING.md](SAFETY_CHECKIN_RING.md). Where this older design differs, that document applies.

**Short version:** the screen is a UI mock with state in memory only. The backend has a one-method `SafetyCheckController` that saves a per-circle `safe` / `need_help` row and does nothing else: no push, no schedule, no reminder settings. The app has a client for it behind a compile-time flag that is off, and no screen calls it. Nothing in the backend runs on a schedule, and no queue worker is confirmed. Reminders and missed check-in alerts need new tables, three endpoints, one artisan command, a cron entry and a queue worker, on top of the FCM project fix that is already pending.

---

## Part 1: Flutter today

### 1.1 Files

| File | What it does |
|---|---|
| `lib/features/safety_reminder/domain/safety_reminder.dart` | `ReminderInterval` (6/12/24 h, `label` "Every N hours"), immutable `SafetyReminder` (`isConfigured`, `enabled`, `interval`, `nextCheckInAt`, `lastCheckInAt`, `isActive`), `formatCheckInTime()` ("Today, 6:30 PM"). |
| `lib/features/safety_reminder/presentation/providers/safety_reminder_controller.dart` | `SafetyReminderController extends Notifier<SafetyReminder>`, exposed as `safetyReminderProvider`. `save()` sets `next = now + interval` (or null when off). `checkIn()` sets `last = now` and `next = now + interval`. **In memory only**: lost on app restart. |
| `lib/features/safety_reminder/presentation/screens/safety_reminder_screen.dart` | The toggle and interval chips are a draft until **Save Reminder**, which calls `save()` and pops. `_StatusCard` shows Interval / Next check-in / Last check-in and the "I'm Safe — Check In" button (only while active). A fixed `AppNotice` says: "Your schedule is kept in the app for now. Reminder notifications are not sent yet." |
| `lib/features/home/presentation/widgets/safety_reminder_card.dart` | Home card: "Set your first reminder" / "Reminder is turned off" / "Every N hours · Next check-in …". Its button opens the screen. |
| `lib/features/home/presentation/screens/home_screen.dart:69,203-205` | Watches `safetyReminderProvider` and pushes `RoutePaths.safetyReminder`. |
| `lib/core/router/route_paths.dart:84-90`, `app_router.dart:296-297` | Route `/safety-reminder` → `SafetyReminderScreen`. No path parameters. |
| `lib/features/safety_reminder/domain/safety_check.dart` | `SafetyCheckStatus` (`safe`, `need_help`) and `SafetyCheckIn.fromJson` for the backend `201` (`checkin_id`, `family_id`, `user_id`, `status`, `checked_in_at`). It throws on a missing field and never fills one in. |
| `lib/features/safety_reminder/data/safety_check_remote_data_source.dart` | `POST /families/{id}/safety-check` with `{status}`. It checks the envelope and that `family_id` and `status` match. It never retries. |
| `lib/features/safety_reminder/presentation/providers/safety_check_providers.dart` | `safetyCheckApiEnabledProvider` ← `AppConfig.safetyCheckApiEnabled` (`--dart-define=EYYE24_SAFETY_CHECK_API`, **default off**, `app_config.dart:73-79`). `safetyCheckRemoteDataSourceProvider` is null while the flag is off. **Nothing reads it.** |
| `lib/core/network/api_endpoints.dart:105-109` | `familySafetyCheck(familyId)`. |
| `lib/features/settings/.../app_preferences_controller.dart:9,23,32` and `notification_settings_screen.dart:224-226` | A "Safety reminders" toggle that maps to the server preference key `safety_reminder` (`PATCH /notifications/preferences`). |
| `lib/features/notifications/domain/app_notification.dart:9-16`, `notification_list_item.dart:30` | `AppNotificationCategory.safetyReminder` exists for the UI, but `fromType()` never produces it: there is no `NotificationType` for it yet. |

### 1.2 What is faked

- All state is in memory. There is no `flutter_secure_storage` or `sqflite` write and no backend call.
- **Next check-in** is computed on the device and does nothing: no local notification is scheduled and no push is sent.
- **Last check-in** is a local timestamp. The "I'm Safe" button tells no one.
- `isConfigured == false` on every cold start, so Home shows "Set your first reminder" after every restart.
- The backend client exists but is unused, and its flag is off.

### 1.3 Tests

- `test/features/safety_reminder/safety_reminder_test.dart`: 3 tests (time label, save/turn-off schedule, screen fits a small screen).
- `test/features/safety_reminder/safety_check_remote_data_source_test.dart`: 13 tests of the unused client.
- `test/features/home/home_screen_test.dart`: routes to the real screen (`:107,124`).
- `test/features/settings/notification_preferences_server_test.dart`: covers the `safety_reminder` preference key.

### 1.4 Local notifications, permissions and background limits

- Packages: `firebase_messaging ^16.7.0`, `flutter_local_notifications ^22.3.2`. The `timezone` package is **not** included, and `zonedSchedule` is not used anywhere. The app only uses `show()`, which displays a notification immediately.
- `AndroidManifest.xml` declares `POST_NOTIFICATIONS`, location and `FOREGROUND_SERVICE(_LOCATION)`. **No** `SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM`, **no** `RECEIVE_BOOT_COMPLETED`, and no `ScheduledNotificationReceiver` / `ScheduledNotificationBootReceiver`. Scheduled local notifications would not survive a reboot today, and exact timing is not possible.
- Channels (`lib/features/notifications/domain/push_message.dart:43-53`): `eyye24_general` (high importance, the manifest default at `AndroidManifest.xml:62-63`) and `eyye24_sos_alerts_v2` (max importance).
- Background isolate (`data/firebase_background_handler.dart`): a push with a `notification` block is shown by the OS. A data-only push is shown only when it is an SOS.

### 1.5 How FCM taps are routed

- `PushNotificationController` listens to `onMessageOpenedApp` and `getInitialMessage()` (`push_notification_controller.dart:103,128`), and the local-notification tap callback. All three go to `NotificationTapRouter.handleTap`.
- `NotificationTapRouter` (`presentation/notification_tap_router.dart`) holds the tap until the session is authenticated and onboarded and the router has left `/auth/*`. It drops a tap whose `recipient_user_id` belongs to someone else. It marks `data.notification_id` read, then calls `resolveNotificationDestination()`: `family_invitation` → Safe Circle + invitations, `sos` → Home + SOS detail, **anything else → Home**.
- `NotificationType` (`domain/notification_payload.dart`) knows only `family_invitation` and `sos` (alias `sos_alert`). Any other value parses as `unknown`.
- Foreground pushes with a `notification` block are added to the Notification Center and shown on `eyye24_general` (or the SOS channel).

---

## Part 2: Backend today

### 2.1 `SafetyCheckController` and `SafetyCheckin`: exactly what they do

`app/Http/Controllers/Api/SafetyCheckController.php` has **one method**:

```php
public function store(Request $r, FamilyGroup $family, FamilyAccess $access): JsonResponse
{
    $access->active($family, $r->user()->id);                          // 403 if not an active member
    $v = $r->validate(['status' => 'required|in:safe,need_help']);     // 422
    $check = SafetyCheckin::create([...family_group_id, user_id, status, 'checked_in_at' => now()]);
    return response()->json([... 'checkin_id','family_id','user_id','status','checked_in_at'], 201);
}
```

- Route: `POST /api/v1/families/{family}/safety-check` (`routes/api.php:211-215`), inside `auth:sanctum`, **no throttle**.
- It is **only an insert**. There is no notification to anyone, `need_help` triggers nothing, there is no idempotency (each call adds a row), no location, and no read or list endpoint.
- It is scoped to a circle, not to a user. One check-in in the app would need one call per circle.
- Model `app/Models/SafetyCheckin.php`: `$table = 'safety_checkins'`, `$guarded = []`, cast `checked_in_at` → datetime. No relations.
- Table (`database/migrations/2026_10_19_000001_create_eyye24_fcm_tables.php:75-82`): `id`, `family_group_id` FK cascade, `user_id` FK **without cascade**, `status string(24)`, `checked_in_at timestamp`, timestamps. **No index** other than the FKs.
- Documented in `Api Docs/FCM-apis.txt` (API 12), `API_EXAMPLES-FCM.txt:52-54` and the 18-API Postman collection.
- **Not used by this feature.** The Safety Reminder screen never calls it, and the app client is behind a flag that is off. In the local dev snapshot, rows have not been checked (the DB is a dev copy, see the memory note). Production use is unknown; ask the backend developer.

### 2.2 Other related backend pieces

- **No reminder settings exist anywhere**: no table, no endpoint, no column on `users`.
- `NotificationPreferenceController.php:13` lists `safety_reminder` as a preference type (default `true`). **`NotificationService` never reads preferences** (grep: no use of `NotificationPreference` outside its own controller and model), so today every preference is stored and ignored.
- `PlanSeeder.php:41` lists "Safety Reminders" as a feature of the Trial plan. Nothing in the API gates features by plan.
- `users` has no timezone column. The app timezone is `UTC` (`config/app.php:68`).

### 2.3 Scheduler and commands

- `app/Console/` **does not exist**. `routes/console.php` contains only the stock `inspire` command. `bootstrap/app.php` has no `withSchedule()`.
- **No scheduled task exists today.** `schedule:run` would do nothing even if cron called it, and there is no evidence that a cron entry exists on the server.
- Queue: `QUEUE_CONNECTION=database`. `DeliverFcm` is a `ShouldQueue` job, so **every push waits for a `queue:work` process**, which is not confirmed to run in production ([PUSH_DIAGNOSIS.md](PUSH_DIAGNOSIS.md)).

### 2.4 `NotificationService` / `FcmService` (to reuse)

- `NotificationService::notify($userId, $type, $title, $body, $data)` creates a `user_notifications` inbox row, merges `type` and `notification_id` into `data`, and creates a `notification_deliveries` row and a `DeliverFcm` job (`afterCommit`) **for each active device with a token**. With no device, it still creates the inbox row and sends no push. Reuse it unchanged for both new pushes.
- `FcmService::send()` stringifies `data` and picks the Android channel: `type === 'sos'` → `eyye24_sos_alerts_v2`, **everything else → `eyye24_alerts`**. **The app has no `eyye24_alerts` channel.** Android then falls back to the manifest default `eyye24_general`. This works by accident, and it would put a missed check-in alert on the ordinary channel.
- `FcmService` throws `RuntimeException` on HTTP failure, never `FcmSendException`, so `DeliverFcm`'s `catch (FcmSendException)` never runs. Every failure is retried 3 times and then marked `RETRIES_EXHAUSTED`, and an `UNREGISTERED` token is never deactivated. This already appears in the do-not-copy list in BACKEND_CONVENTIONS.md. It matters more here because reminders will be the highest-volume push.
- **FCM project mismatch** (backend `eyye24-48ce8-9b19a` vs app `eyye24-48ce8`, [PUSH_DIAGNOSIS.md](PUSH_DIAGNOSIS.md)): until the backend developer fixes it, no backend push reaches the app.

### 2.5 Location (for the missed check-in alert)

- `user_latest_locations` (one row per user: `latitude`, `longitude`, `accuracy`, `recorded_at`, model casts to float).
- Visibility rule, `LocationController::canSee()` (`:44-60`): a member may see another user's location only if that user has `location_settings.tracking_enabled && sharing_enabled` **and** `family_location_shares.sharing_enabled` for that circle. **The missed alert must apply the same rule for each circle**, or it would reveal a location that the user has hidden from that circle.

### 2.6 Account deletion

`AccountDeletionService` only inserts into `account_deletion_requests`. Nothing processes the requests yet. `User` uses soft deletes. A deleted or pending-deletion user must therefore be excluded explicitly; foreign key cascades will not do it.

---

## Part 3: Design proposal

### 3.1 Tables

#### `safety_reminders` (new): one row per user

| Column | Type | Notes |
|---|---|---|
| `id` | `id()` | |
| `user_id` | `foreignId()->unique()->constrained()->cascadeOnDelete()` | one per user |
| `enabled` | `boolean()->default(false)` | |
| `interval_hours` | `unsignedTinyInteger()->default(12)` | validated `in:6,12,24` |
| `next_due_at` | `timestamp()->nullable()` | null while disabled |
| `last_check_in_at` | `timestamp()->nullable()` | |
| `last_reminded_at` | `timestamp()->nullable()` | reminder claim for the current cycle |
| `missed_alert_sent_at` | `timestamp()->nullable()` | missed-alert claim for the current cycle |
| timestamps | | |
| index | `['enabled', 'next_due_at']` | the scheduler's scan |

A **cycle** is identified by `next_due_at`. A claim column counts for the current cycle only when it is `>= next_due_at`. A check-in or settings change moves `next_due_at` forward, and that automatically "resets" both claims without clearing them. The old values stay as history.

#### Check-in history: reuse `safety_checkins`, with changes

The existing table is the natural history (one row per check-in), and nothing in the app uses it yet. It is per-circle, has no idempotency key and has a non-cascading `user_id`. Proposed changes:

| Change | Why |
|---|---|
| `family_group_id` → nullable | a reminder check-in belongs to the user, not to a circle |
| `user_id` FK → `cascadeOnDelete()` | otherwise it blocks a future hard delete of a user |
| `+ source string(16)->default('circle')` | `circle` (old endpoint) or `reminder` |
| `+ check_in_uuid uuid()->nullable()` + `unique(['user_id','check_in_uuid'])` | idempotency (MySQL allows several NULLs, so old rows stay valid) |
| `+ latitude/longitude decimal(10,7)->nullable()`, `accuracy decimal(9,2)->nullable()` | optional location sent with the check-in |
| `+ index(['user_id','checked_in_at'])` | history reads |

The old `POST /families/{family}/safety-check` keeps working unchanged (it writes `source = circle`). If the backend developer prefers not to change an existing table, the alternative is a new `safety_reminder_checkins` table with the same columns and `safety_checkins` left as it is. The API below does not change either way.

#### Migrations (listed separately, Style B, `$t`, hand-numbered)

1. `2026_12_xx_000001_create_safety_reminders_table.php`: creates `safety_reminders` as above; `down()` drops it.
2. `2026_12_xx_000002_add_reminder_fields_to_safety_checkins_table.php`: `->nullable()->change()` on `family_group_id`, then `dropForeign(['user_id'])` and re-add it with cascade, add `source`, `check_in_uuid`, `latitude`, `longitude`, `accuracy`, the unique key and the index. `down()` reverses all of it. (Laravel 13 supports `->change()` natively. Test on MySQL; per conventions §10, sqlite may not run every migration.)
3. Models: `app/Models/SafetyReminder.php` (`$table`, `$guarded = []`, casts: `enabled` boolean, all `*_at` datetime, `interval_hours` integer). `SafetyCheckin` gains casts for `latitude`/`longitude`/`accuracy` → `float`.

### 3.2 API contract

All routes go inside `v1` + `auth:sanctum`, under a new boxed comment **"Safety Reminder"** next to "Safety Check". There is no `{family}` in the path because the reminder belongs to the user, so there is no `FamilyAccess` check. Authorization is "the signed-in user's own row only": the user id always comes from `$r->user()`, and no id is accepted from the client. New `SafetyReminderController` in `App\Http\Controllers\Api`, with a private `data(SafetyReminder $s)` helper that builds the response.

```php
Route::get('/safety-reminder', [SafetyReminderController::class, 'show']);
Route::put('/safety-reminder', [SafetyReminderController::class, 'update'])->middleware('throttle:30,1');
Route::post('/safety-reminder/check-in', [SafetyReminderController::class, 'checkIn'])->middleware('throttle:30,1');
```

**Shared `data` shape** (`toISOString()` dates, UTC; `null` where there is no value):

```json
{
  "enabled": true,
  "interval_hours": 12,
  "next_due_at": "2026-12-21T22:00:00.000000Z",
  "last_check_in_at": "2026-12-21T10:00:00.000000Z",
  "status": "ok",
  "missed_alert_sent_at": null,
  "grace_minutes": 60,
  "server_time": "2026-12-21T10:00:05.000000Z"
}
```

`status` is computed, not stored: `off` (disabled), `ok` (now < `next_due_at`), `due` (past due, within grace), `missed` (past due + grace). `server_time` lets the app correct for a wrong device clock.

#### `GET /safety-reminder`

- `200 {"success": true, "data": {…}}`. With no row it returns defaults (`enabled: false`, `interval_hours: 12`, all dates `null`, `status: "off"`) **without creating a row**. The app treats `last_check_in_at == null && enabled == false` as "not configured".
- `401` unauthenticated.

#### `PUT /safety-reminder`

Request:
```json
{ "enabled": true, "interval_hours": 12 }
```
Validation: `'enabled' => 'required|boolean'`, `'interval_hours' => 'required|integer|in:6,12,24'`. PUT replaces both fields, which matches the screen's single Save button.

Rules, applied in a `DB::transaction` with `firstOrCreate(['user_id'])` followed by `lockForUpdate()`:
- `enabled: false` → `next_due_at = null`. The claims are kept as history.
- `enabled: true`, either newly enabled or with a changed interval → `next_due_at = now + interval_hours`. This starts a fresh cycle, so any overdue or missed state is cleared, the same as the app's current `save()`.
- `enabled: true` with the same interval as before → **no change** to `next_due_at`. This keeps a repeated PUT idempotent and does not let a user cancel an overdue state silently. Only a check-in does that.

Response `200 {"success": true, "message": "Safety reminder updated.", "data": {…}}`. Errors: `422` validation (Laravel shape, no `success` key), `429`, `401`.

#### `POST /safety-reminder/check-in` (idempotent)

Request:
```json
{ "check_in_uuid": "3f0e…-uuid", "latitude": 28.6139, "longitude": 77.2090, "accuracy": 12.5 }
```
Validation: `'check_in_uuid' => 'required|uuid'`, `'latitude' => 'nullable|required_with:longitude|numeric|between:-90,90'`, `'longitude' => 'nullable|required_with:latitude|numeric|between:-180,180'`, `'accuracy' => 'nullable|numeric|min:0|max:100000'`.

Rules:
- `abort_unless($reminder?->enabled, 409, 'Safety reminder is off.')`. Check-in is part of the reminder. A manual check-in while the reminder is off is an open question (§3.10).
- In a transaction: look for `safety_checkins` (`user_id`, `check_in_uuid`). **If it exists → return `200` with the current state and change nothing** (a retry after a timeout). Otherwise insert (`source = reminder`, `status = safe`, `checked_in_at = now`, coordinates) and update the reminder: `last_check_in_at = now`, `next_due_at = now + interval`. A unique-key race (`QueryException` 23000) is caught and treated as the replay case.
- After commit: if the cycle that just ended had `missed_alert_sent_at >= old next_due_at` (members were alerted), send `safety_checkin_resolved` to the same recipients (§3.4). Optional; see open questions.
- If `latitude`/`longitude` are sent, they are stored on the check-in row only. They do **not** write `user_latest_locations`; the location pipeline owns that table.

Response, first time: `201 {"success": true, "message": "Check-in recorded.", "data": {…reminder…, "check_in": {"check_in_id": 901, "checked_in_at": "…"}}}`. On replay: `200` with the same body (the original `check_in_id` and `checked_in_at`). Errors: `409` reminder off, `422`, `429`, `401`.

Docs: a new `Api Docs/EYYE24_Safety_Reminder.postman_collection.json` (`{{base_url}}/api/v1/…`, bearer `{{token}}`, `Accept` + `Content-Type`, a test script that saves `check_in_uuid` and replays it), then update `API_INTEGRATION_STATUS.md` and `ApiEndpoints` in the app.

### 3.3 Scheduler design

**Wiring.** Add to `routes/console.php`:
```php
Schedule::command('safety-reminders:process')->everyMinute()->withoutOverlapping(5)->onOneServer();
```
The command is `app/Console/Commands/ProcessSafetyReminders.php`; Laravel 13 discovers `app/Console/Commands` automatically. `onOneServer()` needs a shared cache lock store (database or redis, not `file`/`array`). Check `CACHE_STORE` in production.

**Each run** (`$now = now()`, all UTC):

1. **Reminders due.** Select `id`s where `enabled = 1 AND next_due_at <= $now AND (last_reminded_at IS NULL OR last_reminded_at < next_due_at)`, joined to `users` with `deleted_at IS NULL` and no `account_deletion_requests` row, chunked by 200. For each id, **claim** it with an atomic conditional update:
   ```sql
   UPDATE safety_reminders SET last_reminded_at = :now
   WHERE id = :id AND enabled = 1 AND next_due_at <= :now
     AND (last_reminded_at IS NULL OR last_reminded_at < next_due_at)
   ```
   Send only if `affected rows === 1`. Then, unless the user's `safety_reminder` preference is `false`, call `notify($userId, 'safety_reminder', …)`. With the preference off, the claim is still written, so the cycle counts as handled and nothing is retried.
2. **Missed check-ins.** Select where `enabled = 1 AND next_due_at <= $now - 60 min AND (missed_alert_sent_at IS NULL OR missed_alert_sent_at < next_due_at)`, with the same user filters. Claim with the same conditional update on `missed_alert_sent_at`. Then:
   - Recipients: the `user_id`s of **active** `family_members` in **every circle where the subject is an active member** (owner included, because owners have a member row; see `FamilyAccess::active`), excluding the subject, deduplicated **per (recipient, circle)**. A person who shares two circles with the subject gets one push per circle, each with its own `family_id`. Alternative: one push per person; see open questions.
   - Location for each circle: only if the subject passes the `canSee()` rule for that circle (§2.5) **and** has a `user_latest_locations` row. Otherwise the alert says "Location not shared".
   - Call `notify()` for each recipient (§3.4).
   - No circles or no active members → the claim is still written, nothing is sent, and the command logs `Log::info('Safety check-in missed, no recipients', ['user_id' => …])`. Ids only, no personal data.
3. Errors: wrap each user in try/catch so that one failure does not stop the batch. Log `['safety_reminder_id' => …, 'error_type' => $e::class]`. A failure after the claim means that cycle's push is lost, not duplicated (**at most once** is the right default for alerts to other people). The inbox row is created inside `notify()`, so a failure before `notify()` leaves no trace. Run `notify()` immediately after the claim to keep that window small.

**Idempotency summary.** The conditional `UPDATE … WHERE claim < next_due_at` is the single guard against duplicates: two overlapping runs or two servers cannot both get `affected = 1`. `withoutOverlapping` and `onOneServer` are a second layer. `DeliverFcm` already skips `sent` deliveries on retry.

**After a missed alert.** `next_due_at` is **not** rolled forward. The user stays `missed`, and no more reminders or alerts are sent until they check in (or re-save the settings). This avoids alerting members every 6 hours about someone who has lost their phone. The trade-off is that nobody is reminded again.

**Timezones.** All stored times and calculations are UTC. The interval is a duration, so no local time is needed. The app shows times in the device's local zone. A device-clock error does not affect the schedule, because the server is the clock; the app uses `server_time` to fix its countdown. Quiet hours (for example, no reminder at 3 AM) would need a user timezone column; out of scope, see open questions.

**Edge cases**

| Event | Behaviour |
|---|---|
| User disables | `next_due_at = null` → the scheduler never selects the row. A reminder already queued in `DeliverFcm` may still arrive; the app handles that by reloading (§3.5). |
| Interval changed | `next_due_at = now + new interval`; the old cycle is abandoned with no push. |
| Removed from / leaves all circles | Reminders continue (they are for the user). A missed alert finds no recipients → it is skipped and logged. Recipients are worked out **at send time**, so someone removed yesterday is not alerted. |
| A recipient left the circle | Not selected (`status = active` only). Their older inbox rows stay. |
| Circle soft-deleted | Excluded: the `family_groups.deleted_at IS NULL` join. |
| Account deleted (soft) or deletion requested | Excluded by the `users.deleted_at` / `account_deletion_requests` filter. A hard delete cascades `safety_reminders` and `safety_checkins` (after migration 2). |
| No device token | `notify()` still creates the inbox row, with no delivery. The reminder is then only seen in the app; the missed alert to members still works, because it depends on *their* devices. |
| Queue worker down | Inbox rows and `queued` deliveries pile up; pushes go out late or never. A late reminder that arrives after the user has checked in is harmless, because the app shows server state. |
| Scheduler down for N minutes | The next run catches up: each overdue row gets at most one reminder and one missed alert. After a long outage, a reminder and a missed alert can go out in the same minute. Acceptable, and they are labelled clearly. |

### 3.4 Notification types, payloads, channels, inbox

All are created through `NotificationService::notify()`, so each one is an inbox row (`user_notifications`) plus one delivery for each device. All `data` values are strings; `type` and `notification_id` are added by the service. Add `recipient_user_id` so the app's existing wrong-account guard works.

| `type` | To | Title / body (fixed English) | `data` | Android channel |
|---|---|---|---|---|
| `safety_reminder` | the user | "Safety check-in" / "Tap to let your Safe Circle know you are safe." | `recipient_user_id`, `due_at` | `eyye24_general` |
| `safety_checkin_missed` | circle members | "Missed safety check-in" / "{Name} has not checked in. Last known location attached." or "… Location not shared." | `recipient_user_id`, `family_id`, `subject_user_id`, `due_at`, and if allowed `latitude`, `longitude`, `location_recorded_at` | **new** `eyye24_safety_alerts` (high importance, not the SOS alarm) |
| `safety_checkin_resolved` (optional) | the same members | "{Name} checked in" / "{Name} is safe." | `recipient_user_id`, `family_id`, `subject_user_id`, `checked_in_at` | `eyye24_general` |

Backend change in `FcmService` (small): replace the two-way `$isSos` choice with a map, `sos` → `eyye24_sos_alerts_v2`, `safety_checkin_missed` → `eyye24_safety_alerts`, default → **`eyye24_general`** (this also fixes the non-existent `eyye24_alerts`). Coordinates go into the inbox `data` and the FCM `data` only when the `canSee` rule allows. The SOS push carries no coordinates. If the team does not want coordinates in FCM, leave them out and let the app load them from `GET /families/{family}/members/{member}/location`, which applies the same rule live.

Using a name in the body is new: SOS uses the generic "A Safe Circle member needs help". Use `users.name`, falling back to "A Safe Circle member".

### 3.5 Flutter plan

**Data**
- `SafetyReminderRemoteDataSource` with `fetch()`, `update({enabled, intervalHours})` and `checkIn({uuid, lat?, lng?, accuracy?})`. It parses the envelope like `SafetyCheckRemoteDataSourceImpl` (throw on missing fields, never invent values) and adds endpoints to `ApiEndpoints`.
- `SafetyReminderRepository` maps to the domain. Extend `SafetyReminder` with `status` (`off/ok/due/missed`), `missedAlertSentAt` and `serverOffset`. Derive `isConfigured` from the server (see GET).
- Behind a new `EYYE24_SAFETY_REMINDER_API` flag while the backend rolls out, like the SOS and inbox flags (dev only; production builds turn it on, see [live-flag notes](DEVELOPMENT_CONTEXT.md)). Remove the flag after release.
- Retire `SafetyCheckRemoteDataSource` and `EYYE24_SAFETY_CHECK_API` (the per-circle endpoint is not this feature), or keep them only if `need_help` gets a meaning.

**State**
- Replace `SafetyReminderController` with an `AsyncNotifier<SafetyReminder>`. `build()` calls GET. It refreshes on app resume (reuse the `InboxResumeRefresher` pattern), on login, and when a `safety_*` push arrives in the foreground.
- **Save**: optimistic. Set the new enabled/interval with `next` marked "pending", call PUT, replace with the server state; on failure, roll back and show a SnackBar ("Couldn't save. Try again."). Keep the draft-until-Save behaviour of the screen.
- **Check-in**: generate a UUID **once per button press** and keep it until that request succeeds or fails for good, so a retry reuses it. Optimistic: show "Checked in" and set `last = now`; reconcile with the server's `next_due_at`. On a network error, retry automatically with the same UUID (safe because the endpoint is idempotent), at most 3 attempts with backoff while the screen is open; then show "Not sent. Retry" and keep the UUID.
- Optional location: send the last fix the app already has from the location feature, only if location permission and sharing are on. Never ask for permission because of a check-in.

**Offline**: show the last loaded state with a "You're offline" notice (cache the last GET in `flutter_secure_storage` or the existing store, so that Home does not show "Set your first reminder" after a restart). Disable Save while offline. A check-in made offline is **queued** with its UUID and sent when the app is online again, and the UI says "Check-in will be sent when you're online". Its `checked_in_at` is the server time when it arrives, and the screen explains that.

**Loading / error / empty**: a skeleton for the status card on first load; on an error, a retry card (Home's card shows "Couldn't load reminder" with Retry, and no fake values); empty (no row) is the current "Set your first reminder". Remove the "kept in the app" `AppNotice` and replace it with a status line: "Reminder notifications on" / "Notifications are off for EYYE24 — enable them to get reminders" (check notification permission and the `safety_reminder` preference). `due` and `missed` get a warning tone and the button text "Check in now".

**Taps**
- Add `NotificationType.safetyReminder('safety_reminder')`, `safetyCheckinMissed('safety_checkin_missed')` and `safetyCheckinResolved('safety_checkin_resolved')`. Map them in `AppNotificationCategory.fromType()` (`safetyReminder` category; `missed` urgent).
- `resolveNotificationDestination`: `safety_reminder` → `go(home)` + `push(/safety-reminder)`. `safety_checkin_missed` / `_resolved` → `go(safeCircle)` + push the member's location screen when `family_id`/`subject_user_id` are valid ids (`notificationPayloadId`); otherwise Safe Circle alone. That screen loads the location with the user's token, as the SOS screen does; payload coordinates are never treated as trusted.
- Add the `eyye24_safety_alerts` channel to `AppNotificationChannel` (created with `createIfNotExists`) and pick it in the foreground `show()`.

**Local-notification fallback: no** (for now). Reasons:
1. The server already owns the schedule. A local alarm as well would make **two reminders** whenever both work, and they drift whenever the interval changes on another device or a check-in arrives from a queued retry.
2. Exact alarms need `SCHEDULE_EXACT_ALARM` (Android 13+ requires the user to allow it, and Play policy restricts `USE_EXACT_ALARM` to clock/calendar apps) and `RECEIVE_BOOT_COMPLETED` + boot receivers. Neither is set up, and inexact alarms under Doze can be hours late, which is no better than a late push.
3. The safety value is the **missed alert to members**, which only the server can send. A local reminder does not help when the phone is lost or off.
4. It adds a `timezone` dependency and more test surface.

Reconsider only if production shows FCM delivery problems for the user's own reminders. In that case, use one **inexact** `zonedSchedule` at `next_due_at + 5 min`, cancelled whenever the server state arrives, tagged so it never counts as a check-in.

**Tests to add**
- Data source: GET defaults (no row), PUT body and rules, check-in 201 vs 200 replay, 409/422/429/401 mapping, a malformed body → `ServerException`, UUID reused on retry.
- Notifier: optimistic save + rollback, optimistic check-in + reconcile, offline queue sent on reconnect, refresh on resume, wrong-account push ignored.
- Payload/tap router: the three new types, invalid ids → fallback route, `notification_id` marked read.
- Widgets: the screen in `off/ok/due/missed`/loading/error/offline states; Home card states; small-screen fit (keep the existing test).
- Update `safety_reminder_test.dart` and remove the "kept in the app" notice assertion.
- Backend (if automated tests are added, per conventions §10): `tests/Feature/Api/SafetyReminderTest.php` (own row only, PUT rules, idempotent check-in, 409 when off) and `ProcessSafetyRemindersTest.php` (one reminder per cycle across two runs, missed alert after 60 min, no alert to removed members, location only when shared, deleted users skipped, preference off → no push but claimed). Note that sqlite may not run every migration.

### 3.6 Production prerequisites

1. **FCM project fix** (backend developer): the service-account project must match the app's `eyye24-48ce8` ([PUSH_DIAGNOSIS.md](PUSH_DIAGNOSIS.md)). Without it, nothing in this design reaches a phone; only inbox rows appear.
2. **Queue worker**: a supervised `php artisan queue:work --tries=3 --timeout=60` (Supervisor or systemd, or the host's equivalent), restarted on deploy (`queue:restart`).
3. **Cron**: `* * * * * cd /path/to/eyye24-Backend && php artisan schedule:run >> /dev/null 2>&1`. Shared hosting may only allow 5- or 15-minute crons; that makes timing coarser but still correct (claims catch up).
4. A **shared cache store** for `onOneServer` / `withoutOverlapping` (`database` or `redis`).
5. Recommended: the `FcmService` channel map (§3.4) and throwing `FcmSendException` properly (§2.4), so dead tokens are cleaned up as reminder volume grows.
6. `APP_DEBUG=false` (conventions §4).

### 3.7 Rollout order

1. Backend: migrations → model → `SafetyReminderController` + routes → Postman collection. Deploy; the endpoints are harmless without a scheduler.
2. Infra: queue worker + cron + FCM fix confirmed with a test push (an SOS to a test circle).
3. Backend: `ProcessSafetyReminders` command + schedule entry + `FcmService` channel map. Run it once by hand (`php artisan safety-reminders:process`) on staging data.
4. App: data layer + notifier behind `EYYE24_SAFETY_REMINDER_API`, new notification types, channel and tap routing. Release with the flag on in production builds.
5. Device test (§3.9 phase 3), then remove the flag and the old `EYYE24_SAFETY_CHECK_API` client.

### 3.8 Risks

- **Alert fatigue / false alarms**: a dead battery triggers a missed alert to the whole circle. Mitigations: clear wording ("has not checked in", not "is in danger"), one alert per cycle, a "checked in" follow-up.
- **Location privacy**: the alert must apply `canSee()` for each circle. Getting this wrong reveals a location the user hid. Coordinates in FCM `data` go through Google; that is the same exposure the app already accepts for pushes, but the SOS push avoids it.
- **Delivery depends on three things that do not work today** (FCM project, worker, cron). Shipping the app first would turn a visible "not sent yet" notice into a silent failure.
- **At-most-once**: a crash between claim and `notify()` loses that push. This is chosen on purpose over duplicates.
- **Clock and catch-up bursts** after a scheduler outage (§3.3).
- **Preferences are not enforced anywhere else**: honouring `safety_reminder` only here is inconsistent with other types, but that is still better than ignoring it.
- **`DeliverFcm` retry bug** (§2.4) makes failed reminders retry 3 times and never clears dead tokens.
- Migration 2 changes an existing FK. Run it in a maintenance window, and check production `safety_checkins` rows first.

### 3.9 Phases

| Phase | Work | Done when |
|---|---|---|
| **1. Backend** | migrations 1-2, `SafetyReminder` model, controller (GET/PUT/check-in), routes + throttles, command + schedule, `FcmService` channel map, Postman collection, (optional) Pest tests; infra: worker, cron, FCM fix | Postman: every status code; two `schedule:run`s in the same minute send one reminder; a missed alert reaches a second test account with or without location according to sharing |
| **2. Frontend** | data source, repository, `AsyncNotifier`, optimistic save/check-in, offline queue, cache, new types/channel/tap routing, UI states, remove the "kept in the app" notice, tests | `flutter analyze` clean, all tests pass, flag on in a dev build against staging |
| **3. Device test** | two real Android devices (one Android 13+ for `POST_NOTIFICATIONS`) on the 6 h interval, with `next_due_at` shortened by hand in the staging DB: reminder in foreground, background and terminated states; tap opens the screen; a check-in from the notification flow; missed alert with sharing on and off; leave the circle before the deadline → no alert; disable → no reminder; airplane-mode check-in sent later; wrong-account guard after switching users | all cases pass; `notification_deliveries` show `sent` |

### 3.10 Open questions

1. Is `POST /families/{family}/safety-check` used by anything in production (admin panel, another client)? Can `safety_checkins` be altered, or should history go in a new table?
2. What should `need_help` do? Trigger an SOS, or a separate alert? Out of scope here, but the existing status implies it.
3. After a missed alert: stay quiet until check-in (proposed), or keep reminding the user, or alert members again each cycle?
4. Grace period: fixed at 60 minutes, or user-selectable?
5. One missed alert per recipient per circle, or one per recipient?
6. Should a recipient's own preferences silence `safety_checkin_missed`? Proposed: no, it is a safety alert, like SOS.
7. Coordinates in the push `data`, or only in the app after a tap?
8. Is Safety Reminder a paid/plan feature (PlanSeeder lists it under Trial)? If so, what happens when a subscription expires: disable, or keep?
9. Quiet hours / user timezone, now or later?
10. Allow "I'm Safe" while the reminder is off (proposed: no, 409)?
11. Is iOS in scope for this release (`FCM_IOS_SETUP.md`)? APNs critical alerts would need an Apple entitlement and are not proposed.
