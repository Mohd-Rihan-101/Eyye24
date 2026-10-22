# Family / Safe Circle API — integration status

Source of truth: `FAMILY-SAFE-CIRCLE-API-ENDPOINTS.txt` and
`EYYE24_Family_Safe_Circle_API_Summary.xlsx` (21 endpoints). Last updated
2026-10-21.

"Live" means a request from this app (or the developer, recorded here) reached
the real backend. Fake-HTTP tests never touch the network. In the Live column:
**Verified** = live 200 parsed by the app's own parser; **Pending** = never
called live; anything else is spelled out.

## Endpoints

| # | Method & path | UI entry point | Tests | Live |
|---|---|---|---|---|
| 1 | `POST /families` | Safe Circle → Create Family Group; onboarding Create | data source, controller, widget | Not recorded |
| 2 | `GET /families` | Safe Circle tab, Home summary | data source, controller, widget | **Verified** (read-only run, Owner/Admin token) |
| 3 | `GET /families/{id}` | Dashboard / Edit fallback when not in the list | data source, widget | **Verified** (matches the list entry) |
| 4 | `PATCH /families/{id}` | Dashboard → Edit (pencil) | data source, controller, widget | Pending |
| 5 | `POST /families/{id}/invitations` | Dashboard → + Add Member; onboarding Add Member | data source, controller, widget | Invitation created (seen in API 7); push **blocked**, see below |
| 6 | `GET /families/{id}/members` | Dashboard → Members | data source, widget | **Verified** (non-empty, exactly one owner) |
| 7 | `GET /family-invitations` | Safe Circle → Pending invitations | data source, controller, widget | **Verified** for the Owner/Admin account; invitee run skipped (see below) |
| 8 | `POST /family-invitations/{id}/accept` | Pending invitations → Accept | data source, controller, widget | Pending |
| 9 | `POST /family-invitations/{id}/reject` | Pending invitations → Reject | data source, controller, widget | Pending |
| 10 | `PATCH /families/{id}/members/{member_id}` | Member Detail → Manage Permission | data source, controller, widget | Pending |
| 11 | `DELETE /families/{id}/members/{member_id}` | Member Detail → Remove Member | data source, controller, widget | Pending |
| 12 | `POST /families/{id}/leave` | Dashboard → Leave Group | data source, controller, widget | Pending |
| 13 | `POST /families/{id}/transfer-ownership` | Member Detail → Transfer Ownership (owner) | data source, controller, widget | Pending |
| 14 | `POST /families/join-code/validate` | Safe Circle → Join with a code; onboarding Join Family | data source, controller, widget | Pending |
| 15 | `POST /families/join` | same, → Send Join Request | data source, controller, widget | Pending |
| 16 | `GET /families/{id}/join-requests` | Dashboard → Join requests | data source, controller, widget | Owner/Admin: **Verified envelope only** — list was empty; item shape unverified. View-only: **Verified — HTTP 403** |
| 17 | `POST /families/{id}/join-requests/{member_id}/approve` | Join requests → Approve | data source, controller, widget | Pending |
| 18 | `POST /families/{id}/join-requests/{member_id}/reject` | Join requests → Reject | data source, controller, widget | Pending |
| 19 | `GET /families/{id}/join-code` | Dashboard → Join Code | data source, controller, widget | Owner/Admin: **Verified** (code or enabled flag present). View-only: **Verified — HTTP 403** |
| 20 | `POST /families/{id}/join-code/regenerate` | Join Code → Generate New Code | data source, controller, widget | Pending |
| 21 | `PATCH /families/{id}/join-code` | Join Code → Accept join requests switch | data source, controller, widget | Pending |

Every mutation above is consequential (SMS, membership, ownership, codes).
Live verification needs explicit approval and a test family, with two test
accounts (owner/admin and invitee/joiner).

## Behaviour the app relies on

- Actions are offered from the backend's own `is_owner` / `my_permission`
  (`GET /families`), falling back to the signed-in user's row in
  `GET .../members`. If the role is unknown, actions are offered and the
  backend's `403` is shown. The backend remains the authority.
- The Owner is asked to transfer ownership before leaving; no request is
  sent in that case.
