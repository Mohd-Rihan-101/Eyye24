# Backend conventions (how the previous developer built the EYYE24 API)

Read-only study of `eyye24-Backend` (`main` @ `22599f3`, Laravel 13.6), 2026-12-21. It describes what the code **does**, not general Laravel advice. All `file:line` references are relative to `eyye24-Backend/`.

## 0. Two styles, one developer

The API was written in two styles:

| | **Style A, "Family" (Oct 2026)** | **Style B, "compact" (Oct 19 2026 onward)** |
|---|---|---|
| Features | Family, members, invitations, join codes, profile, auth | FCM/notifications, SOS, device ring, safety check, location 1-3, screen time, payments rework, account deletion |
| Look | One argument per line, blank lines, `$request`, `$validated` | Long one-line statements, `$r`, `$v`, `$u`, `$p` |
| Validation | Array rules `['required', 'string', Rule::in([...])]` | Pipe strings `'required\|string\|max:191'` |
| Errors | Inline `response()->json(['success' => false, 'message' => …], 409)` | `abort_unless(cond, 403, 'Message.')` / `abort_if` |
| Authorization | `$this->authorize('manage', $family)` (Policy) | `FamilyAccess` service or a private `member()`/`active()` helper |
| Output | API Resources | Inline arrays |
| Model | `$fillable` + `$casts` property | `$guarded = []` + `casts()` method |
| Migration | `$table`, multi-line, docblocks | `$t`, one line per column, several tables per file |

**Style B is the one to copy.** It is used by the newest and most complete features: screen time (`2026_11_29`), account deletion (`2026_12_06`), payments (`RazorpayPaymentService`) and SOS/notifications. Use Style A only when you change an existing Family controller, so that the file stays consistent.

---

## 1. Routes

- **One file:** `routes/api.php`. The `/api` prefix comes from `bootstrap/app.php:10`. Everything the app uses is inside `Route::prefix('v1')` (`routes/api.php:45`). There are two legacy un-prefixed payment routes (`routes/api.php:34-37`).
- **Groups:** public routes first (auth, webhook, `routes/api.php:53-66`), then one big `Route::middleware('auth:sanctum')->group(...)` (`routes/api.php:74`). Inside it, each feature has a boxed comment header:
  ```php
  /*
  |--------------------------------------------------------------------------
  | SOS Emergency Alerts
  |--------------------------------------------------------------------------
  */
  ```
- **Syntax:** always `Route::verb('/path', [Controller::class, 'method'])` with a leading slash. Controllers are imported at the top (`routes/api.php:5-26`). No `Route::resource`, no `->name()` (the only named API route is the webhook, `routes/api.php:66`).
- **Throttles** are set per route, only on mutations that cost money or send something: `->middleware('throttle:10,1')` on SOS, ring and create-order, `throttle:30,1` on device register and location batch, `throttle:120,1` on location update, `throttle:5,1` on account-deletion OTP (`routes/api.php:35,104,194,205,223,302`).
- **Paths:** plural, kebab-case resources nested under the family: `/families/{family}/sos/{sos}/acknowledge`, `/families/{family}/join-requests/{member}/approve`. Actions are **POST sub-paths** (`/accept`, `/reject`, `/leave`, `/resolve`, `/read-all`, `/regenerate`), not custom verbs. "Me" endpoints use `/me` (`/locations/me/status`).
- **Verbs:** GET read · POST create or action · PATCH partial update · PUT only once (`/families/{family}/location-sharing`, `routes/api.php:233`) · DELETE remove or deactivate.
- **Static before dynamic:** `// Keep static routes before dynamic family routes.` (`routes/api.php:117-119`).
- **Route parameters / binding:**
  - `{family}` → implicit model binding to `FamilyGroup $family` everywhere (soft-deleted circles give 404 automatically).
  - `{sos}`, `{invitation}`, `{device}`, `{ringRequest}`, `{notification}` → bound models (`SosAlert $sos`, …).
  - ⚠ `{member}` means **two different things**: a `family_members.id` bound to `FamilyMember $member` in the members and join-request routes (`FamilyMemberController.php:36-39`, `FamilyJoinController.php:176-178`), but a **`users.id` as `int $member`** with `->whereNumber('member')` in the location and screen-time routes (`routes/api.php:235-236,247,292-293`, `LocationController.php:222`). New member-scoped reads in Style B use the second form (user id + `whereNumber`).
  - The SOS location routes also take `int $sos` rather than a model (`LocationAdvancedController.php:256`).

