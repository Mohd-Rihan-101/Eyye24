# Safety Reminder: device test against the local backend

Prepared 2026-12-22 for a physical Android phone. Backend: `eyye24-Backend` (branch `main`), local XAMPP database `eyye24_db`. App: `eyye24_app` (branch `feature/safety-reminder-realtime`). Background: [SAFETY_REMINDER_FRONTEND.md](SAFETY_REMINDER_FRONTEND.md) and `eyye24-Backend/Api Docs/SAFETY-REMINDER-APIs.txt`.

> **Do not commit** `android/app/src/debug/AndroidManifest.xml` (cleartext change) or `dart_defines/local_backend.local.json`. The define file is gitignored (`.gitignore:57`, `dart_defines/*.local.json`). The manifest change is not, so restore it when you are done (see Cleanup).

> For the check-in ring and loud missed check-in alerts, use the phone test in [SAFETY_CHECKIN_RING.md](SAFETY_CHECKIN_RING.md).

## What is prepared

| Item | State |
|---|---|
| PC LAN IP | `10.26.18.51` (adapter "Wi-Fi", MediaTek MT7921; the other adapters are disconnected). The gateway is `10.26.18.180`, probably a phone hotspot. The test phone must be on the same network. If the test phone is the hotspot itself, that also works. **The IP can change after a reconnect:** check it again with `ipconfig` and edit the define file if needed. |
| `dart_defines/local_backend.local.json` | `APP_ENV=development`, `EYYE24_DEMO=false`, `API_BASE_URL=http://10.26.18.51:8000/api/v1`. Read by `lib/core/config/app_config.dart:14` (`String.fromEnvironment('API_BASE_URL')`) and used as Dio's `baseUrl` in `lib/core/network/api_client.dart:34`. |
| `android/app/src/debug/AndroidManifest.xml` | `<application android:usesCleartextTraffic="true"/>` added. Merged into **debug builds only**; `src/main` and release/profile builds are untouched. |
| Local DB | `eyye24_db`: both `2026_12_21_000001_create_safety_reminders_table` and `2026_12_21_000002_add_reminder_fields_to_safety_checkins_table` are **Ran**, with 0 pending. `safety_reminders` is empty, and the `jobs` table is empty. |

Optional: add `"EYYE24_NOTIFICATION_INBOX_API": "true"` to the define file if you also want to see the inbox records (development builds keep the inbox off by default).

### Why `DB_URL`, not only `DB_DATABASE`

`.env` holds the production `DB_DATABASE=eyee_24` **and a non-empty `DB_PASSWORD`**. With only `DB_DATABASE=eyye24_db`, MySQL answers `Access denied for user 'root'@'localhost' (using password: YES)`, because local XAMPP root has no password. The one-off override that works, without editing `.env`, is:

```
DB_URL="mysql://root:@127.0.0.1:3306/eyye24_db"
```

(`DB_DATABASE=eyye24_db DB_PASSWORD=` would also work.) Verified: `DB::connection()->getDatabaseName()` = `eyye24_db`, and the config is not cached, so env overrides apply.

## OTP and real messages: read this before logging in

| Provider in the local `.env` | Credentials present? | Effect on a local run |
|---|---|---|
| Bulk9 **SMS** (`SMS_API_URL`, `SMS_API_KEY`, `SMS_ROUTE`, `SMS_SENDER_ID`, `SMS_MESSAGE`) | **Yes** | `POST /auth/send-otp` sends a **real SMS** through the production account (`AuthController::sendSmsOtp`). |
| Bulk9 **WhatsApp** (`BULK9_WHATSAPP_API_KEY`, `..._PHONE_NUMBER_ID`, welcome / invitation / payment message ids) | **Yes** | Sent by queued jobs (`QUEUE_CONNECTION=database`), for example the signup welcome message from `ProfileController:85`. Nothing goes out unless a queue worker runs. **Do not run `queue:work`.** |
| FCM (`FCM_PROJECT_ID`, `FCM_CREDENTIALS`) | Yes | Not used by this test unless you trigger SOS, invites or the scheduler. |
| Mail (`MAIL_*`) | Yes | Not used by OTP login. |
| Google Play review account (`GOOGLE_PLAY_REVIEW_ENABLED/MOBILE/OTP`) | Yes, enabled | A fixed OTP for one number, **no SMS sent**. |

**The OTP cannot be read from `storage/logs/laravel.log`.** The local log line is commented out (`AuthController.php:389-390`). After a send, the log only records `Bulk9 SMS HTTP request succeeded` with the HTTP status and the last 4 digits of the mobile number. The database keeps only a bcrypt hash (`mobile_otps.otp`). So without the steps below, the only way to get an OTP is a real SMS to your phone.

### Safest login path (no SMS, no code change, no `.env` edit)

Reuse the backend's existing review-account branch with one-off env overrides on `artisan serve`:

