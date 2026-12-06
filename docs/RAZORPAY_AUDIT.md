# Razorpay integration — audit (Phase 1)

Date: 2026-12-01 · Branch: `feature/razorpay-integration` (cut from `main` @ `e51e728`, all uncommitted work kept).
Scope: the uncommitted Razorpay TEST MODE work under `lib/features/subscription` and related core files, compared with the **verified** backend contract (Postman collection `EYYE24_Payments.postman_collection.json` and the sample responses supplied by the developer).

Each finding is tagged:

- **[code]**: checked in code.
- **[docs]**: from docs, the collection or the Razorpay/Flutter documentation.
- **[assumption]**: not verifiable here.

---

## 1. Summary: the top issues

| # | Severity | Finding |
|---|---|---|
| 1 | **Blocker** | All four payment paths are wrong, and `GET /plans` is not used at all. The app calls `/subscription/orders`, `/subscription/payments/verify`, `/subscription/orders/{id}` and `/subscription/current`. The real paths are `/create-order`, `/verify-payment`, `/payments/{order_id}/status` and `/subscriptions/current`. **[code]** `lib/core/network/api_endpoints.dart:204-218` |
| 2 | **Blocker** | create-order parsing reads `key_id`, but the backend sends `key`. Every real order would be rejected as an "unexpected response", so checkout would never open. **[code]** `domain/razorpay_payment.dart:42,48-50` |
| 3 | **Blocker** | Plans are hardcoded (`presentation/models/plan_option.dart:66-108`). Backend plan IDs come from build flags (`EYYE24_RAZORPAY_TRIAL_PLAN_ID` / `_FAMILY2_PLAN_ID`, `app_config.dart:132-137`) and are sent as a **string**. The backend expects the integer `id` from `GET /plans`. **[code]** |
| 4 | **High** | `GET /subscriptions/current` ignores `data.is_active`. Activity is computed on the device from a guessed `subscription` object (`plan_id`, `transaction_id`, `starts_at`, `expires_at`, `max_members`, … in `razorpay_payment.dart:312-370`), and that parser is strict. So when the real active object has any other shape, the parse fails. `subscription_status_provider.dart:36-43` then turns the failure into "no subscription". **A user who has paid would be shown as having no plan.** **[code]** |
| 5 | **High** | The success body of verify-payment is guessed (`{verified: bool}`, `razorpay_payment.dart:230-240`). A real 200 without `verified` becomes a `ServerException`, so a successful payment is shown as "couldn't confirm". It doesn't crash, but it's wrong. **[code]** |
| 6 | **High** | No 401 handling anywhere in subscription. On 401, create-order shows text but doesn't call `expireSession()` (`razorpay_test_payment_gateway.dart:213`). On 401, verify becomes "pending" (`:199-204`). The status provider swallows every error as `null` (`subscription_status_provider.dart:41`). `DEVELOPMENT_CONTEXT.md` already lists this as open issue #4. **[code]** |
| 7 | **High** | Cancel, failure and external wallet clear the pending order immediately (`razorpay_test_payment_gateway.dart:121-135`). Every Retry then creates a **new** backend order and a new pending subscription. Clearing also drops reconciliation for the "callback said failed/cancelled but the payment was later captured" case, which happens with UPI intent flows. **[code]** + **[docs]** (Razorpay notes that late authorisation and capture can happen after a client-side failure) |
| 8 | Medium | The order-status enum is guessed: `created/attempted/paid/failed/expired` (`razorpay_payment.dart:248-277`). The real known value `pending` maps to `unknown`, which is safe (not terminal). But `paid/failed/expired` are unverified, and so is the `payment_id` key (the real key is `razorpay_payment_id`). **[code]** |
| 9 | Medium | Checkout prefill uses the session user's name, **email** and mobile (`payment_providers.dart:61-64`). The contract supplies `customer_name` and `customer_mobile` for prefill, and these are ignored, along with `payment_order_id`, `subscription_id` and `plan_name`. **[code]** |
| 10 | Medium | Raw error strings can reach the UI. `_orderErrorMessage` falls back to `'${e.message} No payment was taken.'` (`razorpay_test_payment_gateway.dart:215`), so a Laravel 422 message such as "The plan id field is required." is shown verbatim. `ApiClient` turns any non-Dio error into `UnknownException(e.toString())` (`core/network/api_client.dart:122`). **[code]** |
| 11 | Medium | "Verify OK but not active yet" returns `PaymentPending` at once, with no short polling of status or current (`razorpay_test_payment_gateway.dart:180-185`). **[code]** |
| 12 | Low | Dead code from the older "Individual/Family monthly/yearly" flow is still routed: `/security/payment-success` → `PaymentSuccessScreen` (`app_router.dart:244-245`, `route_paths.dart:69`). Nothing navigates to it. It is fed by `SubscriptionFlowController.payNow` + `PaymentRepository` (always null) + `payment_ui_preview.dart`. **[code]** |

