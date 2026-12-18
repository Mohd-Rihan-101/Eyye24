# Plan purchase: admin only — audit and implementation

Date: 2026-12-18 · Branch `feature/plan-admin-only`, created from `main` @ `ce79dd9`.
Status: Phase 1 audit (below) was confirmed with D1, D2 (a), D3 "View plans" and D4 "finish the payment first". Phase 2 is implemented; see **§8 Implementation**. Not committed and not pushed.

Each finding has a tag:
- **[code]** checked in code on this branch.
- **[docs]** taken from the project docs and not checked again in code.
- **[assumption]** not proven by the code or the docs. Needs confirmation.

> **Branch note.** This branch does **not** contain the unmerged `fix/sos-delivery` work (commit `328a2b2`: Home banners and bell changes in `home_screen.dart` and `home_header.dart`). All Home entry points below are audited as they exist on `main`. Once Phase 2 is done, the final report lists every file this task touched, to show where a merge with `fix/sos-delivery` could conflict (especially `home_screen.dart`, `home_header.dart` and the router).

---

## 1. Every way to reach Choose Plan or Payment today

### 1a. Automatic landing (the "plan prompt")

| # | Where | What happens | Tag |
|---|---|---|---|
| A1 | `lib/features/subscription/presentation/providers/plan_prompt_controller.dart:29-37` | `landingRoute()` returns `/security/plans` once per launch for any signed-in account with a complete profile and **no active subscription**. Otherwise it returns Home. Role and circles are not considered. | [code] |
| A2 | `lib/features/auth/presentation/screens/splash_screen.dart:58` | App start with a stored session and a complete profile → `landingRoute()` → Choose Plan. | [code] |
| A3 | `lib/features/auth/presentation/screens/otp_verification_screen.dart:72` | After login (OTP), when the profile is complete → `landingRoute()` → Choose Plan. | [code] |
| A4 | `lib/features/auth/presentation/screens/profile_setup_screen.dart:30-33` | After sign-up (Profile Setup saved) → `landingRoute()` → Choose Plan. **This is why a brand-new user sees Choose Plan right after installing.** | [code] |

The onboarding Create/Join step (`/family/setup`, `app_router.dart:138-141`) is registered, but no code navigates to it. A new user therefore goes Profile Setup → Choose Plan → Home, and never passes a circle step. **[code]**

### 1b. Buttons and rows

| # | Where | Entry | Tag |
|---|---|---|---|
| B1 | `lib/features/home/presentation/screens/home_screen.dart:212-215` | Home card "Security & Subscription" (`SecuritySubscriptionEntryCard`; text "Add guardian numbers and choose your plan." at `security_subscription_entry_card.dart:35-41`) → pushes Uninstall Protection. | [code] |
| B2 | `lib/features/subscription/presentation/screens/uninstall_protection_screen.dart:71-78` | Uninstall Protection → Continue (valid guardian numbers) → pushes **Choose Plan**. The guardian numbers are kept only in memory (`subscriptionFlowProvider`). | [code] |
| B3 | `lib/features/settings/presentation/screens/privacy_security_screen.dart:82-91` | Settings → Privacy & security → "Guardian contacts" → Uninstall Protection → (B2) Choose Plan. | [code] |
| B4 | `lib/features/profile/presentation/screens/profile_screen.dart:46-53` | Profile tab → Account → "Subscription" ("Your plan and its validity") → pushes **Choose Plan**. With an active plan, Choose Plan shows it and offers no purchase. | [code] |
| B5 | `lib/features/subscription/presentation/screens/choose_plan_screen.dart:182-185` | Choose Plan → Continue → pushes **Payment**. | [code] |
| B6 | `lib/features/subscription/presentation/screens/payment_screen.dart:58-73` and `:88-94` | Payment → Pay Now → `PlanPurchaseController.purchase` → gateway (Razorpay or the dev demo) → `go` to the success screen. | [code] |
| B7 | `confirmed_payment_success_screen.dart:53, :168` and `demo_payment_success_screen.dart:32, :41, :131` | The success screens lead only to Home. They contain no further payment entry. | [code] |

