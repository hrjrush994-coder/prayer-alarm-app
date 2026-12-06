# Prayer Alarm App — Build-Ready Spec (prepared 2026-12-06, 14:40 Africa/Cairo)

Yousef asked about this app idea on 2026-12-06 and is currently discussing its UI in the live WhatsApp chat. Do NOT start building until he approves the UI and says go.

## Agreed specs (from Yousef)
- Knows the five prayer times, refreshed from an external source ~once a day, cached offline so it works without internet.
- ONE tap sets several alarms before a prayer — e.g. Dhuhr at 12:00 → alarms at 11:55, 11:56, 11:57, 11:58, 11:59. Count and spacing configurable (5 / 10 / 15 min before, etc.).
- Each alarm works like Azkar's: a scheduled notification with a sound file, showing snooze (غفوة) and close (إغلاق) buttons on the lock screen.
- Same GitHub Actions → AltStore install path as the Mushaf app (free Apple ID cert, 7-day renewal via AltServer).
- Extremely smooth on 120Hz ProMotion, same as the Qiraat app requirement.

## UI as described to Yousef in chat (2026-12-06 12:37 UTC, awaiting his reply)
- Home: Hijri + Gregorian date and current time at top; big card with the next prayer (e.g. Asr 3:15) and countdown ("باقي ساعتين و10 دقايق"); below it the alarms set before it; then a list of the five prayers, each row with name, time, on/off toggle, and alarm count; big button at the bottom: "ظبط منبهات النهاردة" — one tap sets all prayers for today.
- Settings: number of alarms before prayer (1–10), gap between alarms, how many minutes before the prayer to start, alarm sound, snooze duration.
- When an alarm rings: lock-screen notification with prayer name and time remaining, snooze + close buttons.
- Colours: dark green and white, clear Arabic font, large readable numbers. Optional home-screen widget showing next prayer + countdown.

## iOS constraints (be honest about these)
- Third-party apps CANNOT create real alarms in the built-in Clock app; alarms are local notifications.
- iOS caps pending notifications at 64 per app, so only ~1–2 days ahead can be scheduled at once; the app re-schedules daily.

## Prayer-times source (verified 2026-12-06)
- Method: Egyptian General Authority of Survey (the standard for Egypt).
- Planned source: Aladhan API, method 5 (Egyptian General Authority of Survey), timingsByCity for Cairo, Egypt.
  - Direct API fetch from this run returned HTTP 403, so the endpoint was NOT verified live here — re-check at build time. Fallbacks using the same method: prayertime.info, azkar.me.
- Today's Cairo times (verified across several sources using this method, 2026-12-06, Africa/Cairo):
  Fajr 05:05, Sunrise 06:37, Dhuhr 11:46–11:47, Asr 14:36, Maghrib 16:55, Isha 18:17.
  Hijri date: 26 Jumada al-Thani 1448 AH (one source says 25 — confirm at build time).
- Note: sources disagree by 1 minute on Dhuhr/Maghrib/Isha (11:46 vs 11:47, 16:55 vs 16:56, 18:17 vs 18:18) — minute-level variance between calculators using the same method; the app should use one source consistently and let Yousef adjust by ±minutes if he wants.

## Open decisions for Yousef
1. Approve the UI as described, or change anything (colours, layout, widget)?
2. Say go to build v1.0 (same Flutter + GitHub Actions + AltStore path as the Mushaf app).
3. Later: the modded Telegram iOS client idea is still postponed behind this (agreed 2026-12-06).

## Status of the Qiraat app (context)
- v2.1.0+3 delivered 2026-12-06 ~12:18 UTC (14:18 local): GitHub Actions run 47647022003, commit 249f515, IPA 434 MB, all 8 features + widget, sent to laptop Telegram @joe1234566789 (message 16197). Yousef said at 12:34 UTC "تمام هثبته الوقتي" (installing now). Awaiting his confirmation that it installed and works — only then remove the `qiraat-progress-updates` cron (every 10 min).
- Note: the Mushaf tracking item still says "build failed 3 times" (last update 12:00:50 UTC) — stale; update it to delivered when confirming.
- The pending proactive update from 2026-12-06 10:42 ("which project next: prayer alarm or Telegram client?") is superseded by the live chat — Yousef is already discussing the alarm app.
