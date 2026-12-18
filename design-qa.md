# FocusRide · Early timer design study

This is an archived review of an earlier design. For the current app, see the [illustrated focus screen](README.md#take-the-long-way). The comparison files referenced here were local test outputs.

The reference (`Option4.png`) and native focus screen (`verified-04-active.png`) show a 25-minute drive on Pacific Coast Highway with 18:01 left and the task “Write the opening paragraph”. The test used an isolated journal with a seeded start time. The SwiftUI view drew the time, task, progress and controls.

Full comparison (`verified-Compare.png`) · Clock detail (`verified-Clock.png`) · Car detail (`verified-Car.png`) · First pass (`v1-Compare.png`)

The reference is on the left in each comparison. The source was 1536 × 1024 px, scaled to 960 × 640 for comparison. The app viewport was 960 × 640 pt with a 960 × 640 px AppKit capture at 1×. The paired image is 1920 × 640 px. Both detail views use the same crop and zoom on each side. Evidence is local to this build in `dist/Review`.

## What changed after inspection

- The first clock was too wide. Tabular DIN Alternate digits, centered separators and a slightly wider task label now match the reference proportions. The header sits higher and uses an upright wordmark.
- The charcoal background, off-white digits, silver task and orange car preserve the intended contrast. The native flag has a slight wave. The progress line has equal five-percent divisions.
- The [transparent coupe](Sources/RideCore/Resources/Coupe.png) is a separate 2206 × 713 px illustration made with ImageGen using the saved prompt (`CarPrompt.txt`). Both tires meet the line. The center is slightly farther right than in the still because the whole car fits between the first tick and the pole throughout the drive. The visual is driven by the existing clock, with no video or separate animation loop.
- The compact setup (`compact-01-duration.png`) layout keeps the car inside the window. Mode (`verified-02-mode.png`), ready (`verified-03-cockpit.png`), paused (`verified-05-paused.png`) and finish (`verified-06-finished.png`) were checked independently. The ready state waits for Start.

## Verification

| Check | Result |
| --- | --- |
| Native button sequence (`press.log`) | Continue, Get in, Back, Start, change from 25 to 45 minutes, pause, open the map (`press-04-map.png`), return to the same paused timer, resume, finish and Done passed. The quiet view had no mounted map. |
| Session checks (`verified.log`) | Focus, untimed Hyperfocus, paused time, saved drives and return to setup passed. The finish map ended at the saved car with matching distance, including early, exact, zero and overtime cases. The floating timer checks used simulated activation and key-window notifications. |
| Resizing | 770 × 550 (`compact-04-active.png`) and 1300 × 590 (`wide-04-active.png`) fit. The 24-hour timer (`compact-15-long-running.png`), overtime (`compact-16-overtime.png`) and untimed drive (`compact-17-untimed.png`) kept the controls visible. |
| Build | All 39 tests passed with `./scripts/test.sh`. The release built with `./scripts/build.sh`. The extracted local ZIP passed strict code signature verification and matched the built app. |

The native checks used test windows and temporary data. The session clock was advanced for long-duration cases. VoiceOver and a full real-time drive were outside this check. Real scenery during focus is deferred.

**Result** · Passed for this earlier build.
