# Razorpay Standard Checkout — test and live

Status (2026-12-05): the Flutter side uses the **verified** backend endpoints. Test-mode payments were built and tested. **Live payments in production builds** are implemented on branch `feature/razorpay-live` (uncommitted, not yet run live). For the audit and the open backend questions, see `RAZORPAY_AUDIT.md`.

- SDK: `razorpay_flutter` 1.4.7 (Android `com.razorpay:checkout:1.6.+`, iOS `razorpay-pod`).
- The key id always comes from the backend (create-order `data.key`). It is never hardcoded, and the key secret never exists in the app.

## Which payment path each build uses

| Build | Payment path | Backend keys accepted | Test-mode texts |
|---|---|---|---|
| **`APP_ENV=production`** (`dart_defines/production.json`) on Android/iOS | **Razorpay only.** The demo is unreachable, whatever `EYYE24_RAZORPAY_TEST` says | `rzp_test_…` **or** `rzp_live_…`; any other prefix is refused | Only when the order's key is `rzp_test_` |
| Development, `EYYE24_RAZORPAY_TEST=true` | Razorpay | `rzp_test_…` only (a live key is refused) | Always (keys are test keys) |
| Development, no flag (default) | Labelled on-device demo | — | "Demo" labels |
| Production on web/desktop | Unavailable: purchases refused, never the demo | — | — |

**How the production guard works** (`resolvePaymentProvider`, `planPaymentGatewayProvider`, `subscriptionStatusProvider`):
- In production, the demo gateway is never returned, and a demo record saved on the device never counts as a plan.
- A plan is active only when `GET /subscriptions/current` says `is_active: true`.
- The production behaviour is tested in `test/features/subscription/razorpay_live_mode_test.dart`.

**Test-mode texts:**
- On the Payment screen, the "TEST MODE" notice appears in production only once the stored order's key is `rzp_test_`. Before any order exists, and for a live key, nothing test-related is shown.
- On Payment Success, the "TEST MODE" badge, the "no real money" line and "Amount (test)" appear only after a test-key payment.

**409 from create-order** ("An active subscription already exists."):
- No order is created and nothing is retried.
- The app re-reads `GET /subscriptions/current`:
  - **active:** a calm "You already have an active plan…" notice, and Pay Now is disabled;
  - **not active yet:** a calm "being set up" notice with Check Payment Status.

## Flow

```
Choose Plan  <- GET /plans (active plans, backend order; ids, prices "1.00" -> paise)
  Continue   -> Payment review screen (no API call)
Pay Now
  1. stored pending order for this user?
       GET /payments/{order_id}/status
         unpaid + same plan + not yet paid on device -> reopen the SAME order
         paid / paid-on-device                       -> "confirming", never pay again
         closed (failed/expired) / 404 / other plan  -> forget it, go to 2
         cannot check (offline)                      -> error, NO new order
  2. POST /create-order {plan_id:int}  (never retried automatically)
       409 "active subscription already exists" -> re-read /subscriptions/current
  3. checks: key prefix allowed for this build (test; production: test or live),
     order_ id, INR, amount == price shown
  4. pending order saved (order id, key id, amount, currency, plan id, stage)
  5. Razorpay Checkout(key, order_id, amount paise, currency, prefill customer_name/mobile)
  6. success -> POST /verify-payment {3 values}  (never retried; 2xx = "submitted")
  7. GET /subscriptions/current: is_active == true -> Payment Success
     not yet: poll status + current after 2 s, 3 s, 5 s -> then a calm
     "we're confirming your payment" + Check Payment Status; order kept
cancel / failure / external wallet -> message + Retry; order KEPT (reused if
                                      still unpaid; a late UPI capture is still
                                      reconciled)
401 anywhere -> session cleared -> Login; pending order kept for that user
launch / return to Payment -> GET /payments/{id}/status + GET /subscriptions/current
```

The **only** thing that decides "the plan is active" is `GET /subscriptions/current` returning `data.is_active == true`. The Razorpay callback, verify-payment, and status strings never decide it.