No other screen mentions plans or payment: Home (apart from B1), Safe Circle, Family screens, SOS, Settings and Help were searched. `legal_document.dart:29-30` has a "Subscriptions" paragraph in the draft legal text, but it contains no button or link. **[code]**

### 1c. Routes, redirects, deep links, notifications

| # | Where | Finding | Tag |
|---|---|---|---|
| R1 | `lib/core/router/app_router.dart:236-251` | Routes `/security/plans`, `/security/payment`, `/security/demo-payment-success` and `/security/payment-confirmed` are top-level routes with **no guard**. `/security/uninstall-protection` (`:232-235`) is the same. | [code] |
| R2 | `app_router.dart:109-116` | The only global redirect is the auth check: unauthenticated → Login. There is **no** subscription redirect ("no plan → Choose Plan"). The comment at `:94-99` states that plans are deliberately not a route guard. | [code] |
| R3 | `app_router.dart:107-108` | `refreshListenable` listens only to the auth status. Nothing re-runs the redirect when circles or roles change. | [code] |
| R4 | `android/app/src/main/AndroidManifest.xml:49-52` | The only intent filter is MAIN/LAUNCHER. There is no VIEW/BROWSABLE filter, no URL scheme and no app links. iOS `Info.plist` has no `CFBundleURLSchemes`. No web link can open a route. | [code] |
| R5 | — | Flutter's built-in deep linking is on by default in recent Flutter versions. The launcher activity is exported, so an explicit intent that carries a path (for example via `adb`) might still open `/security/plans`. This was not tried. It is one reason the routes need a guard, not only hidden buttons. | [assumption] |
| R6 | `lib/features/notifications/presentation/notification_tap_router.dart:21-25` | Notification taps lead only to Safe Circle, Home, invitations or an SOS alert. `subscription_reminder` is not a known type, so it maps to `unknown` → Home. | [code] |
| R7 | — | No state restoration (`restorationScopeId`) is set up. After the app is killed, it always restarts at Splash. The back stack while the app is running is the only "restored state" case. | [code] (no `restorationScopeId` in `lib/`) |

---

## 2. What "admin" means in the data

### 2a. Fields

| Source | Field | Parsed into | Tag |
|---|---|---|---|
| `GET /families` (one item per circle; the list is `data` itself, with no paging) | `is_owner: bool`, `owner_id: String`, `my_permission: String` | `FamilyGroup.isOwner`, `.ownerId`, `.myPermission` (`family_group.dart:64-68, :103-107`) | [code]; shape observed live per [docs] `FAMILY_API_STATUS.md:114-123` |
| `GET /families/{id}` | same fields, plus join code | same | [docs] `FAMILY_API_STATUS.md:126-133` |
| `GET /families/{id}/members` | per member: `permission: String`, `is_owner: bool`, `user.id` | `FamilyMember.permissionValue`, `.isOwner`, `.userId` (`family_member.dart:260-279`) | [code]; [docs] `:136-140` |
| Permission values | `view`, `admin`, `emergency_only` | `PermissionLevel` (`family_member.dart:149-170`), labels "View", "Admin", "Emergency Only" | [code] |

### 2b. How the Group detail badges map to fields

- **"Owner" pill** = the member's `is_owner == true` from the members API (`member_list_tile.dart:82-88`, `member_detail_screen.dart:219`). **[code]**
- **"Admin" / "View" / "Emergency Only" pill** = the member's `permission` (`member_list_tile.dart:32, :89-94`). **[code]**
- Dashboard actions use `FamilyRole.of(group)` (`family_management_providers.dart:24-51`). It takes `is_owner` and `my_permission` from `GET /families`, and falls back to the user's own row in the members list. **[code]**
- **Important:** `FamilyRole.mayManage` **offers** actions when the role is unknown (`isOwner != false || isAdmin != false`). That is right for family actions, because the backend answers 403 anyway. For payments it is the opposite of what we need. The plan rule must be **strict**: only `is_owner == true` or `my_permission == admin` counts, and `null` means "not admin". **[code]**
- `is_owner` and `owner_id` "have been observed to disagree". The app only logs this, in debug builds and with IDs only (`family_controller.dart:283-302`). The plan rule should use `is_owner` and `my_permission` as the backend sends them, and should **not** derive ownership from `owner_id`. **[code]**
- Whether the Owner's `my_permission` is also `"admin"`, or something else such as `"owner"`, is not recorded. The rule "owner **or** admin" does not depend on this. **[assumption]**

