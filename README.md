# Meniscus

A window-level ⌘Tab for macOS. Every window of every app, ordered by when you last used it, in a liquid glass panel.

## Install

1. Open `dist/Meniscus.dmg`, drag Meniscus to Applications, launch it.
2. Grant **Accessibility** when asked (required: catches ⌘Tab and raises the exact window).
3. Optionally grant **Screen Recording** for live window previews, then quit and relaunch.

A drop icon appears in the menu bar. The system switcher is disabled while Meniscus runs and restored when it quits.

## Keys

| Keys | Action |
|---|---|
| ⌘Tab / ⌘⇧Tab | Next / previous window |
| Release ⌘ | Switch to selected |
| Quick ⌘Tab tap | Jump to previous window, no panel |
| Arrows | Move selection |
| ⌘W / ⌘M / ⌘H / ⌘Q | Close window / minimize / hide app / quit app |
| esc | Cancel |
| Mouse | Hover to select, click to switch |

## Menu bar

Window previews, include apps without windows, launch at login, permissions.

## Build

```bash
./build.sh
```

Produces `build/Meniscus.app` (Apple silicon, ad-hoc signed) and `dist/Meniscus.dmg`. Each rebuild changes the ad-hoc signature, so macOS asks for Accessibility again: remove the old Meniscus entry in System Settings > Privacy & Security > Accessibility and re-add it.

`Meniscus --demo` shows the panel cycling on its own, for visual checks.
