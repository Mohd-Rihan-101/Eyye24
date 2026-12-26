# EYYE24 — Implemented Features (status report)

Audit date: 2026-11-29 (SOS sections updated 2026-12-26). Status values: **Fully implemented** · **Partially implemented** · **UI only** · **API integrated** · **Not implemented** · **Needs verification**.

"API integrated" means the code calls the real endpoint in the default build. "Live-verified" means a recorded run against the real backend (from project docs). Every row is fake-tested unless stated otherwise.
Test result for the whole suite: 1392 passed / 22 skipped / 0 failed. `flutter analyze` is clean.

## Summary table

| # | Feature | Status | Backend | Default build |
|---|---|---|---|---|
| 1 | Auth (OTP login, session restore, logout) | **Fully implemented · API integrated** | 5 endpoints | On |
| 2 | Profile setup / edit / photo | **API integrated** | `POST /profile`, `GET /me` | On |
| 3 | Family / Safe Circle management | **API integrated** (reads live-verified, most writes **needs verification**) | 21 endpoints | On |
| 4 | Live location sharing (GPS upload) | **API integrated** (Phase 1) + offline queue (Phase 2) | 7 location endpoints + batch | On |
| 5 | Family map (Google Maps, markers, freshness) | **API integrated** (Android) | family/member location + status | On |
| 6 | Location onboarding (permission / mode / consent screens) | **UI only** (local mock, not linked to real tracking) | none | On |
| 7 | Location history / trail | **Not implemented** (only the `history_enabled` flag is sent) | none known | — |
| 8 | SOS trigger / details / ack / resolve / active list | **API integrated** (always on in production) | 5 endpoints | Production: on. Development: demo (flag off) |
| 9 | SOS live location (sender upload + member map) | **API integrated** (Android) · sharing card phone-tested on 2026-12-27 on two phones | 3 endpoints | As row 8 |
| 10 | Push notifications (FCM, Android) | **API integrated** (device register) | `/devices/register`, `DELETE /devices/{id}` | On |
| 11 | Notification inbox / unread / read | **API integrated behind flag** · **Needs verification** | 4 endpoints | Off |
| 12 | Notification preferences sync | **API integrated behind flag** | 2 endpoints | Off (local prefs) |
| 13 | Lost Phone | **Partially implemented** (list behind flag; ring/track missing) | `GET /devices` | Sample preview |
| 14 | Special Ring | **UI only** (sample devices) | none | Sample |
| 15 | Safety Reminder | **API integrated** | `/safety-reminder`, `/safety-reminder/check-in`; safety-check client exists, unused | On |
| 16 | Call / WhatsApp family | **API integrated**, not yet tested on a phone | via family members | On |
| 17 | Screen Time | **Partially implemented** (Android local only; iOS not integrated; no backend) | none | On (Android) |
| 18 | Subscription & payment | **Partially implemented** (local demo default; Razorpay test **uncommitted**, backend 404) | 4 proposed endpoints | Demo |
| 19 | Settings / Help / Feedback / About / Legal | **UI only** (local); feedback not sent; legal is an outline | none | On |
| 20 | Home dashboard | **Partially implemented** (mix of real family data + local state) | via family | On |

---

## 1. Authentication — Fully implemented · API integrated
- **UI:** Splash, Login (country code + mobile), OTP (resend countdown, expiry), Profile Setup. Screenshots are in `docs/auth-verification/`.
- **API:** `POST /auth/send-otp`, `/auth/resend-otp`, `/auth/verify-otp`, `GET /me`, `POST /auth/logout`. OTP responses are strictly validated: `success:true` plus a `data` object is required, and any `otp` field in the response is never read.
- **State:** `AuthFlowController` (login/OTP), `AuthSessionController` (restore / authenticated / expire / logout), `ProfileSetupController`.
- **Errors:** 401/403 at restore clear the session, and a 403 shows the account-status message. A network error at restore keeps the token and offers Retry. 429 `retry_after` is honoured in the countdown.
- **Storage:** the token and token type are kept in `flutter_secure_storage`.
- **Tests:** data source, controllers, screens, error mapper, full OTP flow.
- **Gaps:** no refresh token (none documented). 401 handling is per feature rather than global.

## 2. Profile — API integrated
- `POST /profile` multipart: `name`, `age_group`, `gender?`, `relationship`, `profile_photo?` (jpg/jpeg/png/webp ≤ 5 MB). The app then re-reads `GET /me`. `is_profile_complete` always comes from the backend.
- Screens: `ProfileScreen`, `EditProfileScreen`, `LogoutAction`.
- Tests: `profile_remote_data_source_test`, `profile_update_test`, `profile_setup_*`.
- **Needs verification:** iOS photo picking (Info.plist has no photo/camera usage strings, see TECHNICAL_ISSUES).