### 2c. Can the app know the role in every circle without extra requests?

**Yes. [code]** One `GET /families` call already returns `is_owner` and `my_permission` for **every** circle of the signed-in user, 16 or more, in one list. `familyProvider` (`family_controller.dart:59-135`, `:305`) is:
- global (not auto-disposed) and scoped to the user: it rebuilds when the account changes and drops results from a stale session;
- loaded automatically after sign-in (`build()` → `loadFamilies()` microtask, `:66-75`);
- de-duplicated: calls made while a fetch is running share that request (`:85-94`);
- in states `initial`/`loading` → `loaded` (a list, possibly empty) or `error` (never shown as empty). A failed **refresh** keeps the last list and only sets `refreshWarning` (`:124-131`).

No members calls (`GET /families/{id}/members`) are needed. Home, Safe Circle, Map, SOS and Call/WhatsApp already read this same provider. **The role provider can be derived from `familyProvider` with no new request.**

When it is reloaded **[code]**: sign-in; Retry on Home, Safe Circle and Map; pull-to-refresh on Safe Circle (`safe_circle_screen.dart:70-71`); after accepting an invitation (`family_invitation_providers.dart:314`); and after family mutations made by this user: leave, transfer ownership, permission change and similar (`family_management_providers.dart:394-413`). There is **no** reload on app resume or on a timer.

---

## 3. Subscription semantics (critical)

| Question | Finding | Tag |
|---|---|---|
| Per user or per circle? | **Per user** as far as the app can see. `POST /create-order` sends only `{plan_id}`, with no family id (`api_endpoints.dart:220-225`). `GET /subscriptions/current` is read for the bearer token's account (`:236-238`). The app stores and checks the subscription by `userId` (`subscription_status_provider.dart:64-107`, `user_subscription.dart`). | [code] + [docs] |
| Does a plan cover other members? | Plans have `total_users` (Trial 1, Family 2) (`api_endpoints.dart:215-218`). **How** the purchaser's plan applies to other circle members, and to which circle, is not documented anywhere. | [assumption] — backend question |
| Where does the app gate features on an active plan? | **Nowhere.** `subscriptionStatusProvider` and `hasActiveSubscription` are used only by the plan prompt, Choose Plan, the purchase controller and the two success screens. Location, SOS, Call/WhatsApp, Map, Screen Time, Lost Phone and Special Ring never check a subscription. The router comment confirms this (`app_router.dart:94-99`). | [code] |
| Does a non-admin's access depend on their own plan or the admin's? | In the **app**: on neither, because nothing is gated. On the **backend**: unknown. No doc mentions a 402 or "subscription required" response for any feature endpoint. | [code] / [assumption] |
| Would hiding the purchase UI lock a non-admin out of anything? | **Not in the app today.** Every feature behaves the same with or without a plan. A lockout could only come from backend-side gating that is not documented. If the backend gates by the **caller's own** subscription, a non-admin who can no longer buy would lose those features. See the backend questions. | [code] / [assumption] |

Possible ways to handle backend gating, if it turns out to exist. These are **not proposed for implementation now**:
1. The backend grants members access through the admin's plan, which matches "admin manages the plan". No app change is needed.
2. The backend keeps per-user gating, and the app shows non-admins "Ask your Safe Circle admin" wherever a gated feature fails. This needs a documented error code.
3. Non-admins may buy for themselves. This contradicts this task, so it would be a product decision.

---

## 4. Edge cases

