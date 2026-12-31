# SOS push diagnosis: inbox record created, FCM push never arrives

Read-only discovery, 2026-12-21. Nothing was sent (no SOS, no push, no payment), nothing in the backend was changed, and no worker was started.

Labels: **[code]** read in the source · **[config]** read in the local backend `.env` / credential file (production may differ) · **[db-dev]** dev database snapshot · **[platform]** FCM/Android behaviour, not proven by this repo.

## 0. Symptom

- Phone A raises an SOS. The server answers 201. Phone B's server inbox gets the SOS record (`user_notifications`), so the app's inbox banner works.
- Phone B never gets the FCM push, in any app state.
- A test push from the **Firebase Console** reaches the same phones.

What the Console test proves: the tokens are valid **for the app's Firebase project**, Google Play services delivers to the phone, notification permission is granted and the channel is not blocked. So the fault is between `NotificationService::notify` and FCM accepting the message: the device row, the queue, the FCM credentials or project, or the send itself.

## 1. The push path, end to end [code]

| Step | Where | Sync or queued | Can fail silently? |
|---|---|---|---|
| 1. SOS row + recipients | `SosController.php:36-62` (transaction) | sync | no |
| 2. Inbox record | `NotificationService.php:21-38` | sync | no: **this is the part that works** |
| 3. Pick devices: `user_id = recipient AND is_active = 1 AND fcm_token IS NOT NULL` | `NotificationService.php:41-45` | sync | **yes**: no row means no delivery and no log |
| 4. `notification_deliveries` row `queued` + `DeliverFcm::dispatch()->afterCommit()` | `NotificationService.php:48-56` | dispatch only | writes a row in `jobs` |
| 5. A queue worker runs `DeliverFcm` | `config/queue.php:16` (`database`) | **queued: needs `php artisan queue:work`** | **yes**: without a worker the job waits in `jobs` forever |
| 6. OAuth token from the service account (cached 40 min) | `FcmService.php:12-22` | inside the job | throws → job retries |
| 7. `POST …/v1/projects/{FCM_PROJECT_ID}/messages:send` | `FcmService.php:30, 80-88` | inside the job | non-2xx → plain `RuntimeException` (90-94) |
| 8. Result | `DeliverFcm.php:37-50` | | the FCM error code is lost; after 3 tries `failed` / `RETRIES_EXHAUSTED` |

- `QUEUE_CONNECTION=database` in the local `.env`, and `database` is also the code default [config]. Production's value is not on this machine, but nothing suggests `sync`.
- Nothing in the repo starts a worker in production: `routes/console.php` has no schedule, and the only `queue:listen` is the local `composer dev` script [code]. On cPanel the worker has to be a cron job (e.g. `queue:work --stop-when-empty` every minute) set up on the server, outside the repo.
- FCM API: **HTTP v1** (not legacy), OAuth 2 with a service account [code].
- Payload [code], `FcmService.php:59-78`:
  ```json
  { "message": {
      "token": "<device token>",
      "notification": { "title": "Emergency SOS", "body": "A Safe Circle member needs help" },
      "data": { "type": "sos", "sos_id": "<id>", "family_id": "<id>", "notification_id": "<id>" },
      "android": { "notification": { "channel_id": "eyye24_sos_alerts_v2" } } } }
  ```
  It has a `notification` block (so Android shows it in the background and killed states), string data values and the right SOS channel id. It has **no explicit `android.priority: "high"`**. FCM sends notification messages at high priority by default [platform], so this is not the cause, but it should be explicit. Non-SOS types use `eyye24_alerts`, which the app does not create (it has `eyye24_general`), so those fall back to the manifest default.
- Device tokens [code], `DeviceController.php:27-52`: an upsert keyed on `device_id`, which is globally unique (`user_devices_device_id_unique`). One row per installation, owned by the last user who registered, several rows per user if they have several phones. The same token on another `device_id` is cleared. This logic is sound.
- Errors [code]: `FcmService` never logs and throws `RuntimeException('FCM request failed: HTTP <status>')`, dropping the FCM error body. `DeliverFcm` only catches `FcmSendException`, which nothing throws (`FcmService.php:99-108`). So: no log line, a delivery row left at `sending` during the retries, then `failed` / `RETRIES_EXHAUSTED`. The only trace of the real reason is `failed_jobs.exception` ("HTTP 403" etc.). The "deactivate on `UNREGISTERED`" clean-up never runs.
- Logs [config]: the local `storage/logs/laravel.log` has 5 lines (payment WhatsApp + OTP lines) and **no FCM entries**. That is expected, since the FCM path logs nothing. `public/error_log` has only a 2026-05-17 PHP-version fatal.

