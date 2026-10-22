# EYYE24 — UI/UX Implementation Plan
*(No Figma exists. Every layout/navigation/component decision below is a **PROPOSAL** unless explicitly stated as "per requirements doc." Items needing client sign-off are marked **[CONFIRM]** and consolidated in Section G.)*

## Methodology note
The source document mixes two slightly different registration descriptions (a step-by-step "Mobile → OTP → Profile" flow, and a separate "Full Name + Mobile + Email + Password/MPIN" form spec). I did not silently pick one — I propose a reconciliation below and flag the conflict in Section G. Where the doc is silent (e.g., navigation shape, confirmation patterns, exact login mechanism for returning users), I propose an industry-standard pattern and mark it PROPOSAL. I invented no feature not traceable to the document.

Source materials used:
- `eyye24-workprofile (1).docx` (client-provided requirements/proposal document) — sole source of functionality
- Visual direction already established earlier in this project (white background, pink/magenta primary, navy secondary, lavender surfaces, rounded cards/buttons — already encoded in `core/theme/AppColors`/`AppTheme`) — sole source of visual style
- No Figma, no finalized mobile UI screens, no usable website screenshot were available

---

## A. SCREEN INVENTORY (complete list, ~73 screens/dialogs)

### 1. Authentication
1. Splash Screen
2. Onboarding Carousel *(PROPOSAL — value-prop intro, 3 slides)*
3. Mobile Number Entry (country code + number)
4. OTP Verification
5. MPIN Setup *(PROPOSAL placement — see G1)*
6. Returning-user Login (MPIN or biometric unlock) *(PROPOSAL — see G1)*