| Case | Today | Proposed (Phase 2) | Tag |
|---|---|---|---|
| Brand-new user, no circle | Profile Setup → Choose Plan (A4), then Home with the Create/Join empty state (`safe_circle_summary_card.dart:93, :154-185`) | No plan prompt; lands on Home, which already offers **Create Safe Circle** and **Join**. Profile → Subscription shows the "no circle" text with the same two actions. When they create a circle they become its Owner, and the plan UI then appears. | [code] |
| Admin of one circle, member of another | Sees plans (everyone does) | **Admin** (admin in at least 1 circle). | — |
| Member of circles, admin of none | Sees plans | Fixed text, no payment UI. | — |
| Owner transfers ownership | `transferOwnership` reloads `familyProvider` (`family_management_providers.dart:297, :394-413`) | After the reload, if they are no longer owner or admin anywhere, the role becomes member. If they are on Choose Plan or Payment, they are redirected (see the open question about checkout in progress). Whether the former owner keeps `admin` permission is a known open backend question (`FAMILY_API_STATUS.md:82`). | [code] / [docs] |
| Role changed by **someone else** while the app is open | Not noticed until the next families reload (no reload on resume) | Choose Plan, Payment and the Profile "Subscription" entry trigger a `loadFamilies()` refresh when opened (one deduplicated GET). The route guard re-runs when the role changes. Reloading on app resume would change `FamilyController`, which is outside this task, so it is not proposed. | [code] |
| Role still loading | — | Neutral loader. **Never** plan cards or payment wording. The landing logic waits for the first families result, with a timeout. | — |
| Role load fails | Families error state with Retry | **Fail closed:** "We couldn't check your Safe Circle role." with **Retry** (calls `loadFamilies()`). No payment UI. A failed **refresh** keeps the last known list and its role (the existing `familyProvider` behaviour). | [code] |
| Non-admin who already has an active plan | Choose Plan shows their current plan banner | Profile → Subscription shows a read-only status (plan name, valid until, where the backend sends them) and the fixed text. No purchase, no Pay, no Continue. | — |
| 401 while loading | `familyProvider` expires the session (`family_controller.dart:244-...`) → Login | Unchanged. | [code] |
| Demo mode (dev builds only) | Demo families are separate demo data (`demo_family_controller.dart`) | The role comes only from the real `familyProvider`. Demo is always off in production. | [code] / [docs] |

---

## 5. What non-admins and users without a circle see

All texts are fixed, with no payment wording and no buttons that lead to payment. The proposed screen is a small, new "plan status" screen. The Choose Plan design is not changed.

- **Member (not admin anywhere):**
  - Title: **"Plan managed by your admin"**
  - Body: **"Your Safe Circle admin manages the plan."**
  - If they have their own active plan: a read-only line with the plan name and "Valid until <date>" (only the fields the backend sent).
  - Button: **"Back to Home"**.
- **No circle:**
  - Title: **"No Safe Circle yet"**
  - Body: **"Create or join a Safe Circle to get started."**
  - Buttons: **"Create Safe Circle"** (→ `/family/create`, as on Home) and **"Join with a code"** (→ `/family/setup/join`, as on Home).
- **Loading:** a spinner only.
- **Error:** **"We couldn't check your Safe Circle role. Please try again."** with **Retry**.

---

## 6. Existing tests and gaps

Tests that touch these entry points **[code]**:
- `test/features/subscription/subscription_launch_flow_test.dart`: 15 tests covering launch, login and sign-up → Choose Plan, ×, expiry, user switch, and Profile → Choose Plan. They use `FakeFamilyRemoteDataSource()` with **no families**.
- `test/features/subscription/subscription_flow_test.dart`: Uninstall Protection → Choose Plan, Choose Plan, Payment demo and overflow checks.
- `test/features/subscription/razorpay_payment_screen_test.dart` and `razorpay_live_mode_test.dart` (screen groups): Payment and success screens.
- `test/features/settings/settings_test.dart` ("Profile tab … opens its screen" includes the Subscription row) and `test/core/router/app_shell_test.dart` (Profile entry points).

**Gaps:** there are no tests for role-based visibility, route guards for the plan routes, role loading or error states, role changes, or the purchase guard.