What is already good and will be kept:

- The sealed result types.
- The test-key-only guard (`rzp_test_`).
- The `order_` / INR / amount sanity checks.
- The launcher's duplicate-callback, stale-resync and missing-plugin guards.
- The save-pending-before-checkout ordering.
- Per-user secure storage.
- Three layers of double-submit guards.
- No secret in the app.
- No body logging.
- `PaymentConfirmed` is only ever created from a backend answer.

---

## 2. What exists

### SDK and platform

- `razorpay_flutter: 1.4.7` is in `pubspec.yaml:50`. **[code]**
- The plugin needs Android minSdk 19 **[docs: plugin build.gradle]**. The app uses `flutter.minSdkVersion` (`android/app/build.gradle.kts:61`), which is 24 in this Flutter SDK (`FlutterExtension.kt:26`). OK. **[code]**
- R8/ProGuard: `android/app/proguard-rules.pro` has Razorpay's keep rules (JavascriptInterface, `com.razorpay.**`, `onPayment*`, no method inlining). The Flutter Gradle plugin adds `proguard-rules.pro` automatically (`flutter_tools/.../FlutterPlugin.kt:222`). The release build type sets no `isMinifyEnabled` override (`build.gradle.kts:77-82`), so Flutter's default (R8 on in release) applies. **[code]** A release R8 build has not been run in this audit. **[assumption]**
- iOS:
  - The deployment target is 13.0 (`project.pbxproj`). The Razorpay pod needs 10.0+. **[code]** **[docs]**
  - There is no `Podfile` in the repo. It is generated by `pod install` on a Mac. **[code]**
  - There are no `LSApplicationQueriesSchemes` for UPI apps in `Info.plist`. They are needed if UPI intent should launch GPay, PhonePe or Paytm on iOS. **[code]** **[docs]**
  - iOS has never been built. Not in scope.

### Key configuration

- The key id comes only from the create-order response (`RazorpayOrder.keyId`, `razorpay_payment.dart:70`). It is not hardcoded anywhere (a grep for `rzp_test_…`/`rzp_live_…`/`key_secret` in `lib/`, `android/` and `ios/` found nothing). **[code]**
- `validateTestOrder` refuses any key that is not `rzp_test_` (`razorpay_payment.dart:92-97`). **[code]**
- `APP_ENV=production` forces the provider to `unavailable` (`domain/payment_provider.dart:26-34`). **[code]**

### Flow

```
ChoosePlan (local list) → Continue = push /security/payment (no API)
Payment → Pay Now → PlanPurchaseController.purchase
  → (hasActiveSubscription?) → RazorpayTestPaymentGateway.pay
     createOrder → validateTestOrder → pendingStore.save → launcher.open
     success → verify → fetchCurrent → PaymentConfirmed(subscription)
     cancel/failure/wallet → pendingStore.clear → Cancelled/Failed
  → Confirmed → go /security/payment-confirmed
Launch/Splash → subscriptionStatusProvider → Reconciler.load
  → fetchOrderStatus(pending) → fetchCurrentSubscription
```

Files:

