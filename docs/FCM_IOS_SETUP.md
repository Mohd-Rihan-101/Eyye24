# Push notifications — iOS setup (not done, not tested)

**Status: iOS push is NOT production ready.** The Dart code is shared with
Android and has iOS branches, but nothing on this page has been done and no
notification has ever been received on an Apple device. Everything here needs
a Mac with Xcode, an Apple Developer account, and a **physical iPhone** (the
iOS Simulator cannot be relied on for APNs delivery).

Do not ship iOS push until the checklist at the bottom is ticked on a real
device.

## 1. What is missing in the repo today

| Item | State |
| --- | --- |
| `ios/Runner/GoogleService-Info.plist` | **Missing.** `lib/firebase_options.dart` has an iOS app id (`1:470303794737:ios:c0f8fcdfae5fc1c5c21710`), but the plist was never added. |
| iOS deployment target | **Must raise to 15.0.** The Runner target is `IPHONEOS_DEPLOYMENT_TARGET = 13.0`, but `firebase_core` 4.15.0 and `firebase_messaging` 16.7.0 require iOS 15.0, so `pod install` will fail. Set 15.0 for the Runner target in Xcode (and `platform :ios, '15.0'` in the `Podfile` that Flutter generates on the first iOS build). |
| Bundle identifier | **Must change.** Xcode and the Firebase iOS app (`lib/firebase_options.dart` → `iosBundleId`) both use the template id `com.example.eyye24App`. Apple does not accept `com.example.*` for App Store / push distribution. Pick the final id (e.g. `com.eyye24.app`, matching Android), set it in Xcode for Runner, register a **new** iOS app with that id in Firebase, and re-run `flutterfire configure` so `firebase_options.dart` and `GoogleService-Info.plist` match. Do not just edit the id in code — the Firebase registration must match. |
| `Runner.entitlements` with `aps-environment` | Missing (created by Xcode in step 3). |
| `UIBackgroundModes` → `remote-notification` in `Info.plist` | Missing. |
| APNs key uploaded to Firebase | Not done. |

## 2. Apple Developer portal

1. Certificates, Identifiers & Profiles → **Identifiers** → the app's App ID
   → enable **Push Notifications**.
2. **Keys** → create a key with **Apple Push Notifications service (APNs)**
   enabled → download the `.p8` file (downloadable once only). Note the
   **Key ID** and your **Team ID**.

An APNs auth key (`.p8`) is preferred over certificates: one key covers
development and production and does not expire yearly.

## 3. Firebase Console (project `eyye24-48ce8`)

1. Project settings → **General** → iOS app → download
   `GoogleService-Info.plist`. Add it to `ios/Runner/` **through Xcode**
   (Runner target membership ticked) — or run `flutterfire configure` again,
   which also does this.
2. Project settings → **Cloud Messaging** → Apple app configuration →
   **APNs Authentication Key** → upload the `.p8`, with Key ID and Team ID.

## 4. Xcode (`ios/Runner.xcworkspace`)

Runner target → **Signing & Capabilities**:

1. Select the team and confirm the bundle identifier.
2. **+ Capability → Push Notifications** (creates `Runner.entitlements` with
   `aps-environment`).
3. **+ Capability → Background Modes** → tick **Remote notifications** (and
   **Background fetch** if data-only background messages are wanted).

Leave Firebase's method swizzling enabled (the default — do not add
`FirebaseAppDelegateProxyEnabled = NO` to `Info.plist`); the app relies on it
to hand the APNs token to FCM.

`ios/Runner/AppDelegate.swift`: the app uses both `firebase_messaging` and
`flutter_local_notifications`, and both want to be the
`UNUserNotificationCenter` delegate. FlutterFire forwards to an existing
delegate, and on iOS the app shows foreground pushes through the OS (not the
local-notification plugin), so no change is made yet. **Verify on a device**
that a foreground push is presented exactly once and that tapping it routes;
if it does not, add the standard line from the flutter_local_notifications
README (`UNUserNotificationCenter.current().delegate = self as
UNUserNotificationCenterDelegate` in `didFinishLaunchingWithOptions`) and
retest.

## 5. How the Dart code behaves on iOS

- Permission is requested at sign-in via `FirebaseMessaging.requestPermission()`
  (the standard iOS alert). `provisional` is treated as allowed.
- Foreground notifications are shown **by iOS** through
  `setForegroundNotificationPresentationOptions(alert, badge, sound)`; the app
  deliberately does not also show a local notification, to avoid duplicates.
- `getToken()` fails until APNs has issued a token. Without sections 2–4 the
  app will report `tokenSync: failed` ("Could not get a notification token for
  this device") — that is expected, and is the first thing to check.
- On the iOS Simulator, expect the same failure.

## 6. Backend note for iOS

For iOS the backend should add an `apns` block when it starts sending, e.g.
`"apns": { "payload": { "aps": { "sound": "default" } } }`, and
`"content-available": 1` only for data-only background messages. See
`docs/FCM_BACKEND_CONTRACT.md` for the shared message shape.

## 7. Verification checklist (physical iPhone)

- [ ] App builds and runs from Xcode with Push Notifications capability.
- [ ] Permission alert appears after sign-in; Allow → token logged in debug.
- [ ] Firebase Console test message to that token arrives with the app in the
      **foreground** (shown once, not twice).
- [ ] Arrives with the app in the **background**; tapping opens the app on
      the right screen.
- [ ] Arrives with the app **terminated**; tapping launches the app and lands
      on the right screen after Splash.
- [ ] Permission denied → no crash, state shows `denied`.
- [ ] Logout → a message to the old token is no longer delivered.
- [ ] Release/TestFlight build receives a message (production APNs
      environment), not only a debug build.