## 2. Controllers

- Namespace `App\Http\Controllers\Api`, one controller per resource, extending the stock `App\Http\Controllers\Controller` (`AuthorizesRequests, ValidatesRequests`, `app/Http/Controllers/Controller.php:10`). Exception: `AccountDeletionController` lives in `App\Http\Controllers` because the web page and the API share it (`routes/web.php:181-183`, `routes/api.php:302-303`).
- **Method names:** REST names (`index`, `store`, `show`, `update`, `destroy`) plus the action name of the route (`acknowledge`, `resolve`, `leave`, `transferOwnership`, `validateCode`, `regenerateCode`, `readAll`, `markRead`, `unreadCount`).
- **Return type:** `: JsonResponse` in most files. Screen time, payments and account deletion leave it out.
- **Dependency injection:** method injection of services next to the bound models, e.g. `store(Request $r, FamilyGroup $family, FamilyAccess $access, NotificationService $notify)` (`SosController.php:19-24`, `DeviceRingController.php:18`). Constructor injection only in `PaymentController` (`private RazorpayPaymentService $service`, `PaymentController.php:15`).
- **Thin vs fat:** controllers are **fat**. Queries, transactions and business rules sit in the controller. Shared checks go into **private helpers in the same controller** (`ensureMemberBelongsToFamily`, `FamilyMemberController.php:203-211`; `active()`, `device()`, `ok()`, `ScreenTimeController.php:14-29`; `member()`, `requireMember()`, `LocationController.php:30-42`). A Service is created only for (a) external APIs (Razorpay, FCM, SMS), (b) logic used by several controllers or jobs (`NotificationService`, `FamilyAccess`), (c) a flow with locking and caching (`AccountDeletionService`).
- **Transactions:** `DB::transaction(function () use (...) { ... })`, with `, 3` retries when rows are locked (`FamilyInvitationController.php:42,78`; `RazorpayPaymentService.php:36,52`). Row locks: `->lockForUpdate()->findOrFail($id)` re-read inside the transaction (`FamilyInvitationController.php:44,183-185`). Side effects (notifications) are run **after** the transaction (`SosController.php:64-78`) or dispatched with `afterCommit()`.
- **Raw `DB::table()`** is used without models for the screen-time tables, `sos_locations` and `account_deletion_requests` (`ScreenTimeController.php:38-86`, `AccountDeletionService.php:43`). Both styles appear. New code in Style B may do either. Use a model when other code will read the table.

## 3. Validation

- **Always inline `$request->validate([...])`** in the controller, never a FormRequest. The only FormRequests (`app/Http/Requests/Auth/LoginRequest.php`, `ProfileUpdateRequest.php`) are Breeze web leftovers.
- Style B rule format, a single line (`SosController.php:29-33`):
  ```php
  $v = $r->validate([
      'message' => 'nullable|string|max:500',
      'latitude' => 'nullable|required_with:longitude|numeric|between:-90,90',
      'longitude' => 'nullable|required_with:latitude|numeric|between:-180,180',
  ]);
  ```
  Style A uses arrays with `Rule::in([...])` (`FamilyController.php:41-57`). Style B writes enums as `in:a,b` (`DeviceRingController.php:21`, `ScreenTimeController.php:52`).
- Common rules: `max:191` for device ids, `uuid` for idempotency keys (`event_uuid`, `snapshot_id`), `date_format:Y-m-d` + `timezone`, `exists:table,id` for foreign ids, `sometimes|required` for PATCH fields (`FamilyController.php:120-136`), mobile `regex:/^\+[1-9]\d{7,14}$/` (`FamilyInvitationController.php:27`).
- Cross-field and business checks after `validate()` use `abort_if(..., 422, 'Message.')` (`ScreenTimeController.php:58-62`). A field-level business error uses `ValidationException::withMessages(['otp' => '…'])` (`AccountDeletionService.php:39`).
- **Error shape:** Laravel's default, **without `success`**: `422 {"message": "...", "errors": {"field": ["..."]}}` (`vendor/laravel/framework/src/Illuminate/Foundation/Exceptions/Handler.php:838-844`). Only if the client sends `Accept: application/json`; every Postman request sets it.

## 4. Response envelope and status codes

