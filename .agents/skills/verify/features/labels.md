# Labels and HUD

## Sub-features

- Configure active-space labels.
- Configure the heads-up display shown during a switch.
- Review label appearance and visibility settings.

## How to get to it (user POV)

Open DesktopRenamer Settings from the menu-bar app and select Labels. Use the menu-bar app's switching controls only when the change concerns a live label or HUD transition.

## Driving it with Computer Use

Read the Labels page and record the visible setting names and current values. For a behavior change, use a real user-facing Space switch only when it is safe on the current Mac, then capture both the initiating state and the resulting label or HUD. Do not invoke internal setters or simulate a WindowServer notification.

## Gotchas

A live label depends on a usable desktop Space and may be hidden by the user's current visibility preferences. Do not change preferences to force a screenshot. If a safe switch target is unavailable, report that journey as blocked by its precondition.
