# Safety check-in ring and loud missed check-in alerts

Written 2026-12-27, branch `feature/safety-checkin-ring` in both repos. Automated tests only so far; **not yet tested on a phone and not deployed**. API details: `eyye24-Backend/Api Docs/SAFETY-REMINDER-APIs.txt`.

## What it does

T is the time the check-in is due.

| Time | Who | What |
|---|---|---|
| T | The member | "Safety check-in" (unchanged) |
| **T+50 min** | The member, on all their active devices | **Part A:** "Safety check-in needed" / "Open EYYE24 and check in now.", once |
| T+60 min | The other active members of their circles | **Part B:** the existing "Missed safety check-in" alert, on a loud channel |

- Pushes leave the server through two cron jobs (scheduler, then queue worker), so allow about 2 minutes on top of these times.
- With Part B on, each person gets **one** alert per miss, even if they share several circles with the member. With it off, they get one per circle, as before.
- Each person gets at most one loud missed check-in alert in 5 minutes. Others in that time arrive at normal volume.
- Quiet hours are 22:00 to 07:00, always in India time (`Asia/Kolkata`), wherever the user is. There is no ring then, and the circle gets the alert at normal volume. A user can allow loud alerts at night.
- Coordinates are **never** in the missed check-in push or inbox record, whatever the flags. Existing inbox records were not changed.

## Settings

Settings → Notifications → "Safety check-in alerts", stored on the server through `GET/PATCH /safety-reminder/alert-settings`. This does not use `EYYE24_NOTIFICATION_PREFERENCES_API`, which stays off. The app shows only the switches the server returns, so nothing appears until a feature is on for that user.

| Switch | Key | Default |
|---|---|---|
| Ring my phone when I miss a check-in | `safety_checkin_ring` | On |
| Alert me loudly when a circle member misses a check-in | `safety_missed_loud` | On |
| Allow loud alerts at night | `safety_alerts_at_night` | Off |

## Android channels

Android fixes a channel's sound, volume type, vibration and importance the first time the updated app is opened on a phone. **After release, changing any of them needs a new channel id** in `push_message.dart` and the backend's `FcmService.php`.

