# Call / WhatsApp family contacts: audit and proposal

Date: 2026-12-13. Branch: `feature/real-family-contacts` (from `main` @ `3a0b476`). Sections 1 to 10 are the read-only Phase 1 audit. Section 11 is what Phase 2 built; section 12 is the manual test plan.

Evidence labels: **[code]** checked in code · **[docs]** from project docs · **[assumption]** not proven.

## Summary

1. **Every user sees the sample contacts, in production too, whatever Safe Circles they have.** The screens read `FamilyGroup.members`, which nothing ever fills, so the list is always empty and the provider always falls back to samples. No flag guards this. **[code]**
2. The backend already returns what we need: `GET /families/{id}/members` gives name, mobile, relationship, status, user id and photo. **[docs, live-verified]**
3. No documented endpoint returns the members of all circles, so 15 circles need 15 requests. **[docs]**
4. The Call and WhatsApp buttons never open anything. They copy the number to the clipboard. Opening the dialer or WhatsApp needs a new package (recommended) or native code. **This needs approval.** **[code]**

## 1. Where the data comes from today

| Finding | Evidence |
|---|---|
| Both screens are `FamilyContactsScreen(action: …)`, at `/contact/call` and `/contact/whatsapp` | [code] `app_router.dart:261-268` |
| They watch `familyContactsProvider`, which reads `familyProvider.primaryGroup?.members` | [code] `family_contacts_provider.dart:35-36` |
| `FamilyGroup.fromJson` never sets `members`, so it stays `const []` ("stays empty until a members API is integrated") | [code] `family_group.dart` |
| An empty result returns `_sampleContacts` with `isSample: true`. The check is only "is the list empty": no `demoModeProvider`, no `APP_ENV`, no flag | [code] `family_contacts_provider.dart:48-49` |
| Samples therefore also show while loading, on error and offline | [code] |
| Even with members filled in, only the **first** circle would be used, and members without a number would be dropped silently | [code] |

**Other uses of the sample data.** `family_map_screen.dart:110` uses the same provider for the simulated map. That code runs only with `EYYE24_LOCATION_API=false` **and** demo mode on, so production cannot reach it. `family_map_screen_test.dart` expects the three sample people there. **[code]** The map is outside this task, so the fix must not break it.

The existing docs are wrong on this point: `DEVELOPMENT_CONTEXT.md`, `IMPLEMENTED_FEATURES.md` §16 and `README.md` say the screens list members from the API.

## 2. What the Family API returns

`GET /families/{id}/members` (API 6), parsed by `FamilyMember.fromJson`:

| Need | Field | Evidence |
|---|---|---|
| Name | `user.name` | live-verified [docs] |
| Phone | `user.mobile`, a string. The verified sample has `+` and country code | live-verified [docs]; whether it can be null or hidden is an [assumption] |
| User id | `user.id` | live-verified [docs] |
| Relation | `relationship`, e.g. `brother`, `other` | live-verified [docs]; **relative to whom** is undocumented |
| Status | `status`; only `active` has been seen | other values and pending rows are undocumented [docs] |
| Avatar | `user.profile_photo`, string or null | live-verified [docs] |

- `GET /families` (API 2) lists all circles with `members_count` but **no members**. **[docs]**
- No documented endpoint returns all members at once. **[docs]**
- `familyProvider` already holds the circle list for the session. `familyMembersProvider(familyId)` fetches one circle and is auto-disposed, so the app has **no members cache**. **[code]**
- The app shows a member's full number on Member Detail today, so the Call screen exposes no new data. **[code]**

### Request load
- Fifteen parallel requests are undesirable. No general API rate limit is documented. **[docs]**
- `ApiClient` adds a second reason to limit parallelism: after a connection failure it force-closes and recreates the shared Dio, which can break other requests in flight. **[code]**

### Where the phone number, name and label come from

Added after the owner described the invite flow. "Contract" means `FAMILY-SAFE-CIRCLE-API-ENDPOINTS.txt`, which gives requests only, no response bodies.

