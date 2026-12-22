# HealthView project memory

## 13 December 2026 — Initial brief

- The requested product is an iOS-only app with widgets. Show step count and
  step distance recorded in Apple Health. Both displayed values must match
  Apple Fitness.
- Open on the current day. Allow browsing previous days, weeks, months and
  years.
- The workspace was empty at initialisation. No Xcode project, build scheme,
  deployment target or test workflow had been established.

## Product design

Prioritise checking today's activity at a glance. Display large, legible step
and distance totals. Show Refresh Time defaults to on and controls the clock
and time in both the app and widgets regardless of reading age. Exclude goals
and charts from the daily view.

The app and widgets require iOS 26 or later. The app places an on-device AI
summary between the metric cards and the detail list. Summaries should offer
friendly, grounded comparisons without discussing missing data or incomplete
periods. Day and week summaries use weekdays or period descriptions, not full
dates, and discuss steps and distance without separating walking from running.
Summary text uses a serif font in a light grey rounded card. Users can turn
summaries off; cached summaries are stored locally with file protection.
Foundation Models requires a compatible device and an available
model; show an unavailable state otherwise. Generated summaries are not
guaranteed to be accurate.

## Historical views

Weekly, monthly and yearly views show prominent totals and smaller daily
averages. Weeks and months list individual days. Years list individual months.
Match Apple Fitness's average calculation once verified.

## Date navigation

Use a single screen with a Day, Week, Month and Year selector. Support swipes
and arrows. Preserve the selected date when switching periods and restore the
original day after shorter months or non-leap years. The Today toolbar button
has been removed; widget links still open today.

## Widgets

Support small and medium Home Screen widgets and a rectangular Lock Screen
widget. Each displays both measurements for today only. Tapping any widget
opens today's view. Follow iPhone privacy settings.

Refresh widgets independently and through the app. Until today's first
complete pair is available, show whichever measurement exists. Once a
complete pair is available, retain both readings and their original timestamp
during incomplete refreshes. Never combine readings from different refreshes.

## Fitness comparison

Confirm which Health distance measure corresponds to the Fitness display.
Walking + Running Distance is a candidate. The handling of multiple sources,
rounding and the calculation of daily averages still need
verification against Fitness. No live comparison has been performed.

## Workout Effort

- Approved a Debug-only HealthKit write experiment on 22 December 2026.
  The user chooses the existing workout and confirms their own score.
  Release remains read-only pending verification on a physical iPhone.

- On the connected iPhone, the user confirmed that the unrated Hevy sessions
  matched Fitness, the experiment's score appeared on the original session,
  the workout remained a single session, and Fitness showed it in Training Load.
  The Debug probe verified the exact saved sample association after relaunch.
  An independently rated session was unavailable for the read comparison.
- Release uses the manual review path until read coverage is established.
  Debug can verify the exact saved association and try opt-in reminders after
  the user confirms a known rated session. Device notification timing,
  delivery while locked, and Shortcut automation are still unverified.

- Workout Effort has moved into the standalone Effort app at
  `/Users/philip/Repos/Effort`. Direct future feature development there.
  Retain the Footnotes implementation as a reference unless explicitly
  requested otherwise.
