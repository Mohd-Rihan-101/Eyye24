# EYYE24 — API Integration Status

Audit date: 2026-11-29 (SOS rows updated 2026-12-26). Source of truth for paths: `lib/core/network/api_endpoints.dart` **[V]**. Contract status and live results come from the project docs cited **[D]**. Nothing here is invented. Where a response shape is not documented, this says so.

## 1. Basics [V]

| Item | Value |
|---|---|
| Base URL | `https://eyye24.com/api/v1` (`AppConfig.apiBaseUrl`, override `--dart-define=API_BASE_URL=`). The OTP doc's `eyye24.com.com` typo is deliberately not used |
| Backend | Laravel. Error bodies `{success:false, message, errors?}`. Success envelope `{success, message?, data}` |
| Auth | Laravel Sanctum bearer token. `Authorization: <token_type> <access_token>` (`token_type` defaults to `Bearer`), added by `AuthInterceptor` to every path except send/resend/verify OTP |
| Token storage | `flutter_secure_storage` keys `eyye24_access_token`, `eyye24_token_type` |
| Refresh token | **None** (not in any doc). On 401 the session ends and the user goes back to Login |
| Headers | `Accept: application/json` on every call. Location calls also send `Content-Type: application/json` |
| Timeouts | Connect 30 s, receive 30 s |
| Retry | GET: one retry on a connection-level failure (Dio recreated). Mutations: never automatic. Background: `RetryPolicy` (3 attempts, backoff, honours 429) |
| Logging | Debug builds only: method, URL, status and error type. Never headers or bodies |
| Error mapping | 401/403 → `UnauthorizedException(statusCode)`. 422 → `ValidationException(fieldErrors)`. Other HTTP → `ServerException(statusCode, retryAfterSeconds)`. Timeouts → `RequestTimeoutException`. Connection → `NetworkException`. The backend `message` is preferred when present |
| User identity | Always taken from the token. No `user_id` is ever sent |

## 2. Endpoint matrix

Status: **INT** = integrated and used by the default build. **FLAG** = integrated behind an off-by-default flag. **DL** = data layer only, with no caller. **PROP** = proposed contract.
Live: **LV** = live-verified (see source). **—** = not verified live.

### Auth & profile (OTP Authentication API doc, Profile API doc)
| Method | Path | Request | Response used | Status | Live |
|---|---|---|---|---|---|
| POST | `/auth/send-otp` | `{mobile}` (E.164) | `data.expires_in`, `data.resend_after` | INT | LV (login works, auth-verification screenshots) |
| POST | `/auth/resend-otp` | `{mobile}` | same | INT | LV |
| POST | `/auth/verify-otp` | `{mobile, otp}` | `data.access_token, token_type, is_profile_complete, user{…}` | INT | LV |
| GET | `/me` | — | `data.user{id,name,email,mobile,mobile_verified_at,gender,status,age_group,relationship,profile_photo}`, `data.is_profile_complete` | INT | LV |
| POST | `/auth/logout` | — | ignored (a 401 is treated as already logged out) | INT | — (not separately recorded) |
| POST | `/profile` | multipart `name, age_group, gender?, relationship, profile_photo?` | body ignored; the app re-reads `/me` | INT | LV (per README, "uses backend Profile API") |

