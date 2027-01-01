---
name: verify
description: "Drive the DesktopRenamer macOS menubar app through its Settings and menu-bar UI with Computer Use to verify user-facing changes."
---

# DesktopRenamer verification

Use this skill for changes that affect a person using DesktopRenamer. It verifies the native macOS app, not only its source or command-line tests.

## Launch

Build the app and its widget from the repository root:

    REPO_ROOT="$(git rev-parse --show-toplevel)"
    APP_PATH="$REPO_ROOT/.derivedData/Build/Products/Debug/DesktopRenamer.app"
    xcodebuild -project "$REPO_ROOT/DesktopRenamer.xcodeproj" -scheme DesktopRenamer -configuration Debug -derivedDataPath "$REPO_ROOT/.derivedData" build

Open that exact bundle with Computer Use. Reuse it if it is already running. Do not launch a second DesktopRenamer instance when another copy with the same bundle identifier is already running, because app preferences and macOS Space state are shared.

The app is ready when Computer Use can read its Settings window and sidebar, or when the app's menu-bar item is visible and can open Settings. A process existing by itself is not a ready state.

## Doctor

Before driving, check the local bundle identity and build:

    /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_PATH/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_PATH/Contents/Info.plist"
    codesign --verify --deep --strict "$APP_PATH"

The bundle identifier must be dev.mqiu.DesktopRenamer. Record the displayed version and build number with the evidence. Before using Computer Use to open APP_PATH, check the app inventory. If another DesktopRenamer copy is already running and the exact bundle cannot be distinguished, stop and report the conflict rather than launch a second instance.

## Drive

Use Computer Use for native UI interactions. Start with a fresh accessibility tree and find the sidebar row by its visible name. Try the accessibility click first. If it does not change the selected row, use Up or Down from the selected row, then fetch a fresh tree and confirm the intended row. Accessibility indices change after every UI update. Never rely on an index from an older tree.

For the Spaces journey, open Settings, select the Spaces row, and confirm that the active display section and desktop rows are present. Read the names and current display-order selection. Do not rename a desktop, reorder it, or change a toggle during verification.

The feature map in features/ lists the main settings journeys and their observable outcomes. Pick the page most relevant to the change. If a journey requires a missing display, Space, permission, or running window, report the precondition as unavailable and do not fabricate it.

## Evidence

For a real proof, record both the action and its resulting state. Capture a screenshot before leaving the initial Settings page and another after reaching the target feature. Keep the Computer Use accessibility text in the run notes so the visible labels and values can be checked alongside the screenshots. Verify any side effect separately. Do not treat a final screenshot alone as proof.

Create a unique evidence directory under /tmp/DesktopRenamerVerification for each run. Use the macOS screenshot utility after each Computer Use action has reached the intended UI state:

    mkdir -p /tmp/DesktopRenamerVerification
    RUN_DIR="/tmp/DesktopRenamerVerification/$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$RUN_DIR"
    screencapture -x "$RUN_DIR/01-before-general.png"
    screencapture -x "$RUN_DIR/02-spaces.png"
    sips -g pixelWidth -g pixelHeight "$RUN_DIR/01-before-general.png" "$RUN_DIR/02-spaces.png"

Write a short run.txt in RUN_DIR with the repository revision, app version and build, the user path exercised, the observed result, and any unavailable preconditions. If the sandbox blocks screencapture, request permission escalation for those local capture commands. Do not change macOS privacy settings. Evidence stays in /tmp/DesktopRenamerVerification after cleanup and must not be committed.

## Cleanup

Restore the initial Settings page if the app was already open. Do not close or quit a process that existed before the run. If this run launched the local app and no other copy was running, quit only that app through Computer Use after all evidence has been captured. Do not kill processes by name. Remove temporary scratch files created by the run, but preserve RUN_DIR and its evidence.

## Helpers

This skill uses the repository's xcodebuild scheme and the built-in macOS screenshot utility. It ships no UI automation helper. Drive the app with Computer Use and record the observed accessibility state in the run notes.