- Joining: validate shows the family only; submit creates a pending request;
  nothing is added to the family list until an Owner/Admin approves.
- Every mutation is sent once and never retried automatically. After a 2xx,
  404 or 409 the affected data is fetched again. A timeout or 5xx says the
  outcome is unknown.
- `401` clears the session (back to Login); `403` is shown as a permission
  answer; `404`, `409`, `410` and `422` get specific text when the backend
  sends no message of its own.

## Not confirmed by the API contract

The document gives requests only — **no response bodies** for any of the 21
endpoints. The app accepts these shapes and shows an error (never an empty
or invented result) for anything else. Please confirm:

1. API 4 / 20 / 21: the response body. (API 19 is now observed live:
   `data {join_code, enabled, expires_at}`.) The app reads `data` or
   `data.family` for `join_code` / `code` and `join_code_enabled` /
   `enabled` / `is_enabled`; if none is present after a 2xx it re-fetches.
2. API 14: the "basic family information" shape. The app needs at least the
   family `name` (at `data` or `data.family`) and also reads `id`, `type`,
   `members_count`, `owner.name` / `owner_name`.
3. API 16: the live list was **empty**, so the item shape is still an
   assumption: a pending membership like API 6 (`member_id`,
   `user {id, name, mobile}`, `relationship`, `status`), with `id` accepted
   when `member_id` is absent.
4. Statuses for a disabled Join Code (validate/join), for an owner trying to
   leave, and for removing/changing the owner — the app treats 403 and 409
   both as "not allowed in this state" and prefers the backend's message.
5. API 10 on the Owner's own row, and whether an Admin may change another
   Admin or themselves. The app hides permission/remove on the Owner's row
   only.
6. API 13: whether the previous owner keeps `admin` permission afterwards.

## Read-only live results (2026-10-21)

Run by the developer with `test/live/family_api_live_test.dart` (GET only;
non-GET requests are blocked by the harness). Result: **7 passed, 3 skipped,
0 failed**; HTTP 200 on all six GETs. No data was created or changed.

### Live-verified (what the passing assertions prove)

| API | Proven live |
|---|---|
| 2 `GET /families` | 200; the body is one of the list envelopes the app accepts; every family has a non-empty `id` and `name`; the test family ID is in the list |
| 3 `GET /families/{id}` | 200; the parsed family's `id`, `name` and `type` equal the list entry |
| 6 `GET /families/{id}/members` | 200; parsed; non-empty; exactly one member with `is_owner: true` |
| 7 `GET /family-invitations` | 200 for the Owner/Admin account; parsed; every item (if any) has an id |
| 16 `GET /families/{id}/join-requests` | 200 for Owner/Admin; an accepted list envelope; **empty** |
| 19 `GET /families/{id}/join-code` | 200 for Owner/Admin; `join_code`/`code` or an enabled flag present |
| auth | an invalid token on `GET /families` → `UnauthorizedException(401)` |

The API 16/19 tests check against the role reported by `GET /families`, so
they also confirm that this account is Owner/Admin of the test family by the
backend's own answer.

### Observed live response shapes

Copied from the harness's `SHAPE` lines (key names and value types only — no
values are recorded here). These are **observed** on the live backend, not
assumptions. Item counts (`11 ×`, `1 ×`) describe this test run's account and
family only. No GET response included a top-level `message`.

**API 2 — `GET /families` (200)**
```
{success: bool, data: [11 × {id: int, name: String, type: String,
  owner_id: String, is_owner: bool, my_permission: String,
  members_count: String, created_at: String}]}
```
- The list is `data` itself (not `data.families` / a paginator).
- `owner_id` and `members_count` are **strings** while `id` is an int; the
  parser accepts both (`members_count` is read as a numeric string).
- The list items carry **no** `join_code` / `join_code_enabled` (the detail
  endpoint does).

**API 3 — `GET /families/{id}` (200)**
```
{success: bool, data: {id: int, name: String, type: String,
  owner_id: String, is_owner: bool, my_permission: String,
  members_count: String, join_code: String, join_code_enabled: bool,
  created_at: String}}
```
- The family is `data` itself (not `data.family`).
- Same fields as a list item, plus `join_code` and `join_code_enabled`.