### Family / Safe Circle (FAMILY-SAFE-CIRCLE-API-ENDPOINTS.txt, 21 APIs) — details in `FAMILY_API_STATUS.md`
| # | Method | Path | Request | Status | Live |
|---|---|---|---|---|---|
| 1 | POST | `/families` | `{name, type}` | INT | — |
| 2 | GET | `/families` | — | INT | **LV** `data:[{id:int,name,type,owner_id:str,is_owner,my_permission,members_count:str,created_at}]` |
| 3 | GET | `/families/{id}` | — | INT | **LV** (+ `join_code`, `join_code_enabled`) |
| 4 | PATCH | `/families/{id}` | `{name?, type?}` | INT | — |
| 5 | POST | `/families/{id}/invitations` | `{name, mobile, relationship, permission}` | INT | invitation created; no push/inbox record |
| 6 | GET | `/families/{id}/members` | — | INT | **LV** `data:[{member_id,user{id,name,mobile,profile_photo},relationship,permission,status,is_owner,joined_at}]` |
| 7 | GET | `/family-invitations` | — | INT | **LV** (owner account) |
| 8 | POST | `/family-invitations/{id}/accept` | — | INT | — |
| 9 | POST | `/family-invitations/{id}/reject` | — | INT | — |
| 10 | PATCH | `/families/{id}/members/{member_id}` | `{permission}` | INT | — |
| 11 | DELETE | `/families/{id}/members/{member_id}` | — | INT | — |
| 12 | POST | `/families/{id}/leave` | — | INT | — |
| 13 | POST | `/families/{id}/transfer-ownership` | `{member_id:int}` | INT | — |
| 14 | POST | `/families/join-code/validate` | `{join_code}` | INT | — |
| 15 | POST | `/families/join` | `{join_code, relationship}` | INT | — |
| 16 | GET | `/families/{id}/join-requests` | — | INT | **LV** envelope only (empty list), 403 for View-only |
| 17 | POST | `/families/{id}/join-requests/{member_id}/approve` | — | INT | — |
| 18 | POST | `/families/{id}/join-requests/{member_id}/reject` | — | INT | — |
| 19 | GET | `/families/{id}/join-code` | — | INT | **LV** `data{join_code, enabled, expires_at:null}`, 403 for View-only |
| 20 | POST | `/families/{id}/join-code/regenerate` | — | INT | — |
| 21 | PATCH | `/families/{id}/join-code` | `{enabled}` | INT | — |

Note: `member_id` is the membership id. Location endpoints use the account id (`user.id`).

### Live location (EYYE24_Location_Tracking_Phase1 and Phases_2_3 Postman collections — **not stored in repo**)
| Method | Path | Request | Status | Live |
|---|---|---|---|---|
| GET | `/locations/me/status` | — | INT | routes deployed (answer 401 without token) [D: code comment]. Phase 1 tested on Android debug per your brief |
| PATCH | `/locations/me/status` | `{tracking_enabled, sharing_enabled?, history_enabled?}` (unknown flags omitted) | INT | as above |
| POST | `/locations/update` | `{device_id, event_uuid, latitude, longitude, accuracy, speed, heading, battery_level, recorded_at}` | INT | "verified live path" per code comment |
| POST | `/locations/batch` | `{device_id, locations:[{event_uuid, latitude, …, recorded_at}]}` | INT | — (response, batch limit and per-event ack undocumented) |
| GET | `/locations/me` | — | INT | — |
| GET | `/locations/sharing` | — | INT | — |
| PATCH | `/locations/sharing` | `{sharing_enabled}` | INT | — |
| PUT | `/families/{id}/location-sharing` | `{sharing_enabled}` | INT | — |
| GET | `/families/{id}/locations` | — | INT | — |
| GET | `/families/{id}/members/{userId}/location` | — | INT (404 → null) | — |
| GET | `/families/{id}/members/{userId}/tracking-status` | — | INT | — |

Response bodies for location endpoints are **not documented beyond field names**. Parsing in `location_json.dart` reads those names and throws on anything unrecognisable. Uploads require a registered device (`POST /devices/register`).

### Push devices (EYYE24_FCM_All_18_APIs_Postman_Collection.json, FCM-apis.txt)
| Method | Path | Request | Status | Live |
|---|---|---|---|---|
| POST | `/devices/register` | `{device_id (installation id), device_name, platform, fcm_token, app_version}` → `data.id` | INT | **LV** emulator 2026-10-19 |
| DELETE | `/devices/{id}` | `id` = `data.id` from register | INT (logout) | — |
| GET | `/devices` | — | FLAG `EYYE24_DEVICE_LIST_API` (Lost Phone) | LV once (2026-10-24, emulator) |

