# Footnotes

Open `HealthView.xcodeproj` and select the shared HealthView scheme to build Footnotes. The app targets iPhone on iOS 26 or later. Run the scheme on a simulator with the Debug launch argument `-synthetic` for a sample dashboard without Health access. The sample path skips the shared store and is excluded from device and Release builds.

To try the purchase journey, add the Debug launch argument `-purchase-poc` in the scheme. Today and the current week remain free; earlier periods and month and year views open a simulated unlock sheet. The unlock lasts until the app restarts, takes no payment and cannot be enabled in Release builds. Add `-synthetic` as well when using a simulator without Health data.

To install and launch the prototype on a connected, trusted iPhone, run `./scripts/install-prototype-testing.sh`. It uses real Health data and the existing signing settings, builds Debug and launches with `-purchase-poc`. Set `DEVICE` (device name or UDID) or `DEVICE_ECID` to select a phone if necessary, just as with `install-release-testing.sh`. This replaces the installed Footnotes app, not a separate copy. Launch arguments apply only to that launch; rerun the script after the app is terminated to re-enter the prototype. The original installer still defaults to Release and does not launch the app unless arguments are supplied.

For device installation, the app and Widgets extension need HealthKit and the same registered App Group. The project uses provisional identifiers under `com.philipcook.HealthView` and no signing team. If changing the group, update both Config/HealthView.entitlements and Shared/Store.swift.

## Shortcuts

Open Footnotes once to grant Health access. In Shortcuts, search for Footnotes and choose **Get Today’s Steps** for a whole number or **Get Today’s Distance** for a walking and running distance measurement. Distance uses the app’s unit and keeps full precision for calculations.

**Get Last Refresh Time** returns the date and time of today’s latest saved widget reading without refreshing it. Use Format Date in Shortcuts to show just the time.

These three actions can run while locked. Because HealthKit blocks live reads while locked, anyone able to run the shortcut can retrieve the latest saved widget reading for today, which may be out of date. If the reading is missing or the phone has restarted, unlock it and refresh Footnotes first.

Add **Refresh Activity** before the steps or distance actions to require a live refresh. Shortcuts asks you to unlock your iPhone if needed. The action reads both totals from Health, saves them together, requests a widget update and returns the saved refresh date and time. If either total is unavailable or the new reading cannot be saved, the action reports an error. It cannot force Apple Watch to sync or control when iOS redraws the widget.

## Data flow

- Shared/Health.swift requests one merged cumulative sum per metric per local day. Walking and running distance is read independently in metres. Display initially uses Health's preferred distance unit with a regional fallback. Tap the Distance card to switch between km and mi. The app and widgets share the saved choice.
- Shared/Activity.swift owns navigation and totals. The provisional average includes days with an available value for that metric, including zero and today so far. It excludes missing values and future days. Display rounds steps to the nearest integer and distance to two decimal places.
- Shared/Store.swift serialises writers across processes with a file lock. A protected, backup-excluded file holds one local day's latest accepted snapshot. Widgets retain a complete pair during a partial refresh. A scheduled midnight placeholder clears old figures even if the next query is delayed. System scheduling determines actual refresh timing.
- The daily screen and widgets show the successful refresh time, not the time of the last sample. A dash means unavailable. The app does not infer whether read access was denied from an empty query.
- The Hide Empty Hours setting hides daily rows with no steps or distance, including unavailable readings. It is off by default and applies only to the app.
- The sort menu orders detail rows chronologically by default or by descending step count. Missing step counts appear last; ties remain chronological.
- The Show Activity Summary setting controls on-device summaries, enabled by default. The app generates friendly observations from the selected period and, when available, the previous period using Apple's Foundation Models. A protected, backup-excluded local cache avoids regenerating unchanged summaries. Unsupported or unavailable models show a message instead. Summaries may contain errors; they are not medical advice.

## Verification before release

Run Product → Test in Xcode. The unit tests cover period selection, calendar edges, aggregation and snapshot policy. The UI suite uses synthetic readings. The query configuration test checks that HealthKit is asked to merge sources. It cannot establish how Fitness treats overlapping samples.

On a physical iPhone with a paired Watch, compare the following after sync with matching units, periods and refresh times. Record pass, fail or unavailable per surface and investigate differences without logging personal readings or saving personal screenshots.

1. Check the app against Fitness for today, a completed day with both devices recording, a single-source day and a day with missing data. Confirm the distance measure, preferred units and rounding.
2. Check totals and daily averages for full and partial weeks, months and years. Include a missing day and leap day. Compare equivalent Fitness views where available. Track any unobservable behaviour separately.
3. Test each Home Screen size and the rectangular Lock Screen widget separately. Check partial access, offline refresh, foreground updates, locked access, privacy redaction, midnight, time zone changes and opening Today from history.
4. Check VoiceOver order, larger text, Reduce Motion, regional dates and number formatting. Swipe rapidly across periods and confirm late results never replace the visible selection.

Physical validation and Fitness parity are pending. Resolve discrepancies before release.

## Workout Effort

Open Footnotes → Settings → Workout Effort and enable review to request
workout and effort read access. The list covers workouts that ended in the
last seven local calendar days, including today. Filter by Health source or
workout type. Swipe a session to dismiss it and use Dismissed Workouts to
restore it. Both actions apply only in Footnotes.

Recently Rated shows sessions whose workout-level effort Health made visible.
If you expected a workout or rating, check Health access and sync. To review
or add effort, find the original session by date and start time in Fitness →
Sessions, then return to Footnotes and refresh.

The **Review Unrated Workouts** Shortcut opens the same review list after
device authentication and prior opt-in. Targeted notifications and automated
missing-effort results depend on physical verification of Health read
visibility.

### Physical iPhone experiment

Install the signed Debug build and open Settings → Workout Effort Probe on
the iPhone. Compare one
known rated session and one known unrated Hevy session with Fitness before
using Save. For the write experiment, choose the actual score, confirm that
the session is unrated in Fitness, and save once. The Debug writer can
recover an interrupted link using its protected local journal.

After relaunch, reopen the session in the probe and look for “Saved sample
association verified.” Check the exact rating on the original Fitness session,
verify there is one workout, and check that the session appears in Training Load.
Record each result independently. Keep personal values and screenshots out of
test evidence.

On the paired iPhone, the user confirmed that unrated Hevy sessions matched
Fitness. Fitness showed the saved score on the original session, still showed
a single workout, and included the session in Training Load. The Debug probe
verified the exact saved sample association after relaunch. A rating created
outside Footnotes was unavailable for the read comparison.

The Debug probe also offers an opt-in reminder experiment. Confirm a known
rating created outside Footnotes from the session's details after checking it
in Fitness. Reminders start
with a baseline and use 15 minutes after detection by default. iOS can deliver
a pending alert before Footnotes observes a late sync. Device delivery and
Shortcut automation are pending.