## 3. Family / Safe Circle — API integrated
- All 21 endpoints are wired: families CRUD (no delete), members, permission change, remove, leave, transfer ownership, invitations (send / list mine / accept / reject), join code (get / regenerate / enable), validate code, join, join requests (list / approve / reject).
- Screens: Safe Circle tab, Create/Edit family, Dashboard, Members, Member Detail, Invite, Invitation Sent, Pending Invitations, Join (code), Join Requests, Join Code, and onboarding setup create/join/members/add.
- State: `FamilyController` (`familyProvider`), `family_management_providers`, `family_invitation_providers`, drafts. In demo mode `demo_family_controller` adds labelled demo members.
- Errors: mutations are sent once and never retried. 401 → logout. 403 is shown as a permission answer. 404/409/410/422 get specific text. A timeout or 5xx is reported as "outcome unknown".
- **Live-verified [D: FAMILY_API_STATUS.md, 2026-10-21]:** GET APIs 2, 3, 6, 7, 16 (envelope only), 19, and the 403 on 16/19 for a View-only member. **Needs verification:** every mutation (1, 4, 5, 8–15, 17, 18, 20, 21) and the item shape of API 16.
- Backend issue: creating an invitation does not create an inbox record or send a push to the invitee **[D: FCM_BACKEND_CONTRACT §4]**.

## 4. Live location sharing — API integrated (Phase 1 + Phase 2 offline queue)
- **Controller:** `LocationTrackingController`, started from `main()`, app-wide and session-scoped.
  - Consent is stored per user per device (`eyye24_location_consent_<id>`).
  - On enable: permission → device registered (via the push controller) → `PATCH /locations/me/status {tracking_enabled:true, sharing/history unchanged}` → confirm → start the stream.
  - The backend is the source of truth. Tracking resumes only if this device consented AND the server does not say "off".
  - Disable stops the stream first, deletes unsent queued events (privacy policy), then sends the PATCH.
  - A first-fix watchdog restarts the stream once. If the fused provider is refused, it falls back to LocationManager.
  - Mock locations are dropped in release builds.
- **Upload policy:** about 12 s in the foreground while moving, about 45 s in the background, a 3-minute stationary heartbeat (20 m radius).
- **Device:** geolocator Android foreground service ("EYYE24 is sharing your location"). The stream fires every 10 s. No `ACCESS_BACKGROUND_LOCATION`.
- **Offline sync:** `LocationSyncController` + `SqfliteLocationQueueStore`.
  - Every fix is persisted first and sent oldest-first. A lone fresh event uses `POST /locations/update`; backlogs use `POST /locations/batch` (50 per batch).
  - `event_uuid` keeps retries idempotent. Backoff with jitter; 429 honours `retry_after`; 413 halves the batch; 422 bisects down to the bad event and marks it rejected.
  - 401 pauses sync and ends the session. Explicit logout purges the queue. Limits: 20 000 events per user; rejected events are kept 7 days.
- **Endpoints used:** `GET/PATCH /locations/me/status`, `POST /locations/update`, `POST /locations/batch`, `GET /locations/me`, `GET/PATCH /locations/sharing`, `PUT /families/{id}/location-sharing`.
- **Settings UI:** `LiveLocationSettingsView`, `TrackingStatusCard`, `LocationSharingActions`.
- **Tests:** tracking controller, sync controller, queue store (ffi), remote data source, domain, screens. Opt-in live test: `test/live/location_api_live_test.dart`.
- **Shared GPS stream (2026-12-26):** normal sharing and an active SOS listen to one stream through `SharedDeviceLocationService`. SOS sharing never turns normal sharing on or off.
- **Needs verification:** response bodies are not documented, so parsing reads field names only. Physical-device behaviour (OEM battery savers, reboot) is unverified. iOS is not configured.

## 5. Family map — API integrated (Android)
- `LiveFamilyMapView` (Map tab when the location API is on):
  - family selector, Google Map, a custom bitmap `MemberMarker` per member (initials/photo, colour, dimmed when stale);
  - `MapCameraPlanner` (open once per family, Fit all, My location);
  - refreshes every 20 s while visible and in the foreground, and on resume;
  - member detail loads `.../members/{userId}/location` and `.../tracking-status`.
- Freshness (`location_freshness.dart`): under 1 min "Just updated"; up to 10 min "Updated N min ago"; older, or server `is_stale`, shows "Location may be outdated".
- **Directions** (`DirectionsAction`, `maps_launcher.dart`): on every other member's card, or in the detail panel of the selected one, never on "You". Opens Google Maps driving directions to the last known position (`https://www.google.com/maps/dir/?api=1&destination=lat,lng&travelmode=driving`) through `url_launcher`, only on tap; no origin and nothing sent to our server. The age is always shown ("Last seen 8 min ago"), with "They may have moved since." when outdated. The server sets `is_stale` after 5 minutes. Hidden without valid coordinates and after a 403, even while the last position is still on screen.
- If the Maps key is missing (checked through the native channel), a notice is shown instead of a map, because the SDK would crash.
- With `EYYE24_LOCATION_API=false`: a demo schematic map (demo mode) or a placeholder.
- **Needs verification:** iOS. No Maps key setup exists for iOS, and `hasMapsApiKey` always returns false there because the channel is Android-only, so iOS would show the notice.

