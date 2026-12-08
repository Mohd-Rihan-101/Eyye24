# Razorpay production readiness: Phase 1 analysis

Date: 2026-12-08. Code analysed: `main` @ `c167dea`. Read-only: no app code was changed, no API was called, and no payment was made.

Every finding is tagged with where it comes from:

- **[code]** means checked in code.
- **[docs]** means taken from project docs or Razorpay/Flutter documentation, not re-proven here.
- **[assumption]** means not confirmed by anyone.

## 0. Repository state (before any change)

- `git status`: on `main`, the working tree is clean, and there is no stash. **[code]**
- `feature/sos-real` is fully merged into `main` (PR #5). It holds no commits that `main` lacks. There is **no uncommitted SOS work** on this machine. **[code]**
- `feature/razorpay-live` (local and origin) holds **no commits beyond `main`**: it was merged as PR #2. `main` is 10 commits ahead of it, including SOS, Delete Account and the production-config commit `c167dea`. Working on that branch as it stands would mean building on outdated code. **[code]**

## 1. Mode safety

### 1.1 How the key is chosen today

- The key id comes only from create-order `data.key` (`RazorpayOrder.fromData`, `domain/razorpay_payment.dart:46`). It is not hard-coded anywhere. **[code]**
- `allowedRazorpayKeyPrefixes(isProduction: true)` returns **`['rzp_test_', 'rzp_live_']`** (`domain/payment_provider.dart:50-51`). Non-production builds return `['rzp_test_']`. **[code]**
- `validateRazorpayOrder` runs before anything is stored and before checkout opens, both for a new order and for a reused stored order. If a key's prefix is not allowed, it returns *"Payment is unavailable right now. No payment was started."* **[code]**

### 1.2 What happens with `APP_ENV=production`

| Backend key | Today | Target |
|---|---|---|
| `rzp_live_…` | Accepted. Checkout opens with no test texts, and Success has no TEST MODE badge. **[code]** | Same. |
| `rzp_test_…` | **Accepted.** A Razorpay **test checkout opens**. The Payment screen shows "Razorpay TEST MODE" once a test order is stored. If the backend then reports `is_active: true`, the app shows "Payment Successful" with a TEST MODE badge and grants the plan. **[code]** | **Refused** before checkout, with the fixed message *"Payments are temporarily unavailable…"*. No test checkout, no stored order, no test texts. |
| any other prefix | Refused, no checkout. **[code]** | Same, with the same fixed message. |

**Gap G1 (critical).** A production build will open a test checkout and treat a test payment as real access if the backend is still on, or falls back to, test keys.

**Gap G2.** The current internal-testing build (1.0.0+2) accepted test keys, so a tester's phone may hold a pending order with a `rzp_test_` key in secure storage. In production, the Payment screen shows the TEST MODE notice for it (`payment_screen.dart:113-116`), and "Check status" sets `lastPaymentWasTest` from it. An *awaiting-confirmation* test order also blocks Pay Now ("being confirmed") until the backend closes it. **[code]**

### 1.3 Is demo/test code reachable in production?

- `resolvePaymentProvider`: production → `razorpay` (Android/iOS) or `unavailable`, never `localDemo`, whatever `EYYE24_RAZORPAY_TEST` / `EYYE24_DEMO` say. **[code]**
- `planPaymentGatewayProvider` returns `UnavailablePaymentGateway` if `localDemo` is ever selected in production (second guard). **[code]**
- `SubscriptionStatusController` ignores device-saved demo subscriptions in production. **[code]**
- `resolveDemoMode`: production → off for every flag combination. **[code]**
- The `/security/demo-payment-success` route is still registered in production. Only `PaymentScreen._goToSuccess` uses it, and only when `gateway.isDemo`, which cannot happen in production. Reached any other way, it would still print "Demo Payment Successful". The manifest declares no deep links (only the launcher intent filter). Risk: low. **[code]**
- Test texts: they are reachable in production only through a test key (G1/G2). Once production refuses test keys, they become unreachable as long as the UI also stops reading `isTestKey` in production. **[code]**

## 2. Payment flow and what the user sees

1. **Choose Plan.** Plans come from `GET /plans` (only `status == "1"`). Loading, error and retry are handled there. **[code]**
2. **Payment screen.** Shows a summary card (plan, duration, users, amount), the "Payments are processed securely by Razorpay" line, and Pay Now. **[code]**
3. **Pay Now** → `PlanPurchaseController.purchase`. It sets `isProcessing` (button spinner, Back blocked by `PopScope`). If the account already has an active plan, it shows the error "You already have an active plan." **[code]**
4. **Order.** If a pending order is stored, the app first asks `GET /payments/{order_id}/status`:
   - unpaid → reopen the **same** order;
   - paid → "We're confirming your payment… please don't pay again";
   - closed or 404 → forget it and create a new one;
   - unreachable → "We couldn't check your previous payment attempt… No payment was taken." (never a second order);
   - unknown status → blocks for 1 h.

   Otherwise `POST /create-order {plan_id}`:
   - 409 → refresh the subscription and show "You already have an active plan, so no payment is needed";
   - 422 plan_id, 404, 5xx, network → fixed texts ending "No payment was taken.". **[code]**
5. **Order checks.** Key prefix, `order_` id, INR, amount > 0, and amount equal to the shown price. A mismatch stops with a fixed text. **[code]**
6. **Saved as pending, then checkout opens.** Options: key, order_id, amount, currency, name "EYYE24", prefill name/contact, theme, `confirm_close: true`. **[code]**
7. **Checkout result:**
   - **Cancelled** → "Payment cancelled. No money was taken — you can try again." The order is kept for reuse.
   - **Failed** → "The payment didn't go through: *<Razorpay's description>*. Your plan was not activated — you can try again." The button becomes **Retry Payment**. **Gap G3:** this shows Razorpay's raw text.
   - **External wallet** → fixed text.
   - **Success** → the order is marked `submitted`, then `POST /verify-payment`. **[code]**
8. **Verify:**
   - 2xx → confirm;
   - 401 → logout;
   - 422 or `success:false` → "We couldn't verify this payment… If money was deducted, it will be settled automatically — please don't pay again yet.";
   - network, timeout or 5xx → **pending**. **[code]**
9. **Confirm.** `GET /subscriptions/current` is read immediately, then after 2, 3 and 5 s, with the order status in between.
   - Only `is_active: true` counts → **Payment Success**.
   - A closed order → fixed failure text.
   - Still not active → **pending**: a "We're confirming your payment with the server…" notice and a **Check Payment Status** button. **[code]**
10. **Success screen.** Shown only if `subscriptionStatusProvider` holds a Razorpay subscription with `is_active: true` for this account. Otherwise it reads "No confirmed payment to show…". It lists Plan, Members, **Started (date + time)**, Valid until (date + time), Amount and Payment ID (selectable). Back and Continue go Home. **[code]**
11. **App start / Payment screen open.** `SubscriptionStatusController` runs `RazorpaySubscriptionReconciler.load`: the stored order's status, then `/subscriptions/current`. If a stored order is awaiting confirmation, the Payment screen calls `checkStatus` once on open. **[code]**

## 3. Money-safety edge cases

| Case | Behaviour today | Verdict |
|---|---|---|
| Pays, verify fails (422 / `success:false`) | Fixed text "couldn't verify… don't pay again yet". The order stays `submitted`, so Pay Now is blocked until the backend closes it or reports paid. **[code]** | OK |
| Pays, verify times out / network lost | Pending notice + Check Payment Status. Verify is **never re-sent**, and the payment id and signature are not stored (by design). If the backend only activates via verify (no webhook), the user stays "confirming" until the backend reconciles. **[code]** + backend behaviour **[assumption]** | **G4: depends on the backend webhook** |
| App killed / backgrounded after paying, before the callback | The order is stored as `created`. On next start the reconciler asks its status: paid → `submitted` → pending UI. If the backend still says "pending" (no webhook), Pay Now **reopens the same order**. Razorpay refuses a second payment on an order that is already paid **[docs/assumption]**, so there is no double charge, but the user can't get access until the backend learns of the payment. **[code]** | OK in app; G4 again |
| Double tap on Pay | Three guards: `PlanPurchaseState.isProcessing` (returns `busy`), the gateway's `_inProgress`, and the launcher's `_isOpen`. The button shows a spinner. Tested. **[code]** | OK |
| Back during checkout | Razorpay `confirm_close: true` asks before closing. `PopScope(canPop: !isProcessing)` on Payment. **[code]** | OK |
| Checkout dismissed | `PAYMENT_CANCELLED` → cancelled notice, order kept and reused. **[code]** | OK |
| Payment failed | Failure text + Retry (same order reused while unpaid). **[code]** | OK except G3 |
| 409 active subscription exists | No order, no checkout. The subscription is re-read: active → calm notice and Pay Now disabled; otherwise "a plan being set up… no payment was taken". **[code]** | OK |
| Pending-order recovery on next start | `reconcilePendingOrder` on every subscription load. 404/closed → cleared; paid → submitted; network error → kept. **[code]** | OK |
| Access without backend confirmation | Never: only `is_active: true` from `/subscriptions/current` activates. A Razorpay "confirmed" without the server subscription is refused (`plan_purchase_controller.dart:147-151`). **[code]** | OK |
| "Payment successful" before the backend confirms | Never: the success screen renders only for a server-active subscription. **[code]** | OK |
| Server unreachable at start | Counts as "no plan" → Choose Plan. A purchase would hit create-order, and the backend's 409 prevents a second subscription. **[code]** | OK |
| Stale test-key order from the internal build | See G2. **[code]** | **Gap** |

## 4. Security

- **Secrets scan** (working tree + full `git log --all -p`) for `rzp_(test|live)_…`, `key_secret`, `razorpay_secret`, `keySecret`, `RAZORPAY_KEY_SECRET` and `webhook_secret`: **no secret anywhere**. The only key-shaped strings are placeholders such as `rzp_test_EXAMPLEKEY0001` and `rzp_live_EXAMPLE…` in tests (and in the history of `cef2ad1` and `1db7146`). **[code]**
- `dart_defines/production.json` = `{"APP_ENV":"production","EYYE24_DEMO":"false"}`. It holds no key, no URL override and no test flag. **[code]**
- Keys: the public key id comes from the backend only and is never logged. The pending store keeps order id, public key id, amount, currency, plan id, time and stage, but **never** the payment id, signature, name or mobile. **[code]**
- Logs: `LoggingInterceptor` logs method, URL and status only. `AppLogger` is a no-op unless `kDebugMode`. The subscription feature has no `print`/`debugPrint`. Raw backend messages are kept inside exceptions and are not shown (fixed texts), **except G3** (Razorpay's own description). **[code]**
- Release build:
  - `proguard-rules.pro` has Razorpay's rules: keep `com.razorpay.**`, `@JavascriptInterface`, `onPayment*`, and `-optimizations !method/inlining/`. **[code]**
  - R8 minification is enabled for release by the Flutter Gradle plugin, and the release build type is not debuggable by default. **[docs]**; the 1.0.0+2 build report checked the result with `aapt2`. **[docs]**
- Signing: the upload key comes from the git-ignored `android/key.properties` (its contents were not read). No keystore or properties file is tracked. Release builds fail without them, with no fallback to the debug key. **[code]**
- Network: the base URL is `https://eyye24.com/api/v1` (HTTPS). The manifest has no cleartext flag. **[code]**

## 5. UX and quality

- **"Started" shows 5:30 AM**: `confirmed_payment_success_screen.dart:121` uses `formatSubscriptionDateTime` (date and time in local zone). A backend `start_date` of midnight UTC becomes 05:30 IST. **[code]**
  - Note: converting a midnight-UTC date to local time shifts it to the **previous day** for anyone west of UTC. A date-only value should take the calendar date from UTC, not from local time. **[code]**
- "Valid until" and Choose Plan's "Active until / Expired on" also show a time. Whether `expire_date` is a meaningful instant or also midnight UTC is a backend question. Out of scope unless you want it. **[code]**
- Texts: all failures use fixed app texts except G3. The production "test key" refusal uses a generic text with no next step. **[code]**
- Retry paths: Retry Payment (same order), Check Payment Status, and Choose Plan retry. **[code]**
- Accessibility: the buttons are standard Material buttons, the success icon has a semantic label, and the Payment ID is selectable. The notices use plain text (not colour only). There is no live-region announcement when the pending notice appears (minor). **[code]**

## 6. Tests

Baseline on `main` @ `c167dea`: see §8.

Existing coverage **[code]**: production never uses the demo; prefix rules; live key opens checkout with no test texts; unknown prefix refused; 409 at gateway, controller and screen; reuse of the same order after cancel and failure; stored order paid/closed/404/offline/unknown; verify 422, `success:false`, network and timeout → pending; polling; 401 everywhere; double tap (controller); the pending record holds no secrets; and a production.json config test.

Missing:

- a test key refused in production (today the opposite is asserted);
- a stale test-key order ignored in production;
- the demo success screen guarded in production;
- the failure text without Razorpay's description;
- the date-only "Started";
- a gateway-level double `pay()`;
- end-to-end "app killed after paying → next start shows confirming, no new order".

## 7. Gaps found

| # | Gap | Severity |
|---|---|---|
| G1 | Production accepts `rzp_test_` keys → test checkout, test payment treated as real access | **Critical** |
| G2 | A stale test-key pending order (from the 1.0.0+2 internal build) shows TEST MODE / blocks Pay in production | Medium |
| G3 | Razorpay's raw failure description is shown on screen | Low/medium (rule 6) |
| G4 | Verify lost + no webhook → paid user stuck "confirming" | **Backend** (app shows the correct state; no double charge) |
| G5 | "Started" shows a time (5:30 AM) | UX |
| G6 | Demo success route registered in production (unreachable in practice) | Low |

## 8. Baseline

On `main` @ `c167dea`, 2026-12-08:

- `flutter analyze`: no issues found.
- `flutter test`: 1551 passed, 22 skipped, 0 failed.

## 9. Phase 2 results (2026-12-08, branch `feature/razorpay-production-hardening` from `main`, not committed)

| Gap | Fix |
|---|---|
| G1 | `allowedRazorpayKeyPrefixes(isProduction: true)` → `['rzp_live_']`. Any key the build does not accept is refused before checkout with the fixed `paymentsUnavailableMessage`: "Payments are temporarily unavailable. No payment was taken. Please try again later." Development keeps `rzp_test_` behind `EYYE24_RAZORPAY_TEST`. |
| G2 | `PendingPaymentStore.acceptedKeyPrefixes` (wired from the same rule) deletes a stored order whose key the build does not accept. It is never reused, never reconciled and never shown. In production, the Payment and Success screens also never show test texts. |
| G3 | A checkout failure shows the fixed `paymentFailedMessage`. Razorpay's own description is never shown. |
| G4 | No app change (decision). See the backend questions below. |
| G5 | `formatSubscriptionDate` ("8 Dec 2026", UTC calendar date) for Started and Valid until on Success, and Active until / Expired on in Choose Plan. |
| G6 | The demo success screen draws nothing and goes Home in production. |

Results: `flutter analyze` reports no issues, and `flutter test` gives 1578 passed, 22 skipped, 0 failed (baseline 1551; +27 new tests, none removed).

There is no support contact yet. One should be added to the "temporarily unavailable" text later.

## 10. Questions for the backend developer

1. **Live keys.** Are the live key id and secret loaded only on the server, and was the config cache cleared (`php artisan config:clear` / `config:cache`)? Does create-order now return `data.key` starting with `rzp_live_`? (The app now refuses anything else in production.)
2. **Webhook.** Is a LIVE webhook configured and its signature verified (`payment.captured`, `order.paid`, `payment.failed`), so that a paid order activates the subscription **without** the app's verify call? The app never re-sends verify after a timeout or network loss.
3. **Verify twice.** Is `POST /verify-payment` safe to call twice with the same values (no duplicate subscription, no error that hides success)?
4. **Verify response bodies.** What are the exact success and error bodies of verify-payment (2xx shape; 4xx codes and shapes)?
5. **Payment status values.** What values can `GET /payments/{order_id}/status` `data.status` take after payment, failure and expiry? The app currently assumes paid = paid/captured/success/successful/completed, closed = failed/expired/cancelled/canceled, unpaid = pending/created/attempted.
6. **Refunds.** What happens to the subscription when a payment is refunded from the dashboard: is it deactivated, and does `/subscriptions/current` then return `is_active: false`?
7. **Test-mode payments.** Does the server reject test-mode payments and orders now that it runs live (no subscription activated from a `rzp_test_` payment)?
8. **`APP_DEBUG=false`** in production, so error responses carry no stack traces or file paths.
9. **Old test subscriptions.** Please cancel the old test-mode subscriptions on user_id 11 (and any other test accounts) before the live test.
10. **Pending orders.** How are abandoned pending orders and subscriptions from create-order cleaned up? Does create-order reuse or expire them?
11. **Dates.** Are `start_date` and `expire_date` calendar dates (midnight UTC)? Is the plan valid *through* `expire_date` or *until* it?