There is **no response helper or trait**. Every controller writes the array inline:

```php
return response()->json([
    'success' => true,
    'message' => 'SOS acknowledged.',          // on mutations; usually omitted on GET
    'data' => ['sos_id' => $sos->id, 'user_id' => $r->user()->id, 'acknowledged' => true],
]);
```
(`SosController.php:105`). The only shortcut is a private `ok($data)` in `ScreenTimeController.php:26-29`.

Messages are short English sentences ending with a full stop ("Family created successfully.", "Member removed successfully.", "Ring request queued.").

| Case | Status | How |
|---|---|---|
| Read / update / action OK | 200 | default |
| Created | **201** | `FamilyController.php:91`, `FamilyInvitationController.php:121`, `SosController.php:90` |
| Accepted, processing later | **202** | ring request (`DeviceRingController.php:31`), payment not yet captured (`PaymentController.php:54`), account deletion (`AccountDeletionController.php:26`) |
| Not a member / not admin / wrong device | **403** | `abort_unless(..., 403, 'Active family membership required.')`, or a Policy |
| Missing, or belongs to another user/family | **404** | `abort_unless((int)$sos->family_group_id === (int)$family->id, 404)` (`SosController.php:96`); `findOrFail` |
| State conflict | **409** | already processed, already active, owner cannot …, SOS not active (`SosController.php:103`, `FamilyMemberController.php:48-53`, `PaymentController.php:32`) |
| Expired | **410** | invitations only (`FamilyInvitationController.php:195-198`) |
| Validation / business rule | **422** | `validate()`, `abort(422, 'Invalid payment signature.')` (`PaymentController.php:51`) |
| Too frequent | **429** | `abort_if($recent, 429, …)` (`DeviceRingController.php:25`), `RateLimiter::attempt` (`AccountDeletionService.php:18`) |
| Gateway not configured / SMS down | **503** | `RazorpayPaymentService.php:12`, `AccountDeletionService.php:30` |
| Bad webhook signature | 401 | `RazorpayWebhookController.php:14` |
| Unexpected exception (Style A only) | 500 | try/catch with `Log::error` and `{success:false, message:'Unable to … Please try again.'}` (`FamilyInvitationController.php:122-133`) |

**Two error bodies exist.** Style A returns `{"success": false, "message": "…"}`. Style B's `abort*()` goes through Laravel's default handler, because `bootstrap/app.php:17-19` registers nothing. That gives `{"message": "…"}` with **no `success` key**. With `APP_DEBUG=true` it also includes `exception`, `file`, `line` and `trace` (`Handler.php:1064-1075`). A missing bound model gives 404 `{"message": "No query results for model [App\\Models\\…]"}`. Unauthenticated gives 401 `{"message": "Unauthenticated."}`. Policy denials give 403 `"This action is unauthorized."`. The Flutter app copes with both because it reads `message` and the HTTP status. **Keep using `abort*()` in new code**, since that is the dominant pattern. Never rely on `success` being present on errors.

**403 vs 404 rule used:** **403** when the caller is not allowed in the *family* (membership, admin, device ownership). **404** when the *object* is not the caller's, or is not in that family (another user's device, payment, notification; a member or SOS from another family). That hides its existence. See `DeviceController.php:91-93`, `PaymentController.php:46,60`, `NotificationController.php:26`.

**Pagination** has three shapes. Copy the notifications one (`NotificationController.php:17-18`):
```php
$p = $q->paginate($v['per_page'] ?? 20);
return response()->json(['success' => true, 'data' => $p->items(), 'meta' => ['current_page' => $p->currentPage(), 'per_page' => $p->perPage(), 'total' => $p->total(), 'last_page' => $p->lastPage()]]);
```
Do not copy `LocationAdvancedController.php:104,285`, which put the raw paginator inside `data`. Validate `per_page` as `sometimes|integer|min:1|max:100`.

## 5. Authorization

Three mechanisms, all with the same rules:
1. **Policy** `app/Policies/FamilyGroupPolicy.php` (auto-discovered): `view` = active member (10-16), `manage` = owner or active `admin` (18-29), `owner` (31-34). Used by Style A via `$this->authorize('manage', $family)` (`FamilyController.php:117`, `FamilyMemberController.php:41`).
2. **`App\Services\FamilyAccess`** (`app/Services/FamilyAccess.php`): `active($family, $userId)` → 403 `Active family membership required.`; `manage($family, $userId)` → owner or active admin, else 403. Used by SOS and device ring. **Use this in new code.**
3. **Private helpers** that count the **owner as a member even without a `family_members` row** (`LocationController.php:30-37`, `LocationAdvancedController.php:22-25`, `ScreenTimeController.php:14-17`). This is slightly looser than 1 and 2.