- `data/razorpay_test_payment_gateway.dart` (gateway and reconciler)
- `data/razorpay_checkout_launcher.dart` (SDK wrapper)
- `data/subscription_payment_remote_data_source.dart`
- `data/pending_payment_store.dart`
- `data/payment_providers.dart`
- `domain/razorpay_payment.dart`
- `domain/payment_provider.dart`
- `presentation/providers/plan_purchase_controller.dart`
- `presentation/providers/subscription_status_provider.dart`
- `presentation/screens/payment_screen.dart`
- `presentation/screens/confirmed_payment_success_screen.dart`

**[code]**

### Callbacks

`SdkRazorpayCheckoutLauncher` (`razorpay_checkout_launcher.dart:61-176`):

- Uses a fresh SDK per open.
- Only the first callback counts.
- Ignores a callback for a different `order_id` (a stale resync).
- Maps `PAYMENT_CANCELLED` (code 2) to Cancelled.
- Treats the unknown `'error'` event as a failure.
- Uses `clear()` in `finally`.
- Refuses a second open.

All of this is sound. **[code]**

### Data layer and envelope

- `_data()` (`subscription_payment_remote_data_source.dart:99-114`) unwraps `{success, data}` and throws a `ServerException` on `success:false` or a non-map body. **[code]**
- HTTP errors are mapped in `core/network/network_exceptions.dart`:
  - 401/403 → `UnauthorizedException`
  - **422 → `ValidationException(message, fieldErrors)`**, read from `message` + `errors`. This works for Laravel's 422 shape, **which has no `success` key**: nothing reads `success` on error bodies, so it does not crash. **[code]**
  - other statuses → `ServerException(statusCode)`
- `ApiClient` retries a GET once on connection failures only. POST is never retried (`api_client.dart:56-58,170-196`). **[code]**

### Models