## Build flags

| Define | Purpose |
|---|---|
| `APP_ENV=production` (with `EYYE24_DEMO=false`, i.e. `--dart-define-from-file=dart_defines/production.json`) | **Production:** Razorpay only, test or live key from the backend, no demo |
| `EYYE24_RAZORPAY_TEST=true` | **Development:** Razorpay test checkout instead of the demo. Ignored in production |
| `API_BASE_URL` (optional) | Defaults to `https://eyye24.com/api/v1` |

**Production builds:**

```powershell
# APK for your own phone test (install app-arm64-v8a-release.apk)
flutter build apk --release --split-per-abi --dart-define-from-file=dart_defines/production.json
# App Bundle for Google Play
flutter build appbundle --release --dart-define-from-file=dart_defines/production.json
```

Do **not** add `EYYE24_RAZORPAY_TEST` to a production build; it is ignored there anyway. Whether the payment is test or live is decided only by the key the production backend returns.

The old `EYYE24_RAZORPAY_TRIAL_PLAN_ID` and `EYYE24_RAZORPAY_FAMILY2_PLAN_ID` defines are **gone**: plan ids come from `GET /plans`.

**Flag off (default):**
- Choose Plan still loads `GET /plans`.
- Pay uses the labelled on-device **demo**: a confirm dialog, then a "DEMO" success. The subscription is saved on this phone only. Nothing external opens and no money moves.

```powershell
flutter run --dart-define=EYYE24_RAZORPAY_TEST=true
# or
flutter build apk --debug --dart-define=EYYE24_RAZORPAY_TEST=true
```

Flags are compile-time: a plain `flutter run` without the define gives the demo.

## Platform status

- **Android:** minSdk 24 (from Flutter; the plugin needs 19). Razorpay's R8 keep rules are in `android/app/proguard-rules.pro`, which the Flutter Gradle plugin adds automatically. A release (R8) build has not been run.
- **iOS:**
  - Deployment target 13.0. Not built: this is a Windows machine.
  - It needs `pod install` on a Mac.
  - For UPI intent apps, add the `LSApplicationQueriesSchemes` entries to `Info.plist` (e.g. `tez`, `phonepe`, `paytmmp`, `credpay`).

## Distribution rules — a release decision for the client

**Google Play:** Google Play's Payments policy requires apps to use Google Play Billing for digital goods and services sold inside the app. EYYE24's plans unlock in-app features, which very likely counts. Using Razorpay for them is allowed only if an exception applies, or the app is enrolled in Google's alternative / user-choice billing programme for users in India (which has its own requirements and service fee). Publishing a Razorpay-only checkout for the plans without one of these risks rejection or removal. **The client must decide this before the production .aab is published.**

**App Store:** Apple's In-App Purchase rules apply in the same way.

The app does not enforce any of this; it is a release decision.

## First LIVE test (production build, real money, Trial ₹1)

Before you start:
- The backend team confirms the production API now returns `rzp_live_…` in create-order `data.key`.
- The live webhook is configured.
- `APP_DEBUG=false` is set on the server.

| # | Step | Expected |
|---|---|---|
| 1 | Uninstall any older EYYE24 from the phone. Build the production APK (command above) and install `app-arm64-v8a-release.apk` | It installs. The About screen shows environment `production` |
| 2 | Log in with an account that has **no** active plan. Open Choose Plan | The live plans from `GET /plans`. No "Demo" anywhere |
| 3 | Trial → Continue | The Payment screen shows **no** "TEST MODE" notice, only "Payments are processed securely by Razorpay" |
| 4 | Pay Now | Razorpay Checkout shows **₹1**, **no "Test Mode" banner**, and your name and mobile prefilled |
| 5 | Pay ₹1 with your own real UPI or card | "Payment Successful", **no TEST MODE badge**, "Amount ₹1", "Valid until <date in your local time>" |
| 6 | Razorpay Dashboard (**Live** mode) → Payments | One captured ₹1 payment for that order id. Check there is exactly **one** order and **one** payment |
| 7 | Close and reopen the app | Goes to Home (plan active). Choose Plan shows "Your current plan … Active until …" |
| 8 | Website https://eyye24.com/ with the same account | The same active plan |
| 9 | Tap Pay Now again (if reachable) | 409 path: a calm "You already have an active plan" notice, no charge |
| 10 | Refund the ₹1 from the Razorpay Dashboard (Payments → the payment → Refund) | Refund issued. Ask the backend what happens to the subscription on refund (see the questions in `RAZORPAY_AUDIT.md`) |