**API 6 — `GET /families/{id}/members` (200)**
```
{success: bool, data: [1 × {member_id: int, user: {id: int, name: String,
  mobile: String, profile_photo: String}, relationship: String,
  permission: String, status: String, is_owner: bool, joined_at: String}]}
```
- Matches the shape the app was built against. `profile_photo` was a string
  in this run (it has also been `null` before; both are handled).
- One member only (the owner), so this run cannot show whether pending /
  left / removed members are excluded.

**API 7 — `GET /family-invitations` (200)**
```
{success: bool, data: [1 × {id: int, family: {id: int, name: String,
  type: String}, invited_by: {id: int, name: String}, relationship: String,
  permission: String, status: String, expires_at: String}]}
```
- The list is `data` itself. Family and inviter are nested objects; the app
  reads `family.id`, `family.name` and `invited_by.name`.
- No `mobile` or `created_at` on the item; the app treats both as optional.

**API 16 — `GET /families/{id}/join-requests` (200) — envelope only**
```
{success: bool, data: []}
```
- The list was **empty**: the envelope (`data` as a list) is verified, the
  **item shape is not** (see contract item 3).

**API 19 — `GET /families/{id}/join-code` (200)**
```
{success: bool, data: {join_code: String, enabled: bool, expires_at: null}}
```
- The flag is **`enabled`** here but **`join_code_enabled`** on API 3; the
  parser reads both.
- `expires_at` is present and `null`. The contract says Join Codes do not
  expire automatically; the app ignores this field. Ask the backend whether
  it can ever be non-null.

### Still unverified

- **API 16 item shape** — the list was empty (see contract item 3). Proving
  it needs a pending join request, i.e. `POST /families/join` from a second
  account — a mutation that needs separate approval.
- **API 7 from an invitee's side** — the item shape above came from the
  Owner/Admin account's own list; the separate invitee run (below) did not
  happen.
- **Response bodies of every mutation** (APIs 1, 4, 5, 8–15, 17, 18, 20, 21)
  — none was called; e.g. whether `POST .../join-code/regenerate` and
  `PATCH .../join-code` return `join_code` + `enabled` like API 19.