| Model | Status |
|---|---|
| `RazorpayOrder` | Wrong keys (see #2) |
| `PaymentVerification` | Guessed |
| `SubscriptionOrderStatus` / `ServerOrderStatus` | Guessed values |
| `parseServerSubscription` | Guessed shape |
| `CheckoutPlan` / `PlanOption` | Local, hardcoded |
| `PendingPaymentOrder` | `order_id` + `plan_key` + `created_at`, JSON in secure storage, key `eyye24_pending_razorpay_order_<userId>` |

**[code]**

---

## 3. Contract match, endpoint by endpoint

| Endpoint | App today | Verified contract | Match |
|---|---|---|---|
| Plans | none: `plan_option.dart` constants | `GET /plans` → `[{id:int, name, price:"1.00", duration_days, total_users, short_description, status:"1", items[].description}]` | ✗ Not used |
| Create order | `POST /subscription/orders {plan_id:"<string>"}` | `POST /create-order {plan_id:<int>}` | ✗ Path and type |
| Create order (response) | reads `order_id, key_id, amount, currency, plan_id?` | `payment_order_id, order_id, status, amount (paise), currency, subscription_id, key, plan_name, customer_name, customer_mobile, …` | ✗ `key_id`≠`key`; prefill fields ignored |
| Verify | `POST /subscription/payments/verify` with the 3 fields | `POST /verify-payment` with the same 3 fields | Body ✓, path ✗ |
| Verify (success) | expects `data.verified:bool` | **unknown** | ✗ Guessed |
| Verify (422) | `ValidationException` → "could not be verified" | `{message, errors}` with no `success` key | ✓ Parsed safely. The UI message is generic (good) |
| Order status | `GET /subscription/orders/{id}` → `{order_id, status, payment_id}` | `GET /payments/{order_id}/status` → `{order_id, status:"pending", razorpay_payment_id, paid_at, …}` | ✗ Path, `payment_id` key. Values after `pending` are **unknown** |
| Current | `GET /subscription/current` → `data.subscription` (strict guessed object) | `GET /subscriptions/current` → `{is_active:bool, subscription:null\|object}` | ✗ Path; `is_active` ignored; object shape **unknown** |
| Old leftovers | `/security/payment-success` route and `PaymentRepository` / `payment_ui_preview` / `SubscriptionFlowController.payNow` | none | Dead code (see #12) |

---

## 4. Bugs and risks by scenario

| Scenario | Current behaviour | Verdict |
|---|---|---|
| Hardcoded values | Plan list, prices, names, features, plan IDs from build flags, card colour keyed on `id == 'trial'` (`choose_plan_screen.dart:211-212`). No hardcoded key or secret. | ✗ Plans must come from the API **[code]** |
| Secret in app | None. The verify body carries exactly the 3 fields. | ✓ **[code]** |
| Logging | `LoggingInterceptor` logs only method, URI and status in debug builds. The status URI contains the **order id** (not a payment id, signature or token). Bodies and headers are never logged. | ✓ (note: order id in debug log) **[code]** |
| Double tap or double submit | Guarded by `PlanPurchaseController.isProcessing` (`plan_purchase_controller.dart:64`), the gateway's `_inProgress` (`razorpay_test_payment_gateway.dart:58`), the launcher's `_isOpen` (`razorpay_checkout_launcher.dart:80`) and the button's `loading` (`payment_screen.dart:158`). `PopScope` blocks Back while processing. | ✓ **[code]** |
| Cancel | Pending cleared, "Payment cancelled" notice; Retry → **new order** | ⚠ #7 |
| Failure | Pending cleared, "Payment failed: <Razorpay description>" + Retry → new order | ⚠ #7. The Razorpay description is shown verbatim; it is usually user-facing text **[assumption]** |
| External wallet | Treated as failed, pending cleared | ✓ No external wallets are configured in options, so this is rare **[code]** |
| App killed or backgrounded in checkout | The pending order is saved **before** open. On next launch, the reconciler asks status then current. Wrong paths and parsing make this a no-op today. | Design ✓, wiring ✗ **[code]** |
| Network lost after success, before verify | Verify network error → `PaymentPending`, order kept → "Check Payment Status" button + reconcile on launch. The app **never re-sends verify**: if the backend relies on verify (not a webhook) to activate, the subscription stays pending until the backend reconciles. | ⚠ Depends on the backend (question Q5/Q6) **[assumption]** |
| 401 expired session | Not routed to Login (#6) | ✗ **[code]** |
| 422 validation shape | Parsed without crash. On create-order the raw backend message is shown (#10). On verify the message is generic. | ⚠ **[code]** |
| Status provider timeout | 15 s overall around status + current (each GET can retry with 30 s timeouts). On timeout → `null` → the launch prompt shows Choose Plan, even to a paid user. | ⚠ Safe direction, but a wrong prompt **[code]** |
| Another account on the same device | Pending store keyed per user id. The status provider rebuilds on user change. `selectedPlanOptionProvider` is not reset per user (harmless, UI only). | ✓ **[code]** |
| Price changed on server | `validateTestOrder` refuses if the server amount ≠ the price shown. With plans from `/plans` this stays a valid guard: compare to the parsed plan price. | ✓ Keep **[code]** |

---

## 5. Choose Plan design vs real data

**[code]** + **[docs]**

- Backend name `"Family Plan – 2+ Members"`: `_displayText` (`choose_plan_screen.dart:226-227`) rewrites only `2 Member(s)` → `2+ Member`. The real name doesn't match that regex, so it passes through unchanged. But the helper exists to rewrite text, which conflicts with "display backend text as it is". It is used for names and features and must stop touching backend text. The members chip (`_membersChipLabel`) is derived from `total_users` and can stay as it is.
- `short_description` maps to the existing description slot. `items[].description` maps to the feature rows. The cards are `Column`s inside a scroll view, so any number of features (6 vs 7 or more) and long names wrap without overflow (`Expanded` title, `Expanded` feature text).
- Card colour is chosen by `option.id == 'trial'`. Backend ids are ints, so this needs a display-only rule (see the open questions).
- Price: the app uses `int priceRupees`. The backend sends `"1.00"` / `"199.00"` as strings. They must be parsed to integer paise with no `double`. Show `₹1` / `₹199`, and `₹1.50` only if paise ≠ 0.

---

## 6. Tests today

**[code]** There are 8 Razorpay test files (~2,700 lines). They cover:

- launcher callbacks: success, failure, cancel, wallet, unknown, duplicate, stale order, double open, missing plugin, unsupported platform
- order model validation: live key, currency, prefix, amount, plan mismatch
- checkout option building (no invented prefill, no method restriction, no secret)
- gateway outcomes (cancel, failure, wallet, 4xx rejection, `verified:false`, verify network error → pending, current not active → pending)
- reconciler (terminal, attempted, unreachable, 404, newer order kept)
- provider resolution (default/production/unsupported)
- controller double tap, pending → `checkStatus`
- Payment screen widget states

**Gaps:**

- no `GET /plans` parsing (string price/status, `status != "1"` filtered, `items`)
- no create-order parsing of the **real** body (`key`, `customer_*`, `subscription_id`)
- no 422 test on create-order
- no 401 → `expireSession` test anywhere in subscription
- no `is_active` handling
- no "verify ok → poll → active" or "verify ok → poll exhausted → calm pending" test
- no test for reusing a pending order after a cancel
- no Choose Plan widget test with API plans (loading, error, retry)

`razorpay_gateway_test.dart` and `razorpay_test_payment_test.dart` overlap heavily.

**Every existing Razorpay test encodes the old paths and guessed bodies.** Fixing the contract means updating those fixtures and expectations: they assert the wrong behaviour. Each change will be listed. No assertion about safety (no secret, test key only, no auto-activation) will be weakened.

---

## 7. Dead or isolated code proposed for removal (needs approval)

| Item | Why |
|---|---|
| `RoutePaths.securityPaymentSuccess` + route + `presentation/screens/payment_success_screen.dart` | Unreachable; old flow |
| `data/payment_repository.dart`, `data/payment_ui_preview.dart` | Always-null repository; preview path |
| `SubscriptionFlowController.payNow/_checkout` + payment fields in `SubscriptionFlowState` (`plan`, `cycle`, `paymentMethod`, `paymentRequest`, `completion`, …) | Only used by the dead screen. **The guardian part stays** (used by Uninstall Protection and Privacy & Security). |
| `domain/payment.dart` `PaymentRequest`, `PaymentMethod`; `domain/subscription_plan.dart` `PlanType`/`BillingCycle` (keep `formatRupees` or move it) | Old Individual/Family monthly/yearly model |
| `AppConfig.razorpayTrialPlanId` / `razorpayFamily2PlanId` + the two build flags | Plan ids now come from `GET /plans` |
| The old `/subscription/*` endpoint constants | Replaced by the verified paths |

The tests that cover only the dead flow (`subscription_flow_test.dart` and `subscription_flow_controller_test.dart`, in the parts about `payNow` and the `/security/payment-success` route) would be removed together with it. That is a deletion of tests for deleted code, not a weakening.

---

## 8. Build flags today

- `--dart-define=EYYE24_RAZORPAY_TEST=true` turns on Razorpay test checkout. It is off by default.
- Off: the **labelled local demo** is used (a confirm dialog, a subscription saved on the device, a "DEMO" pill, nothing external opened).
- `APP_ENV=production` + the flag: purchases are refused, never demo, never live.
- The two plan-id flags will be removed.

---

## 9. Phase 2 and 3 results (2026-12-01)

| Audit item | Fix |
|---|---|
| 1 Paths | `ApiEndpoints.plans`, `createOrder`, `verifyPayment`, `paymentStatus(id)`, `currentSubscription` (verified paths) |
| 2 `key` | `RazorpayOrder.fromData` reads `key`, `customer_name`, `customer_mobile`, `subscription_id` and `payment_order_id`. A test asserts that the old `key_id` is not accepted |
| 3 Plans | `GET /plans` → `domain/plan_option.dart` (prices are string → integer paise; only `status "1"` plans; features from `items[].description`). The two plan-id build flags are removed. `plan_id` is sent as an int |
| 4 `is_active` | `parseCurrentSubscription` returns an active record only when `is_active == true`. `UserSubscription.serverIsActive` overrides every device date check |
| 5 Verify | Any 2xx means "submitted". Then `GET /subscriptions/current` is polled: 1 call + 3 calls after 2 s, 3 s and 5 s, with the order status between them. After that, a calm "confirming" message. Verify is never repeated |
| 6 401 | The plans provider, status provider and purchase controller (`PaymentUnauthorized`) call `expireSession()`. The status provider does it after its build completes: awaiting it inside the build hung `.future`, and a test caught this |
| 7 Cancel/failure | The order is kept. The next Pay Now checks `/payments/{id}/status` and reopens the same order while it is unpaid (same plan only) |
| 8 Prefill / 422 | Prefill comes from create-order. For an order reopened after a restart, it falls back to the signed-in user's name and mobile (not stored). Create-order errors are mapped from the `errors` keys only. Raw backend text is never shown |
| 11 Polling | See 5 |
| 12 Dead code | Approved. It is the **last** step, after a WIP snapshot commit |

Pending-order record (flutter_secure_storage, key `eyye24_pending_razorpay_order_<userId>`) has these fields:

- `order_id`, `plan_id`, `key_id` (public), `amount`, `currency`, `created_at`
- `stage`: `created` or `submitted`

`plan_id` and `stage` were added beyond the agreed fields. `plan_id` stops an order from being reused for a different plan. `stage` records whether Razorpay reported success on this device, in which case the order is never paid again. Neither is secret. The record never holds a payment id, signature, name, mobile or email. A record written by an older build is deleted on read.

Choose Plan: the design is unchanged.

- Cards alternate indigo and red by API order.
- Backend names and features are shown verbatim. The old "2 Member" → "2+ Member" rewrite of backend text was removed. The members chip, which is the app's own text, still reads "2+ Member" for 2 users and is not shown for 1 user.
- Empty descriptions and empty feature lists are skipped rather than drawn blank.
- Long names and any number of features wrap: the layout is a column in a scroll view.
- A spinner shows while plans load. A failure shows a safe message with Retry. A list with no active plans shows a calm empty message.

### Assumptions (all in `domain/payment_backend_contract.dart`)

1. Payment status values:
   - unpaid: `pending` (confirmed), `created`, `attempted`;
   - paid: `paid`, `captured`, `success`, `successful`, `completed`;
   - closed: `failed`, `expired`, `cancelled`, `canceled`;
   - anything else is unknown. It is never treated as paid. For an order not paid on this device, it blocks a new order for 1 hour.
2. The keys of the active `subscription` object, tried in order. None is required:
   - plan: `plan_id`, `plan_name`/`name`, `total_users`/`max_members`, `duration_days` (also a nested `plan`);
   - payment: `razorpay_payment_id`/`transaction_id`;
   - dates: `starts_at`/`start_date`/`started_at` and `ends_at`/`end_date`/`expires_at`/`expiry_date`.
   - Its `amount` is not read, because its unit is unknown.
3. The verify-payment success body is not read. A 2xx with `success: false` counts as a refusal.
4. `is_active` accepts `true`/`false`, `1`/`0` and `"1"`/`"0"`. Anything else is an error, and the plan is treated as not active.
5. `paid_at` is an ISO-8601 string. It is only parsed, never used to decide anything.

### Tests

- **Baseline:** 1383 passed, 22 skipped, 9 failed. 8 of the failures were in `subscription_flow_test.dart` (pre-existing, from the Choose Plan redesign). The 9th could not be identified from the captured output.
- **Now:** 1454 passed, 22 skipped, 0 failed.
- `flutter analyze`: no issues (after restoring the accidentally reformatted files, TECHNICAL_ISSUES 1.6).

## 10. Dead code removed (2026-12-01, after WIP snapshot `1db7146`)

| Removed | Why |
|---|---|
| `RoutePaths.securityPaymentSuccess`, its `GoRoute` and import in `app_router.dart`, and `presentation/screens/payment_success_screen.dart` | The old flow's success screen; nothing navigated to it |
| `data/payment_repository.dart`, `data/payment_ui_preview.dart` | The repository was always null; the preview path was only for the old flow |
| `SubscriptionFlowController`: `PayNowOutcome`, `selectPlan`, `selectCycle`, `selectPaymentMethod`, `payNow`, `_checkout`, `reset` | The old payment path (`reset`'s only caller was the removed screen). **`setGuardians` is kept** |
| `SubscriptionFlowState`: `CheckoutCompletion` and the plan, cycle, payment-method, processing, error and transaction fields | Old payment state. **`firstGuardian` and `secondGuardian` are kept** |
| `domain/payment.dart`: `PaymentMethod`, `PaymentRequest` | Old model (`PaymentResult` types kept) |
| `domain/subscription_plan.dart` (`PlanType`, `BillingCycle`, `formatRupees`) | Old Individual/Family monthly/yearly model; prices now come from `GET /plans` (`formatPaise`) |
| `presentation/models/plan_option.dart` | Temporary re-export after `PlanOption` moved to `domain/` |
| The plan-id build flags | Already removed from `AppConfig` during the integration; no leftovers in code, `dart_defines/`, `.vscode/` or README |

Tests removed. Each one covered only the removed code:

- `subscription_flow_controller_test.dart`: 12 tests (plan/cycle selection, `payNow`, the repository and `reset`). The guardian test is kept.
- `subscription_domain_test.dart`: 7 tests (`PlanType`, `BillingCycle`, `formatRupees`, `PaymentMethod`, `PaymentRequest`). The guardian-validation tests are kept.
- `subscription_flow_test.dart`: the 2 "Payment Success (legacy UI preview)" tests and the `/security/payment-success` case of the small-screen overflow loop.

In the same file, the Choose Plan test's check that "selection leaves the flow state untouched" now asserts on the guardian fields: the payment fields it used to check no longer exist.

## 11. Live payments (2026-12-05, branch `feature/razorpay-live`)

The audit found these problems (all checked in code):

- **Critical:** a production build without `EYYE24_RAZORPAY_TEST` used the free on-device demo, because `resolvePaymentProvider` returned `localDemo` before checking `isProduction`.
- Production with the flag refused all purchases.
- Only `rzp_test_` keys were accepted.
- The test-mode texts were always shown.
- `expire_date` was not read.
- A 409 from create-order showed a generic error.

Fixes:

- Production → Razorpay only. The demo is guarded in the resolver, `planPaymentGatewayProvider` and `subscriptionStatusProvider`.
- Key prefixes: production accepts `rzp_test_` and `rzp_live_`; other builds accept `rzp_test_` only. Any other prefix is refused.
- Test texts are shown only for a test key.
- The real subscription fields are read (`expire_date`, `start_date`, `price` → paise, `transaction_id`). Dates without a zone are treated as UTC.
- A 409 now leads to a re-read of `/subscriptions/current` (`PaymentAlreadyActive`).

Renames, all internal and not persisted:

| Old | New |
|---|---|
| `PaymentProvider.razorpayTest` | `.razorpay` |
| `razorpayTestPaymentSource` (`'razorpay_test'`) | `razorpayPaymentSource` (`'razorpay'`) |
| `validateTestOrder` | `validateRazorpayOrder` (default: test keys only) |

Tests changed:

- 2 production-resolver tests now expect Razorpay instead of unavailable. Their "never the demo" check was strengthened to cover every flag and platform combination.
- Other existing test files changed only through the renames.
- 28 new tests are in `razorpay_live_mode_test.dart`.

Still to confirm with the backend:

- Live keys on the production API.
- The live webhook (`payment.captured`, `order.paid`) and its signature secret.
- The verify-payment success body.
- Payment status values after `pending`.
- Whether verify-payment is idempotent.
- `APP_DEBUG=false` in production.
- What a refund does to the subscription.
- Cleanup of abandoned pending orders and subscriptions.
- Renewal and expiry behaviour (`auto_renew`).
