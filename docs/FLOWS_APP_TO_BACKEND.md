# Flows: app → backend

Read-only discovery, 2026-12-21. App: `eyye24_app` `main` @ `77a8586`. Backend: local copy of `eyye24-Backend`. Base URL `https://eyye24.com/api/v1`, every authenticated call sends `Authorization: Bearer <Sanctum token>`. App paths are in `lib/core/network/api_endpoints.dart`.

## 1. Login and device-token registration

```
App                                         Backend
Login: POST /auth/send-otp {mobile}  ───▶  AuthController::sendOtp (OTP via SMS; MobileAuthController
                                            also logs the OTP at INFO, see ROADMAP §3)
OTP:   POST /auth/verify-otp         ───▶  Sanctum token + user  → app saves token (secure storage)
       GET  /me                      ───▶  user payload
Push:  FirebaseMessaging.requestPermission() → getToken()  (Firebase project eyye24-48ce8)
       POST /devices/register        ───▶  DeviceController::register
         {device_id = installation id,      1. any OTHER device_id holding this token → token NULL, inactive
          device_name, platform,            2. updateOrCreate by device_id → user_id = caller,
          fcm_token, app_version}              is_active = 1, last_seen_at = now
       ◀── {data:{id, device_id, platform, is_active}}
       app stores {device_id, token, registered_at} per user; skips the call next time
       if the token is unchanged (Settings › Notifications › "Register again" forces it)
Token refresh: POST /devices/register again; DELETE /devices/{old id} if the id changed
Logout: DELETE /devices/{id} (backend: token NULL, inactive) → POST /auth/logout (token deleted)
        → FirebaseMessaging.deleteToken()
```

Notes:
- The backend row is keyed on the installation id, so switching accounts on one phone **moves** the row to the new user. The previous user then has no row for that phone, which is correct.
- `POST /auth/logout` alone does not deactivate device rows. The app covers it with the logout hook.

## 2. Create a Safe Circle

```
POST /families {name, type: home|villa|mansion}  ───▶  FamilyController::store
     transaction: family_groups (owner = caller, join_code) + family_members (owner, admin, active)
     ◀── 201 family resource with members
Invite: POST /families/{f}/invitations  → SendFamilyInvitationWhatsApp + SendFamilyInvitationFCM (queued)
Join:   POST /families/join-code/validate → POST /families/join  → pending member → admin approves
        POST /families/{f}/join-requests/{m}/approve
```

- App: one Safe Circle per user, enforced **only in the app** (create entry points need `is_owner` to say the user owns none). The backend accepts a second create (BACKEND_MAP §3).
- Invitation pushes use the same `NotificationService` → `DeliverFcm` path as SOS, so they fail or succeed together.

## 3. SOS trigger (the flow under investigation)

```
Phone A (sender)                                    Backend
Home SOS → 3 s countdown → for each of the user's circles:
POST /families/{f}/sos {message, latitude?, longitude?}
                                            ───▶  SosController::store
                                                   FamilyAccess::active (sender)
                                                   TX: sos_alerts row (active)
                                                       recipients = active members ≠ sender
                                                   for each recipient: NotificationService::notify
                                                      ├─ user_notifications row (inbox)  ✅ seen working
                                                      └─ for each active device row with token:
                                                           notification_deliveries (queued)
                                                           DeliverFcm → jobs table
            ◀── 201 {sos_id, family_id, triggered_by, status: active, triggered_at}
Phone A shows "SOS alert sent" (proves only that the alert row exists)

   ... later, only if a queue worker processes the jobs table ...
DeliverFcm::handle → FcmService::send
   POST https://fcm.googleapis.com/v1/projects/{FCM_PROJECT_ID}/messages:send
   { message: { token, notification{title:"Emergency SOS", body:"A Safe Circle member needs help"},
                data{type:"sos", sos_id, family_id, notification_id},
                android{notification{channel_id:"eyye24_sos_alerts_v2"}} } }
   200 → delivery 'sent'      non-2xx → RuntimeException → retry ×3 → 'failed' RETRIES_EXHAUSTED

Phone B (receiver)
  background/killed: Android shows the notification on eyye24_sos_alerts_v2 → tap → /sos/alerts/{f}/{s}
  foreground: _onForegroundMessage → local SOS notification (recipient_user_id is absent, which passes)
  fallback (no push): Home inbox poll → GET /notifications → red "Active emergency alert" banner,
                      status checked with GET /families/{f}/sos/{s}
```

The payload shape is what the app expects (notification + data, all strings, SOS channel id). The app's receive path is not the problem (PUSH_DIAGNOSIS.md §4).

## 4. Acknowledge and resolve

```
Phone B: POST /families/{f}/sos/{s}/acknowledge  → SosController::acknowledge
         (active member; 409 if not active; firstOrCreate ack row) → {acknowledged: true}
   or:   POST /notifications/{n}/acknowledge     → NotificationController::acknowledge
         (also marks the inbox record read + acknowledged)
Phone A/owner/admin: POST /families/{f}/sos/{s}/resolve {resolution_note?}
         → SosController::resolve (sender, or FamilyAccess::manage) → status resolved
Details: GET /families/{f}/sos/{s} → alert fields only
```

Gaps: no push to the sender when someone acknowledges, no push to members when it is resolved, and `GET …/sos/{s}` returns no acknowledgements, so Phone A cannot show who responded. There is no list of a circle's active alerts (`GET /families/{f}/sos` does not exist).

## 5. Subscription and payment (Razorpay)

```
GET  /plans                          → active plans with items
GET  /subscriptions/current          → is_active is the app's only source of truth
POST /create-order {plan_id}         → PaymentController::createOrder (10/min)
     403 "Account inactive." when users.status ≠ active · 409 when a subscription is already active
     reuses a pending/processing/failed order < 30 min old for the same plan and key
     ◀── {order fields, key, plan_name, customer_name, customer_mobile}
Razorpay checkout in the app (razorpay_flutter)
POST /verify-payment {razorpay_order_id, razorpay_payment_id, razorpay_signature}
     → signature check (422 on mismatch) → activates the subscription
GET  /payments/{order_id}/status     → polling (60/min)
Webhook: POST /webhooks/razorpay (server to server)
```

- The app shows plan purchase only to the circle owner/admin. The backend has **no** such check: any active user can create an order. A 403 a non-admin might see from `create-order` is the "Account inactive" check, not a role check.