### Notifications (FCM-apis.txt APIs 4–9, 13 — PROP)
| Method | Path | Status | Live |
|---|---|---|---|
| GET | `/notifications?per_page=&page=&unread_only=` | FLAG inbox | LV read-only: 200, **empty list** |
| GET | `/notifications/unread-count` | FLAG inbox | LV read-only |
| PATCH | `/notifications/{id}/read` | FLAG inbox | — |
| POST | `/notifications/read-all` | FLAG inbox | — |
| POST | `/notifications/{id}/acknowledge` | DL (no caller) | — |
| GET | `/notifications/preferences` | FLAG prefs | LV (Postman + read-only test) |
| PATCH | `/notifications/preferences` | FLAG prefs | LV in Postman only |

### Safety check & SOS (FCM-apis.txt APIs 10, 12, 14–16 — PROP)
| Method | Path | Request | Status | Live |
|---|---|---|---|---|
| POST | `/families/{id}/safety-check` | `{status}` | DL behind `EYYE24_SAFETY_CHECK_API`, no UI | — |
| POST | `/families/{id}/sos` | `{message?, latitude?, longitude?}` (location sent when a fresh fix is ready, else omitted; 2026-12-07) | **Always on in production**; FLAG `EYYE24_SOS_API` in development | **LV** 201 (2026-10-24, without location) |
| GET | `/families/{id}/sos/{sosId}` | — | PROD / FLAG | **LV** 200 |
| POST | `/families/{id}/sos/{sosId}/acknowledge` | `{}` | PROD / FLAG | **LV** 200 |
| POST | `/families/{id}/sos/{sosId}/resolve` | `{resolution_note?}` | PROD / FLAG | **LV** 200 |
| GET | `/sos/active` | — | PROD / FLAG (Active SOS list, 2026-12-24) | — |
| POST | `/families/{id}/sos/{sosId}/locations` | `{device_id, event_uuid, latitude, longitude, accuracy, recorded_at}` | PROD / FLAG. **Sender upload** (2026-12-26) | Tested on phones by the developer |
| GET | `/families/{id}/sos/{sosId}/locations?page=` | — | PROD / FLAG. **Live map**: newest position only (2026-12-24) | as above |
| GET | `/families/{id}/sos/{sosId}/tracking-status` | — | PROD / FLAG. **Live map**: freshness, every 20 s (2026-12-24) | as above |

SOS rate limits on the backend, per user, each with its own counter: `sos-create` 10/min, `sos-active` 60/min, `sos-location` 120/min (upload). Deployed to production since 2026-12-24 and verified there. Request, response and access rules: `SOS_API_COVERAGE.md` §1.2 and §1.4.

### Plans and Subscription / Razorpay (test, and live in production builds; VERIFIED contract 2026-12-01/05; see `RAZORPAY_AUDIT.md`, `RAZORPAY_TEST_INTEGRATION.md`)
| Method | Path | Request → response | Status | Live |
|---|---|---|---|---|
| GET | `/plans` | → `[{id, name, price:"1.00", duration_days, total_users, short_description, status:"1", items[{description}]}]` | **Default build** (Choose Plan) | Response verified by the developer; not hit by an app test run |
| POST | `/create-order` | `{plan_id:int}` → `{payment_order_id, order_id, status:"pending", amount (paise), currency, subscription_id, key, plan_name, customer_name, customer_mobile}`; **409** "An active subscription already exists." (handled: re-reads current) | Production builds; dev with FLAG `EYYE24_RAZORPAY_TEST` | Response verified by the developer |
| POST | `/verify-payment` | `{razorpay_order_id, razorpay_payment_id, razorpay_signature}` → 422 Laravel `{message, errors}`; **success body unknown** (any 2xx = submitted) | Production; dev with FLAG | 422 shape verified |
| GET | `/payments/{order_id}/status` | → `{order_id, status, razorpay_payment_id, paid_at, …}`; only `"pending"` confirmed | Production; dev with FLAG | `pending` verified |
| GET | `/subscriptions/current` | → `{is_active, subscription: null or {id, user_id, plan_id, plan_name, price (rupees string), duration_days, start_date, expire_date (ISO UTC), status, auto_renew, cancelled_at, renewed_at, remarks, transaction_id}}` | Production; dev with FLAG | Both shapes confirmed (2026-12-05) |

Still unknown (parsed only in `lib/features/subscription/domain/payment_backend_contract.dart`, each assumption a named constant): the verify-payment success body and the payment status values after `pending`. No live payment has been run yet.