- **Non-member access (403/404)** and an **Admin who is not the Owner** —
  not run yet. (The View-only 403 on APIs 16/19 is verified — see "View-only
  permission run" below.)
- All mutations (1, 4, 5, 8–15, 17, 18, 20, 21) — not run by this harness.

### Why three tests were skipped

The file has 10 tests: 7 in the Owner/Admin group, 1 in the view-only member
group, 2 in the invitee group. The 7 Owner/Admin tests passed, so the token,
`EYYE24_LIVE_FAMILY_READS` and `EYYE24_LIVE_FAMILY_ID` were set. The skipped
three are therefore exactly:

1. `APIs 2/3/6 succeed; 16 and 19 are 403 (Owner/Admin only)` —
   `EYYE24_LIVE_MEMBER_ACCESS_TOKEN` not set.
2. `API 7 lists its pending invitation(s)` —
   `EYYE24_LIVE_INVITEE_ACCESS_TOKEN` not set.
3. `a non-member cannot read the family (403/404)` — same.

Running them needs a view-only member account and an invitee account that is
not a member; both are read-only.

### View-only permission run

Run by the developer with an account that is a **View-only** member of the
selected family (confirmed in the app), the same token in
`EYYE24_LIVE_ACCESS_TOKEN` and `EYYE24_LIVE_MEMBER_ACCESS_TOKEN`, GET only:

```
flutter test test/live/family_api_live_test.dart --name "follows the role|16 and 19 are 403"
```

| API | Result |
|---|---|
| 16 `GET /families/{family_id}/join-requests` | **Verified — HTTP 403** (`UnauthorizedException (HTTP 403)`) |
| 19 `GET /families/{family_id}/join-code` | **Verified — HTTP 403** (`UnauthorizedException (HTTP 403)`) |

- The run reported **All tests passed**. The tests assert the status code is
  exactly **403**, so a 401 (authentication failure) would have failed them.
  The app maps both 401 and 403 to `UnauthorizedException`; the status comes
  from its `statusCode`.
- The 403 is the documented Owner/Admin rule ("403 = Permission denied"):
  `GET /families` reports the account as neither owner nor `admin` for this
  family, which is what the "follows the role" tests check before expecting
  403.
- No join-code value, token or response body was printed or recorded.

### Note for reruns

The token must be the raw `access_token` in printable ASCII only — no quotes,
`Bearer ` prefix, line breaks or invisible characters. Otherwise dart:io
refuses the `Authorization` header (`FormatException`) and every request
fails as `UnknownException — An unexpected error occurred` before reaching the
server (seen on the first attempt, 2026-10-21).

## Read-only live verification plan (APIs 2, 3, 6, 7, 16, 19)

Nothing below changes data. First run: see results above.

### Accounts

| Role | Needed for | Token variable |
|---|---|---|
| **O** — Owner (or Admin) of a dedicated TEST family F | APIs 2, 3, 6, 16, 19 | `EYYE24_LIVE_ACCESS_TOKEN` |
| **V** — view-only active member of F (optional) | 403 on 16/19 | `EYYE24_LIVE_MEMBER_ACCESS_TOKEN` |
| **I** — has a pending invitation, not a member of F (optional) | API 7 with data; non-member 403/404 | `EYYE24_LIVE_INVITEE_ACCESS_TOKEN` |

For API 16 to prove the item shape, F should already have one pending join
request (an empty list only proves the envelope). Creating one is a mutation —
it needs separate approval.

### A. Harness (`test/live/family_api_live_test.dart`)

Uses the app's `ApiClient` + `AuthInterceptor` + `FamilyRepository`. A guard
interceptor rejects every non-GET request. It prints each response's shape
(key names and value types, never values) and never prints a token.

```powershell
$env:EYYE24_LIVE_FAMILY_READS = 'true'
$env:EYYE24_LIVE_ACCESS_TOKEN = '<O token>'          # never commit or paste
$env:EYYE24_LIVE_FAMILY_ID    = '<F id>'
# optional: $env:EYYE24_LIVE_MEMBER_ACCESS_TOKEN / $env:EYYE24_LIVE_INVITEE_ACCESS_TOKEN
flutter test test/live/family_api_live_test.dart
Remove-Item Env:EYYE24_LIVE_FAMILY_READS, Env:EYYE24_LIVE_ACCESS_TOKEN, `
  Env:EYYE24_LIVE_MEMBER_ACCESS_TOKEN, Env:EYYE24_LIVE_INVITEE_ACCESS_TOKEN `
  -ErrorAction SilentlyContinue
```

Record the `SHAPE …` lines and pass/fail in this doc.

### B. App (debug build, emulator) — view only

1. Sign in as **O**. Open the **Safe Circle** tab → API 2. Pull to refresh →
   API 2 again. Check F's name, type and member count.
2. Tap F → Dashboard → API 6 (Members). Check exactly one "Owner" pill and
   that "(You)" is on O's row.
3. Dashboard → **Join requests** → API 16. Check the list or "No pending
   requests". **Do not tap Approve or Reject.**
4. Back → **Join Code** → API 19. Check the code and switch state. **Do not
   touch the switch or "Generate New Code"** — the switch has no
   confirmation dialog and sends `PATCH` on one tap.
5. Do not open Edit, Member Detail actions, Add Member or Leave Group.
6. Sign out; sign in as **I** → Safe Circle → **Pending invitations** →
   API 7. **Do not tap Accept or Reject.**
7. (Optional) Sign in as **V** → F's Dashboard should show no Edit / Add
   Member / Join requests / Join Code.

API 3 has no direct UI path (it is the fallback when a family is missing from
the list); verify it with the harness.

## Backend dependency — family invitation notification

`POST /families/{id}/invitations` creates the invitation (it appears in
`GET /family-invitations` for the invitee) but `GET /notifications` stays
empty for that invitee, so no `family_invitation` inbox record or FCM push is
produced. The app does not fabricate one. Required backend fix and evidence:
`docs/FCM_BACKEND_CONTRACT.md` §4 / §4.1. Other endpoints do not depend on it.
