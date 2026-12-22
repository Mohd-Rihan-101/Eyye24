# Backend map (eyye24-Backend)

Read-only discovery, 2026-12-21. Local copy of the Laravel backend (Laravel 13.6, PHP ^8.3, Sanctum 4, google/auth 1.55, razorpay 2.9, spatie/laravel-permission 7.4). Line numbers refer to the files as they are in `eyye24-Backend/` today. Nothing in the backend was changed.

## 1. Bootstrapping and config

| File | What matters |
|---|---|
| `bootstrap/app.php` | Routes: `web.php`, `api.php` (prefix `/api`), `console.php`, health `/up`. Middleware and exception handlers are **empty**: no custom reporting, so job exceptions are only logged by Laravel's default handler. |
| `routes/console.php` | Only the demo `inspire` command. **No scheduler entries** (nothing runs `queue:work` or prunes jobs on a schedule). |
| `config/queue.php:16` | `'default' => env('QUEUE_CONNECTION', 'database')`. `database` connection: table `jobs`, `retry_after` 90 s, `after_commit` false (jobs opt in with `afterCommit()` themselves). |
| `config/services.php:44-47` | `fcm.project_id = env('FCM_PROJECT_ID')`, `fcm.credentials = storage_path('app/' . env('FCM_CREDENTIALS'))`. |
| `.env` (local copy) | Keys exist for APP_*, DB_*, QUEUE_CONNECTION (= `database`), CACHE_STORE (= `database`), RAZORPAY_KEY/SECRET/WEBHOOK_SECRET, FCM_PROJECT_ID, FCM_CREDENTIALS, SMS_*, WHATSAPP_*, GOOGLE_PLAY_REVIEW_*. `APP_ENV=local`, `APP_DEBUG=true` in this copy. Values not reproduced. |
| `storage/app/firebase-service-account.json` | Present. Its `project_id` is **`eyye24-48ce8-9b19a`**, and `FCM_PROJECT_ID` in `.env` has the same value. The app's Firebase project is **`eyye24-48ce8`** (see PUSH_DIAGNOSIS.md §2). |
| `composer.json:53` | `composer dev` runs `php artisan queue:listen` next to `serve`, so on a developer machine a worker always runs. Production has no equivalent in the repo. |

## 2. API routes used by the app (`routes/api.php`, all under `/api/v1`)

Public: `POST auth/send-otp`, `auth/verify-otp`, `auth/resend-otp` (same handler as send), `POST webhooks/razorpay` (signature-checked).

Authenticated (`auth:sanctum`), with throttles:

| Group | Routes (line) |
|---|---|
| Profile | `GET me`, `POST profile`, `POST auth/logout` (82-84) |
| Payments | `GET plans`, `POST create-order` (10/min), `POST verify-payment` (20/min), `GET payments/{order_id}/status` (60/min), `GET subscriptions/current` (92-96). Legacy un-prefixed `/api/create-order` and `/api/verify-payment` also exist (34-37). |
| Devices | `POST devices/register` (30/min), `GET devices`, `DELETE devices/{device}` (104-106) |
| Families | `GET/POST families`, `POST families/join-code/validate`, `POST families/join`, `GET/PATCH families/{family}` (114-122) |
| Members | `GET families/{f}/members`, `PATCH/DELETE …/members/{m}`, `POST …/leave`, `POST …/transfer-ownership` (130-134) |
| Invitations | `POST families/{f}/invitations`, `GET family-invitations`, `POST family-invitations/{i}/accept|reject` (142-145) |
| Join code / requests | `GET/PATCH families/{f}/join-code`, `POST …/join-code/regenerate`, `GET …/join-requests`, `POST …/join-requests/{m}/approve|reject` (153-165) |
| Notifications | `GET notifications`, `GET notifications/unread-count`, `POST notifications/read-all`, `PATCH notifications/{n}/read`, `POST notifications/{n}/acknowledge`, `GET/PATCH notifications/preferences` (173-186) |
| SOS | `POST families/{f}/sos` (10/min), `GET families/{f}/sos/{s}`, `POST …/acknowledge`, `POST …/resolve` (194-197). **No `GET families/{f}/sos` (list).** |
| Ring / safety | `POST families/{f}/ring`, `GET …/ring/{r}`, `POST device-ring-requests/{r}/acknowledge`, `POST families/{f}/safety-check` (205-215) |
| Location 1-3 | `locations/update|me|me/status|sharing`, family locations, batch, history, sessions, geofences, SOS live location `families/{f}/sos/{s}/locations|tracking-status` (223-282) |
| Screen time | consent, sync, member daily/weekly (290-293) |
| Account deletion | `POST account/delete/send-otp`, `DELETE account/delete` (302-303) |

## 3. Controllers relevant to push and SOS

### `Api/SosController.php`
- `store()` (19-91): `FamilyAccess::active` (sender must be an active member) → validate `message`, `latitude`/`longitude` → **transaction**: create `sos_alerts` row, collect recipients = active members of the family except the sender (52-59; **no permission filter**, View members are included) → **after the transaction**, for each recipient `NotificationService::notify(userId, 'sos', 'Emergency SOS', 'A Safe Circle member needs help', {type, sos_id, family_id})` (65-78) → `201` with `{sos_id, family_id, triggered_by, status, triggered_at}`. The response never says whether any push was queued or sent.
- `show()` (93-98): returns the alert fields. **No acknowledgements** (who acknowledged, when) and no trigger-user name.
- `acknowledge()` (99-106): active member, alert active (409 otherwise), `firstOrCreate` on `(sos_alert_id, user_id)`. Idempotent. Does **not** notify the sender.
- `resolve()` (107-115): sender, or owner/admin via `FamilyAccess::manage`. Sets `resolved`, `resolution_note`, `resolved_at`. Does **not** notify anyone, and does not mark the inbox records.

