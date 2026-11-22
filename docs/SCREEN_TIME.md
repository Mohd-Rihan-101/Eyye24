# EYYE24 Screen Time — platform capabilities, implementation and open work

Status (QA audit, 2026-11-22):

* **Android — implemented.** Unit/widget tested and checked against real
  system data on an **emulator only**. **No physical Android phone has been
  tested.**
* **iOS — Swift source written, NOT integrated into Xcode, NOT compiled,
  NOT run.** Needs a Mac, Xcode, an Apple Developer team and Apple's Family
  Controls entitlement (§4).
* **Backend sync — not connected.** No Screen Time API contract exists.
  iOS usage cannot be synced at all (§4, Apple sandbox).

---

## 1. Platform capability report

| Capability | Android | iOS (iPhone) |
|---|---|---|
| Real per-app usage on this device | **Yes** — `UsageStatsManager` events behind the *Usage Access* special permission | **Displayed only** — inside Apple's `DeviceActivityReport` view, drawn by a sandboxed report extension. EYYE24's code never sees the numbers |
| App names | Yes for launcher apps (`<queries>` LAUNCHER intent); otherwise package name. No `QUERY_ALL_PACKAGES` | Apple renders names/icons from opaque tokens (`Label(token)`). Bundle IDs / display names may be withheld — see §4 |
| Daily + 7-day report | Yes (computed in Dart from raw foreground events) | Yes, inside the report extension (day + week contexts) |
| Daily limit status | Yes — compared locally with measured usage | Yes — inside the report (if the App Group is configured) + optional threshold **alerts** via `DeviceActivityMonitor` |
| Limit notifications | Not implemented (would need a background worker; out of scope) | Yes — local notification from the monitor extension when chosen apps reach the threshold |
| Blocking / restriction | **No** (not implemented, by requirement) | **No** — no `ManagedSettingsStore`, no Shield extensions |
| Authorization | Usage Access toggle in system Settings (user-only; the app cannot revoke it) | `AuthorizationCenter.requestAuthorization(for: .individual)` (iOS 16+) or `.child` (Apple Family Sharing; a parent/guardian approves on the child's iPhone) |
| Minimum OS | API 24 (app minSdk); screen-off events need API 28+ | iOS 16 for individual authorization and `DeviceActivityReport` |
| Upload to Laravel | **Possible** once an API contract exists (data is in-app) | **Not possible** for usage figures — the report extension has no network access and cannot move data out of its sandbox |
| Parent-side remote dashboard | Possible later: child phone uploads, parent reads from backend | Not via EYYE24's backend. Apple's report can only be shown on-device; `DeviceActivityFilter(users: .children)` on a guardian device is documented by Apple but **unverified** here |

**EYYE24 Safe Circle ≠ Apple Family Sharing.** Child authorization only
works for an iPhone that is a child in the guardian's Apple Family Sharing
group. The UI says so explicitly.

---

## 2. Architecture (Flutter, `lib/features/screen_time/`)

```
domain/
  screen_time.dart          AppUsage, DailyScreenTime, WeeklyScreenTime,
                            ScreenTimeReport (+ JSON), ScreenTimeSummary, ScreenTimeSettings
  screen_time_access.dart   ScreenTimePlatform, ScreenTimeAccess, ScreenTimeConsent,
                            ScreenTimeSyncStatus, IosActivitySelection, IosLimitAlerts
data/
  screen_time_native_api.dart      MethodChannel `com.eyye24.app/screen_time`
                                   (AndroidUsageStatsApi / IosFamilyControlsApi)
  usage_event_aggregator.dart      raw foreground events -> per-day per-package time
  screen_time_data_source.dart     ScreenTimeDataSource: Android (real) / Demo (sample)
  screen_time_permission_service.dart  Android Usage Access / iOS Family Controls
  screen_time_local_stores.dart    ScreenTimeConsentRepository, ScreenTimeSnapshotStore
  screen_time_sync_repository.dart ScreenTimeSyncRepository (NotConnected only)
presentation/
  providers/screen_time_providers.dart  providers + ScreenTimeController
  screens/screen_time_screen.dart       one screen, phase-driven
  widgets/…                             dashboard + consent/access/status/iOS cards
```

Flow (`ScreenTimeController.refresh`, also run on every app resume):
consent → platform permission → data → local snapshot → sync status.

Phases: `consentRequired`, `accessRequired`, `ready`, `noData`,
`iosReport`, `unavailable`, `notConfigured`.

**Sample data** (`DemoScreenTimeDataSource`) is used **only** on platforms
without a native source (desktop/web/tests) **and** only in demo builds,
labelled DEMO DATA. Android and iOS never show sample usage.

---

## 3. Android

Files: `android/app/src/main/kotlin/com/eyye24/app/ScreenTimeChannel.kt`
(registered from `MainActivity.kt`), `AndroidManifest.xml`.

* `PACKAGE_USAGE_STATS` (`tools:ignore="ProtectedPermissions"`), granted only
  by the user in Settings › Special app access › Usage access.
* Status via `AppOpsManager` (`OPSTR_GET_USAGE_STATS`, `MODE_DEFAULT` →
  permission check). Rechecked on every resume.
* `openUsageAccessSettings` tries `ACTION_USAGE_ACCESS_SETTINGS` with
  `package:com.eyye24.app` (opens EYYE24's own toggle on supporting
  devices — verified on the emulator), then the general list.
* `queryUsageEvents(start,end)` returns only `ACTIVITY_RESUMED`,
  `ACTIVITY_PAUSED`, `SCREEN_NON_INTERACTIVE` (API 28+) and
  `DEVICE_SHUTDOWN` (API 29+) as `[pkg, class, type, time]`, plus labels /
  categories for those packages and the **default** launcher. Off the UI
  thread. Nothing logged or persisted natively.
* Dart (`UsageEventAggregator`): a package is foreground from its first
  resumed activity to its last pause or screen-off; sessions crossing
  midnight are split; open sessions count to "now"; a pause with no resume
  in range is ignored (not guessed).
* Excluded: EYYE24 itself, the default launcher, `android`,
  `com.android.systemui`.
* **History retention.** `queryEvents` docs: "Events are only kept by the
  system for a few days" (device-dependent). So:
  * The query starts one day before the 7-day window (catches sessions
    already open at the first midnight).
  * Native returns `firstEventMs`, the oldest retained event of any type.
    Each day is `complete` (history starts before it), `partial` (history
    starts during it) or `none` (no history) — `DayCoverage`.
  * `none` days show **"No data"** (outlined bar), never `0m`; average,
    highest, lowest and "days over limit" use only days with data; the
    weekly card says "Based on N of 7 days" when some are unknown.
  * Each successful read is **merged with the saved snapshot**: a past day
    the fresh read covers worse (`none`/`partial`) is taken from the saved
    read of the same date that covered it better. Today is always fresh.
    So a user who opens Screen Time at least every few days keeps 7 complete
    days even on devices with short retention. Gaps from before EYYE24 was
    first opened (or after long absences) stay "No data" — there is no
    other source.
  * Not used as a fallback: `queryUsageStats(INTERVAL_DAILY)` — its buckets
    are not aligned to local midnight and its totals differ from event
    sessions, so mixing it in would make days inconsistent.
* Today's list = top 6 apps of ≥1 min + "Other apps" (total unchanged).
* Snapshot (merged report, per day with its apps and coverage) is stored
  locally per user (`flutter_secure_storage` via `LocalStore`) and survives
  app restarts (tested). When a later read fails it is shown marked stale
  with its time; a snapshot from an **earlier day** is re-dated — titled
  "Screen time on <date> (saved)", and no old day is labelled "today".
  Deleted on consent withdrawal; a read still in flight when consent is
  withdrawn is discarded (it can no longer save or upload).
* Revocation: detected on resume (status) and mid-read (`PERMISSION_DENIED`)
  → back to the Usage Access card.

Google Play: the consent card is the in-app prominent disclosure; the Play
**Data safety** form must declare app-activity / app-usage data (collected:
on-device only until sync exists). No `QUERY_ALL_PACKAGES`, no
AccessibilityService, no background service.

### Verification performed (Android emulator `sdk_gphone64_x86_64`, no physical phone)

Real Kotlin + Dart aggregation run on the emulator via a temporary probe
entrypoint (removed afterwards):

| Check | Result |
|---|---|
| Usage Access denied → status `denied`, read → `ScreenTimeAccessDeniedException` | ✅ |
| Granted (`appops … allow`) → real events read, 7 days returned | ✅ |
| A real Settings session 00:06:02–00:10:19 → counted as 256 s | ✅ (after fixing a bug: Settings' FallbackHome answered the HOME intent and was wrongly excluded — now only the *default* launcher is excluded) |
| Real app label resolved ("Settings", "Calendar") | ✅ |
| EYYE24's own usage excluded | ✅ |
| Revoked again → `denied` | ✅ |
| `ACTION_USAGE_ACCESS_SETTINGS` opens `AppUsageAccessSettingsActivity` | ✅ |
| New sessions appear live | ⚠️ **Not verifiable**: this emulator's UsageStatsService stopped recording after 15:06 (also absent from `dumpsys usagestats`) — an emulator fault, not app code |
| Full UI flow (login → consent → Settings → back) on device | ❌ Not done (needs a signed-in session); covered by widget tests |
| QA re-check: native `firstEventMs` returned (14 Nov 22:39, before the window) → all 7 days `complete`; zero days are real zeros | ✅ emulator |
| `partial` / `none` days on a real device with short retention | ❌ Not reproducible on this emulator (history covers the window); unit/widget tested only |

### Automated tests (no device)

`test/features/screen_time/` — 63 tests: event aggregation (activity
switches, screen-off, midnight split, open sessions, look-back), Android
data source (exclusions, labels, coverage complete/partial/none), stats
over known days only, snapshot merge, restart persistence (snapshot +
limit), consent grant/withdraw, withdraw-during-read race, Usage Access
grant on resume / revocation, stale and earlier-day snapshots, sync
not-connected / failure / retry, iOS authorization states, not-configured,
iOS < 16, limit alerts, sample-data rules, small-screen overflow. Native
APIs are faked; these tests do not prove the native code works on a device.

### Physical Android phone checklist (NOT yet performed)

Devices: Android 10 (API 29), 13 (33), 14+ (34/35), plus Samsung One UI and
Xiaomi/HyperOS (their Usage Access screens and retention differ). Debug and
**release** builds.

1. Fresh install, sign in → Home › Screen Time → consent card text correct.
2. "I agree" → Usage Access card → "Open Usage Access settings" lands on
   EYYE24's own toggle (or the list on OEMs that don't support the direct
   link; note which).
3. Turn on → press Back → dashboard loads automatically (resume re-check).
4. Use 3–4 apps for known durations (stopwatch) incl. one >1 h and one
   session across midnight; compare with **Settings › Digital Wellbeing**
   (expect small differences: Wellbeing counts differently around screen
   lock/notifications; record them).
5. Confirm EYYE24 itself and the launcher are not listed; app names are
   real names, not package names, for launcher apps.
6. This Week: check each day's total and coverage; on a new install note
   how many days Android retained (earliest day not "No data").
7. Turn off Usage Access in Settings while EYYE24 is in the background →
   return → Usage Access card shown, no usage visible.
8. Kill and relaunch the app → previous days still present; daily limit
   kept.
9. Airplane mode / low storage: dashboard still works (no network needed).
10. "Stop using Screen Time" → confirm → snapshot gone (relaunch shows
    consent card), "Turn off Usage Access" opens the toggle.
11. Second account on the same phone: consent and data not shared.
12. Small screen (≤360 dp) and large font (1.3×): no overflow.
13. Release build: R8/minify does not break `ScreenTimeChannel` (it is app
    code, not reflection-based, but verify).

---

## 4. iOS

### What was written (NOT in the Xcode project, NOT compiled)

```
ios/ScreenTime/
  Runner/ScreenTimeChannel.swift        channel handler: authorization, picker,
                                        DeviceActivity threshold alerts, shared limit
  Runner/ScreenTimeReportView.swift     platform view hosting DeviceActivityReport
  Runner/Runner.entitlements.template   Family Controls (+ optional App Group)
  ScreenTimeReport/…                    Device Activity Report Extension (day/week
                                        scenes + SwiftUI views), Info.plist, entitlements
  ScreenTimeMonitor/…                   Device Activity Monitor Extension (threshold →
                                        local notification), Info.plist, entitlements
```

They were deliberately **not** added to `Runner.xcodeproj`: that needs new
bundle IDs, capabilities and provisioning (approval required) and could not
be compiled on this Windows machine. Until they are added, the Flutter app
on iOS shows **"Screen Time isn't set up in this build"** (the channel
throws `MissingPluginException` → `notConfigured`).

Extensions created: **Report** (required to display usage) and **Monitor**
(required for threshold alerts). **Not** created: Shield Configuration /
Shield Action (only needed for blocking, which is not approved).

App Group `group.com.eyye24.app.screentime` is **optional** and carries only
the daily-limit minutes from the app to the report extension. Without it the
report simply omits the limit/remaining time.

### Regional / data-access limitations (India)

* EYYE24 **does not** use `FamilyActivityData`, `DeviceActivityData.activityData`
  export, or any `approvedWithDataAccess`-dependent API. Per Apple, those
  have extra entitlement and regional (EU-only) restrictions; treat them as
  unavailable for Indian customer installs.
* Usage is displayed only via `DeviceActivityReport`. The report extension
  cannot make network requests or pass data out. **Therefore iOS app-wise
  usage cannot be synchronized to the Laravel backend for customers in
  India** (or anywhere, with this approach). This is a platform limitation,
  not a missing feature.
* Picker tokens are opaque, device-specific, and stay in the app's
  UserDefaults; they are never sent to Dart or the backend.
* App names inside the report may be unavailable as strings; the view uses
  `Label(token)`, which Apple renders.

### Current Xcode project state (audited)

`ios/Runner.xcodeproj`: targets **Runner** and **RunnerTests** only;
`IPHONEOS_DEPLOYMENT_TARGET = 13.0`; `SWIFT_VERSION = 5.0`;
`CODE_SIGN_STYLE = Automatic`; **no `DEVELOPMENT_TEAM`**; **no
`CODE_SIGN_ENTITLEMENTS`** (no entitlements file); build phases include
Flutter's "Thin Binary" script; no app extensions; Screen Time Swift files
are not referenced by the project.

### Everything still missing (Mac + Xcode 15+, Apple Developer account)

**Decision first:** keep Runner at iOS 13.0 (code is `@available(iOS 16)`-
guarded; requires weak-linking, step A3) or raise it to 16.0 (drops iOS
13–15 users). Extensions must be 16.0 either way.

A. Runner target
1. Set the **Development Team** (Signing & Capabilities) — currently unset.
2. Add `ios/ScreenTime/Runner/ScreenTimeChannel.swift` and
   `ScreenTimeReportView.swift` to the Runner target (Compile Sources).
3. If staying on 13.0: Frameworks, Libraries › add `FamilyControls.framework`
   and `DeviceActivity.framework`, status **Optional**.
4. **+ Capability › Family Controls** → creates `Runner.entitlements` and
   sets `CODE_SIGN_ENTITLEMENTS` (compare with
   `ios/ScreenTime/Runner/Runner.entitlements.template`).
5. Optional **+ Capability › App Groups** `group.com.eyye24.app.screentime`
   (only for showing the limit/remaining time inside the iOS report).
6. Register in `AppDelegate.didInitializeImplicitFlutterEngine`:
   ```swift
   if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "EYYE24ScreenTime") {
     ScreenTimeChannel.register(with: registrar)  // channel + report platform view
   }
   ```

B. Report extension target (required to display usage)
1. File › New › Target › **Device Activity Report Extension**, product
   `ScreenTimeReport`, bundle `com.eyye24.app.ScreenTimeReport`, iOS 16.0,
   same team, Swift 5, "Embed in Application: Runner".
2. Replace generated sources/Info.plist with
   `ios/ScreenTime/ScreenTimeReport/*` (the `Context` names must match
   `ScreenTimeReportView.swift`).
3. **+ Family Controls**; + the same App Group if A5 was done;
   `CODE_SIGN_ENTITLEMENTS` = `ScreenTimeReport.entitlements`.

C. Monitor extension target (required for limit alerts)
1. New Target › **Device Activity Monitor Extension**, `ScreenTimeMonitor`,
   bundle `com.eyye24.app.ScreenTimeMonitor`, iOS 16.0, same team, embedded
   in Runner.
2. Use `ios/ScreenTime/ScreenTimeMonitor/*`; `NSExtensionPrincipalClass` =
   `$(PRODUCT_MODULE_NAME).EYYE24ScreenTimeMonitor`.
3. **+ Family Controls**; entitlements file `ScreenTimeMonitor.entitlements`.
4. Its notification uses the app's notification authorization (requested by
   the existing push flow at sign-in); if the user denied notifications,
   the alert is silent — verify.