| Question | Answer | Evidence |
|---|---|---|
| Does an **accepted** member carry a phone number? | **Yes.** `user.mobile` in the members response, for `status: "active"` rows. The app already parses it and shows it on Member Detail | [code] `family_member.dart:128`, `member_detail_screen.dart:69, 254-256`; [docs] live-verified |
| Is it the member's account number or the number the inviter typed? | It sits inside the `user` object, next to the account id and photo, so it looks like the account number. Invitations are matched to the invitee's **verified** mobile, so the two should be equal at the time of accepting | Position: [docs]. Matching rule: contract, API 7. Which one the server stores here: [assumption] |
| Do we need the invite record? | No. The app has no API that lists a circle's sent invitations, and `GET /family-invitations` lists only the user's own pending ones, with no mobile in the observed response | [code], [docs] |
| Which name does Group detail show? | `FamilyMember.displayName`, which is `user.name`, or "Unnamed member" if blank | [code] `family_member.dart:127`, `member_list_tile.dart` |
| Is that the inviter-typed name or the profile name? | Also inside `user`, so it looks like the profile name. No document says whether the server ever copies the typed name into it | [docs]; origin is an [assumption] |
| Which relationship does Group detail show? | `relationshipLabel`: the `relationship` of that membership, prettified (`son` becomes "Son") | [code] |
| Who chose that relationship? | The **inviter** for an invitation, but the **joining person** for a Join Code. The label can therefore point either way | Contract, APIs 5 and 15 |

The new screens will use the same `displayName` and `relationshipLabel` from the same parser, so names and labels match Group detail whatever the server's source is.

### Which members to include

- Group detail lists **every** row the backend returns and puts a status badge on rows that are not `active`. The Call and WhatsApp screens will list only `active` rows, so they can be shorter than Group detail. **[code]**
- **Permission level:** the app has no rule linking permission to calling or messaging. `permission` is used only for labels and for Owner/Admin actions. "Emergency Only" under Location is a separate tracking mode. So View, Admin and Emergency Only members are all included. **[code]**
- In development demo mode, Group detail also adds on-device "Demo" members. They will **not** appear on these screens. **[code]**

## 3. Merging people who are in several circles

1. Same `user.id` → same person.
2. No user id → same complete international number (`+…`) → same person.
3. Neither → keep the rows separate. Never merge by name.

The existing `normalizeMobile` compares only the last ten digits, so it could merge numbers from two countries. It should not be used here. **[code]**

- **Logged-in user:** removed by user id, or by exact phone match if the row has no user id.
- **Status:** only `active` is shown. A missing or unknown status is not shown, as on the live map. **[code]**
- **Number:** if one circle's row has no number and another has one, use the number.
- **Subtitle:** relationship and circle name from the person's first circle, in Safe Circle list order: "Son · Khan Family", or "Son · Khan Family +2 more". The label always belongs to the circle named beside it, so it matches that circle's Group detail even when circles disagree. The circle name is already loaded, so this costs no extra request. If there is no relationship, show only the circle.

## 4. Opening the dialer and WhatsApp

| Finding | Evidence |
|---|---|
| `contactActionLauncherProvider` always returns `false`; the screen then copies the number and says so | [code] |
| No `url_launcher` in `pubspec.yaml` or `pubspec.lock`; no dialer code in `MainActivity.kt` | [code] |
| The app's manifest has no `tel:` or WhatsApp `<queries>` entry | [code] |

**Recommended: add `url_launcher` (6.3.2).** It is the official Flutter package, its current Android version fits this project's Flutter 3.44.4, and it also covers iOS later. Its Android part uses `ACTION_VIEW`, returns `false` if no app can open the link, and adds no permission. **[code, package source]**

- **Call:** `tel:+<digits>` opens the dialer with the number filled in. The user must press call. `CALL_PHONE` is neither needed nor requested.
- **WhatsApp:** `whatsapp://send?phone=<digits>`. If WhatsApp is missing, the launch returns `false` and we show a fixed message.
- **Why not `https://wa.me/`:** without WhatsApp it opens a browser page, so the app could not tell that WhatsApp is missing. WhatsApp officially documents only `wa.me`; the `whatsapp://` link is widely used but must be checked on a real phone. **[assumption]**
- **Android 11+ visibility:** those rules limit *asking* whether an app exists, not *opening* it. We open directly and never call `canLaunchUrl`, so **no manifest change is expected**. `canLaunchUrl` would also write the number to the debug log. **[package source; confirm on a phone]**

Alternative: a small Kotlin channel in `MainActivity.kt`. No package, but more code to maintain and nothing for iOS.

## 5. Phone numbers

- The app sends numbers as `+<country><number>` at login and for invitations. **[code]** Members came back in that form in the verified response. **[docs]**
- `toE164Mobile` adds +91 to a bare 10-digit number. That is right for the invite form but would be a guess here, so it will not be used.