**Expected test changes in Phase 2 (fixtures only, no weaker assertions):** the tests above that expect Choose Plan or Payment need their fake account to be an **admin**. That means adding one family with `is_owner: true` to their `FakeFamilyRemoteDataSource`, or overriding the new role provider. With no families, they would now correctly see the "no circle" screen instead. Every test that changes will be listed with the reason.

**Baseline on this branch (2026-12-18), before any change:** see the final section.

---

## 7. Proposal for Phase 2

**Definition of admin:** the signed-in user has `is_owner == true` **or** `my_permission == "admin"` (as parsed by `PermissionLevel`) in **at least one** circle returned by `GET /families`. Any other value, including missing values, means not admin there.

**Single source of truth:** a new derived provider `planAccessProvider` in `lib/features/subscription/presentation/providers/plan_access_provider.dart`, computed from `familyProvider` with no new request:
`loading` (initial or loading) · `error` (first load failed) · `noCircle` (loaded, empty) · `member` · `admin`.
There is also a small async helper that waits for the first result, with a timeout, for the landing decision.

**Changes:**
1. **Landing (A1):** `landingRoute()` returns Choose Plan only for an `admin` with no active plan. Everyone else goes to Home. Unknown, error or timeout also goes to Home, never to plans. Splash, OTP and Profile Setup are not changed: they already call `landingRoute()`.
2. **Route guard (R1, R3):** the router redirect sends `/security/plans`, `/security/payment`, `/security/demo-payment-success` and `/security/payment-confirmed` to a new `/security/plan-status` route unless the role is `admin`. The router also refreshes when `planAccessProvider` changes.
3. **Plan status screen (new):** shows the loading, error with Retry, no-circle and member states from §5. If the role becomes `admin` while it is open, it shows a single "View plans" button. **(Decision D3)**
4. **Profile "Subscription" (B4):** admin → Choose Plan (unchanged). Others → plan status screen.
5. **Home card (B1) and Uninstall Protection (B2/B3):** see **D2**.
6. **Purchase guard (B6):** at the very start of `PlanPurchaseController.purchase()`, if the role is not `admin`, return a failure with a fixed text before the gateway is called. The gateway, Razorpay launcher, order and verify code are **not changed**. `checkStatus()` (reconciling an order already paid) is left as it is. **(Decision D4)**
7. **Admins:** Choose Plan, Payment, Razorpay and the success screens are unchanged.
8. **Tests:** every case in the task list, plus the fixture changes listed in §6.

### Decisions needed from the developer

- **D1 — Admin definition.** Confirm: owner **or** `admin` permission in **at least one** circle, using `is_owner` and `my_permission` from `GET /families`, strict (unknown = not admin).
- **D2 — Home "Security & Subscription" card and guardian contacts.** The guardian screen exists only as the first step of the plan flow.
  - **(a) Recommended:** hide the Home card for non-admins and keep it for admins. Keep the Privacy & security "Guardian contacts" row for everyone. For non-admins, Uninstall Protection → Continue saves the numbers (in memory, as today) and goes back, never to plans.
  - (b) Hide both the Home card and the Privacy row for non-admins.
- **D3 — Role becomes admin while the status screen is open:** show a "View plans" button (recommended), or switch to Choose Plan automatically.
- **D4 — Checkout in progress when the role drops:** do not redirect away from Payment while a payment is processing (recommended; the payment result is still reconciled by the backend), or redirect immediately.

---

## Questions for the backend developer