## 6. Location onboarding screens — UI only
- `/location/permission`, `/location/tracking-mode`, `/location/consent` use `locationPermissionProvider`, `trackingModeProvider` and `locationConsentProvider`. Their own doc comments say they are in-memory mocks: they request no OS permission and persist nothing.
- They are **not connected** to `LocationTrackingController`. Home's "Safety Setup" card reads this mock consent, so it resets on every app start. See TECHNICAL_ISSUES §3.

## 7. Location history — Not implemented
- Only `history_enabled` is preserved in `PATCH /locations/me/status`. No history or trail endpoint, model or screen exists. No contract was found in the repo.

## 8–9. SOS — API integrated
- Always on in production builds; `EYYE24_SOS_API=true` in development. `SosLiveScreen` is one tap (since 2026-12-20): 3 s cancelable countdown → sent to every circle of the user. It sends `POST /families/{id}/sos {message?, latitude?, longitude?}` and handles a "may have been sent" state.
- `SosAlertScreen` covers details, acknowledge (anyone except the raiser) and resolve (the raiser, owner or admin), and reloads on 409. A push tap opens the alert.
- `SosAlertScreen` shows the sender's live position on a map (`SosLiveLocationSection`) with one **Directions** button below it: to the newest live position with its age, or, until one arrives, to where the SOS was raised, labelled as such and never as the sender's current position. Only while the alert is active and was raised by someone else. "View on map" in the Active SOS list opens this screen.
- **Live location, member side:** the map refreshes every 20 s while the screen is open. After about 2 minutes without a new position it says "This location may be outdated." The details row "Location when raised" is the fixed position sent with the SOS, or "Not shared". After the resolve, members can no longer load positions.
- **Live location, sender side (2026-12-26):** `SosLocationUploadController` sends the phone's position to each own active SOS, even with normal sharing off. At most every 15 s while moving and 55 s while still, for up to 24 hours from when the SOS was raised; opening the alert after that starts a new 24 hours.
- **`SosSharingCard`** on the sender's own alert shows whether the location is reaching the circle, with **Stop sharing** (one alert, asks first), **Resume sharing**, **Share from this phone** (after a logout, a reinstall or on another phone) and a fix for permission, location off, registration and clock problems. Notices also on the sent screen, the Home banner and the location settings, and a Privacy Policy section. Details: `SOS_SENDER_ACTIVE_ALERT.md` §9.
- **Active SOS list** (`ActiveSosScreen`, `GET /sos/active`, 2026-12-24): active alerts of all the user's circles, their own included. Opened from Notifications.
- **Limits:** swiping the app away, a force stop or a reboot stops sharing until the app is reopened, and sharing can only start while the app is visible (Android). No offline queue. The server never deletes SOS positions, and a forgotten SOS never expires. Push depends on the backend FCM fix. iOS is not ready.
- **Tested:** automated tests with fakes. The upload, normal sharing on the shared GPS stream and the member map endpoints were tested on phones by the developer. The sharing card and its Stop / Resume / "Share from this phone" flow were phone-tested on 2026-12-27 on two phones (step 3c). **Needs verification** on a phone: the cases listed as not covered in `SOS_SENDER_ACTIVE_ALERT.md` §9.7.
- **Live-verified once [D: README, 2026-10-24]:** trigger 201, details 200, ack 200, resolve 200.
- ~~**Gap:** `send()` never passes latitude/longitude; SOS location APIs 5–7 are not implemented~~ — closed: the trigger sends the location when a fix is ready (2026-12-07), and APIs 5–7 are integrated (2026-12-26).
- In development with the flag off (the default), `/sos` is the local demo (`SosScreen`, `SosDemoController`, categories) and sends nothing.
- ~~SOS controllers do not call `expireSession` on a 401~~ — fixed 2026-12-07.

## 10–12. Notifications
- **FCM (Android): API integrated.**
  - Permission is asked at sign-in. The token is registered with `POST /devices/register {device_id, device_name, platform, fcm_token, app_version}`, using `data.id` for delete.
  - The token is re-registered on refresh. On logout the app calls `DELETE /devices/{id}` and then deletes the FCM token.
  - Foreground messages are shown by `LocalNotificationPresenter` (SOS channel `eyye24_sos_alerts_v2`, custom sound and vibration). A background handler is registered.
  - **Verified [D]:** registration on the emulator (2026-10-19), and tap routing with hand-sent FCM HTTP v1 messages.
  - **Needs verification:** backend-sent pushes, a physical device, logout delete.