| Stored value, after removing spaces, `-`, `.`, `(`, `)` | Call | WhatsApp |
|---|---|---|
| `+` and 8 to 15 digits, first digit not 0 | `tel:+…` | `phone=` digits without `+` |
| 7 to 15 digits, no `+` | Dialer with the digits exactly as stored | No button: "Country code missing" |
| Missing or blank | No button: "No phone number" | same |
| Anything else (letters, `*`, `#`, too short or long) | No button: "Phone number not valid" | same |

Blocking `*` and `#` also keeps dialer service codes out of the link.

## 6. Screen states

Today there is no loading, error, offline or 401 state: all of them look like sample contacts. **[code]**

| State | Proposed behaviour |
|---|---|
| Loading | Loader |
| No circles, or nobody else active | "No family members yet" and a "Go to Safe Circle" button |
| Member without a usable number | Listed, with the fixed text from section 5 and no button |
| Offline or timeout | Fixed connection text and Retry |
| Other error | Fixed text and Retry |
| Some circles failed | Show the members that loaded, plus "Some members could not be loaded" and Retry |
| 401 | `expireSession()`, then the router opens Login, as in Family and Location |
| 403 or 404 for one circle | Counts as a failed circle; the session stays |

`describeAuthError` can return the backend's own message for 4xx errors, and `familyProvider.listError` is built from it. These screens will therefore use their own fixed texts. If the *circle list* itself fails, `familyProvider` keeps only that text and not the error type, so one message must cover both offline and server errors. **[code]**

## 7. Tests

`family_contacts_screen_test.dart` has 7 tests. Six use the sample contacts, and the first one **asserts** that samples show by default. `home_screen_test.dart` opens both screens but does not check for samples. **[code]**

Missing: real members, all circles, merging, self and pending exclusion, no number, loading, error, retry, 401, number rules, the link that is opened, and samples in production.

Baseline on `main`: `flutter analyze` clean, 1578 tests passed, 22 skipped (opt-in live), 0 failed.

## 8. Proposal for Phase 2

1. **Data.** A new provider in `family_contact` takes the circles from `familyProvider` and calls the existing `FamilyRepository.fetchMembers`, at most 3 at a time. It stops on a 401 or a lost connection.
2. **Reuse.** Call and WhatsApp share one result, kept in memory for 2 minutes for the same user and circles, so going from one screen to the other costs no requests. It is also fetched again whenever the circle list reloads, which the app already does after the user changes or removes a member. Pull-to-refresh and Retry always fetch again. Nothing is saved to disk, and the result is dropped on logout or user change.
3. **Samples.** The two screens stop using sample data in **every** build. The sample list remains only for the simulated map and only when demo mode is on, so the map code and its tests stay unchanged. Tests prove that production never yields it.
4. **Rules.** Merging and number handling are pure functions in one file each.
5. **Launching.** `url_launcher` behind the existing `contactActionLauncherProvider`, so tests use a fake and open nothing.
6. **Failed launch.** A fixed message, for example "WhatsApp is not installed on this phone." The number is no longer copied automatically, because that puts it on the clipboard without being asked.
7. The confirmation sheet stays.

**Files:** `lib/features/family_contact/**`, its tests, `pubspec.yaml`, `pubspec.lock`, the Flutter-generated plugin registrant files, and docs. No change to the manifest, Family, Location, Home, SOS, auth or payments.

**Existing tests that must change:** in `family_contacts_screen_test.dart`, the sample-list test (reversed: samples must never show), the tests that use "Ayesha Khan" as data (they get fake real members), and the clipboard test (replaced by the fixed-message test).

### Decisions (owner, 2026-12-13)
1. `url_launcher` approved; no manifest change without asking.
2. The number is no longer copied; a fixed message is shown. WhatsApp uses `wa.me`, never with a guessed country code.
3. The subtitle "Son · Khan Family +2 more" is approved.
4. "Emergency Only" members are included for now.

## 9. Questions for the backend developer

1. Does `GET /families/{id}/members` always return `user.mobile` to every circle member, including View-only ones? Can it be null or hidden?
2. Is `mobile` always `+<country code><number>`, also for old accounts?
3. Do members' consent and privacy settings allow showing their number to the whole circle?
4. Does the endpoint return accepted members only? What are all possible `status` values?
5. From whose perspective is `relationship`? The inviter chooses it for an invitation, but the joining person chooses it for a Join Code.
6. Is `user.id` always present and the same person in every circle?
7. Can you add one endpoint that returns the members of all my circles?
8. Is there a rate limit on these GET requests?
9. Are `user.name` and `user.mobile` the member's own account values, or copied from the invitation? If a member changes their number, does this response change too?
10. Should members with the "Emergency Only" permission appear on the Call and WhatsApp screens? They do for now.

