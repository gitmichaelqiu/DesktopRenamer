# Switching and Launcher

## Sub-features

- Configure how DesktopRenamer switches between Spaces.
- Open the Launcher and choose a desktop.
- Use keyboard shortcuts and window actions that target a Space.

## How to get to it (user POV)

Open DesktopRenamer Settings and select Switch or Launcher in the sidebar. For a change to the actual picker, open Launcher through the app's visible menu-bar command or its configured shortcut.

## Driving it with Computer Use

Read the selected settings page using a fresh accessibility tree. For a Launcher change, open the real Launcher through a visible app command or the shortcut shown in Settings, confirm the current Space rows and selection, then dismiss it without choosing a destination. If the requested change concerns a real switch, use a safe destination only after confirming it in the current UI.

## Gotchas

A switch changes the active macOS Space and may move the user's focus. Do not switch Spaces when the destination or return path is unclear. Do not use a remembered keyboard shortcut without reading the current Settings value.