### 2. Registration/Profile
7. Profile Creation (Name, Photo, Age Group, Gender, Relationship)
8. Photo Upload/Crop (bottom sheet, sub-flow of #7)
9. Registration Success / Welcome

### 3. Family / Safe Circle
10. Safe Circle List/Home (0, 1, or many groups)
11. Create Family Group (Name, Type: Home/Villa/Mansion)
12. Invite Members (mobile entry or Contacts picker, Relationship, Permission Level)
13. Invitation Sent Confirmation (Join Code + SMS notice)
14. Join via Code / Accept Invitation (invitee side, deep-link entry)
15. Pending Invitations list (Accept/Reject)
16. Family Dashboard (member roster + live status summary)
17. Member Detail (profile, permission, location, quick actions)
18. Manage Member Permission (Admin only)
19. Remove Member / Leave Group (confirmation dialogs)

### 4. Location/Tracking
20. Location Permission Rationale (pre-prompt explainer)
21. Tracking Mode Selection (Always / Emergency-Only)
22. Location Sharing Consent
23. Family Live Map (all members' pins)
24. Location History (12-hour window only — see G6 on backend auto-delete)

### 5. SOS
25. SOS trigger — persistent button on Home, not its own screen
26. SOS Confirm/Countdown *(PROPOSAL — see G2, doc says "one-tap")*
27. SOS Active / Alert Sent (status, "Mark Safe" / cancel)
28. Incoming SOS Alert (recipient side, full-screen, sound+vibration)
29. SOS History Log *(PROPOSAL)*
30. SOS/Panic Settings (custom help message, recipient selection)

### 6. Special Ring
31. Select Member to Ring
32. Ring Triggered Confirmation (sender)
33. Ring Received — full-screen alarm override (receiver) **[CONFIRM iOS feasibility — G7]**

### 7. Lost Phone
34. Lost Phone Entry (login-from-another-device, contextual banner)
35. Select Lost Device (if multiple)
36. Lost Phone Tracking Map (location + ring + directions)
37. Trigger Ring Confirmation (reuses #32 pattern)

### 8. Safety Reminder
38. Reminder Settings (enable, interval — default 12h)
39. Check-in Prompt ("I'm Safe" quick response)
40. Reminder History/Log *(PROPOSAL)*

### 9. Calling / WhatsApp Quick Access
41. Quick Actions Sheet (Call / WhatsApp — bottom sheet from Member Detail, not full screen)
42. Contacts Permission Rationale
43. Call Permission Rationale

### 10. Subscription/Payment
44. Plans/Pricing (Individual ₹49/mo · ₹499/yr; Group-5 ₹199/mo · ₹1999/yr; Group-12 ₹499/mo · ₹4999/yr — **exact figures per doc**)
45. Plan Compare *(PROPOSAL, optional)*
46. Checkout/Payment Method **[CONFIRM gateway — G3]**
47. Payment Processing
48. Payment Success (Transaction ID, membership activated)
49. Payment Failed
50. Subscription Management (plan, expiry, renew/upgrade/cancel)
51. Expiry/Renewal Reminder

### 11. Profile
52. My Profile View
53. Edit Profile
54. Change Mobile Number (re-verification OTP)

### 12. Settings
55. Settings Home
56. Notification Preferences
57. Privacy & Security
58. Guardian Contacts Setup (2 numbers, per doc §"Security & Uninstall Protection")
59. Uninstall/Deactivate Request
60. Uninstall OTP Verification (code sent to guardians, not the user)
61. About / Legal
62. Privacy Policy Viewer
63. Terms & Conditions Viewer
64. Disclaimer Viewer
65. Help & Support
66. Feedback / Ratings (per doc §"Client Experience & Engagement")
67. Logout Confirmation

### 13. Onboarding/Permissions
68. Notification Permission Rationale
69. Battery-optimization Exemption Rationale *(PROPOSAL, Android-only, needed for reliable background tracking/Special Ring — platform-sensitive per original scope caveat)*
70. Permissions Checklist Summary *(PROPOSAL — one screen consolidating GPS/Notifications/Contacts/Call before first use)*

### 14. Home
71. Home/Dashboard (hub: SOS button, Safe Circle summary, quick actions)

**Explicitly excluded from this app (per original scope + doc §Phase 3):** the Super Admin Panel (web-based, separate product) and multi-language support (doc lists it as Future Scope, not v1).

---

## B. NAVIGATION MAP *(PROPOSAL — no confirmed IA exists)*

```
Splash
 └─ (no session) → Onboarding Carousel → Mobile Entry → OTP → Profile Creation → MPIN Setup → Home
 └─ (has session, MPIN not entered) → Login (MPIN/biometric) → Home
 └─ (has session, MPIN valid) → Home

Home (Bottom Nav — PROPOSAL, 4 tabs) ── [CONFIRM tab set, G4]
 ├─ Tab: Home/Dashboard
 │    ├─ SOS button (persistent, top-priority) → SOS Confirm → SOS Active
 │    ├─ Quick actions → Special Ring / Lost Phone entry points
 │    └─ Safety Reminder check-in prompt (modal, when due)
 ├─ Tab: Safe Circle
 │    ├─ Safe Circle List → Create Group / Join via Code
 │    └─ Family Dashboard → Member Detail → Manage Permission / Quick Actions Sheet
 ├─ Tab: Map
 │    └─ Family Live Map → Location History
 └─ Tab: Profile
      ├─ My Profile → Edit Profile / Change Mobile Number
      ├─ Subscription Management → Plans → Checkout → Payment result
      └─ Settings → Notification Prefs / Privacy & Security / Guardian Contacts /
                     Uninstall flow / Legal pages / Help & Support / Feedback / Logout

Cross-cutting (reachable from multiple places, not nav-tied):
 - Incoming SOS Alert (push-triggered full-screen)
 - Ring Received (push-triggered full-screen, overrides silent)
 - Permission rationale screens (contextual, triggered right before each OS permission prompt)
```

Route protection: once auth/MPIN screens are implemented, `go_router`'s existing `redirect` hook point (already scaffolded, unused) is where session-gating logic goes — no routing architecture change needed.

---

## Per-screen specifications

*(Full 14-point breakdown for the primary/unique screen in each flow; secondary screens in the same flow are given a condensed reference row — they reuse the same state patterns, detailed once in Section E, rather than repeating identical prose.)*

### Flow 2 — Authentication

**Screen: Mobile Number Entry**
- **Purpose:** Capture the primary identifier to begin registration/login (per doc §3 Step 1)
- **Entry point:** Onboarding carousel "Get Started," or Splash if no session
- **Exit/navigation:** → OTP Verification
- **UI sections:** Logo/header, country code picker + number field, primary CTA, legal consent line (link to T&C/Privacy)
- **Required fields:** Mobile Number, Country Code
- **Buttons/actions:** "Send OTP" (primary), country picker
- **Loading state:** Button shows spinner while OTP dispatch API is pending
- **Empty state:** N/A (single form)
- **Error state:** Inline field error (invalid number format); toast for server-side send failure
- **Permission requirements:** None yet
- **API-dependent data:** OTP-send request (endpoint TBD)
- **Static/local data:** Country code list
- **UX considerations:** Auto-detect country by SIM/locale as default *(PROPOSAL)*; disable resend for a cooldown period once implemented

**Screen: OTP Verification**
- **Purpose:** Verify ownership of the mobile number (doc §3 Step 2, mandatory per doc §Technical Spec "Essential for security")
- **Entry point:** Mobile Number Entry
- **Exit/navigation:** New user → Profile Creation; returning user → Home
- **UI sections:** 6-digit OTP input, countdown timer, resend link, edit-number link
- **Required fields:** OTP code
- **Buttons/actions:** Auto-submit on complete entry, "Resend OTP," "Change number"
- **Loading state:** Verifying spinner on submit
- **Empty state:** N/A
- **Error state:** Inline "Incorrect OTP" with shake animation *(PROPOSAL)*; expired-code message with resend CTA
- **Permission requirements:** SMS auto-read permission *(PROPOSAL, Android-only, for auto-fill)*
- **API-dependent data:** OTP verify request/response, issues an Auth_Token per doc's DB schema (Table A)
- **Static/local data:** None
- **UX considerations:** Auto-fill via SMS Retriever API where possible; must work without auto-read (manual entry always available)

**Screen: MPIN Setup** *(condensed — PROPOSAL, see G1)*
Purpose: set a quick-unlock PIN for return visits. Fields: 4–6 digit PIN + confirm. Error state: mismatch inline. No API dependency if stored locally only, or API-dependent if synced server-side **[CONFIRM]**.

**Screen: Returning-user Login** *(condensed — PROPOSAL, see G1)*
Purpose: fast re-entry without full OTP each launch. MPIN or biometric. Fallback to full OTP flow after N failed attempts *(PROPOSAL)*.

---

### Flow 3 — Registration/Profile

**Screen: Profile Creation**
- **Purpose:** Capture identity details (doc §3 Step 3)
- **Entry point:** OTP Verification (new user only)
- **Exit/navigation:** → Registration Success → Home (or → Create/Join Family if no group yet, per doc's journey map)
- **UI sections:** Photo picker (avatar placeholder), Name field, Age Group selector, Gender selector, Relationship selector
- **Required fields:** Full Name, Age Group. *(Photo, Gender = optional per doc)*
- **Buttons/actions:** "Continue," "Skip photo"
- **Loading state:** Spinner on submit while profile-create API runs
- **Empty state:** N/A
- **Error state:** Inline validation (name required); upload-failure toast for photo
- **Permission requirements:** Camera/Gallery (only if photo selected)
- **API-dependent data:** Profile create/update endpoint
- **Static/local data:** Age Group options, Gender options, Relationship options (all static enums)
- **UX considerations:** "Relationship" here is a personal default label; **[CONFIRM G5]** whether it should instead (or also) be set per-family at join time, since a person's relationship label may differ across multiple family groups

---

### Flow 4 — Family / Safe Circle

**Screen: Create Family Group**
- **Purpose:** Establish a Safe Circle (doc §4 Step 1)
- **Entry point:** Safe Circle List (empty state CTA) or Home quick action
- **Exit/navigation:** → Invite Members
- **UI sections:** Group Name field, Group Type selector chips (Home/Villa/Mansion)
- **Required fields:** Group Name, Group Type
- **Buttons/actions:** "Create Group"
- **Loading state:** Spinner on create
- **Empty state:** N/A
- **Error state:** Inline validation; duplicate-name handling **[CONFIRM]** whether names must be unique
- **Permission requirements:** None
- **API-dependent data:** Group create endpoint (doc DB Table B: Groups)
- **Static/local data:** Group Type options
- **UX considerations:** Admin role auto-assigned to creator (per doc Table B `Admin_User_ID`)

**Screen: Invite Members**
- **Purpose:** Add family members (doc §4 Step 2)
- **Entry point:** After group creation, or "+ Add Member" from Family Dashboard
- **Exit/navigation:** → Invitation Sent Confirmation
- **UI sections:** Contacts-picker toggle vs manual entry, Mobile Number field, Relationship selector, Permission Level selector (View/Admin/Emergency Only)
- **Required fields:** Mobile Number, Permission Level
- **Buttons/actions:** "Send Invite," "Pick from Contacts"
- **Loading state:** Spinner per invite sent
- **Empty state:** Contacts list empty/denied → manual-entry fallback shown
- **Error state:** Invalid number; "already a member" conflict; send-failure toast
- **Permission requirements:** Contacts (only if picker used)
- **API-dependent data:** Invite-send endpoint, generates Join Code + SMS per doc
- **Static/local data:** Relationship list, Permission Level list
- **UX considerations:** Bulk-invite support *(PROPOSAL)*; show pending vs joined status distinctly

**Screen: Family Dashboard** *(condensed)*
Purpose: central roster + live-status view of the group. Shows each member as a card: name, avatar, last-seen, battery icon, permission badge. Empty state: "No members yet, invite your first family member." Tapping a member → Member Detail.

**Screen: Member Detail** *(condensed)*
Purpose: individual member profile + live map pin + Quick Actions Sheet trigger (Call/WhatsApp/Special Ring). Overlaps conceptually with "Location Detail" — **proposed to merge** rather than build two near-duplicate screens.

---

### Flow 5 — Location/Tracking

**Screen: Location Permission Rationale**
- **Purpose:** Explain *why* location access is needed before the OS system dialog, to improve grant rates
- **Entry point:** First app use requiring tracking, or Settings if later re-requested
- **Exit/navigation:** → OS permission dialog → Tracking Mode Selection (granted) or Permission-Denied state (denied)
- **UI sections:** Illustration, explanatory copy, "Allow" CTA
- **Required fields:** None
- **Buttons/actions:** "Continue," "Not now"
- **Loading state:** N/A
- **Empty state:** N/A
- **Error/Permission-denied state:** Dedicated denied-state screen explaining reduced functionality, with a "Open Settings" deep link
- **Permission requirements:** This *is* the permission gate (GPS, Background Location)
- **API-dependent data:** None
- **Static/local data:** Rationale copy
- **UX considerations:** Background location is a Android/iOS-sensitive, heavily scrutinized permission — copy must be specific and honest about usage, per store policy; **[CONFIRM G8]** exact background-tracking cadence/geofencing behavior before writing final copy, since doc says "every 5 minutes OR significant movement," which is itself a technical decision, not just UI

**Screen: Family Live Map** *(condensed)*
Purpose: map with all consenting members' live pins, color-coded by status (online/stale/offline). Empty state: no members sharing location yet. Error state: location fetch failure banner, last-known-location fallback shown with timestamp.

**Screen: Location History** *(condensed)*
Purpose: timeline/list of a member's positions over time. **Must clearly communicate the 12-hour retention window** (doc's backend auto-deletes older records) — empty state for "no data older than 12h" is a real, expected state, not an error.

---

### Flow 6 — SOS

**Screen: SOS Confirm/Countdown** *(PROPOSAL — see G2)*
- **Purpose:** Prevent accidental triggers while keeping activation fast
- **Entry point:** SOS button (Home, always visible)
- **Exit/navigation:** → SOS Active, or auto-cancel back to Home if user backs out
- **UI sections:** Large countdown ring (e.g., 3s), "Cancel" button, urgent red/alert color treatment
- **Required fields:** None
- **Buttons/actions:** "Cancel" (only action needed — confirmation is time-based, not tap-based, to stay fast under real stress)
- **Loading state:** N/A (local countdown only)
- **Empty state:** N/A
- **Error state:** If the alert-send API fails after countdown, show retry banner **without** blocking manual fallback (e.g., direct call to emergency contact)
- **Permission requirements:** Location (must already be granted), Notifications
- **API-dependent data:** SOS trigger endpoint (payload per doc §6: Name, Live Location, Timestamp, Battery Status)
- **Static/local data:** None
- **UX considerations:** This countdown is **not** in the source doc (which says "One-Tap") — flagged for client confirmation since a truly zero-friction one-tap risks accidental triggers, while a countdown adds a small delay during a real emergency. Either way, works entirely offline-first up to the point of send (queue-and-retry if no connectivity) — **[CONFIRM]** offline behavior expectations.

**Screen: Incoming SOS Alert** *(condensed)*
Purpose: full-screen, high-priority alert for recipients — name, live location on mini-map, timestamp, battery %, one-tap Call and Navigate actions. Must be able to display over lock screen (push notification design, not just in-app).

---

### Flow 7 — Special Ring

**Screen: Ring Received** *(condensed)*
Purpose: full-screen alarm-style UI, plays sound overriding silent/DND, big "Stop" button. **[CONFIRM G7 — iOS feasibility]**: iOS does not allow third-party apps to override Do Not Disturb/Silent Mode the way Android allows; Apple's Critical Alerts entitlement is special-approval-only and behaves differently. This screen's Android and iOS behavior will diverge — plan accordingly, do not assume parity.

---

### Flow 8 — Lost Phone

**Screen: Lost Phone Tracking Map** *(condensed)*
Purpose: reuses Family Live Map pattern, scoped to one device, with an added "Ring this device" action and directions/navigate-to button. Entry per doc requires **login via a secondary device** — so this screen must be reachable even when the user isn't the one holding this particular phone.

---

### Flow 9 — Safety Reminder

**Screen: Check-in Prompt**
- **Purpose:** Periodic "are you safe?" nudge (doc §8, default 12h interval)
- **Entry point:** Local/push notification when interval elapses
- **Exit/navigation:** Dismiss → returns to whatever screen was active
- **UI sections:** Modal/bottom-sheet with short prompt text, single big "I'm Safe" button
- **Required fields:** None
- **Buttons/actions:** "I'm Safe," (no "unsafe" button — that's what SOS is for; snoozing is a **[CONFIRM]** open question)
- **Loading state:** Brief spinner on response submit
- **Empty state:** N/A
- **Error state:** Retry-silently on failure (non-blocking) — a failed check-in log shouldn't block the user
- **Permission requirements:** Notifications
- **API-dependent data:** Response logging (doc: Reminder Time, User Response Status)
- **Static/local data:** None
- **UX considerations:** Must not be dismissible-forever without response, but also must not be so intrusive it gets the app uninstalled — needs careful frequency/snooze design **[CONFIRM]**

---

### Flow 10 — Calling/WhatsApp

**Screen: Quick Actions Sheet** *(condensed)*
Purpose: not a screen — a reusable bottom-sheet component (Call / WhatsApp / Special Ring / Locate) opened from Member Detail, Family Dashboard cards, and Incoming SOS Alert. One component, many entry points.

---

### Flow 11 — Subscription/Payment

**Screen: Plans/Pricing**
- **Purpose:** Present membership tiers (doc §Membership & Revenue Model — exact figures)
- **Entry point:** Onboarding (optional soft paywall point) or Profile → Subscription
- **Exit/navigation:** → Checkout
- **UI sections:** Toggle Monthly/Yearly, plan cards (Individual, Group-5, Group-12) with price + feature bullets, "Most Popular" badge *(PROPOSAL)*
- **Required fields:** Plan selection
- **Buttons/actions:** "Choose Plan"
- **Loading state:** Skeleton cards while plan data loads (if server-driven) or instant (if static — **[CONFIRM]** whether pricing is server-configurable or hardcoded per release)
- **Empty state:** N/A
- **Error state:** Fallback to cached/static pricing if plan-fetch fails *(PROPOSAL)*
- **Permission requirements:** None
- **API-dependent data:** Plan list (if server-driven)
- **Static/local data:** Plan copy/marketing text
- **UX considerations:** Must clearly show what "per user" means for group plans (doc's group pricing is per-group covering N users, not per-user-within-group — copy must avoid ambiguity)

**Screen: Checkout/Payment Method** *(condensed)* **[CONFIRM G3]**
Doc mentions Razorpay/Stripe only as *examples* ("e.g."), not a confirmed choice — gateway selection affects this screen's exact fields/redirect behavior and must be confirmed before building.

**Screen: Payment Success** *(condensed)*
Shows Transaction ID and new membership status (doc Table E: Subscriptions), per-doc explicit output.

---

### Flow 12 — Profile
Standard profile view/edit pattern; Change Mobile Number requires re-OTP-verification (security-sensitive, reuses OTP Verification screen with different context copy).

---

### Flow 13 — Settings

**Screen: Guardian Contacts Setup**
- **Purpose:** Set the 2 numbers required for uninstall/critical-setting protection (doc §"Security & Uninstall Protection Setup" — very explicit spec)
- **Entry point:** Settings → Privacy & Security, likely also prompted during onboarding *(PROPOSAL)*
- **Exit/navigation:** → Settings Home
- **UI sections:** Two mobile number fields, explanatory copy on why this matters
- **Required fields:** Guardian Contact 1, Guardian Contact 2
- **Buttons/actions:** "Save"
- **Loading state:** Spinner on save
- **Empty state:** Prompt to set up if not yet configured (treated as a required-setup empty state, not optional)
- **Error state:** Validation (can't be the user's own number, can't be duplicate of each other) **[CONFIRM]** exact validation rules
- **Permission requirements:** None (Contacts picker optional convenience)
- **API-dependent data:** Guardian contact storage endpoint
- **Static/local data:** None
- **UX considerations:** This is a **safety-critical, hard-to-reverse** setting — changing it should itself require guardian verification (doc: "If user tries to... change critical settings, an OTP is sent to these numbers, not the user's phone") — the *change* flow for this exact screen needs its own guardian-OTP step, not just the initial setup

**Screen: Uninstall/Deactivate Request → OTP Verification** *(condensed)*
Reuses the OTP pattern, but codes go to **guardians**, not the user — UI copy must make this explicit so the user isn't confused waiting for their own phone. **[CONFIRM G7]**: true OS-level uninstall *prevention* is not something either Android or iOS allows a regular app to enforce — this flow can gate **in-app deactivation/data-wipe** and warn the user, but cannot literally stop someone from long-pressing the app icon and uninstalling at the OS level. This must be scoped honestly to the client.

---

## E. STATE INVENTORY (shared design patterns, applied consistently app-wide)

| State | Pattern | Notes |
|---|---|---|
| **Loading** | Skeleton placeholders for list/card content; inline button spinners for actions; full-screen spinner only for hard gates (e.g., initial auth check) | Never block the whole screen for a single-section load |
| **Empty** | Icon + short message + primary CTA where an action resolves it (e.g., "No family members yet" → "Invite someone") | Distinguish *true* empty (no data ever) from *filtered* empty (proposal: add if filters are introduced later) |
| **Error** | Inline field errors for forms; retry banner/snackbar for transient network failures; full-screen error view only when the entire screen's data is unusable | Reuses the already-built `AppErrorView` component |
| **Permission-denied** | Dedicated explainer state (not a generic error) with "Open Settings" deep link, since these are recoverable via OS settings, not a retry | Applies to Location, Notifications, Contacts, Call, Camera |
| **Success** | Toast/snackbar for minor confirmations (e.g., "Invite sent"); dedicated full success screen for major milestones (Registration, Payment) | |
| **Confirmation dialogs** | Standard modal dialog for reversible-but-notable actions (Leave Group, Change Guardian Contact); the SOS/uninstall flows use dedicated full screens instead of small dialogs, given their stakes | |

---

## C. DESIGN SYSTEM PROPOSAL

*(Extends what's already implemented in `core/theme/`; nothing here contradicts the existing `AppColors`/`AppTheme`/`AppTextStyles` files — this section documents the system for the new screens listed above and proposes the additions they'll need.)*

**Colors** *(already implemented — restated for completeness, PROPOSAL to extend)*
- Primary: `#E6007E` (magenta/pink), Primary Dark `#B8005F`, Primary Light `#F9C9E2`
- Secondary: `#1B1F3B` (navy), Secondary Light `#3A3F63`
- Background `#FFFFFF`, Surface `#FFFFFF`, Surface Alt (lavender) `#FBF0F6`
- Text Primary `#1B1F3B`, Text Secondary `#6B6F8A`, Text on Primary `#FFFFFF`
- Border `#E7E5EF`
- Success `#2E9E5B`, Warning `#E0A020`, Error `#D32F2F`
- **New (PROPOSAL, for this phase's screens):** an **SOS/Emergency accent** — distinct from the brand magenta, since SOS needs unmistakable urgency without being confused with normal primary-action buttons — e.g., a saturated red reserved *only* for SOS/emergency UI, never reused for ordinary CTAs **[CONFIRM before implementing]**

**Typography** — existing scale (`headlineLarge/Medium`, `titleLarge`, `bodyLarge/Medium/Small`) is sufficient; propose adding a `labelSmall`/`overline` style for badges (permission level, plan tier) and a `numericLarge` style for countdowns/OTP digit display.

**Font recommendation:** Platform default (current choice) is fine for this phase; if the client wants a distinct brand font later, "Inter" or "Poppins" (Google Fonts, rounded-friendly, matches the "premium but approachable" family-safety tone) are reasonable candidates — **[CONFIRM]**, not decided.

**Buttons:** existing `AppButton` (filled + outlined) covers primary/secondary actions. Propose adding: a **destructive** variant (red, for Leave Group/Deactivate) and an **emergency** variant (SOS-only, using the new SOS accent color) — both as new `AppButton` style options, not new widgets.

**Text fields:** existing `AppTextField` covers standard input; propose adding an **OTP-digit-box** variant (segmented single-digit boxes) as a small new component, since OTP entry is used repeatedly (registration, mobile-number change, uninstall verification).

**Cards:** existing `AppCard` (rounded, bordered) covers general content; propose a **status card** variant with a left-edge color bar for member-status cards (online/stale/offline) on the Family Dashboard.

**App bar:** existing centered, flat, no-elevation style is fine; propose a transparent/overlay variant for the Live Map screen (map fills the screen behind the bar).

**Bottom navigation:** **new component, needed** — 4-tab bar (Home, Safe Circle, Map, Profile) using primary color for the active tab, per Section B **[CONFIRM tab set/count]**.

**Dialogs:** standard rounded modal matching card radius (16px), primary button on the right, destructive actions colored with the error color, never the primary magenta (to avoid implying "this is a good action").

**Spacing system:** existing `AppConstants` scale (4/8/16/24/32) is sufficient — no change needed.

**Border radius:** existing 16px system-wide radius is sufficient; propose a smaller 8px radius specifically for small chips/badges (permission level, plan tier tags) so they don't look like miniature cards.

**Icon style:** propose committing to Material rounded/outlined icon set consistently (currently using `Icons.shield_outlined` in the placeholder) — avoid mixing filled and outlined icon styles across screens.

**Elevation/shadow:** current flat, border-based card style (no shadow) should stay consistent — propose reserving elevation/shadow *only* for the Incoming SOS Alert and Ring Received full-screen overlays, to visually signal "this is interrupting you," everywhere else stays flat per current brand direction.

---

## D. COMPONENT INVENTORY (new components this plan requires, beyond existing `core/widgets/`)

| Component | Reused across |
|---|---|
| Bottom Navigation Bar | App shell |
| OTP digit-box input | OTP Verification, Change Mobile Number, Uninstall Verification |
| Countdown ring (SOS) | SOS Confirm |
| Member status card (with color bar) | Family Dashboard, Live Map list view |
| Quick Actions bottom sheet | Member Detail, Family Dashboard, Incoming SOS Alert |
| Permission rationale template screen | Location, Notifications, Contacts, Call (4 reuses of 1 template) |
| Full-screen alert overlay (SOS/Ring received) | Incoming SOS, Ring Received |
| Plan/pricing card | Plans/Pricing, Subscription Management |
| Guardian-protected action confirmation | Uninstall, Guardian Contact change |

---

## F. API-DEPENDENT UI AREAS *(none implemented yet — flagged for when backend docs arrive)*

- OTP send/verify, Auth token issuance
- Profile create/update, photo upload
- Group create/invite/join/accept, permission changes
- Live location push + fetch, location history (12h window)
- SOS trigger + fan-out to members/emergency contacts
- Special Ring signal (push with `action: play_alarm` payload, per doc §Phase 4)
- Lost Phone locate + ring
- Safety Reminder scheduling + response logging
- Guardian contact storage, uninstall OTP dispatch
- Plan list, payment gateway integration, transaction/membership status
- All of the above are currently **not implemented** — `core/network/api_endpoints.dart` remains intentionally empty per the existing project foundation rules until real API docs arrive.

---

## G. CLIENT DECISIONS / CONFIRMATIONS STILL REQUIRED

1. **Login mechanism for returning users** — the doc's two sections imply OTP-only *or* Password/MPIN; this plan proposes MPIN + biometric with OTP fallback, but this needs explicit confirmation.
2. **SOS activation pattern** — doc says "one-tap"; this plan proposes a brief cancelable countdown to prevent accidental triggers. Needs explicit confirmation either way.
3. **Payment gateway** — doc names Razorpay/Stripe as *examples only* ("e.g."), not a decision.
4. **Bottom navigation tab set** — 4 proposed tabs (Home/Safe Circle/Map/Profile); not specified in the doc at all.
5. **Relationship field scope** — set once at profile creation, or per-family-group at join time (a person can have different relationships in different Safe Circles).
6. **Location History retention/UI** — doc's backend auto-deletes after 12 hours; confirm whether the UI should even offer a "history" concept beyond that window, or if this is purely a live/recent view.
7. **iOS feasibility limits** — Special Ring (DND/silent override) and true uninstall-prevention are **not fully achievable on iOS** the way Android allows. The uninstall flow can only gate in-app deactivation/data, not the OS uninstall action itself, on either platform. This needs to be explicitly scoped with the client before UI copy promises something the OS won't allow — flagged from the very first planning session's caveat and still unresolved.
8. **Background tracking cadence** — doc mentions "every 5 minutes OR significant movement (geofencing)" as an example, not a locked spec; affects permission-rationale copy and battery-usage messaging.
9. **Social login (Google/Facebook)** — still unconfirmed per the original project brief; not referenced at all in this requirements doc, so currently **excluded** from this plan pending explicit client confirmation.
10. **Multi-language support** — doc lists it under Future Scope; excluded from this v1 plan.
11. **Visual design** — there is still no Figma/mockup; this entire plan's screen layouts are structural/functional proposals only, not pixel designs. A design review pass (internal or client-facing) is still needed before development.

---

## H. RECOMMENDED IMPLEMENTATION ORDER

1. **Design system finalization** — lock down the color/typography/component additions in Section C/D (fast, low-risk, unblocks everything else)
2. **Auth flow** (Mobile Entry → OTP → Profile Creation) — foundational, nothing else works without it
3. **Home shell + Bottom Navigation** — establishes the app's skeleton early
4. **Family/Safe Circle flow** — the app's core organizing concept; most other features reference a group/member
5. **Location/Tracking flow** — depends on Family flow existing (location is always shown *within* a Safe Circle context)
6. **SOS flow** — highest business priority per doc's "Executive Summary," but depends on Family + Location being in place to know *who* to alert
7. **Safety Reminder** — simpler, mostly self-contained, can slot in anytime after Auth
8. **Special Ring + Lost Phone** — share patterns with SOS (push-triggered full-screen alerts); natural to build alongside/after SOS
9. **Calling/WhatsApp quick actions** — small, cross-cutting, easy to add once Member Detail exists
10. **Subscription/Payment** — can be built in parallel with the above once a payment gateway is confirmed (G3); doesn't block core safety features
11. **Settings + Guardian Contacts/Uninstall protection** — security-sensitive, should follow once Auth + Family are stable
12. **Profile management, Legal pages, Help/Feedback** — lowest priority, easiest to slot in last

This order assumes the client decisions in Section G are resolved roughly in the order they're needed — you don't need G3 (payment gateway) resolved before starting Auth, for example.

---

This is a plan only — no code, no files changed, no architecture touched, as of the writing of this document.