| | Check-in ring | Missed check-in alerts |
|---|---|---|
| Id | `eyye24_checkin_ring_v1` | `eyye24_missed_checkin_v1` |
| Importance | High (pops up on screen) | High (pops up on screen) |
| Sound | `content://settings/system/alarm_alert` (the phone's alarm sound) | Same |
| Volume used | **Alarm** | **Notification** |
| Vibration (ms, off/on) | 0, then 800 on / 400 off, 8 pulses | 0, then 600 on / 400 off, 3 pulses |
| Overrides Do Not Disturb | No | No |

### Check them on a phone

Open the updated app once, signed in. Then:

1. Android Settings → Apps → EYYE24 → Notifications. "General", "SOS alerts", "Check-in ring" and "Missed check-in alerts" are listed. The names of these menus differ between brands.
2. Open each of the two new ones. Expect: alerting (not silent), pop on screen on, vibration on, the phone's alarm sound, and "Override Do Not Disturb" off.
3. The volume type is not shown there. With USB debugging on, `adb shell dumpsys notification` lists each channel (read only). Look for the two ids and check `mImportance=4`, the sound address, the vibration numbers, and `USAGE_ALARM` for the ring or `USAGE_NOTIFICATION` for the missed alert.

If a value has to change before release, a phone that already has the channel keeps the old one until the app is uninstalled.

## Deploying

1. Release the app first. Phones get the channels when the updated app is opened.
2. Back up the production database.
3. Upload the changed backend files, in this order, so that the cron never runs new code without the files it needs:
   1. `config/safety.php`, `app/Services/SafetyAlertSettings.php`, `app/Http/Controllers/Api/SafetyAlertSettingsController.php`, `app/Models/SafetyReminder.php`, and the migration `2026_12_27_000001_add_ring_sent_at_to_safety_reminders_table.php`
   2. `app/Services/FcmService.php`, `app/Jobs/DeliverFcm.php`
   3. `app/Console/Commands/ProcessSafetyReminders.php`, `routes/api.php`
4. Run `php artisan migrate --force`. It adds one empty column, `safety_reminders.ring_sent_at`, and changes no data.
5. In the server's `.env`, set who is included **first** and the flags **last**, in this order:

```
SAFETY_ALERT_AUDIENCE=test
SAFETY_ALERT_TEST_USER_IDS=<test account id>
SAFETY_RING_ENABLED=true
SAFETY_MISSED_LOUD_ENABLED=true
```

6. Do the phone test below. Only check-ins missed by the test account ring or alert loudly.
7. **Very last step, only after the phone test has passed:** open the features to everyone.

```
SAFETY_ALERT_AUDIENCE=all
```

To start with Part A only, set `SAFETY_MISSED_LOUD_ENABLED=false` before this step, and turn it on later.

| `SAFETY_ALERT_AUDIENCE` | Who is included |
|---|---|
| `test` (**the default**), missing or misspelled | Only the ids in `SAFETY_ALERT_TEST_USER_IDS`. An empty list means **nobody** |
| `all` (exactly, in small letters) | **Everyone**, including real circles. The id list is then ignored |

The same rule decides who is rung, whose missed check-in is loud, and who sees the switches in the app. The normal missed check-in alert is sent to every circle in any case.

> **Never run `php artisan migrate:rollback` on production.** It can undo other migrations too, and rolling back `2026_12_21_000002` deletes check-ins. To turn a feature off, set its flag to `false`. The unused column does no harm.

## Phone test

**Rules**

- Only the **test account** misses check-ins, and only in the test circle **"delhi friends"**.
- Your own account **only receives**. Keep your own Safety Reminder **off**: a miss by you would alert your real circles.
- Change only the test account's row in `safety_reminders`. Never change another row or table.

### Before you start

1. The updated app is open and signed in on two phones: phone T (test account) and phone M (your account).
2. Find the test account's id in phpMyAdmin → `users`. It is `TEST_ID` below. Check it by name and mobile number.
3. Check the circles. These two only read data:

```sql
-- Must return exactly one row: "delhi friends".
SELECT g.id, g.name FROM family_members m JOIN family_groups g ON g.id = m.family_group_id
WHERE m.user_id = TEST_ID AND m.status = 'active' AND g.deleted_at IS NULL;

-- Put the id from above in CIRCLE_ID. Must return exactly two rows: the test account and yours.
SELECT u.id, u.name FROM family_members m JOIN users u ON u.id = m.user_id
WHERE m.family_group_id = CIRCLE_ID AND m.status = 'active';
```

**Stop if either result is different.**

4. Set the `.env` values of deploy step 5, with the test account's id. `SAFETY_ALERT_AUDIENCE` must be `test`.
5. On phone T, note the current Safety Reminder settings so you can restore them. Then turn it on with **6 hours**.
6. Test between 07:00 and 21:30 India time.

### Simulating T+50 and T+60

Do this for every run:

1. On phone T, tap **I'm Safe**. This starts a new 6-hour cycle.
2. **Within a minute**, look at the row in phpMyAdmin → SQL:

```sql
SELECT * FROM safety_reminders WHERE user_id = TEST_ID;
```

3. Then run this once. It moves only this row back by 6 hours 49 minutes, so the check-in was due 49 minutes ago:

```sql
UPDATE safety_reminders
SET next_due_at = next_due_at - INTERVAL 409 MINUTE,
    last_reminded_at = next_due_at,
    ring_sent_at = NULL,
    missed_alert_sent_at = NULL
WHERE user_id = TEST_ID
  AND enabled = 1
  AND interval_hours = 6
  AND next_due_at > last_check_in_at + INTERVAL 5 HOUR
LIMIT 1;
```

phpMyAdmin must say **1 row affected**. If it says 0, nothing changed: check the id, that the reminder is on with 6 hours, and that you tapped I'm Safe first. Running it twice by accident also changes nothing.

4. **T+50:** phone T rings 1 to 3 minutes later. Phone M gets nothing.
5. **T+60:** wait, without changing the database again. About 10 minutes after the ring, phone M gets one loud alert.

It uses no clock times on purpose: the database and phpMyAdmin may use different time zones. The first "Safety check-in" notification is skipped in these runs.

### Runs

| # | Do | Expect |
|---|---|---|
| 1 | Simulate and ignore the ring | Ring on T only, once. Then one loud "Missed safety check-in" on M, once |
| 2 | Tap the ring on T, then I'm Safe | Opens Safety Reminder, the ring disappears, M gets nothing |
| 3 | Tap the alert on M | Opens "delhi friends" with the test account pointed out |
| 4 | Repeat run 1 with both apps open, in the background, swiped away, and with the phones locked | Same each time |
| 5 | Repeat with both phones on vibrate, silent, then Do Not Disturb | Note what happens. Expected: T still rings at alarm volume (in Do Not Disturb only if alarms are allowed); M stays silent |
| 6 | Turn off "Ring my phone…" on T | No ring; M is still alerted |
| 7 | Turn off "Alert me loudly…" on M | M gets the alert with its normal notification sound |
| 8 | After 22:00: one run with "Allow loud alerts at night" off, one with it on, on both phones | Off: no ring, normal alert. On: ring and loud alert |
| 9 | Deny notification permission for EYYE24 on T | No ring on T; M is still alerted |
| 10 | Sign the test account in on a second phone | Both of its phones ring. After I'm Safe, the ring clears on that phone only |
| 11 | Send a test SOS in "delhi friends" and resolve it | Same SOS sound as before |

Leave at least 5 minutes between alerts on M, or the second one arrives at normal volume. Also note how long the alarm sound lasts on each phone: it depends on the phone's alarm tone, and some tones may repeat until the notification is opened or dismissed.

### Afterwards

1. On phone T, tap **I'm Safe**. This sets correct times in the row again, so nothing needs to be typed back into the database.
2. Set the Safety Reminder and the switches on both phones back to what you noted.
3. Run the `SELECT` again: `next_due_at` is in the future, or empty if you turned the reminder off.
4. Leave the notification and check-in records in place. Do not delete rows.
5. If you are not releasing yet, keep `SAFETY_ALERT_AUDIENCE=test` and set both flags in `.env` to `false`.

## Limits

- No ring if the phone is off, offline, or the app was force-stopped. Battery restrictions on some brands can delay it.
- Nothing is shown when notification permission is denied (Android 13+) or the channel is turned off.
- If the phone's alarm sound is set to "None", it only vibrates.
- Phones that have not opened the updated app get both alerts on "General", at normal volume.
- Android 7 has no channels: background alerts use the normal notification sound.
- iOS is not supported.
- The text still says "Last known location attached." when the location is shared with that circle. The location itself is seen in the app, not in the notification.

Later: a full-screen alert with a Stop button, together with Lost Phone "Ring Phone". That needs changes in `android/`.