Patterns:
- The first line of every family-scoped action is the access check, **before** `validate()` (`SosController.php:27`).
- "Sender or admin": `if ((int)$sos->triggered_by !== (int)$r->user()->id) $access->manage($family, $r->user()->id);` (`SosController.php:111`).
- A child object must belong to the family in the URL: `abort_unless((int)$child->family_group_id === (int)$family->id, 404)`.
- Ids are compared with `(int)` casts on both sides in Style B.
- Permission values: `view`, `admin`, `emergency_only`. **Nothing checks `emergency_only`** today; only `admin` matters.
- Invitations are matched by **mobile** (`$invitation->mobile !== $request->user()->mobile` → 403, `FamilyInvitationController.php:331-336`).

## 6. Models and database

**Models** (`app/Models`, singular PascalCase; table names plural snake_case):
- Style B (copy this) (`app/Models/SosAlert.php`):
  ```php
  class SosAlert extends Model
  {
      protected $table = 'sos_alerts';
      protected $guarded = [];
      protected function casts(): array
      {
          return ['triggered_at' => 'datetime', 'resolved_at' => 'datetime'];
      }
  }
  ```
  Explicit `$table` even when it matches the default. No relations unless needed. Payments and subscriptions add typed relations (`: BelongsTo`, `Payment.php:32-45`).
- Style A: `$fillable` list + `protected $casts = [...]`, untyped relation methods (`FamilyGroup.php:14-45`). `UserDevice` is the only model with `$hidden` (`fcm_token`).
- Casts: `datetime` for every `*_at`, `boolean` for flags, `array` for JSON (`data`, `metadata`, `gateway_response`), `decimal:2` for money (`Payment.php:20`), `float` for coordinates only in `UserLatestLocation.php:10`.
- **Soft deletes only on `FamilyGroup`** (`FamilyGroup.php:10`) and `User`. Members are never deleted: `status` becomes `left` / `removed` with `left_at` (`FamilyMemberController.php:106-109`). Devices are deactivated: `fcm_token = null`, `is_active = false`.

**Migrations** (`database/migrations`):
- File names: generated `YYYY_MM_DD_HHMMSS_create_x_table.php` for single tables (Style A). Style B uses hand-numbered **feature files** with several tables: `2026_10_19_000001_create_eyye24_fcm_tables.php`, `2026_11_01_000001_create_location_tables.php`, `2026_11_01_000002_create_location_phase2_3_tables.php`, `2026_11_29_000001_create_screen_time_tables.php`. Column additions: `add_<what>_to_<table>_table`.
- Anonymous class, `$t` for the Blueprint, one column per line, then indexes (`2026_10_19_000001_create_eyye24_fcm_tables.php:10-21`):
  ```php
  Schema::create('user_notifications', function (Blueprint $t) {
      $t->id();
      $t->foreignId('user_id')->constrained()->cascadeOnDelete();
      $t->string('type', 60);
      ...
      $t->timestamps();
      $t->index(['user_id', 'read_at']);
  });
  ```
  `down()` drops in reverse with a loop: `foreach ([...] as $name) Schema::dropIfExists($name);` (same file :84-87).
- **Foreign keys:** always `foreignId(...)->constrained(<table>)->cascadeOnDelete()`; `nullOnDelete()` for optional links (`user_device_id` on deliveries); no cascade for the actor (`triggered_by`).
- **Indexes:** a composite index for the main lookup (`[family_group_id, status]`, `[user_id, read_at]`) and a **unique constraint for idempotency** (`[sos_alert_id, user_id]`, `[notification_id, user_device_id]`, `[user_id, event_uuid]`, `[summary_id, package_name]`).
- **Enums vs strings:** Style A uses `enum()` columns (`family_members.permission/status`, `family_groups.type`, `user_devices.platform`). **Style B uses `string(..., 24)` with a default** (`sos_alerts.status`, `notification_deliveries.status`, `screen_time.coverage_status` 16) and validates the values in the controller. Copy Style B.
- Coordinates: `decimal(10,7)` latitude and longitude, `decimal(9,2)` accuracy. Durations in seconds: `unsignedInteger`. Idempotency ids: `uuid`. Short codes: `string(n)`. Timestamps: `timestamp` (Style B screen time uses `dateTime` for UTC collection windows).

