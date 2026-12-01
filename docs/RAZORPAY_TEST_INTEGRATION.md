# Razorpay Standard Checkout — TEST MODE integration

Status (2026-12-01): the Flutter side uses the **verified** backend endpoints, on branch `feature/razorpay-integration` (uncommitted). Unit and widget tests pass. **No end-to-end payment has been run on a device yet.** For the audit and the open backend questions, see `RAZORPAY_AUDIT.md`.

- SDK: `razorpay_flutter` 1.4.7 (Android `com.razorpay:checkout:1.6.+`, iOS `razorpay-pod`).
- Switch: `--dart-define=EYYE24_RAZORPAY_TEST=true`. It is **off by default**.
- Test mode only:
  - The app refuses to open checkout unless create-order returns a `rzp_test_…` key.
  - The key id comes from the server (`data.key`). It is never hardcoded.
  - The key secret never exists in the app.
  - `APP_ENV=production` refuses purchases. It never falls back to the demo and never goes live.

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
  3. checks: rzp_test_ key, order_ id, INR, amount == price shown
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
| `EYYE24_RAZORPAY_TEST=true` | Use Razorpay test checkout instead of the demo |
| `API_BASE_URL` (optional) | Defaults to `https://eyye24.com/api/v1` |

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

## Distribution rules — this is NOT store-ready

A Razorpay checkout for digital subscriptions in a Play Store or App Store build has to meet Google Play Billing and Apple IAP rules first. Use the define for internal APK testing only.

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
