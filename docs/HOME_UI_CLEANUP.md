# Home UI cleanup (2026-12-20)

Branch: `feature/home-ui-cleanup`. Only the Home screen's UI changed.

## Removed from Home

| Item | What it was | Still reachable from |
|---|---|---|
| **Special Ring** Quick Action tile | Opened `/special-ring` | The route, screen, API and notification handling are unchanged. Home no longer links to it. |
| **Security & Subscription** card ("Add guardian numbers and choose your plan.") | Admin-only card that opened Uninstall Protection, then Choose Plan | Profile > Subscription (Choose Plan for admins, Plan Status for members). Settings > Privacy & Security > Uninstall Protection. |

## New Quick Actions layout

```
┌─────────────────────────────────────┐
│ [icon]  Lost Phone                 > │   full width, row layout
│         Track your phone             │
└─────────────────────────────────────┘
┌────────────────┐ ┌────────────────┐
│ [icon]         │ │ [icon]         │
│ Call           │ │ WhatsApp       │   two equal tiles, same height
│ Contact family │ │ Message family │
└────────────────┘ └────────────────┘
┌─────────────────────────────────────┐
│ Screen Time (unchanged)              │
└─────────────────────────────────────┘
```

- Lost Phone keeps its "prominent" style (larger icon and title), laid out as a row so the full-width tile has no empty space.
  - **Height:** at least 112 px (`QuickActionTile.wideMinHeight`), the height of a Call or WhatsApp tile: 16 px padding top and bottom and at least 80 px of content.
  - **Icon:** the larger 56 px icon circle, vertically centered.
  - **Large text:** this is a minimum height, not a fixed one, so the tile grows instead of clipping.
- Call and WhatsApp keep their earlier style.
- All text is limited to one line with an ellipsis, so large text doesn't overflow.
- Spacing is unchanged: 12 between tiles, and 32 between sections. The Security & Subscription card and its 16 spacer are gone, so the Safety Reminder card is followed directly by the usual 32 before Stay Prepared.

## Kept as is

- **Code outside Home:** the whole subscription, plan, payment and Razorpay code, plan status, the plan prompt, route guards and the admin-only plan rules.
- **Routes:** all route definitions.
- **Other screens:** the Profile screen (including Subscription), and the Uninstall Protection and guardian numbers screens.
- **Special Ring:** its code, route, API and notification handling.
- **Other features:** SOS, notifications and every other screen.
- **The card's widget:** `SecuritySubscriptionEntryCard`, in the subscription feature, is no longer used by Home. It was left in place because it is subscription code and is still used by `subscription_flow_test.dart`.

## Files

- `lib/features/home/presentation/screens/home_screen.dart`: removed the tile and the card, and the two imports they needed. Added the new layout.
- `lib/features/home/presentation/widgets/quick_action_tile.dart`: the prominent tile now uses a row layout. The doc comment is updated.
- `test/features/home/home_screen_test.dart`:
  - Removed the Special Ring expectations.
  - New "Home UI cleanup" group: no Special Ring and no Security & Subscription card, also for an admin; the layout geometry; and every action still opening its screen at 320×560 with 2× text and at 360×640 with 1.5× text.
- `test/features/subscription/plan_admin_only_test.dart`: "Home card: admins only" became "Home has no Security & Subscription card, for anyone". The next test in that file, "Profile 'Subscription' stays visible…", still passes unchanged.

## Known issue (already there, not changed)

The hero banner's text row (`home_hero_banner.dart`) overflows by about 108 px at 320 px width with 2× text. This already happened before this change, and the banner is outside this task's scope. The 2× test accepts only that one known error, and any other layout error fails it.