## 10. Risks

- `relationship` may be wrong from the viewer's side (question 5). Member Detail already shows it the same way.
- If **someone else** removes or renames a member, the old entry can stay for up to 2 minutes, or until a refresh.
- If the backend uses a status other than `active` for accepted members, they would be missing here (question 4).
- With 15 circles the first load takes about five rounds of requests.

## 11. Phase 2: what was built (2026-12-13)

The sections above are the audit as approved. Sections 1, 4, 6 and 7 describe the app **before** this change. Differences from the proposal:

- **WhatsApp uses `https://wa.me/<digits>`** (owner's decision), opened in `url_launcher`'s `externalNonBrowserApplication` mode.
  - Android 11+: a phone without WhatsApp reports failure, and the app shows its fixed message.
  - Android 10 and older ignore that mode, so the WhatsApp web page may open in the browser instead.
- **No manifest change.** `canLaunchUrl` is not used, so no `<queries>` entry is needed.
- `url_launcher` opens `tel:` with `ACTION_VIEW`, which, like `ACTION_DIAL`, only shows the number in the dialer. The app has no `CALL_PHONE` permission, so it cannot place a call. The confirmation button now says "Open Dialer" instead of "Call Now".
- The failure texts are "Couldn't open WhatsApp. Check that it is installed on this phone." and "Couldn't open the phone dialer on this phone." Android does not say *why* a link failed, so the text does not claim WhatsApp is missing.
- The partial-failure notice reads "Some family members could not be loaded."
- Sample people have no phone numbers any more: the simulated map needs only names.

| File in `lib/features/family_contact/` | Purpose |
|---|---|
| `domain/contact_phone.dart` | The only place phone numbers are interpreted |
| `domain/family_contact.dart` | One person, and merging across circles |
| `presentation/providers/family_contact_list_provider.dart` | Loading, 3 at a time, 2-minute reuse, 401 |
| `presentation/providers/contact_launcher.dart` | Opening the dialer and WhatsApp |
| `presentation/providers/family_contacts_provider.dart` | Sample names for the simulated map only |
| `presentation/screens/family_contacts_screen.dart` | Both screens |

**Results.** `flutter analyze`: no issues. `flutter test`: 1633 passed, 22 skipped, 0 failed (baseline 1578 / 22 / 0; this feature went from 7 to 62 tests). The 62 also pass with `dart_defines/production.json`. The debug APK builds, with no `CALL_PHONE` permission in the merged manifest. **Not yet run on a phone or against the live backend.**


## 12. Manual test plan

Use a real Android phone and two accounts, A (you) and B (a second person or phone). Pressing the call or send button is never needed.

1. **Setup.** A creates a circle and invites B as "Son". Before B accepts, open Call on A's phone: B must **not** be listed.
2. **Accept.** B accepts. On A's phone, pull to refresh: B appears with the same name and "Son" label as Group detail, the real number, and the circle name. A is not listed, and there is no sample contact or banner.
3. **From B's side.** B opens Call and sees A, not themselves. Note whether the relationship label makes sense from B's side.
4. **Call.** Tap Call, then Open Dialer. The dialer shows the number with country code and does **not** start a call.
5. **WhatsApp installed.** Tap WhatsApp, then Open WhatsApp. A chat with B opens and nothing is sent.
6. **WhatsApp missing.** Uninstall or disable WhatsApp (and WhatsApp Business) and repeat. Android 11+: the fixed message. Android 10 or older: the browser may open.
7. **Same person twice.** Invite B to a second circle with another relationship. B appears once, with "+1 more".
8. **Many circles.** Open Call on the account with 15 circles. Then go back and open WhatsApp within 2 minutes: it opens without loading.
9. **No number.** If the backend can provide a member without a number, they show "No phone number" and no button. The app cannot create such a member.
10. **Offline, nothing loaded.** Close the app, open it with internet, turn on airplane mode, then open Call: offline message and Retry. Turn the internet on and tap Retry: the list loads.
11. **Offline, list open.** With the list open, turn on airplane mode and pull to refresh: the list stays, with "may be out of date".
12. **Session expired.** Have the backend revoke A's token, then pull to refresh: Login opens.
13. **Account switch.** Log out of A and log in as B on the same phone: none of A's people appear.
14. **No members.** With an account that has no circle: "No family members yet", and the button opens the Safe Circle tab.
