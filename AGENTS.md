# HealthView

Build an iOS-only app and widgets for steps and distance recorded in Apple
Health. Use Apple Fitness as the reference for displayed totals. Read
[`MEMORY.md`](MEMORY.md) for product decisions and verification gaps before
changing data queries, date navigation or widgets. Before project work, check
`~/Repos/AGENTS.md` and `~/Repos/MEMORY.md` for general instructions.

## Development workflow

- Inspect the working-tree status and relevant diffs before editing. Preserve
  unrelated staged and unstaged changes.
- Read `README.md` for the current project structure and test workflow. Keep
  HealthView iOS-only; do not add other platform or companion targets unless
  requested.

## Data and presentation

- Use read-only HealthKit access for the required metrics. Check how Fitness
  combines overlapping iPhone and Apple Watch records before choosing an
  aggregation strategy. Avoid double-counting and deriving distance from steps.
- Keep HealthKit reads and aggregation off the main actor. Avoid blocking
  launch or UI updates, and ensure stale asynchronous results cannot replace
  the currently selected period.
- Share date boundaries, units and rounding rules across the app and widgets.
  Use calendar intervals for local days, weeks, months and years. Refresh the
  current period at rollover and after a time zone change.
- Keep unavailable data distinct from a measured zero. Preserve the measurement
  period and refresh time so a widget cannot present yesterday's total as today's.
- Keep personal health values out of logs, fixtures and committed screenshots.
  Use synthetic data for previews and automated tests.
- Preserve SwiftUI accessibility, including Dynamic Type, VoiceOver and Reduce
  Motion, and verify interface changes in light and dark appearances.

## Verification

- Check the active Xcode scheme, destination and target membership before
  testing. Start with relevant unit or UI tests; broaden coverage when shared
  app and widget behavior is affected.
- Development may continue using synthetic data and simulator testing while
  physical device verification is outstanding. Matching Apple Fitness on a
  physical iPhone is required before release.
- Test calendar boundaries, daylight saving changes, leap days, overlapping
  sources, missing data and stale widget updates. Check that the app opens on
  today and can browse earlier periods at every supported scale.
- Compare both metrics with Fitness on a physical iPhone for the same period,
  units and data freshness. Check the app and widgets separately. Record any
  discrepancies and distinguish live comparisons from fixture or simulator tests.

## Git commits

Commit often, once per coherent change, unless the user says otherwise.
Stage only task-related files or hunks, preserve other staged and unstaged work,
and review the exact staged diff. Use a concise imperative subject. Push only
when explicitly requested.

## Workout Effort experiment

- Workout review is an optional, app-only HealthKit reader. The approved
  write exception is a Debug-only experiment for a single explicitly
  confirmed manual effort score on an existing workout. Release must remain
  read-only until the physical Fitness verification gates in the plan pass.
