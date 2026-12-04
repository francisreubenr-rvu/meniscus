# Meniscus 1.2 roadmap (branch `feature/insights-and-demo`)

`main` stays the stable 1.1 release. Everything below lands in this branch's PR.

## Status

| # | Item | Status |
|---|---|---|
| 0 | Roast-loop bug fixes (see ROAST.md) | done, in this branch |
| 1 | App insights in the panel (CPU, memory, GPU, uptime, idle time) | done, unverified on 20+ real windows |
| 2 | Overflow tiers for 20+ apps | done (list tier, group by app), unverified on 20+ real windows |
| 3 | Idle app management (detect, suggest, act) | in progress (A: notify-only) |
| 4 | Sleep / wake an app (freeze in place) | in progress (B: ship it) |
| 5 | Website "Try it" demo | done (C: Option+Tab plus on-screen keys), verified in Chromium dark and light, desktop and 390px |
| 6 | Crash watchdog that restores system ⌘Tab | in progress |
| 7 | Build 1.2.0 DMG, verify, push | pending |

Decisions (user, 2026-12-04): A notify-only, never auto-quit. B ship sleep with the stated trade-offs. C Option+Tab inside the stage plus on-screen keycaps.

## 1. Insights: filling the empty space

The caption row becomes a quiet stats strip. Real numbers only, sampled while the panel is open.

| Metric | Scope | Source | Feasible |
|---|---|---|---|
| CPU % | system and per app | `host_processor_info` deltas; per app `proc_pid_rusage` summed over the app's process tree (Chrome helpers counted with Chrome) | yes |
| Memory | per app, plus system pressure | `proc_pid_rusage` phys_footprint; `DISPATCH_SOURCE_TYPE_MEMORYPRESSURE` | yes |
| GPU % | system only | IOKit `IOAccelerator` › PerformanceStatistics › Device Utilization | yes |
| GPU % | per app | no public API (Activity Monitor uses private ones) | no, not shown |
| Uptime | per app | `NSRunningApplication.launchDate` | yes |
| Idle time | per app | last activation, already tracked for ordering | yes |
| Thermal state | system | `ProcessInfo.thermalState` | yes |

Layout: selected app on the left (`SAFARI · 3 WINDOWS · 412 MB · 2% CPU · UP 3H · IDLE 40M`), hairline, system on the right (`CPU 18% · GPU 6% · MEM NORMAL`). Tiles get a thin usage bar under the icon only when an app is above a threshold, so the panel stays calm.

## 2. Overflow: 20+ apps

| Count that fits | Tier | Tile |
|---|---|---|
| fits at 212 x 150 | Previews | thumbnail + badge icon |
| fits at 104 / 84 / 64 | Icons | icon only (done in this branch) |
| still does not fit | List | multi-column rows: icon, title, app, memory, CPU; selection scrolls into view |

Plus an optional "Group by app" toggle: one tile per app with a window-count badge; Tab cycles apps, the backtick key cycles that app's windows.

## 3. Idle app management

- Idle means: not frontmost for longer than a threshold (default 2 h, per-app overrides) and CPU below 1% over that time. Audio playing, downloads and apps on an allow-list never count.
- Idle apps get a dimmed tile and an `IDLE 2H` tag in the panel, and a one-key action: `⌘S` sleep, `⌘Q` quit.
- Optional automation, off by default: after the threshold, either notify ("Figma idle 3 h · Sleep · Quit · Keep"), or act automatically.
- Quit is always a normal quit (`terminate`), so apps still ask to save. Never force-quit.

**Decision A:** automatic action, or notify-only?

## 4. Sleep and wake

- Sleep sends `SIGSTOP` to the app and its helper processes: zero CPU and zero wakeups, memory stays and macOS compresses or swaps it over time. Wake sends `SIGCONT`; the app continues exactly where it was, open documents intact.
- Real hibernation to disk for arbitrary apps is not possible on macOS; freeze plus memory compression is the closest equivalent.
- Trade-offs to accept: a sleeping app's windows beachball if clicked (Meniscus wakes it first when you switch to it); network connections and calls drop; audio stops. Apple system apps and the frontmost app are never frozen.
- In the panel: sleeping tiles show a frost overlay and `ASLEEP`; selecting one wakes it automatically.

**Decision B:** ship sleep with these trade-offs, or hide/quit only?

## 5. Website "Try it" demo

Browsers never receive ⌘Tab (macOS takes it first), so the demo uses keys a page can catch:

- A square stage on the site: a miniature desktop (menu bar, wallpaper, a few app windows, a dock).
- Click the stage to enter: page scroll locks, a hint appears. Hold **⌥ Option** (or Ctrl) and tap **Tab** inside the stage to drive a real web version of the panel: same fluted glass, liquid rim, iridescent edge, ordering, and release-to-switch. Esc or clicking outside exits.
- Touch and mouse: on-screen **⌘** and **Tab** keycaps (press and hold ⌘, tap Tab), so it works on phones too.
- Windows in the demo are illustrative and labelled as a demo; this is the one place the site shows non-real content.

**Decision C:** ⌥Tab plus on-screen keys as above, or click-only?

## 6. Crash watchdog

A tiny helper launched alongside Meniscus re-enables the system ⌘Tab if the main process dies without cleanup. Closes the last item in ROAST.md.
