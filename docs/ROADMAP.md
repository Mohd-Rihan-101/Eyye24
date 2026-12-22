# Roadmap: SOS push fix, then gaps and risks

Written 2026-12-21 after the read-only discovery (PUSH_DIAGNOSIS.md, BACKEND_MAP.md). Nothing here is implemented. Backend items are for the backend developer. The app team does not change `eyye24-Backend`.

## 1. Now: make the SOS push reach phones (backend + server)

| # | Task | Owner | Done when |
|---|---|---|---|
| 1.1 | Run the production SELECTs in PUSH_DIAGNOSIS §6 and `crontab -l` | backend | We know: delivery status of recent SOS, `failed_jobs` reasons, whether `jobs` is backing up |
| 1.2 | Replace the FCM service account with one from project **`eyye24-48ce8`**, set `FCM_PROJECT_ID=eyye24-48ce8`, clear the config and the `eyye24_fcm_oauth` cache | backend | A test send returns 200 with a message name |
| 1.3 | Run a queue worker (cPanel cron, same PHP version as the web), or send SOS pushes synchronously or on a priority queue | backend | `jobs` stays empty, deliveries move to `sent` within seconds |
| 1.4 | `FcmService`: parse the FCM error code, throw `FcmSendException` (own file), log failures without tokens | backend | `notification_deliveries.error_code` shows real codes, `UNREGISTERED` tokens are deactivated |
| 1.5 | Payload: `android.priority HIGH`, SOS `ttl`, non-SOS channel `eyye24_general` | backend | |
| 1.6 | Two-phone test (after approval): SOS + invitation, in the foreground, background and killed states | app + backend | Push received on Phone B on the SOS channel, delivery row `sent` |

## 2. Next: SOS contract gaps

| # | Gap | Proposal |
|---|---|---|
| 2.1 | `GET /families/{f}/sos/{s}` returns no acknowledgements | Add `acknowledgements: [{user_id, name, acknowledged_at}]` and the trigger user's name |
| 2.2 | No active-SOS list | `GET /families/{f}/sos?status=active` (and/or `GET /sos/active` across the user's circles). Lets the app drop the inbox-based workaround and the old-alert problem |
| 2.3 | No push on acknowledge or resolve | Notify the sender on acknowledge, and notify the members on resolve (`type: sos_acknowledged` / `sos_resolved`) |
| 2.4 | Active alerts never expire | Decide an auto-resolve/expiry rule and resolve the old test alerts (app Q12) |
| 2.5 | Delivery is invisible to the sender | Return `notified_devices` count in the SOS 201 response |

## 3. Security and hygiene risks found (backend / server)

| # | Risk | Where | Severity | Fix |
|---|---|---|---|---|
| 3.1 | **Unauthenticated `public/up.php`** boots Laravel and runs `artisan up`: anyone can take the site out of maintenance mode | `public/up.php` (tracked in git, so every deploy restores it) | High | Delete it from the repo and the server. Use SSH/cPanel terminal for `artisan up` |
| 3.2 | **OTP codes written to the log** at INFO (`Mobile login OTP for <mobile>: <otp>`) | `app/Http/Controllers/Auth/MobileAuthController.php:207`; the local `storage/logs/laravel.log` contains such lines | High | Remove the log line (or log only in `local` with a masked OTP), purge old logs |
| 3.3 | **PHP error log in the web root** (server paths, PHP version) | `public/error_log` | Medium | Move `error_log` outside `public_html/public` (php.ini / `.user.ini`), delete the file, deny `error_log` in `.htaccess` |
| 3.4 | CKEditor sample pages served publicly | `public/assets/ckeditor/samples/` | Low/Medium | Delete `samples/` (and any other unused editor demo pages) |
| 3.5 | Backup controllers in the autoload tree | `app/Http/Controllers/Api/FamilyInvitationController-bk.php`, `ProfileController-bk.php` | Low | Delete. Keep history in git instead |
| 3.6 | `APP_ENV=local`, `APP_DEBUG=true` in the `.env` copy | `.env` | High if production has the same | Production must have `APP_ENV=production`, `APP_DEBUG=false` |
| 3.7 | FCM credentials for a second, unexpected Firebase project | `storage/app/firebase-service-account.json` | Medium | Revoke that key after 1.2. Confirm who owns `eyye24-48ce8-9b19a` |
| 3.8 | Production PHP vs Composer platform mismatch seen 2026-05-17 (8.2.30 vs ">= 8.4.0") | `public/error_log` | Medium | Pin web and CLI PHP to the same supported version (matters for the cron worker) |

## 4. Consistency gaps (server does not enforce what the app enforces)

| # | Gap | Where | Proposal |
|---|---|---|---|
| 4.1 | One Safe Circle per user is app-only | `FamilyController::store` (no check); `family_groups.owner_id` not unique; dev DB already has an owner with 2 circles | Reject a create when the user owns (or, if that is the rule, belongs to) an active circle: 409 + a fixed message. Decide what happens to existing users who already have 2 circles |
| 4.2 | Plan purchase is admin-only in the app only | `PaymentController::createOrder` (only `Account inactive.` 403) | Decide the rule (per user or per circle?). If per circle: 403 `{success:false, message:"Only a Safe Circle admin can manage the plan."}` for non-admins (PLAN_ADMIN_ONLY_AUDIT.md, backend question 1) |
| 4.3 | Logout keeps the device row active | `AuthController::logout` | Deactivate the device row for the current installation (or all of the user's rows) on logout, as a safety net for app versions that skip `DELETE /devices/{id}` |

## 5. Later

- iOS push (APNs key in `eyye24-48ce8`, `apns` payload block), see FCM_IOS_SETUP.md.
- SOS live location APIs (already routed: `families/{f}/sos/{s}/locations|tracking-status`), with contracts to agree before the app uses them.
- Rate limits documented per endpoint (app questions Q11/Q14).
