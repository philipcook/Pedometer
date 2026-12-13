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
and time in both the app and widgets regardless of reading age. Exclude goals, charts and
comparisons from the daily view.

## Historical views

Weekly, monthly and yearly views show prominent totals and smaller daily
averages. Weeks and months list individual days. Years list individual months.
Match Apple Fitness's average calculation once verified.

## Date navigation

Use a single screen with a Day, Week, Month and Year selector. Support swipes
and arrows. Preserve the selected date when switching periods and restore the
original day after shorter months or non-leap years. Provide a Today button
to return to the current day.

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