- `GOOGLE_PLAY_REVIEW_MOBILE=+91XXXXXXXXXX`: **your own** test number, in E.164 form (as the app sends it).
- `GOOGLE_PLAY_REVIEW_OTP=<6-digit OTP>`: any 6 digits you choose. Never write the real value in a doc.
- `SMS_API_URL=disabled`: a kill switch. `sendSmsOtp` accepts only the exact Bulk9 URL, so any other number fails with "Invalid Bulk9 API endpoint configuration" **before any HTTP request**. Use a non-empty value: in PowerShell `$env:X=""` deletes the variable, and `.env` applies again.

Verified 2026-12-22: these overrides take precedence over `.env` (config is not cached). The review branch applies only when your number **already exists as an `active` user in `eyye24_db`**. Check it first:

```bash
/c/xampp/mysql/bin/mysql.exe -uroot eyye24_db -e "SELECT id, status FROM users WHERE mobile='+91XXXXXXXXXX'"
```

Note the `id`: you need it as `recipient_user_id` for the push tests. If there is no row, sign-up with that number fails safely, with no SMS, because of the kill switch. Then either pick a number that exists and belongs to you, or accept one real SMS to your own phone by leaving `SMS_API_URL` out of the overrides. A first registration also queues a WhatsApp welcome job, which is harmless without a worker.

## Do not

- Do **not** run `php artisan safety-reminders:process`, `schedule:work`, `schedule:run` or `queue:work`. The dev DB may contain real users' device tokens, and missed check-in alerts push to every circle member.
- Do not trigger SOS, family invitations or payments from the app during this test.
- Do not edit `.env`, and do not run migrations.

## Step by step

All backend commands use **Git Bash**, from the workspace root `<your project folder>` (the folder that holds both `eyye24_app` and `eyye24-Backend`).

### 1. Start MySQL (XAMPP)

```bash
/c/xampp/mysql/bin/mysqld.exe --defaults-file=C:/xampp/mysql/bin/my.ini --standalone &
# or use the XAMPP Control Panel → MySQL → Start
netstat -ano | grep ":3306 .*LISTEN"     # must print a LISTENING line
```

(It was started on 2026-12-22 during preparation and left running.)

### 2. Allow TCP 8000 through Windows Firewall (admin PowerShell, run once)

The Wi-Fi network is classified as **Public**, so the rule targets that profile and only the local subnet:

```powershell
netsh advfirewall firewall add rule name="Eyye24 local backend 8000" dir=in action=allow protocol=TCP localport=8000 profile=public remoteip=localsubnet
```

If Windows shows an "allow php.exe" prompt on the first `serve`, allow **Private networks only** or cancel it. The rule above already covers port 8000.

### 3. Start the backend on all interfaces

```bash
cd eyye24-Backend
DB_URL="mysql://root:@127.0.0.1:3306/eyye24_db" \
GOOGLE_PLAY_REVIEW_MOBILE="+91XXXXXXXXXX" \
GOOGLE_PLAY_REVIEW_OTP="<6-digit OTP>" \
SMS_API_URL="disabled" \
/c/xampp/php/php.exe artisan serve --host=0.0.0.0 --port=8000
```

PowerShell equivalent:

```powershell
cd eyye24-Backend
$env:DB_URL="mysql://root:@127.0.0.1:3306/eyye24_db"; $env:GOOGLE_PLAY_REVIEW_MOBILE="+91XXXXXXXXXX"; $env:GOOGLE_PLAY_REVIEW_OTP="<6-digit OTP>"; $env:SMS_API_URL="disabled"
C:\xampp\php\php.exe artisan serve --host=0.0.0.0 --port=8000
```

The `$env:` values stay set in that PowerShell window only.

Check on the PC: `curl -s -o /dev/null -w "%{http_code}\n" http://10.26.18.51:8000/api/v1/safety-reminder -H "Accept: application/json"` should print `401` (route exists, no token).

### 4. Confirm the phone can reach the backend

On the phone (same Wi-Fi), open **`http://10.26.18.51:8000`** in the browser: the Laravel page must load. `http://10.26.18.51:8000/api/v1/safety-reminder` should show `{"message":"Unauthenticated."}`. If it times out, check the firewall rule, that both devices are on the same network, and the IP (`ipconfig`). Some hotspots isolate clients from each other.

### 5. Run the app (debug) on the phone

```bash
cd eyye24_app
flutter devices
flutter run --dart-define-from-file=dart_defines/local_backend.local.json
```

Sign in with your test number. Enter the OTP you chose in `GOOGLE_PLAY_REVIEW_OTP`.

## Test table

Inspect the backend state at any time (read-only):

```bash
/c/xampp/mysql/bin/mysql.exe -uroot eyye24_db -e "SELECT * FROM safety_reminders WHERE user_id=<ID>\G; SELECT id,source,check_in_uuid,checked_in_at FROM safety_checkins WHERE user_id=<ID> ORDER BY id DESC LIMIT 5;"
```