- **Inbox (flag): API integrated, needs verification.** `GET /notifications` (paginated), unread-count, `PATCH /{id}/read`, read-all. Records refresh on resume (30 s throttle), and a push's `notification_id` marks its record read. The live GETs work but return an empty list, because the backend is not creating records.
- **Preferences (flag):** `GET/PATCH /notifications/preferences` for the mapped categories (`family_invitation`, `safety_reminder`). Other categories stay local.
- `POST /notifications/{id}/acknowledge` is implemented but has **no caller**.
- **iOS push: Not implemented.** No `GoogleService-Info.plist` and no APNs setup (`FCM_IOS_SETUP.md`).

## 13. Lost Phone — Partially implemented
- With `EYYE24_DEVICE_LIST_API=true`: `GET /devices`, read-only, marks "This device". It was live-verified once on the emulator [D].
- **Track** (`MemberTrackScreen`): one Safe Circle member's live location on a map, with **Directions** to the position shown (see §5). None when sharing is off or there is no location.
- The Ring button is disabled. The backend now has ring routes (`/families/{family}/ring`), but the app does not use them. With the flag off, the screen shows sample devices.

## 14. Special Ring — UI only
- `devicesProvider` is a fixed sample list, commented "SAMPLE DATA". No device API exists.

## 15. Safety Reminder — API integrated
- `SafetyReminderController` loads and saves the settings on the server (backend PR #1, app PR #13). Home shows a card for it.
- `SafetyCheckRemoteDataSource` (`POST /families/{id}/safety-check`) exists behind `EYYE24_SAFETY_CHECK_API` and is not used by any screen.

## 16. Call / WhatsApp — API integrated, not yet tested on a phone
- Lists the active members of all the user's circles, once each and never the user. Members without a usable number are listed without a button. No sample data in any build.
- Opens the phone dialer (`tel:`) or a WhatsApp chat (`wa.me`) through `url_launcher`. It never places a call or sends a message. Details: `FAMILY_CONTACTS_AUDIT.md`.

## 17. Screen Time — Partially implemented
- **Android:** consent screen → Usage Access → `UsageStatsManager` events aggregated in Dart. Daily view, 7-day report and daily limit status. Local snapshot per user. Emulator-verified only [D].
- **iOS:** Swift sources for Family Controls / DeviceActivity exist under `ios/ScreenTime/`, but they are **not added to Xcode and not compiled**.
- **Backend:** no API. `NotConnectedScreenTimeSync` shows "Not uploaded — kept on this phone". `SCREEN_TIME.md §5` holds a proposed contract.
- Nothing is blocked or restricted (by design).

## 18. Subscription & Payment — Partially implemented
- **Flow:** Uninstall Protection → Choose Plan (Trial ₹1 / 15 days / 1 user; Family-2 ₹199 / 30 days / 2 users) → Payment → Success. Choose Plan is offered once per launch when no plan is active, and it can be closed.
- **Default:** `LocalDemoPaymentGateway`, a labelled demo. The subscription is saved on the device per user (`LocalSubscriptionRepository`) and leads to `DemoPaymentSuccessScreen`.
- **Razorpay test mode (UNCOMMITTED working-tree changes):**
  1. `POST /subscription/orders` → the app validates the order (`rzp_test_` key, `order_` id, INR, amount = price shown).
  2. The pending order is saved, then Standard Checkout opens.
  3. `POST /subscription/payments/verify`, then `GET /subscription/current`, leading to `ConfirmedPaymentSuccessScreen`.
  4. If the app was killed, it reconciles with `GET /subscription/orders/{id}`.
  - Tests exist and pass.
  - **The backend endpoints return 404 (not deployed, 2026-11-28) [D].** Plan IDs are not published, so they are supplied as build defines.
- `PaymentSuccessScreen` (`/security/payment-success`) is registered in the router, but the grep found no navigation call to it. **Needs verification:** is this route still used?
- No plans-list API: prices and plans are hard-coded in the client (`plan_option.dart`) and must match the backend price check.

## 19. Settings — UI only
- Settings hub, Notifications (local, or server prefs with the flag), Location (live view or local mock), Privacy & Security, Permissions, Help & Support, Feedback (stored on the device, **not sent**; the screen says so), About, and Legal (terms/privacy/disclaimer as a labelled outline, not final text).
- `AppPreferencesController` is per-user and saved locally.

## 20. Home — Partially implemented
- Header with the unread badge (inbox flag), hero, SOS card (live / demo / "not connected"), safety status (**mock consent**, see §6), Safe Circle summary (real `familyProvider`), quick actions (Special Ring, Lost Phone, Call, WhatsApp, Screen Time), reminder card (local), and tips.