## 7. Services, jobs, notifications, logging

- **Services** (`app/Services`), plain classes resolved by the container, no interfaces and no provider bindings (`AppServiceProvider` is empty for the API). They may `abort*()` directly, e.g. `RazorpayPaymentService::api()` aborts 503 (`RazorpayPaymentService.php:12`), so the controller stays short.
- **Jobs** (`app/Jobs`): `implements ShouldQueue` + `use Queueable`, constructor takes **only an id** (`public int $deliveryId`), and the job re-reads the row in `handle()`. Properties: `public int $tries`, `public int $timeout`, optional `backoff()`, `failed()`. `afterCommit()` in the constructor (`DeliverFcm.php:19-22`). **No named queues**: everything goes to `default` on the `database` connection.
  - Messages to people (WhatsApp) are **claimed** for idempotency: the row is locked and `whatsapp_claimed_at` is set inside a transaction before sending, and the job has `tries = 1` (`SendFamilyInvitationWhatsApp.php:20,29-52`).
  - A dispatch from a controller is wrapped in its own try/catch, so that a queue failure does not undo the main action (`FamilyInvitationController.php:89-106`).
- **Notifications (in-app + push): always through `NotificationService::notify($userId, $type, $title, $body, $data)`** (`app/Services/NotificationService.php:12`). It creates the `user_notifications` inbox row, adds `type` + `notification_id` to `data`, creates one `notification_deliveries` row per active device and dispatches `DeliverFcm`. Callers pass **string ids** in `data` (`'sos_id' => (string) $sos->id`, `SosController.php:72-76`), plus fixed English title and body text. Laravel's own Notification classes are **not** used. `type` values: `sos`, `family_invitation`, `ring_request` (prefs also list `join_request`, `safety_reminder`, `subscription_reminder`, `NotificationPreferenceController.php:13`).
- **Logging:** `Log::info` / `Log::error` with a fixed message and a context array, **without personal data or exception text**: `['invitation_id' => …, 'user_id' => …, 'error_type' => $exception::class]` (`FamilyInvitationController.php:93-96`), and `mobile_last4` instead of the number in the WhatsApp jobs. There is **no audit table**. State history is kept in `*_at` columns (`responded_at`, `acknowledged_at`, `resolved_at`, `left_at`). Style B features (SOS, FCM, screen time, payments) log nothing. Exception to avoid: the OTP log line (§13).

## 8. API Resources and field formats

- Resources exist only for Family: `FamilyResource`, `FamilyMemberResource` (used in `FamilyController`, `FamilyMemberController.php:32`). `FamilyInvitationResource` is an unused stub (`app/Http/Resources/FamilyInvitationResource.php:17`). **Every later feature builds the array inline** in the controller or a private `xData()` helper (`LocationController.php:62-72`) or a service method (`RazorpayPaymentService::status()`, `RazorpayPaymentService.php:55-58`). Copy the inline approach.
- Resource conventions worth keeping: viewer-relative flags (`is_owner`, `my_permission`), and hiding admin-only fields with `$this->when($canManage, …)` (`FamilyResource.php:19-48`).
- **Field names:** snake_case everywhere. A response uses the domain name, not the column name: `family_id` (column `family_group_id`), `sos_id`, `member_id`, `invitation_id`, `ring_request_id`, `notification_id`. Booleans are adjectives or past participles (`is_active`, `is_owner`, `is_stale`, `acknowledged`, `granted`).
- **Dates** (app timezone `UTC`, `config/app.php:68`), three formats in use:
  - Resources and invitations: `->toISOString()` → `2026-12-21T10:00:00.000000Z` (`FamilyResource.php:50`, `FamilyInvitationController.php:119`).
  - Location and screen time: `->toIso8601String()` → `2026-12-21T10:00:00+00:00` (`LocationController.php:69`).
  - SOS, ring and payments return the Carbon object, which Laravel serialises as `2026-12-21T10:00:00.000000Z` (same as `toISOString`).
  - For new code: `->toISOString()`, or a raw Carbon object; both give the same string. Plain dates as `Y-m-d` (`usage_date`).