If anything is off at step 4 (a test banner, the wrong amount), **close checkout without paying**: no money moves until you complete a payment.

## Manual test plan (device or emulator, TEST mode)

Before you start:
- The backend is in test mode, so `data.key` starts with `rzp_test_`.
- Build with `EYYE24_RAZORPAY_TEST=true`.
- Sign in with a test account that has **no active plan**.

Check the current test instruments on Razorpay's official page: <https://razorpay.com/docs/payments/payments/test-card-details/> (and the UPI test page linked from it). At the time of writing, Razorpay lists:
- **Cards (domestic):** Mastercard `2305 3242 5784 8228` or Visa `4386 2894 0766 0153`, with any future expiry and any CVV. On the test bank page, choose **Success** or **Failure**.
- **UPI:** `success@razorpay` (succeeds) or `failure@razorpay` (fails).
- **Netbanking:** any bank, then **Success** or **Failure** on the test page.

| # | Scenario | Steps | Expected |
|---|---|---|---|
| 1 | Plans | Open Choose Plan | Two cards: "Trial" ₹1 / 15 Days (indigo, no user chip) and "Family Plan – 2+ Members" ₹199 / 30 Days (red, "2+ Member" chip). The features match `GET /plans` items. No inactive plans. |
| 2 | Plans offline | Airplane mode, open Choose Plan | A calm error and **Retry**. Continue is disabled. Retry works once you are online again. |
| 3 | Trial success | Trial → Continue → Pay Now → card success (or `success@razorpay`) | Checkout shows **₹1** and the "Test Mode" banner, prefilled with your name and mobile. Then Payment Successful (TEST MODE) and Home. Relaunching goes straight to Home. In the Razorpay dashboard (test) the payment is captured. |
| 4 | Family success | As #3 with Family | Checkout shows **₹199**. |
| 5 | Cancel | Pay Now → close checkout (confirm close) | "Payment cancelled" notice. No "confirming" banner. **Pay Now again reopens the same order**: the dashboard shows one order with two attempts, not two orders. |
| 6 | Failure | Pay Now → `failure@razorpay` or card **Failure** | "The payment didn't go through…" with **Retry Payment**. No plan. Retry reuses the order. |
| 7 | Other plan after cancel | Cancel Trial → back → Family → Pay Now | A new order for ₹199. Never the ₹1 order. |
| 8 | Killed mid-payment | Pay Now → in checkout, swipe the app away from recents (or `adb shell am force-stop <package>`) → reopen | No crash, no charge. If you had already completed the payment, after relaunch Payment (or Choose Plan) shows the plan once the backend activates it, and you can never pay twice for it. |
| 9 | Network lost after paying | Pay with UPI success, then turn on airplane mode right after the success screen in checkout | "We're confirming your payment…" + **Check Payment Status**. Back online: tap it, then Payment Successful. |
| 10 | Session expired | Revoke the token on the server (or log out on another device if that revokes it), then Pay Now | Back to Login. No crash, no raw error text. |
| 11 | 422 | (Backend-assisted) make verify return 422 | A calm "couldn't verify" message. The raw Laravel text never appears. |
| 12 | Double tap | Tap Pay Now rapidly | One order, one checkout. |

For each test, note the `order_id` from the dashboard and the app's behaviour, so that each step can be traced to the order in the dashboard.
