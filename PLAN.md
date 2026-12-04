# Meniscus build checkpoint (2026-12-04)

| Deliverable | Status | Note |
|---|---|---|
| Window-level ⌘Tab, true most-recently-used order | done | AX focus observers per app, stacking-order seed |
| Windows on other desktops and full-screen Spaces | done | AX remote-token discovery, indexed in background |
| Focus a window on another Space | done | SLPSSetFrontProcessWithOptions + AXRaise |
| Native switcher suppressed, restored on quit/kill | done | CGSSetSymbolicHotKeyEnabled via dlsym |
| Ice frost panel: deep blur, grain, rippling rim, no blue tint | done, visually verified | NSVisualEffectView + Liquid Glass on macOS 26+ |
| Live previews | done | ScreenCaptureKit, needs Screen Recording |
| Close / minimize / hide / quit from switcher | done | |
| Menu bar settings, launch at login, onboarding | done | |
| arm64 .app + DMG | done | dist/Meniscus.dmg |
| Live ⌘Tab path and cross-Space switching end-to-end | not verified | needs user-granted Accessibility for the installed app |