1. **Should `POST /create-order` reject non-admins?** Hiding the UI in the app is only a convenience; the backend must refuse too. Which HTTP status and message: `403` with `{success: false, message: "Only a Safe Circle admin can manage the plan."}`? The app currently treats `409` as "already active". Please give the exact shape.
2. **How is a subscription tied to circle members?** `create-order` takes only `plan_id`. Which circle does a purchase cover? How are the `total_users` seats assigned? Does a member of an admin's circle count as covered?
3. **What does "admin" mean for billing?** Owner only, or Owner plus `my_permission: admin`? What is the Owner's `my_permission` value (`admin` or something else)? Does a former owner keep `admin` after a transfer?
4. **How can the app tell a user's role cheaply?** Today it uses `is_owner` and `my_permission` from `GET /families`, one call for all circles. Are these fields guaranteed, and in sync with `owner_id` (they have been seen to disagree)? Could `GET /subscriptions/current` or `/me` return a `can_manage_plan` flag instead?
5. **What happens to a non-admin member's features when the admin's plan expires?** Does any endpoint (location, SOS, members, etc.) refuse access based on a subscription? With which status code? Does it check the caller's own plan or the circle admin's?
6. **What does `GET /subscriptions/current` return for a non-admin member** whose admin has an active plan: `is_active: true` or `false`?

---

## 8. Implementation (Phase 2)

### Decisions applied
- **D1** Admin = `is_owner: true` or `my_permission: admin` in at least one circle of `GET /families`. Missing or unknown values count as not admin, and `owner_id` is never used.
- **D2 (a)** The Home card is admin-only. The Privacy & security "Guardian contacts" row stays for everyone. For a non-admin, Uninstall Protection → Save & Continue keeps the numbers (in memory, as before), shows "Guardian numbers entered on this device." and goes back.
- **D3** If the role becomes admin while Plan Status is open, a "View plans" button appears. There is no automatic switch.
- **D4** A payment that is processing or awaiting confirmation keeps Payment open whatever the role. The user is moved to Plan Status only after it finishes.
- **Money safety** The guard blocks only *starting* a purchase. The following keep working whatever the role, including an unknown role:
  - Pending-order reconciliation (`subscriptionStatusProvider` and the reconciler, unchanged).
  - "Check Payment Status" (`checkStatus`, unchanged). From Plan Status, a stored order awaiting the backend offers "Check payment status", which opens Payment.
  - The success screens, while the user's plan is active.

### How it works
| Piece | File | What it does |
|---|---|---|
| Single source of truth | `lib/features/subscription/presentation/providers/plan_access_provider.dart` (new) | `planAccessProvider` = `loading / error / noCircle / member / admin`, derived from `familyProvider` with no new request. `resolvePlanAccess` waits for the first result, with a 15 s timeout that counts as `error`. `planRouteRedirect` and `planRouteRedirectFor` hold the route rule. |
| Route guard (entry) | `lib/core/router/app_router.dart` | The global `redirect` calls `planRouteRedirectFor` for `/security/plans`, `/security/payment`, `/security/demo-payment-success` and `/security/payment-confirmed`. Others go to `/security/plan-status`. |
| Route guard (while open) | `lib/features/subscription/presentation/widgets/plan_route_guard.dart` (new) | Wraps the 4 guarded screens. When the role changes, the blocked screen is replaced by a neutral loader (never plans or payment), and the user is moved once that page is the top-most one. Choose Plan also refreshes the circle list when it opens. |
| Plan Status | `lib/features/subscription/presentation/screens/plan_status_screen.dart` (new), route `/security/plan-status` in `route_paths.dart` | The fixed texts from §5. Shows the user's own plan read-only, Retry on error, Create/Join with no circle, "View plans" once admin, and "Check payment status" for a stored paid order. |
| Launch prompt | `plan_prompt_controller.dart` | `landingRoute()` sends only an admin with no active plan to Choose Plan. An unknown, failed or timed-out role goes to Home. |
| Purchase guard | `plan_purchase_controller.dart` | `purchase()` fails with "Your Safe Circle admin manages the plan." before the gateway is called if the role isn't admin. `checkStatus()` is unchanged. |
| Home card | `home_screen.dart` | "Security & Subscription" is shown only when the role is `admin`, so it is also hidden while the role is unknown. |
| Profile row | `profile_screen.dart` (**unchanged**) | Still visible for everyone and still opens `/security/plans`. The router sends non-admins to Plan Status. |

**Not changed:** the Choose Plan visual design, the Payment screen, the success screens, the Razorpay gateway, launcher, order/verify/status data source and pending store, SOS, auth, Call/WhatsApp, location, family code, `profile_screen.dart`, `privacy_security_screen.dart` and `home_header.dart`.