| # | Test | Steps | Expected | Pass/Fail |
|---|---|---|---|---|
| 1 | Save reminder | Home → Safety Reminder → switch on, 12 h → Save | Screen pops at once. The Home card shows "Every 12 hours · Next check-in …" with an "Active" badge. The DB row has `enabled=1`, `interval_hours=12`, `next_due_at` ≈ now + 12 h. | |
| 2 | Restart persistence | Kill the app (swipe away) and start it again from the launcher | The Home card shows the same interval and next check-in, loaded from `GET /safety-reminder`. No "Set your first reminder". | |
| 3 | Check-in | Open the screen → check-in button | "Last check-in" = now, next = now + interval. One new `safety_checkins` row with `source=reminder` and a uuid. No location permission prompt. | |
| 4 | Offline check-in queue and sync | Airplane mode on → check-in → wait for retries (~6 s) → airplane mode off | While offline: "Your check-in from … hasn't been sent yet", button "Send Check-In Again", no new DB row. After reconnect: it is sent automatically with the **same uuid**, one DB row only, and the notice disappears. Optional: kill the app while queued, then reopen it online, and it is sent on load. | |
| 5 | Turn off → Home state | Screen → switch off → Save → back to Home | Home: "Reminder is turned off", button "Edit Reminder" (**not** "Set your first reminder"). The screen shows the switch off and the saved interval selected. DB: `enabled=0`, `next_due_at=NULL`. `GET` returns `configured: true`. | |
| 6 | Backend down → "not available yet" | **a)** Stop `artisan serve` (Ctrl+C) → pull to refresh / reopen the screen | a) Server unreachable: the cached copy with "(offline)" / "Can't reach the server…" (this is the **stale** state, not "not available"). | |
|   |   | **b)** To get "not available", the API must answer **404**: restart `serve` and, in the app, point at a server without the route. Easiest: temporarily set `API_BASE_URL` to `http://10.26.18.51:8000/api/v0` in the define file and run again. | b) The screen shows "Safety Reminder isn't available yet" with no controls. Home shows the same line with a disabled button. Restore `/api/v1` afterwards. | |
| 7 | Push tap: `safety_reminder_due` | Firebase Console (see below). App in background → tap the notification | The app opens Home, then the Safety Reminder screen, which reloads. | |
| 8 | Push tap: `safety_check_missed` | Firebase Console (see below). App in background → tap | The app opens Safe Circle → family dashboard with the notice "<member name> missed a safety check-in…". The name comes from the circle's member list. An invalid `family_id` opens Safe Circle only. | |

### Firebase Console test pushes (tests 7 and 8)

These pushes go **only to your phone**, sent by you, and need no backend scheduler. Use the **app's** Firebase project `eyye24-48ce8` (`android/app/google-services.json`), not the backend's `eyye24-48ce8-9b19a` (see [PUSH_DIAGNOSIS.md](PUSH_DIAGNOSIS.md)).

1. Get the phone's FCM token: from the debug log (`flutter run` console, search for the token printed at device registration) or from `device_tokens` for your user id in `eyye24_db`.
2. Firebase Console → Messaging → New campaign → **Notifications** → title and body → "Send test message" is only for a quick look. For tap routing, create the campaign targeting the token / your app, and under **Additional options → Custom data** add the keys below. Put the app in the background before you send.
3. Leave `notification_id` out: an invalid or unknown id is only skipped for mark-read.
4. `recipient_user_id` **must equal your signed-in user id**, or the tap is ignored by the wrong-account guard.

**safety_reminder_due**

| Key | Value |
|---|---|
| `type` | `safety_reminder_due` |
| `recipient_user_id` | `<your users.id>` |
| `due_at` | `2026-12-22T10:00:00.000000Z` |

**safety_check_missed**

| Key | Value |
|---|---|
| `type` | `safety_check_missed` |
| `recipient_user_id` | `<your users.id>` |
| `family_id` | `<id of a circle you are an active member of>` |
| `subject_user_id` | `<id of another member of that circle>` |
| `due_at` | `2026-12-22T10:00:00.000000Z` |
| `location_shared` | `false` |

Find the ids (read-only): `SELECT family_group_id, user_id, status FROM family_members WHERE family_group_id IN (SELECT family_group_id FROM family_members WHERE user_id=<ID>);`. Check the exact table and column names with `SHOW TABLES LIKE 'family%'` if this errors. The type strings must match exactly: `safety_reminder` or `safety_checkin_missed` are treated as unknown.

## Cleanup

```bash
# 1. Stop the backend: Ctrl+C in the artisan serve terminal. Stop flutter run with q.
# 2. Stop MySQL if you want (leave it if XAMPP is normally on):
/c/xampp/mysql/bin/mysqladmin.exe -uroot shutdown
# 3. Undo the cleartext change (MUST NOT be committed):
cd eyye24_app
git restore android/app/src/debug/AndroidManifest.xml
# 4. Optional: remove the local define file (gitignored, so it is harmless to keep):
rm dart_defines/local_backend.local.json
# 5. Optional: remove the firewall rule (admin PowerShell):
#    netsh advfirewall firewall delete rule name="Eyye24 local backend 8000"
# 6. Check:
git status --short   # the manifest must not be listed
```

Test data in `eyye24_db` (your `safety_reminders` row and `safety_checkins` rows) is local only. Leave it, or delete it for your user id only.