## 2. Most likely root cause: the backend sends through a different Firebase project [config + code]

| | Value | Evidence |
|---|---|---|
| App's Firebase project (mints the device tokens) | **`eyye24-48ce8`** (project number 470303794737) | `eyye24_app/android/app/google-services.json`, `eyye24_app/lib/firebase_options.dart:47` |
| Backend `FCM_PROJECT_ID` | **`eyye24-48ce8-9b19a`** | `eyye24-Backend/.env` (compared, not printed), used at `FcmService.php:30` and in the URL at `FcmService.php:86` |
| Backend service account (`FCM_CREDENTIALS`) | `project_id` **`eyye24-48ce8-9b19a`**, `client_email` `…@eyye24-48ce8-9b19a.iam.gserviceaccount.com` | `eyye24-Backend/storage/app/firebase-service-account.json`, loaded at `config/services.php:46` → `FcmService.php:15-17` |

`eyye24-48ce8-9b19a` is a **different Firebase/Google Cloud project**: a project ID is globally unique, and the `-9b19a` suffix is what Google adds when the requested ID is taken. An FCM HTTP v1 send to project X with a registration token issued for project Y is rejected with **HTTP 403 `SENDER_ID_MISMATCH`** [platform].

This explains every symptom:
1. The inbox record is created (step 2 does not touch FCM).
2. The push never arrives: every send gets 403, `FcmService.php:90-94` throws, `DeliverFcm` retries 3 times (10 s, 60 s, 180 s), then marks the delivery `failed` / `RETRIES_EXHAUSTED`.
3. Firebase Console tests arrive: the Console sends **from `eyye24-48ce8`**, the project the tokens belong to.
4. No error is visible anywhere: nothing is logged and the 201 says nothing about delivery.
5. It matches the app records: no backend-sent push (SOS or invitation) has ever been received on any device (SOS_DELIVERY_INVESTIGATION.md §3, cause 1).

Caveat: this is the backend's **local** `.env` and credential file (2026-12-20). If production uses the same files, which is likely since they were copied from the same place, this is the cause. Confirm with the production queries in §6: `failed_jobs` rows for `DeliverFcm` containing `HTTP 403`.

## 3. Second, independent blocker to rule out: no queue worker in production [code]

If no worker runs, the symptom is identical (inbox yes, push never), except that the delivery rows stay `queued` with `attempted_at` NULL and the `DeliverFcm` jobs pile up in `jobs`. Nothing in the repo starts a worker in production. Even after the project is fixed, pushes will not leave the server without a worker. Both must be checked.

Possible trap on cPanel: the web PHP and the CLI PHP that a cron uses can be different versions. `public/error_log` shows production once ran PHP 8.2.30 against dependencies that require ">= 8.4.0". A cron `php artisan queue:work` with an old CLI PHP fails at boot, and nothing processes the queue.

## 4. Ruled out or unlikely

| Candidate | Verdict |
|---|---|
| App receive handling | Not the cause. A notification-block push is shown by Android in the background and killed states. In the foreground, the absent `recipient_user_id` passes the filter (`push_notification_controller.dart:478-479`, `recipient != null && …`). The Console test proves the device side. |
| Data-only payload | No: the payload has a `notification` block. |
| Channel id | Correct for SOS (`eyye24_sos_alerts_v2`, created by the app at every launch). |
| View permission excluded | No: recipients are all `active` members except the sender (`SosController.php:52-59`). |
| Legacy FCM API | No: HTTP v1. |
| Token stored on the wrong user | Possible on a single phone after an account switch, but the upsert by `device_id` moves the row to the last user who registered. Check `user_devices` for the receiver (§6, query 2). It would not explain *every* push failing. |
| OAuth failure (credential file unreadable) | Would also look like "inbox yes, push never" (`RuntimeException('FCM credentials not readable')`). The file exists in the local copy. Production must be checked in `failed_jobs`. |

## 5. Database evidence available here [db-dev]

The only local database is the developer's dev snapshot (DATABASE_SCHEMA.md): 0 SOS, 0 inbox, 0 deliveries, 0 `jobs`, 1 device row without a token, and 8 `failed_jobs`, all WhatsApp. It cannot show the production SOS rows. **Production SELECTs are needed** (below).

## 6. Production SELECT queries for the backend developer (read-only, no personal data)