### `Api/DeviceController.php`
- `register()` (14-64): validate → transaction: (1) every **other** `device_id` that holds the same `fcm_token` loses it (`fcm_token=null`, `is_active=false`) (31-36); (2) `updateOrCreate` keyed on **`device_id` only** (38-51), setting `user_id` to the caller. So one installation = one row, and the row **moves** to whichever user registered last. A repeat register by the same user with the same token is an upsert to the same row (answers app question Q8).
- `index()`: the caller's rows, token hidden. `destroy()` (87-104): owner only (404 otherwise), sets `fcm_token=null`, `is_active=false` (soft deactivate, the row stays).

### `Api/NotificationController.php`
Inbox CRUD for the caller only: paginated list (default 20, max 100, `unread_only`), unread count, mark one read, read all, SOS acknowledge through the inbox record (also creates the `sos_acknowledgements` row). No delivery status is exposed.

### `Api/FamilyController.php`
- `store()` (39-84): creates the group (owner = caller) and the owner's `family_members` row (`admin`, `active`). **No check that the caller already owns or belongs to a circle**: the dev DB already has an owner with 2 circles.

### `Api/AuthController.php`
- `logout()` (324-334): deletes the current Sanctum token only. It does **not** deactivate the caller's `user_devices` row (the app calls `DELETE /devices/{id}` itself first).

### `Api/PaymentController.php`
- `createOrder()` (22-41): its only 403 is `Account inactive.` (`users.status` ≠ `active`). There is **no Safe Circle admin/owner check**, so any active user can create an order (the app's plan-admin rule is client-side only).

## 4. Services

| Service | Behaviour |
|---|---|
| `NotificationService::notify()` (`NotificationService.php:12-60`) | Creates `user_notifications` (inbox) **first**, then merges `type` + `notification_id` into `data`, then for each `user_devices` row of that user with `is_active=1` and a token: creates a `notification_deliveries` row (`queued`) and `DeliverFcm::dispatch($id)->afterCommit()`. If the user has no active device row, the inbox record exists and **nothing else happens, silently**. |
| `FcmService::send()` (`FcmService.php:23-97`) | FCM **HTTP v1** (`POST https://fcm.googleapis.com/v1/projects/{FCM_PROJECT_ID}/messages:send`), OAuth token from the service-account JSON, cached 40 min in the cache store (14-21). Payload: `notification{title, body}`, `data` (all values cast to string), `android.notification.channel_id` = `eyye24_sos_alerts_v2` for `type=sos`, else `eyye24_alerts`. **No `android.priority`**, no `apns` block. On any non-2xx it throws a **plain `RuntimeException('FCM request failed: HTTP <status>')`** (90-94): the FCM error body (`UNREGISTERED`, `SENDER_ID_MISMATCH`, …) is thrown away and nothing is logged. |
| `FcmSendException` (`FcmService.php:99-108`) | Declared in the same file as `FcmService` (not PSR-4 compliant), has `permanent()`. **Never thrown anywhere.** |
| `FamilyAccess` | `active()` = active membership or 403 `Active family membership required.`; `manage()` = owner or active admin, else 403. |
| `RazorpayPaymentService`, `AccountDeletionService`, `FileService` | Payments, account deletion, uploads (not part of this investigation). |

## 5. Jobs (all `ShouldQueue`, `database` connection)

| Job | Notes |
|---|---|
| `DeliverFcm` (`DeliverFcm.php`) | `tries=3`, `timeout=40`, `backoff [10,60,180]`, `afterCommit`. Skips (status `skipped`, `DEVICE_NOT_ACTIVE`) when the device is gone, inactive, tokenless or now belongs to another user (33-36). Sets `sending` (37), calls `FcmService::send` (39), `sent` + `fcm_message_id` on success (40). The `catch (FcmSendException)` (41-45) **never matches** (see above), so every FCM error escapes: the row stays `sending`, the job retries, and after 3 attempts `failed()` (47-50) sets `failed` / `RETRIES_EXHAUSTED`. The real reason is only in `failed_jobs.exception` as "FCM request failed: HTTP 4xx". The `UNREGISTERED` → deactivate-token clean-up (43) is dead code. |
| `SendFamilyInvitationFCM` | Looks up the invited user by mobile and calls `NotificationService::notify('family_invitation', …)`. So invitations follow the same path as SOS. |
| `SendFamilyInvitationWhatsApp`, `SendPaymentSuccessWhatsApp`, `SendSignupWelcomeWhatsApp` | Bulk9 WhatsApp. All 8 rows in the dev `failed_jobs` are these (null inviter name, invalid URL, invalid mobile). |

Other `notify()` callers: `DeviceRingController::store` (`ring_request`).

## 6. Files in the codebase that should not be there (detail in ROADMAP.md §3)

- `public/up.php`: unauthenticated web script that boots the app and runs `artisan up`.
- `public/error_log`: PHP error log in the web root (shows server paths and a PHP 8.2.30 vs Composer ">= 8.4.0" platform failure from 2026-05-17).
- `public/assets/ckeditor/samples/`: CKEditor sample pages in the web root.
- `app/Http/Controllers/Api/FamilyInvitationController-bk.php`, `ProfileController-bk.php`: backup copies inside the autoloaded tree.
- `app/Http/Controllers/Auth/MobileAuthController.php:207` logs `Mobile login OTP for <mobile>: <otp>` at INFO, so `storage/logs/laravel.log` holds working OTPs.
