# Database schema (push, SOS, family)

Read-only discovery, 2026-12-21. SELECT / `information_schema` queries only.

**Source:** the local XAMPP MariaDB 10.11 database `eyye24_db`, imported 2026-12-20. It is the backend developer's **development** database, not production: its `failed_jobs` rows point to `D:\laragon\www\local\eyee24`, and it has no SOS rows, whereas production has SOS 1, 2 and later tests. The schema matches the migrations in `eyye24-Backend/database/migrations` (35 rows in `migrations`, latest `2026_12_06_000001_create_account_deletion_requests_table`). **Row counts below are from the dev DB and say nothing about production.** The production queries to run are in PUSH_DIAGNOSIS.md §6.

The MariaDB server was started read-only for the queries (`--read-only`) and stopped afterwards.

## 1. Row counts (dev DB, exact `COUNT(*)`)

| Table | Rows | Note |
|---|---|---|
| `users` | 9 | |
| `family_groups` | 3 | owner A has 2 circles, owner B has 1 (no one-circle rule on the server) |
| `family_members` | 4 | all `active`: 3 `admin`, 1 `view` |
| `user_devices` | 1 | android, `is_active=1`, **`fcm_token` NULL** (from 2026-10-18) |
| `user_notifications` | 0 | |
| `notification_deliveries` | 0 | |
| `sos_alerts` | 0 | |
| `sos_acknowledgements` | 0 | |
| `jobs` | 0 | |
| `failed_jobs` | 8 | all WhatsApp jobs (6 × `SendFamilyInvitationWhatsApp`, 2 × `SendPaymentSuccessWhatsApp`), 2026-11-08. **No `DeliverFcm`.** |

## 2. Tables

### `user_devices`
| Column | Type | Null | Default |
|---|---|---|---|
| id | bigint unsigned PK | no | |
| user_id | bigint unsigned → `users.id` | no | |
| device_id | varchar(191) **UNIQUE** | no | |
| device_name | varchar(255) | yes | |
| platform | enum('android','ios','web') | no | |
| fcm_token | text | yes | |
| app_version | varchar(30) | yes | |
| is_active | tinyint(1) | no | 1 |
| last_seen_at, created_at, updated_at | timestamp | yes | |

Indexes: `device_id` unique (**global, not per user**), `(user_id, is_active)`. No index on `fcm_token` (it is `text`; the duplicate-token clean-up in `DeviceController::register` scans the table).
Consequence: one row per app installation. The row belongs to the last user who registered from that installation. A user can have several rows (several phones).

### `user_notifications` (the inbox)
id PK · user_id → users · type varchar(60) · title varchar(255) · body text · data longtext (JSON, cast to array) · read_at · acknowledged_at · created_at · updated_at. Index `(user_id, read_at)`.

### `notification_deliveries` (one per notification × device)
id PK · notification_id → user_notifications · user_device_id → user_devices (nullable) · **status** varchar(24) default `queued` · fcm_message_id varchar(255) · **error_code** varchar(255) · attempted_at · sent_at · created_at · updated_at. Unique `(notification_id, user_device_id)`.

Status values written by the code: `queued` (created) → `sending` (worker picked it up) → `sent` (FCM 200, `fcm_message_id` set) | `skipped` + `DEVICE_NOT_ACTIVE` | `failed` + `RETRIES_EXHAUSTED` (after 3 failed attempts). `retrying` and `failed` + a real FCM code are only reachable through `FcmSendException`, which is never thrown. **There is no error-message column, and the FCM error body is never stored.**

How to read a row:
- `queued`, `attempted_at` NULL: no worker ever ran the job.
- `sending` for minutes: the job threw and is waiting for a retry, or the worker died.
- `failed` / `RETRIES_EXHAUSTED`: FCM rejected the send (or credentials failed). The HTTP status is in `failed_jobs.exception`.
- No delivery row at all for a notification: the recipient had no active device row with a token when the SOS was raised.

### `sos_alerts`
id PK · family_group_id → family_groups · triggered_by → users · status varchar(24) default `active` · latitude / longitude decimal(10,7) · message varchar(500) · resolution_note text · triggered_at (not null) · resolved_at · timestamps. Index `(family_group_id, status)`. No expiry column; nothing auto-resolves an alert.

### `sos_acknowledgements`
id PK · sos_alert_id → sos_alerts · user_id → users · acknowledged_at (not null) · timestamps. Unique `(sos_alert_id, user_id)`.

### `sos_locations` (SOS live location, phase 3)
id · sos_alert_id · user_id · user_device_id (not null) · event_uuid char(36) · latitude · longitude · accuracy · recorded_at timestamp(3). Unique `(user_id, event_uuid)`.

### `jobs` (database queue)
id · queue varchar(255) (indexed) · payload longtext · attempts smallint · reserved_at int (unix) · available_at int · created_at int.

### `failed_jobs`
id · uuid (unique) · connection · queue · payload · exception longtext · failed_at default now.

### `family_groups`
id · owner_id → users (indexed, **not unique**) · name varchar(100) · type enum('home','villa','mansion') · join_code varchar(12) unique · join_code_enabled · timestamps · deleted_at (soft delete).

### `family_members`
id · family_group_id → family_groups · user_id → users · relationship · **permission** enum('view','admin','emergency_only') default `view` · **status** enum('pending','active','left','removed') default `active` · joined_at · left_at · timestamps. Unique `(family_group_id, user_id)`, index `(user_id, status)`. **No uniqueness per user across groups**, so the one-circle rule is not enforced in the schema either.

## 3. Foreign keys
`family_groups.owner_id`, `family_members.{family_group_id,user_id}`, `notification_deliveries.{notification_id,user_device_id}`, `sos_acknowledgements.{sos_alert_id,user_id}`, `sos_alerts.{family_group_id,triggered_by}`, `user_devices.user_id`, `user_notifications.user_id`.

## 4. Other tables present
account_deletion_requests, blogs, cache, cache_locks, channel_partners, departments, designations, device_ring_requests, enquiries, faqs, geofences, geofence_events, job_batches, location_settings, location_tracking_sessions, migrations, mobile_otps, model_has_permissions, model_has_roles, notification_preferences, password_reset_tokens, payments, permissions, personal_access_tokens, plans, plan_items, roles, role_has_permissions, safety_checkins, screen_time_* (4), sessions, site_settings, states, subscribers, subscriptions, testimonials, user_latest_locations, user_locations, user_logs.
