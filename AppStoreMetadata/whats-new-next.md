# What's New — next update (after 1.0)

A running draft of the App Store "What's New" text for the first update after
1.0 (build 46). Add a line whenever a user-visible change lands, and keep the
"Changes since 1.0" log below in step so nothing is reconstructed from memory at
release time. App Store limit: 4,000 characters. Translate into the 1.0 locales
(see `version/1.0/`) when the release is final.

## Draft (en-US)

- Home now glows in your creature's own colour, and the app's accent colour
  matches your creature. Prefer a fixed colour? Pick one in Settings → Appearance.
- The 12 newest creature families animate smoothly instead of stuttering.
- Switching tabs and opening Settings are noticeably faster.
- The "Let's evolve today." line under your creature's name is gone, giving Home
  more room.

## Changes since 1.0

Each entry: what users notice, then where it lives. Base: `de10979` (build 46).

| Commit | User-facing change | Details |
|---|---|---|
| `799cb14` | Home background in the creature's colour; creature colour is the default accent | `HomeBackdrops.swift`, `NanoTheme.swift`, `AppRootView.swift` |
| `799cb14` | "Let's evolve today." removed from Home | `LabView.swift` |
| `799cb14` | New-roster creature animations play smoothly (24 fps, no freezes) | Idle loops moved to R2 `expanded-roster-v1/idle-v2/`; see `Design Assets/Expanded Roster/R2 Delivery/idle-v2/README.md` |
| `799cb14` | Faster tab switching (tab return 55–89 ms → 17–23 ms) and Settings (stutter 435 → 61 ms) | `AppRootView.swift`, `AppStore.swift`, `NanoTheme.swift` |

Not user-facing (leave out of What's New): playback benchmark mode and device
thermal logging in `PerfBenchmark.swift` / `Scripts/perf_benchmark.sh`.

## Pending user feedback

Add items here as 1.0 feedback arrives and is addressed.
