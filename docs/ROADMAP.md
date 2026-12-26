# Roadmap: SOS push fix, then gaps and risks

Written 2026-12-21 after the read-only discovery (PUSH_DIAGNOSIS.md, BACKEND_MAP.md). Updated 2026-12-26: live SOS location is done (§7), the open SOS and release items are in §6. Items marked **Done** are finished; everything else is open. Backend items are for the backend developer. The app team does not change `eyye24-Backend`.

## 1. Now: make the SOS push reach phones (backend + server)

| # | Task | Owner | Done when |
|---|---|---|---|
| 1.1 | Run the production SELECTs in PUSH_DIAGNOSIS §6 and `crontab -l` | backend | We know: delivery status of recent SOS, `failed_jobs` reasons, whether `jobs` is backing up |
| 1.2 | Replace the FCM service account with one from project **`eyye24-48ce8`**, set `FCM_PROJECT_ID=eyye24-48ce8`, clear the config and the `eyye24_fcm_oauth` cache | backend | A test send returns 200 with a message name |
| 1.3 | Run a queue worker (cPanel cron, same PHP version as the web), or send SOS pushes synchronously or on a priority queue | backend | `jobs` stays empty, deliveries move to `sent` within seconds |
| 1.4 | `FcmService`: parse the FCM error code, throw `FcmSendException` (own file), log failures without tokens | backend | `notification_deliveries.error_code` shows real codes, `UNREGISTERED` tokens are deactivated |
| 1.5 | Payload: `android.priority HIGH`, SOS `ttl`, non-SOS channel `eyye24_general` | backend | Update 2026-12-26: both channels are set in the backend code; priority and `ttl` are not |
| 1.6 | Two-phone test (after approval): SOS + invitation, in the foreground, background and killed states | app + backend | Push received on Phone B on the SOS channel, delivery row `sent` |

## 2. Next: SOS contract gaps

| # | Gap | Proposal |
|---|---|---|
| 2.1 | `GET /families/{f}/sos/{s}` returns no acknowledgements | Add `acknowledgements: [{user_id, name, acknowledged_at}]` and the trigger user's name (see 6.4) |
| 2.2 | ~~No active-SOS list~~ **Done 2026-12-24** (`GET /sos/active` + Active SOS screen) | `GET /families/{f}/sos?status=active` (and/or `GET /sos/active` across the user's circles). Lets the app drop the inbox-based workaround and the old-alert problem |
| 2.3 | ~~No push on acknowledge or resolve~~ **Done in code 2026-12-24**; delivery depends on §1 | Notify the sender on acknowledge, and notify the members on resolve (`type: sos_acknowledged` / `sos_resolved`) |
| 2.4 | Active alerts never expire | Decide an auto-resolve/expiry rule and resolve the old test alerts (app Q12). See 6.3 |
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
- ~~SOS live location APIs (already routed: `families/{f}/sos/{s}/locations|tracking-status`), with contracts to agree before the app uses them.~~ **Done 2026-12-26**, see §7.
- Rate limits documented per endpoint (app questions Q11/Q14).

## 6. Open: SOS follow-ups and release

| # | Task | Owner | Notes |
|---|---|---|---|
| 6.1 | Delete old SOS location points | backend | The server keeps `sos_locations` forever. Decide how long to keep them, then add a scheduled purge. Only after that can the privacy text state a deletion time |
| 6.2 | Include SOS points in "delete history" | backend | Deleting the location history clears only normal location |
| 6.3 | End forgotten SOS alerts automatically | backend | Same as 2.4. The app stops sharing after 24 hours, but the alert stays active and its stored positions stay readable to the circle |
| 6.4 | Sender's name on the SOS detail screen | backend + app | Shows "A member of this Safe Circle". `GET /sos/active` already returns `triggered_by_name`; SOS Details does not (2.1) |
| 6.5 | Active SOS list: "Acknowledged" chip and "1 acknowledged" text say the same thing twice | app | Show one of them when the user is the only one who acknowledged |
| 6.6 | "Your SOS" (Home banner, Notifications) is stored only on the phone | app | Rebuild it from `GET /sos/active` (`raised_by_me`). Until then, after a logout or on another phone the sender uses the Active SOS list |
| 6.7 | Lost Phone: "Ring Phone" | app + backend | The button is disabled. The backend has ring routes; agree the contract first |
| 6.8 | Backend tests for the three SOS location endpoints | backend | `SosThrottleTest` covers only rate limits. Missing: who may upload and read, 409 after resolve, repeated `event_uuid`, time limits, `is_stale` |
| 6.9 | ~~Phone test of the sharing card and its Stop / Resume / "Share from this phone" flow (step 3c)~~ **Done 2026-12-27** on two phones | app | Not covered yet: permission denied, approximate location, larger font sizes and the other cases in `SOS_SENDER_ACTIVE_ALERT.md` §9.7. For those: two phones, a separate test account in a Test Circle; raise the SOS only from that account |
| 6.10 | Google Play release | app | Foreground service (location) declaration, Data safety form (location, also during an SOS), privacy policy, a higher version code, AAB built with `dart_defines/production.json`, then Internal testing |
| 6.11 | iOS | app | Not started for live SOS location: location permission texts, background location, Maps key, push (`FCM_IOS_SETUP.md`) |

## 7. Done: live SOS location (2026-12-26, branch `feature/sos-live-location`)

| Part | What works now |
|---|---|
| Members | Live map on the SOS Alert screen, "may be outdated" after about 2 minutes, "Location when raised", one Directions button |
| Sender | The phone shares automatically during an own active SOS, at most every 15 s while moving and 55 s while still, for up to 24 hours from when it was raised. Stop, Resume and "Share from this phone" (phone-tested on 2026-12-27 on two phones: 6.9) |
| Notices | Sent screen, Home banner, location settings, Privacy Policy |
| Backend | Separate rate limits: `sos-create`, `sos-active`, `sos-location`. Deployed to production since 2026-12-24 and verified there |

Known limits (Android): swiping the app away, a force stop or a reboot stops sharing until the app is reopened, and sharing can only start while the app is visible. Details: `SOS_SENDER_ACTIVE_ALERT.md` §9.