D. Build integration
1. Runner › Build Phases: if Xcode reports **"Cycle inside Runner"** after
   adding extensions (known Flutter issue), move **Embed Foundation
   Extensions** above **Thin Binary** / Run Script.
2. `flutter build ios` / Archive must succeed with both extensions embedded.
3. Not needed: Shield Configuration / Shield Action extensions,
   ManagedSettings store (no blocking).

E. Apple Developer account
1. Register App IDs `com.eyye24.app.ScreenTimeReport` and
   `com.eyye24.app.ScreenTimeMonitor`; enable Family Controls on all three
   App IDs; register the App Group (if used) and assign it to Runner + report.
2. **Request the Family Controls (Distribution) entitlement** from Apple for
   all three bundle IDs. Development signing works without approval;
   TestFlight/App Store distribution does not.
3. Regenerate development and distribution provisioning profiles for the
   three targets (automatic signing does this once the team and capabilities
   are set).
4. App Store Connect: App Privacy answers (usage stays on device; nothing
   collected by EYYE24 servers on iOS) and App Review notes explaining Family
   Controls use.

F. Physical iPhone verification (Simulator cannot authorize Family Controls)
1. Individual authorization: allow / deny / revoke via Settings › Screen
   Time › EYYE24 and via "Stop using Screen Time".