```sql
-- 1. Recent SOS and what happened to each push
SELECT s.id sos_id, s.family_group_id, s.triggered_at,
       n.id note_id, n.user_id recipient,
       d.id delivery_id, d.user_device_id, d.status, d.error_code,
       d.attempted_at, d.sent_at, d.created_at
FROM sos_alerts s
JOIN user_notifications n ON n.type='sos' AND JSON_UNQUOTE(JSON_EXTRACT(n.data,'$.sos_id')) = CAST(s.id AS CHAR)
LEFT JOIN notification_deliveries d ON d.notification_id = n.id
ORDER BY s.id DESC LIMIT 30;
--  no delivery row      → recipient had no active device row with a token (step 3)
--  queued, attempted NULL → no worker (§3)
--  failed / RETRIES_EXHAUSTED → FCM or credentials rejected it (§2), see query 3

-- 2. Receiver's device rows (never select the token itself)
SELECT id, user_id, LEFT(device_id,8) dev, platform, is_active,
       fcm_token IS NOT NULL has_token, last_seen_at, updated_at
FROM user_devices WHERE user_id IN (<receiver ids>);

-- 3. Why the FCM jobs failed (first line of each exception)
SELECT id, failed_at, LEFT(SUBSTRING_INDEX(exception, CHAR(10), 1), 200) reason
FROM failed_jobs WHERE payload LIKE '%DeliverFcm%' ORDER BY id DESC LIMIT 20;
--  "FCM request failed: HTTP 403" → project mismatch (SENDER_ID_MISMATCH) or missing IAM permission
--  "FCM request failed: HTTP 404" → token UNREGISTERED
--  "FCM credentials not readable" / "FCM OAuth failed" → credentials

-- 4. Jobs still waiting (worker check)
SELECT queue, COUNT(*) n, MIN(FROM_UNIXTIME(created_at)) oldest, MAX(attempts) max_attempts
FROM jobs GROUP BY queue;

-- 5. Delivery status summary
SELECT status, error_code, COUNT(*) FROM notification_deliveries GROUP BY status, error_code;
```

Plus on the server (read-only): `crontab -l` (is there a `queue:work` or `schedule:run` line, with which PHP binary?) and `grep FCM storage/logs/laravel.log`.

## 7. Fix plan (not implemented; backend changes are the backend developer's)

1. **Point the backend at the app's project.** In Firebase Console for **`eyye24-48ce8`** → Project settings → Service accounts → generate a new private key. Install it on the production server as the `FCM_CREDENTIALS` file, set `FCM_PROJECT_ID=eyye24-48ce8`, then `php artisan config:clear` (or `config:cache`) and `php artisan cache:forget eyye24_fcm_oauth` (the OAuth token for the old project is cached for 40 min in the `database` cache). Delete the old key and decide what to do with project `eyye24-48ce8-9b19a`. Do **not** change the app's `google-services.json`: every installed token belongs to `eyye24-48ce8`.
2. **Make sure a worker runs.** cPanel cron every minute: `cd ~/public_html && /usr/local/bin/<php 8.4 binary> artisan queue:work --stop-when-empty --tries=3 --max-time=55 >> storage/logs/queue.log 2>&1`, using the same PHP version as the web. Alternative for SOS only: send the SOS push synchronously (`dispatchSync`) after the response, or on a dedicated `sos` queue that is processed first. SOS should not wait up to a minute for a cron tick.
3. **Stop losing the error.** In `FcmService::send`, on non-2xx, read `error.details[].errorCode` (`UNREGISTERED`, `SENDER_ID_MISMATCH`, `INVALID_ARGUMENT`, `QUOTA_EXCEEDED`, `UNAVAILABLE`, …) and throw `FcmSendException($code, $status)`. Move `FcmSendException` to its own file (`app/Services/FcmSendException.php`). Log one line per failure (delivery id, status, code, never the token). Then `DeliverFcm` stores the real `error_code`, deactivates `UNREGISTERED` tokens and stops retrying permanent errors, as it was written to do.
4. **Harden the payload.** Add `android.priority: "HIGH"` and, for SOS, `android.ttl` (e.g. `"3600s"`). Change the non-SOS channel id to `eyye24_general`, the app's real channel. Add an `apns` block when iOS ships.
5. **Verify** with one test SOS between two test accounts (only after approval): query 1 shows `sent` + `fcm_message_id`, Phone B shows the notification on the SOS channel in the foreground, background and killed states, and an invitation push arrives too, since it uses the same path.
6. App side: no change needed for the root cause. Optional later: an admin/debug endpoint or a field in the SOS response with the number of devices queued, so "SOS alert sent" can say "notified N devices".
