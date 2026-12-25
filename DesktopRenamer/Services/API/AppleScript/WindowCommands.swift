import Foundation
import AppKit

private final class WindowMoveResult {
    var moved = false
}

class MoveWindowNextCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DiagnosticEventLog.shared.record(subsystem: "AppleScript", level: "info", "Command performed: MoveWindowNextCommand")
        guard isAPIEnabled() else { return nil }
        guard runOnMain({ AppDelegate.shared.spaceManager != nil }) else {
            _ = failAppUnavailable()
            return nil
        }
        DispatchQueue.main.async {
            if let manager = AppDelegate.shared.spaceManager {
                manager.moveActiveWindowToNextSpace()
            }
        }
        return nil
    }
}

class MoveWindowPreviousCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DiagnosticEventLog.shared.record(subsystem: "AppleScript", level: "info", "Command performed: MoveWindowPreviousCommand")
        guard isAPIEnabled() else { return nil }
        guard runOnMain({ AppDelegate.shared.spaceManager != nil }) else {
            _ = failAppUnavailable()
            return nil
        }
        DispatchQueue.main.async {
            if let manager = AppDelegate.shared.spaceManager {
                manager.moveActiveWindowToPreviousSpace()
            }
        }
        return nil
    }
}

class MoveWindowToSpaceCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        guard isAPIEnabled() else { return nil }
        guard let spaceID = requiredDirectString(parameter: "space ID") else { return nil }
        guard let manager = runOnMain({ AppDelegate.shared.spaceManager }) else {
            _ = failAppUnavailable()
            return nil
        }
        guard runOnMain({ manager.spaceNameDict.contains(where: { $0.id == spaceID }) }) else {
            _ = failInvalidArgument("Invalid space ID.")
            return nil
        }
        DiagnosticEventLog.shared.record(subsystem: "AppleScript", level: "info", "Command performed: MoveWindowToSpaceCommand (spaceID: \(spaceID))")
        
        DispatchQueue.main.async {
            manager.moveActiveWindowToSpace(id: spaceID)
        }
        return nil
    }
}

class ReloadSpaceLabelsCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DiagnosticEventLog.shared.record(subsystem: "AppleScript", level: "info", "Command performed: ReloadSpaceLabelsCommand")
        guard isAPIEnabled() else { return false }
        return runOnMain {
            guard let manager = AppDelegate.shared.statusBarController?.labelManager else {
                _ = failAppUnavailable()
                return nil
            }
            manager.reloadAllWindows()
            return true
        }
    }
}

class GetWindowsCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DiagnosticEventLog.shared.record(subsystem: "AppleScript", level: "info", "Command performed: GetWindowsCommand")
        guard isAPIEnabled(access: .read) else { return scriptErrorString ?? "API Disabled" }
        
        // Fetch necessary space data on the main thread.
        let data: ([DesktopSpace], [String: String])? = runOnMain {
            guard let manager = AppDelegate.shared.spaceManager else { return nil }
            let spaces = manager.spaceNameDict
            var names: [String: String] = [:]
            for s in spaces {
                names[s.id] = manager.getSpaceName(s.id)
            }
            return (spaces, names)
        }
        
        guard let (spaces, names) = data else {
            _ = failAppUnavailable()
            return nil
        }
        
        // Perform heavy window enumeration on the background thread (NSScriptCommand defaults to background).
        return SpaceHelper.getWindowsForAllSpaces(spaces: spaces, spaceNames: names)
    }
}

class FocusWindowCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        guard isAPIEnabled() else { return nil }
        guard let windowIDStr = requiredPositiveIntegerString(directParameter, parameter: "window ID"),
              let windowID = Int(windowIDStr),
              let pidStr = requiredProcessIDString(evaluatedArguments?["ownerPID"], parameter: "owner PID"),
              let pid = Int32(pidStr)
        else { return nil }
        DiagnosticEventLog.shared.record(subsystem: "AppleScript", level: "info", "Command performed: FocusWindowCommand (windowID: \(windowIDStr), pid: \(pidStr))")

        DispatchQueue.main.async {
            SpaceHelper.focusWindow(id: windowID, pid: pid)
        }
        return nil
    }
}

class MoveSpecificWindowToSpaceCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        guard isAPIEnabled() else { return nil }
        guard let windowIDStr = requiredPositiveIntegerString(directParameter, parameter: "window ID"),
              let windowID = Int(windowIDStr),
              let fromSpaceStr = requiredArgumentString("fromSpace"),
              let targetSpaceStr = requiredArgumentString("targetSpace")
        else { return nil }
        let arguments = evaluatedArguments ?? [:]
        DiagnosticEventLog.shared.record(subsystem: "AppleScript", level: "info", "Command performed: MoveSpecificWindowToSpaceCommand (windowID: \(windowIDStr), fromSpace: \(fromSpaceStr), targetSpace: \(targetSpaceStr))")

        let pid: Int32
        if let pidValue = arguments["ownerPID"] {
            guard let pidStr = requiredProcessIDString(pidValue, parameter: "owner PID"),
                  let resolvedPID = Int32(pidStr) else { return nil }
            pid = resolvedPID
        } else if let windowInfo = SpaceHelper.getWindowInfo(id: windowID) {
            // Older clients may omit ownerPID, but the window record still
            // gives us enough information to use the same presentation-aware
            // transaction as native launcher and current Raycast clients.
            pid = windowInfo.pid
        } else {
            failInvalidArgument("Could not resolve the window's process ID.")
            return nil
        }

        let result = WindowMoveResult()
        let completion = DispatchSemaphore(value: 0)
        Task { @MainActor in
            defer { completion.signal() }
            result.moved = await WindowActionCoordinator.moveWindow(
                windowID: windowID,
                pid: pid,
                fromSpaceID: fromSpaceStr,
                targetSpaceID: targetSpaceStr
            )
        }

        guard waitForCompletion(completion, timeout: 15) else {
            failAppUnavailable("Timed out while moving the window.")
            return nil
        }
        guard result.moved else {
            failInvalidArgument("Window move failed.")
            return nil
        }
        return true
    }

    private func waitForCompletion(_ completion: DispatchSemaphore, timeout: TimeInterval) -> Bool {
        guard Thread.isMainThread else {
            return completion.wait(timeout: .now() + timeout) == .success
        }

        let deadline = Date(timeIntervalSinceNow: timeout)
        while completion.wait(timeout: .now()) == .timedOut {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { return false }
            RunLoop.current.run(
                mode: .default,
                before: Date(timeIntervalSinceNow: min(0.01, remaining))
            )
        }
        return true
    }
}

class GetCurrentSpaceIDCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DiagnosticEventLog.shared.record(subsystem: "AppleScript", level: "info", "Command performed: GetCurrentSpaceIDCommand")
        guard isAPIEnabled(access: .read) else { return scriptErrorString ?? "API Disabled" }
        return runOnMain {
            let ids = SpaceHelper.getCurrentSpaceIDs()
            return ids.joined(separator: ",")
        }
    }
}

class ExecuteWindowActionCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        guard isAPIEnabled() else { return nil }
        guard let windowIDStr = requiredPositiveIntegerString(directParameter, parameter: "window ID"),
              let windowID = Int(windowIDStr),
              let pidStr = requiredProcessIDString(evaluatedArguments?["ownerPID"], parameter: "owner PID"),
              let pid = Int32(pidStr),
              let actionName = requiredArgumentString("actionName")
        else { return nil }
        guard DesktopRenamerAPIContract.windowActionNames.contains(actionName) else {
            _ = failInvalidArgument("Unsupported window action: \(actionName)")
            return nil
        }
        if let action = SpaceAPISensitiveAction.action(
            method: "executeWindowAction", arguments: ["action": actionName]
        ) {
            let client = Self.authenticatedAppleScriptClient(for: appleEvent)?.application
            let allowed = runOnMain {
                guard let controller = AppDelegate.shared.spaceManager.spaceAPI?.accessController else { return false }
                return controller.authorizeSensitiveAction(action, client: client) {
                    AppDelegate.shared.statusBarController?.presentSensitiveActionRequest(
                        action: action, client: client,
                        arguments: ["windowID": windowIDStr, "pid": pidStr, "action": actionName]
                    ) ?? .deny
                }
            }
            guard allowed else {
                scriptErrorNumber = DesktopRenamerScriptErrorCode.accessDenied
                scriptErrorString = "The requested sensitive action was denied."
                return nil
            }
        }
        DiagnosticEventLog.shared.record(subsystem: "AppleScript", level: "info", "Command performed: ExecuteWindowActionCommand (windowID: \(windowIDStr), pid: \(pidStr), actionName: \(actionName))")
        
        // Raycast restores the original desktop after this command completes.
        // Wait for the main-actor action to finish so that restoration cannot
        // race the delayed switch to the window's space.
        let completion = DispatchSemaphore(value: 0)
        Task { @MainActor in
            defer { completion.signal() }
            await executeActionAsync(windowID: windowID, pid: pid, actionName: actionName)
        }
        waitForCompletion(completion)
        return true
    }

    private func waitForCompletion(_ completion: DispatchSemaphore) {
        guard Thread.isMainThread else {
            completion.wait()
            return
        }

        // NSScriptCommand may be invoked on the main thread. Pump the run loop
        // while the main-actor task performs its asynchronous settling delays.
        while completion.wait(timeout: .now()) == .timedOut {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
        }
    }
    
    @MainActor
    private func executeActionAsync(windowID: Int, pid: Int32, actionName: String) async {
        let windowSpaceID = SpaceHelper.getWindowSpaceID(id: windowID)
        
        // Find if this space is fullscreen in SpaceManager
        var isFullscreenWindow = false
        if let spaceID = windowSpaceID,
           let manager = AppDelegate.shared.spaceManager,
           let spaceObj = manager.spaceNameDict.first(where: { $0.id == spaceID }) {
            isFullscreenWindow = spaceObj.isFullscreen
        }
        
        let requiresAX = (actionName == "close" || actionName == "minimize" || actionName == "enterFullScreen" || actionName == "exitFullScreen" || actionName == "restore" || (actionName == "hide" && isFullscreenWindow))
        
        // If target window is on a different space, switch to its space first so AX APIs can access it.
        if requiresAX,
           let spaceID = windowSpaceID,
           let manager = AppDelegate.shared.spaceManager,
           manager.currentSpaceUUID != spaceID,
           let spaceObj = manager.spaceNameDict.first(where: { $0.id == spaceID }) {
            manager.switchToSpace(spaceObj, forceInstant: true)
            try? await Task.sleep(nanoseconds: 600_000_000) // 0.6s settle time
        }
        
        // Un-fullscreen first if the window is currently fullscreen and the action requires it
        if isFullscreenWindow && (actionName == "close" || actionName == "minimize" || actionName == "hide") {
            var axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
            if axWindow == nil {
                if let app = NSRunningApplication(processIdentifier: pid) {
                    app.activate(options: .activateIgnoringOtherApps)
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
                }
            }
            if let targetAXWindow = axWindow {
                AXUIElementSetAttributeValue(targetAXWindow, "AXFullScreen" as CFString, false as CFTypeRef)
                try? await Task.sleep(nanoseconds: 1_200_000_000) // Wait for exit-fullscreen animation to settle
            }
        }
        
        switch actionName {
        case "close":
            var axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
            if axWindow == nil {
                if let app = NSRunningApplication(processIdentifier: pid) {
                    app.activate(options: .activateIgnoringOtherApps)
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
                }
            }
            if let targetAXWindow = axWindow {
                var closeButtonRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(targetAXWindow, kAXCloseButtonAttribute as CFString, &closeButtonRef) == .success,
                   let closeButton = closeButtonRef,
                   CFGetTypeID(closeButton) == AXUIElementGetTypeID() {
                    // The Core Foundation type check guarantees this bridge.
                    let closeButtonElement = closeButton as! AXUIElement
                    AXUIElementPerformAction(closeButtonElement, kAXPressAction as CFString)
                }
            }
        case "minimize":
            var axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
            if axWindow == nil {
                if let app = NSRunningApplication(processIdentifier: pid) {
                    app.activate(options: .activateIgnoringOtherApps)
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
                }
            }
            if let targetAXWindow = axWindow {
                AXUIElementSetAttributeValue(targetAXWindow, kAXMinimizedAttribute as CFString, true as CFTypeRef)
            }
        case "hide":
            if let app = NSRunningApplication(processIdentifier: pid) {
                app.hide()
            }
        case "enterFullScreen":
            var axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
            if axWindow == nil {
                if let app = NSRunningApplication(processIdentifier: pid) {
                    app.activate(options: .activateIgnoringOtherApps)
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
                }
            }
            if let targetAXWindow = axWindow {
                AXUIElementSetAttributeValue(targetAXWindow, "AXFullScreen" as CFString, true as CFTypeRef)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        case "exitFullScreen":
            var axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
            if axWindow == nil {
                if let app = NSRunningApplication(processIdentifier: pid) {
                    app.activate(options: .activateIgnoringOtherApps)
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
                }
            }
            if let targetAXWindow = axWindow {
                AXUIElementSetAttributeValue(targetAXWindow, "AXFullScreen" as CFString, false as CFTypeRef)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        case "quit":
            if let app = NSRunningApplication(processIdentifier: pid) {
                app.terminate()
            }
        case "restore":
            if let app = NSRunningApplication(processIdentifier: pid) {
                app.unhide()
            }
            var axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
            if axWindow == nil {
                if let app = NSRunningApplication(processIdentifier: pid) {
                    app.activate(options: .activateIgnoringOtherApps)
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
                }
            }
            if let targetAXWindow = axWindow {
                AXUIElementSetAttributeValue(targetAXWindow, kAXMinimizedAttribute as CFString, false as CFTypeRef)
            }
        default:
            break
        }
        try? await Task.sleep(nanoseconds: 150_000_000) // 150ms settle delay
    }
}