- **Numbers:** ids are integers. **Decimal columns come back as strings** unless cast: SOS `latitude`/`longitude` are strings like `"28.6139000"` (no cast in `SosAlert`), whereas latest-location coordinates are floats (`UserLatestLocation.php:10`). Money: `amount` in **paise as an int** in payment responses (`RazorpayPaymentService.php:57`), while `Payment.amount` is `decimal:2` rupees. FCM `data` values are always strings.

## 9. Config, env, helpers, constants

- `env()` appears **only in `config/*.php`**. Code reads `config('services.fcm.project_id')`, `config('services.razorpay.key_id')`, `config('services.sms.api_key')`. New integrations get a `config/services.php` block (`config/services.php:38-60`) and new `.env` keys (`FCM_*`, `RAZORPAY_*`, `SMS_*`, `BULK9_WHATSAPP_*`). Remember to add them to `.env.example`; the existing ones are missing there.
- A missing config value is checked at use time and aborts 503 (`RazorpayPaymentService.php:12`) or throws `RuntimeException` (`FcmService.php:16,33`).
- Constants: `private const` in the controller that uses them (`AuthController.php:21-31` OTP timings, `NotificationPreferenceController.php:13` types). Allowed value lists also live in private methods (`relationships()`, `FamilyInvitationController.php:356-372`). There is no `app/Enums`.
- `app/Helpers/helpers.php` (autoloaded via `composer.json` `files`) holds **admin panel / Blade helpers only** (`generate_slug`, `dateFormat`, `photo`, `rowStatus`…). Not used by the API.

## 10. Tests

- Pest + PHPUnit, `phpunit.xml`: sqlite `:memory:`, `QUEUE_CONNECTION=sync`, `CACHE_STORE=array`. `tests/Pest.php` applies `RefreshDatabase` to `Feature`.
- **Only the Breeze starter tests exist** (`tests/Feature/Auth/*`, `ProfileTest.php`, two `ExampleTest.php`), and they test the web auth. **There are no API tests.** The developer tested by hand with Postman.
- Run: `php artisan test` (or `./vendor/bin/pest`). Note: some migrations use MySQL-only features (`enum`, JSON `->` paths in queries), so sqlite may not run them all. That has not been tried.
- If you add tests, put them in `tests/Feature/Api/<Feature>Test.php` in Pest style (`test('…', function () { … })`, `actingAs($user, 'sanctum')`, `postJson`).

## 11. API documentation habit (`Api Docs/`)

- Each feature gets a **Postman collection** named `EYYE24_<Feature>.postman_collection.json` (`EYYE24_Payments…`, `EYYE24_Location_Tracking_Phase1…`, `…Phases_2_3…`, `ScreenTime…`, `EYYE24_FCM_All_18_APIs…`), with:
  - collection-level `auth: bearer {{token}}` and variables (`base_url`, `token`, plus ids such as `family_id`, `sos_id`, `device_id`);
  - headers `Accept: application/json` and `Content-Type: application/json` on every request;
  - raw JSON bodies with `{{variables}}`;
  - folders per phase and numbered request names (`01 Offline location batch`, `12 Delete geofence (DESTRUCTIVE)`);
  - the occasional test script that copies an id from the response: `pm.collectionVariables.set("consent_token", pm.response.json().data.consent_token)` (ScreenTime "Grant consent");
  - **no saved example responses**.
- `base_url` is inconsistent: `…/api/v1` is inside the variable in the Location collections, but appended in the request URL (`{{base_url}}/api/v1/...`) in ScreenTime and Payments. The newest collections use the second form.
- Older features also have a **plain-text spec**: `FAMILY-SAFE-CIRCLE-API-ENDPOINTS.txt` (numbered sections, Method / Endpoint / Request / allowed values), `FCM-apis.txt` (status block, tables, request + response JSON), `otp_auth_api_documentation.txt`, `profiles-api.txt`. Larger work orders came as PDF/DOCX/XLSX (`EYYE24_Screen_Time_Backend_Tasks_Short.pdf`, `…_Workflow.docx`, `…_API_Summary.xlsx`).

## 12. Naming glossary