2. Child authorization on a real Apple Family Sharing child device (guardian
   approval prompt); a non-Family-Sharing device must fail gracefully.
3. Day and week report render inside the app; names/icons appear; check
   behaviour on an Indian-region account (no bundle IDs/names exposed is
   expected; `Label(token)` should still render).
4. Picker → alerts at limit → notification fires once at the threshold;
   change limit → alert re-armed; turn off → no notification.
5. iOS 15 device (if Runner stays at 13.0): app launches, Screen Time shows
   "unavailable (iOS 16 or later)".

No bundle identifier, certificate or release signing setting was changed.

---

## 5. Backend synchronization

There is **no Screen Time API** in the backend handoff documents (`docs/`
contains Auth, Family and FCM contracts only). No endpoint was invented or
called. **iOS:** no usage is synced or claimed to be synced — the app shows
"Stays on this iPhone — Apple doesn't let apps export Screen Time", and the
sync step only runs on Android. `ScreenTimeSyncRepository` has only `NotConnectedScreenTimeSync`;
the dashboard shows "Not uploaded — kept on this phone".

### PROPOSAL for the backend developer (not implemented — please confirm or replace)

Android only. iOS sends capability/status, never usage.

```
POST /screen-time/snapshots            (auth: user token)
{
  "installation_id": "<existing installation id>",
  "platform": "android",
  "timezone": "Asia/Kolkata",
  "generated_at": "2026-11-22T09:30:00Z",
  "days": [
    { "date": "2026-11-22", "total_seconds": 12300,
      "coverage": "complete|partial|none",   // never store "none" as 0
      "apps": [ { "package": "com.whatsapp", "label": "WhatsApp",
                  "category": "social", "foreground_seconds": 3900 } ] }
  ]
}
→ 200 { "accepted_days": 7 }    idempotent per (installation_id, date): replace

GET /screen-time/report?member_id=&from=&to=   (guardian access rules: backend)

PUT /screen-time/capabilities
{ "installation_id": "...", "platform": "ios",
  "app_usage_sync": false, "reason": "ios_report_sandbox",
  "consent": "granted|withdrawn", "authorization": "individual|child|none" }

DELETE /screen-time/snapshots?installation_id=   (on consent withdrawal)
```

Recommended server fields: `platform`, `app_usage_sync` capability,
`last_synced_at`, `consent_status`, retention period, and who (which Safe
Circle roles) may read a member's report. When agreed, implement a remote
`ScreenTimeSyncRepository` and override `screenTimeSyncRepositoryProvider`;
the controller already uploads after each successful read and surfaces
failures (tested).

---

## 6. Privacy

* Explicit consent screen before any read; withdraw anytime (deletes the
  local snapshot; iOS also stops alerts and revokes authorization; Android
  points the user to the Usage Access switch, which only they can turn off).
* Collected: foreground app identity + duration only. Never: screen
  contents, screenshots, messages, keystrokes, passwords, browsing history.
* Consent, snapshot and limit are stored per user, on device.
* No usage data or tokens are logged.