## 3. Integrated vs missing

**Integrated in the default build:** Auth (5), Profile (1), Family (21), Location (11), device register/delete (2). Total: 40 endpoints.
**Integrated in the default build (subscription):** `GET /plans` (1).
**Integrated behind flags:** inbox (4), preferences (2), device list (1), safety check (1, no UI), Razorpay (4). SOS (4) is always on in production builds (2026-12-07), and so are the active SOS list (1) and SOS location (3) (2026-12-26).

**Missing APIs (no contract found in repo; ask the backend team):**
1. **Location history / trail** for normal tracking. Only `history_enabled` exists.
2. ~~**SOS location APIs 5–7**~~ (upload SOS location, SOS trail, SOS tracking status) — now integrated (2026-12-26), with the contract taken from the backend code. Still missing on the server: deleting old SOS positions, and ending a forgotten SOS.
3. **Special Ring / Lost Phone actions** (ring a device, locate a device). The backend now has ring routes (`/families/{family}/ring`); the app does not use them (`ROADMAP.md` §6).
4. **Safety Reminder** settings/scheduling. Safety check exists, but what `need_help` triggers is unknown.
5. ~~Plans list / pricing~~ — now `GET /plans` (2026-12-01).
6. **Subscription/payment: unknown response shapes** — verify-payment success body, payment status values after `pending`, the active `subscription` object, renewal/expiry rules (see the questions in `RAZORPAY_AUDIT.md`).
7. **Screen Time sync** (proposal only, `SCREEN_TIME.md §5`).
8. **Feedback submission**, and **legal content** (terms/privacy).
9. ~~Account deletion~~ — now `POST /account/delete/send-otp` + `DELETE /account/delete` `{otp, confirm: true}` (2026-12-06). Still unconfirmed: the DELETE success body (the app requires `{"success": true}`), the status code for a wrong/expired OTP, and whether a send-OTP cooldown exists.

**Undocumented response bodies (the app parses defensively):** all family mutations (1, 4, 5, 8–15, 17, 18, 20, 21); the API 16 item shape; all location responses; `POST /devices/register` (partly confirmed); notification `created_at` conflict (FCM_BACKEND_CONTRACT §1.4).

## 4. Known API errors / backend issues [D]
| Issue | Source |
|---|---|
| ~~Razorpay mobile endpoints return 404~~ — superseded: the real endpoints are `/create-order`, `/verify-payment`, `/payments/{id}/status`, `/subscriptions/current` (2026-12-01) | RAZORPAY_AUDIT.md |
| `/verify-payment` 422 has no `success` key (Laravel default); parsed safely by `mapDioException` | RAZORPAY_AUDIT.md |
| `GET /notifications` earlier returned 500 (`App\Model\UserNotification` not found). Now 200 but always empty, because the backend does not create inbox records (e.g. for invitations) | FCM_BACKEND_CONTRACT §3, §4.1 |
| Family invitation creates no `user_notifications` record and sends no push to the invitee | FCM_BACKEND_CONTRACT §4 |
| Backend FCM sends no `android.notification.channel_id`, so background SOS pushes use the General channel (no SOS sound). Update 2026-12-26: the backend code now sets the channel. Whether pushes reach phones still depends on the FCM fix (`ROADMAP.md` §1) | FCM_BACKEND_CONTRACT §2.1 |
| The server never deletes SOS positions (`sos_locations`), and a forgotten SOS never expires (2026-12-26) | backend code, `ROADMAP.md` §6 |
| Notification preferences are not enforced server-side (`notify()` ignores them) | FCM_BACKEND_CONTRACT §4 |
| Inconsistent field names: `enabled` (API 19) vs `join_code_enabled` (API 3). `owner_id` and `members_count` are strings while `id` is an int | FAMILY_API_STATUS.md |
| OTP doc "Full URL" examples contain a `eyye24.com.com` typo | app_config.dart comment |
| Tokens containing quotes, a `Bearer ` prefix or newlines make dart:io reject the header (`FormatException` → `UnknownException`), seen in live tests | FAMILY_API_STATUS.md |
| Emulator "connection timed out" at Splash: emulator DNS or server IP blocking, not the app | developer memory notes |