| Concept | Name used |
|---|---|
| Safe Circle | table `family_groups`, model `FamilyGroup`, route `{family}`, response `family_id` (column `family_group_id`) |
| Membership | `family_members` / `FamilyMember`, response `member_id`; `permission` ∈ `view, admin, emergency_only`; `status` ∈ `pending, active, left, removed` |
| Owner | `family_groups.owner_id`; response `owner_id`, `is_owner` |
| Circle type | `home, villa, mansion` |
| Relationship | `father, mother, son, daughter, husband, wife, brother, sister, grandfather, grandmother, guardian, other` |
| Invitation | `family_invitations`; `invited_by`; `status` ∈ `pending, accepted, rejected, expired`; `expires_at` (+7 days); `responded_at` |
| Device | `user_devices`; `device_id` = installation id (string), `id` = row id; `platform` ∈ `android, ios, web`; `is_active`; `fcm_token` |
| Inbox / push | `user_notifications` (`type, title, body, data, read_at, acknowledged_at`), `notification_deliveries` (`status` ∈ `queued, sending, sent, skipped, retrying, failed`; `error_code`) |
| SOS | `sos_alerts` (`triggered_by`, `status` ∈ `active, resolved`, `triggered_at`, `resolved_at`, `resolution_note`), `sos_acknowledgements`, `sos_locations` |
| Ring | `device_ring_requests`; `status` ∈ `pending, acknowledged, failed, expired`; `reason` ∈ `find_phone, safety_alert` |
| Payment | `payments` (`gateway_order_id`, `gateway_payment_id`, `status` ∈ `pending, processing, paid, failed`, `metadata.channel = android_api`), `subscriptions` (`status` ∈ `pending, active, …`, `start_date`, `expire_date`) |
| Actor columns | `triggered_by`, `invited_by`, `requested_by`, `user_id` |
| Time columns | `<event>_at` (`joined_at`, `left_at`, `read_at`, `sent_at`, `granted_at`, `withdrawn_at`, `requested_at`) |
| Idempotency keys | `event_uuid`, `snapshot_id`, `consent_token` (uuid) |

---

## How to add a new API the same way

Worked example: the real endpoint **`POST /api/v1/families/{family}/sos/{sos}/acknowledge`**, with each step showing where that endpoint's code lives. A new endpoint (e.g. `GET /families/{family}/sos` listing alerts) follows the same steps.

1. **Migration.** New table(s) for the feature in one hand-numbered file: `database/migrations/2026_MM_DD_000001_create_<feature>_tables.php`. Use `$t`, `foreignId()->constrained('<table>')->cascadeOnDelete()`, `string('status', 24)->default('…')` rather than an enum, `timestamp('<event>_at')`, a composite lookup index, and a **unique key that makes the action idempotent**. Example: `sos_acknowledgements` with `unique(['sos_alert_id', 'user_id'])` (`2026_10_19_000001_create_eyye24_fcm_tables.php:56-63`). `down()` drops in reverse order.
2. **Model.** `app/Models/SosAcknowledgement.php`: `$table`, `$guarded = []`, `casts()` with every `*_at` as `datetime`, booleans, JSON as `array`, decimals that must be numbers as `float`.
3. **Validation**, inline at the top of the method after the access check, pipe-string rules. Acknowledge has no body. Resolve shows the pattern: `$v = $r->validate(['resolution_note' => 'nullable|string|max:2000']);` (`SosController.php:112`).
4. **Controller method** in the feature controller (`app/Http/Controllers/Api/SosController.php:99-106`), Style B:
   ```php
   public function acknowledge(Request $r, FamilyGroup $family, SosAlert $sos, FamilyAccess $access): JsonResponse
   {
       $access->active($family, $r->user()->id);                                  // 403: not a member
       abort_unless((int)$sos->family_group_id === (int)$family->id, 404);        // 404: not this family's
       abort_unless($sos->status === 'active', 409);                              // 409: wrong state
       SosAcknowledgement::firstOrCreate(['sos_alert_id' => $sos->id, 'user_id' => $r->user()->id], ['acknowledged_at' => now()]);  // idempotent
       return response()->json(['success' => true, 'message' => 'SOS acknowledged.', 'data' => ['sos_id' => $sos->id, 'user_id' => $r->user()->id, 'acknowledged' => true]]);
   }
   ```
   Order: access check → ownership of child → state → validate → transaction (`DB::transaction`, `lockForUpdate` if racing) → side effects after commit → inline response. Give the `abort` a message when the reason is not obvious (`'SOS is no longer active.'`, `NotificationController.php:41`).