### Tests
New: `test/features/subscription/plan_admin_only_test.dart` (35 tests):
- The admin rule, including owner, admin permission, view, emergency_only, missing and unknown values, `owner_id` ignored, 16 circles, member in one circle and admin in another, and a stale refresh.
- The route rule and money safety.
- The purchase guard: member, no circle and unknown role never reach the gateway; an admin does; `checkStatus` works for a member.
- The landing route: admin, admin with a plan, member, no circle, failed role, and a slow role.
- Real-router widget tests: admin and admin-permission see Choose Plan; for a member, every guarded route leads to Plan Status with no payment UI; a member's own plan is shown read-only; no circle shows Create/Join; loading shows a loader and then "View plans"; an error fails closed and Retry works; a role change while open moves the user; D4 during a held checkout; Choose Plan refreshes the role; member recovery opens Payment; the Home card is admin-only; the Profile row; Uninstall Protection for a member and for an admin.

Existing tests changed. These are fixtures only: no assertion was removed or loosened.

| File | Change | Why |
|---|---|---|
| `test/support/subscription_test_doubles.dart` | Added the `planAdminOverride` helper | The plan and payment flow is now admin-only; tests of that flow need an admin account |
| `test/features/subscription/razorpay_gateway_test.dart` | `planAdminOverride` in the `make()` container | Its purchases would now be refused (account had no circle) |
| `test/features/subscription/razorpay_live_mode_test.dart` | `planAdminOverride` in the 409 controller container and the screens container | Same |
| `test/features/subscription/razorpay_payment_screen_test.dart` | `planAdminOverride` in the container | Same |
| `test/features/subscription/subscription_flow_test.dart` | `planAdminOverride` in the container | Uninstall Protection → Choose Plan and the demo purchase are admin-only |
| `test/features/subscription/local_subscription_test.dart` | `planAdminOverride` in the controller container | Its demo purchases would now be refused |
| `test/features/subscription/razorpay_purchase_controller_test.dart` | `planAdminOverride` in `_container` | Its purchases would now be refused |
| `test/features/subscription/subscription_launch_flow_test.dart` | `planAdminOverride` in `_launch` | The launch prompt is admin-only. The family fake stays empty, so other screens (Map, Safe Circle) behave exactly as before; a real owned circle made those tabs' live screens never settle |

### Results
| | `flutter analyze` | `flutter test` |
|---|---|---|
| Baseline (this branch, before changes) | No issues | 1633 passed, 22 skipped, 0 failed |
| After Phase 2 | No issues | **1668 passed, 22 skipped, 0 failed** (1633 + 35 new) |

The Flutter tool was run with `FLUTTER_ALREADY_LOCKED=true` because a separate `flutter run` held the startup lock. That only skips the lock wait.

---

## 9. Notes for the developer and the client

- **(a) Product question: nothing in the app is gated by a subscription.** Location, SOS, Call/WhatsApp, Map, Screen Time, Lost Phone and Special Ring work the same with or without a plan (§3, checked in code). Hiding the purchase from non-admins therefore locks nobody out today. But it also means the plan currently unlocks nothing in the app. Please decide with the client what a plan should unlock, and whether a member is covered by their admin's plan.
- **(b) After a new user creates their first circle (and becomes its Owner), no plan prompt appears automatically.** The prompt runs only at app start, login and sign-up, and at that point the new user had no circle. They can reach the plans from the Home "Security & Subscription" card, which appears once they are Owner, or from Profile → Subscription. From the next app start the normal prompt applies, if they have no plan. No prompt was built for this, as requested.
- The role is refreshed when Choose Plan or Plan Status opens, after the user's own family actions, and on Retry or pull-to-refresh. It is **not** refreshed on app resume (that would change `FamilyController`, outside this task). A role changed by someone else is noticed at the next refresh.
- A member who reaches Payment only to recover a stored paid order still sees the Payment screen as it is (unchanged), including its Pay button. Pressing Pay is refused by the purchase guard with the fixed text, and no order is created.