5. **Service / job.** Only if the endpoint talks to an outside API, notifies users, or the logic is shared. To notify, call `NotificationService::notify($userId, '<type>', 'Title', 'Body.', ['<x>_id' => (string)$id, 'family_id' => (string)$family->id])` **after** the transaction (`SosController.php:65-78`). Never call FCM directly. Long work → a `ShouldQueue` job taking only an id, with `tries`/`timeout`, `afterCommit()`.
6. **Resource.** None. Build the `data` array inline with snake_case domain names (`sos_id`, `family_id`), ISO-8601 dates, int ids, string FCM data.
7. **Route** in `routes/api.php`, inside the `v1` + `auth:sanctum` group, under the feature's boxed comment, static paths before `{param}` paths, POST sub-path for actions, `->middleware('throttle:N,1')` if it sends or costs anything:
   ```php
   Route::post('/families/{family}/sos/{sos}/acknowledge', [SosController::class, 'acknowledge']);
   ```
   (`routes/api.php:196`). Use `->whereNumber('member')` for a user-id parameter.
8. **Docs / Postman.** Add the request to the feature collection in `Api Docs/` (`{{base_url}}/api/v1/…`, `Accept` + `Content-Type` headers, collection bearer auth, `{{family_id}}`/`{{sos_id}}` variables, a test script that saves new ids). For a new feature, create `EYYE24_<Feature>.postman_collection.json`, and a `.txt` spec if the app team needs one. Then update the app's contract docs (`eyye24_app/docs/`) and `ApiEndpoints`.
9. **Test.** By the existing habit, a manual Postman run covering the happy path and each status (403 non-member, 404 other family, 409 wrong state, 422 bad body, a repeat call stays idempotent). If automated tests are added: Pest feature test in `tests/Feature/Api/`, `actingAs($user, 'sanctum')->postJson(...)->assertStatus(…)->assertJsonPath('success', true)`.

## Known inconsistencies / do-not-copy

| Don't copy | Where | Do instead |
|---|---|---|
| Backup controllers `*-bk.php` inside `app/` | `app/Http/Controllers/Api/FamilyInvitationController-bk.php`, `ProfileController-bk.php` | Delete; rely on git |
| OTP written to the log | `app/Http/Controllers/Auth/MobileAuthController.php:207` | Never log secrets; mask (`mobile_last4`) as the WhatsApp jobs do |
| `FcmSendException` declared inside `FcmService.php` and never thrown; real FCM error discarded | `app/Services/FcmService.php:90-108` | One class per file; throw typed exceptions you actually catch |
| Unauthenticated maintenance script, error log and editor samples in the web root | `public/up.php`, `public/error_log`, `public/assets/ckeditor/samples/` | Keep tools out of `public/` |
| Hard-coded SMS URL although `services.sms.url` exists | `app/Services/AccountDeletionService.php:23` | Read it from `config()` |
| Three membership checks with slightly different rules (owner-without-row counts as member in location/screen time) | §5 | `FamilyAccess` |
| `{member}` = member row id in some routes, user id in others | §1 | Name new params explicitly (`{user}` + `whereNumber`), or follow the Style B user-id form and document it |
| Mixed error bodies (`{success:false,…}` vs `{message}`) and debug traces when `APP_DEBUG=true` | §4 | `abort*()` + `APP_DEBUG=false` in production. A future `bootstrap/app.php` renderer could unify them, but that is a team decision |
| Raw paginator inside `data` | `LocationAdvancedController.php:104,285` | `data` + `meta` (§4) |
| Decimal coordinates returned as strings in SOS, floats in location | `SosAlert` (no cast) vs `UserLatestLocation.php:10` | Cast new decimal coordinates to `float` |
| `enum()` columns | Family migrations | `string(n)` + validation (Style B) |
| Missing server-side rules the app relies on: one circle per user, plan purchase by admin only, logout keeps device active | `FamilyController::store`, `PaymentController::createOrder`, `AuthController::logout` | Enforce in the controller (ROADMAP.md §4) |
| Unused `FamilyInvitationResource` stub | `app/Http/Resources/FamilyInvitationResource.php` | Don't add Resources for new features |
| New `.env` keys not added to `.env.example` | `.env.example` lacks FCM/Razorpay/SMS keys | Add keys (no values) to `.env.example` |
