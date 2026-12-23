import Foundation
import AppKit
import Combine

extension SpaceAPI {

    func executeCommand(_ command: String, arguments: [String: String]) async throws -> String {
        guard let manager = spaceManager else { throw SpaceAPIError.appUnavailable }

        switch command {
        case "getAPIVersion":
            return DesktopRenamerAPIVersion.current
        case "getSpaceSnapshot":
            return try makeSpaceSnapshot(manager)
        case "getCurrentSpaceName":
            return manager.getSpaceName(manager.currentSpaceUUID)
        case "getCurrentSpaceID":
            return SpaceHelper.getCurrentSpaceIDs().joined(separator: ",")
        case "getAllSpaces":
            return manager.spaceNameDict.sorted {
                if $0.displayID != $1.displayID {
                    return $0.displayID.localizedStandardCompare($1.displayID) == .orderedAscending
                }
                return $0.num < $1.num
            }.map { space in
                let name = manager.getSpaceName(space.id)
                return "\(space.id)~\(name)~\(space.displayID)~\(space.num)~\(space.isFullscreen ? "1" : "0")~\(space.appPath ?? "")"
            }.joined(separator: "\n")
        case "switchToSpace":
            guard let requestedSpaceID = arguments["spaceID"],
                  let spaceID = managedSpaceID(forSpaceIdentifier: requestedSpaceID, manager: manager),
                  let space = manager.spaceNameDict.first(where: { $0.id == spaceID }) else {
                throw SpaceAPIError.invalidArgument("Invalid space ID.")
            }
            manager.switchToSpace(space, forceInstant: true)
            return ""
        case "closeSpace":
            guard let requestedSpaceID = arguments["spaceID"],
                  let spaceID = managedSpaceID(forSpaceIdentifier: requestedSpaceID, manager: manager),
                  let space = manager.spaceNameDict.first(where: { $0.id == spaceID }),
                  let managedSpaceID = UInt64(space.id) else {
                throw SpaceAPIError.invalidArgument("Invalid space ID.")
            }
            guard !manager.pendingProgrammaticSpaceSwitches.values.contains(where: {
                $0.spaceID == space.id
            }) else {
                throw SpaceAPIError.operationFailed(
                    "Wait for the Space switch to finish before closing this Space."
                )
            }
            guard !manager.movedWindowsOriginalSpaces.values.contains(where: {
                $0.originalSpaceUUID == space.id || $0.currentSpaceUUID == space.id
            }) else {
                throw SpaceAPIError.operationFailed(
                    "Restore moved windows before closing this Space."
                )
            }
            do {
                try await SpaceRemovalService.shared.closeSpace(managedSpaceID: managedSpaceID)
            } catch let failure as SpaceRemovalService.Failure {
                if failure == .spaceNotFound {
                    throw SpaceAPIError.invalidArgument("Invalid space ID.")
                }
                throw SpaceAPIError.operationFailed(failure.localizedDescription)
            }
            manager.lockedSpaceIDs.remove(space.id)
            UserDefaults.standard.set(Array(manager.lockedSpaceIDs), forKey: SpaceManager.lockedSpaceIDsKey)
            manager.refreshSpaceState(afterConfirmedRemoval: space.id)
            return ""
        case "toggleLockSpace":
            guard let requestedSpaceID = arguments["spaceID"],
                  let spaceID = managedSpaceID(forSpaceIdentifier: requestedSpaceID, manager: manager),
                  let space = manager.spaceNameDict.first(where: { $0.id == spaceID }) else {
                throw SpaceAPIError.invalidArgument("Invalid space ID.")
            }
            guard !space.isFullscreen else {
                throw SpaceAPIError.operationFailed("Fullscreen Spaces cannot be locked.")
            }
            manager.toggleLockSpace(spaceID)
            return ""
        case "restoreMovedWindows":
            manager.restoreAllMovedWindows()
            return ""
        case "renameCurrentSpace":
            guard let name = arguments["name"] else { throw SpaceAPIError.invalidArgument("Missing space name.") }
            manager.renameSpace(manager.currentSpaceUUID, to: name)
            return ""
        case "renameSpace":
            guard let requestedSpaceID = arguments["spaceID"], let name = arguments["name"],
                  let spaceID = managedSpaceID(forSpaceIdentifier: requestedSpaceID, manager: manager) else {
                throw SpaceAPIError.invalidArgument("Missing space ID or name.")
            }
            manager.renameSpace(spaceID, to: name)
            return ""
        case "rearrangeSpace":
            guard let requestedSpaceID = arguments["spaceID"], let direction = arguments["direction"],
                  let spaceID = managedSpaceID(forSpaceIdentifier: requestedSpaceID, manager: manager) else {
                throw SpaceAPIError.invalidArgument("Missing space ID or direction.")
            }
            return try await rearrangeSpace(spaceID: spaceID, direction: direction, manager: manager)
        case "moveWindowNext":
            return try await performWithAutomaticSpaceReturn(
                command: command,
                arguments: arguments,
                manager: manager
            ) {
                manager.moveActiveWindowToNextSpace()
                return ""
            }
        case "moveWindowPrevious":
            return try await performWithAutomaticSpaceReturn(
                command: command,
                arguments: arguments,
                manager: manager
            ) {
                manager.moveActiveWindowToPreviousSpace()
                return ""
            }
        case "moveWindowToSpace":
            guard let requestedSpaceID = arguments["spaceID"],
                  let spaceID = managedSpaceID(forSpaceIdentifier: requestedSpaceID, manager: manager) else {
                throw SpaceAPIError.invalidArgument("Missing or invalid space ID.")
            }
            return try await performWithAutomaticSpaceReturn(
                command: command,
                arguments: arguments,
                manager: manager
            ) {
                try await moveActiveWindow(toSpaceID: spaceID, manager: manager)
                return ""
            }
        case "reloadSpaceLabels":
            guard let labelManager = AppDelegate.shared.statusBarController?.labelManager else {
                throw SpaceAPIError.appUnavailable
            }
            labelManager.reloadAllWindows()
            return ""
        case "toggleMenubar":
            StatusBarController.toggleStatusBar()
            return StatusBarController.isStatusBarHidden ? "false" : "true"
        case "toggleLauncher":
            LauncherWindowController.shared.toggle()
            return LauncherWindowController.shared.window?.isVisible == true ? "true" : "false"
        case "toggleLabels":
            guard let labelManager = AppDelegate.shared.statusBarController?.labelManager else {
                throw SpaceAPIError.appUnavailable
            }
            labelManager.showActiveLabels.toggle()
            labelManager.showPreviewLabels.toggle()
            return labelManager.showActiveLabels && labelManager.showPreviewLabels ? "true" : "false"
        case "toggleActiveLabel":
            guard let labelManager = AppDelegate.shared.statusBarController?.labelManager else {
                throw SpaceAPIError.appUnavailable
            }
            labelManager.showActiveLabels.toggle()
            return labelManager.showActiveLabels ? "true" : "false"
        case "togglePreviewLabel":
            guard let labelManager = AppDelegate.shared.statusBarController?.labelManager else {
                throw SpaceAPIError.appUnavailable
            }
            labelManager.showPreviewLabels.toggle()
            return labelManager.showPreviewLabels ? "true" : "false"
        case "toggleDesktopVisibility":
            guard let labelManager = AppDelegate.shared.statusBarController?.labelManager else {
                throw SpaceAPIError.appUnavailable
            }
            labelManager.showOnDesktop.toggle()
            return labelManager.showOnDesktop ? "true" : "false"
        case "getWindows":
            let spaces = manager.spaceNameDict
            let names = Dictionary(uniqueKeysWithValues: spaces.map { ($0.id, manager.getSpaceName($0.id)) })
            return SpaceHelper.getWindowsForAllSpaces(spaces: spaces, spaceNames: names)
        case "focusWindow":
            guard let windowID = Int(arguments["windowID"] ?? ""), let pid = Int32(arguments["pid"] ?? "") else {
                throw SpaceAPIError.invalidArgument("Missing window ID or process ID.")
            }
            SpaceHelper.focusWindow(id: windowID, pid: pid)
            return ""
        case "executeWindowAction":
            guard let windowID = Int(arguments["windowID"] ?? ""),
                  let pid = Int32(arguments["pid"] ?? ""),
                  let action = arguments["action"] else {
                throw SpaceAPIError.invalidArgument("Missing window action arguments.")
            }
            return try await performWithAutomaticSpaceReturn(
                command: command,
                arguments: arguments,
                manager: manager
            ) {
                try await executeWindowAction(windowID: windowID, pid: pid, action: action, manager: manager)
                return ""
            }
        case "moveSpecificWindow":
            guard let windowID = Int(arguments["windowID"] ?? ""),
                  let requestedFromSpaceID = arguments["fromSpaceID"],
                  let requestedTargetSpaceID = arguments["targetSpaceID"],
                  let fromSpaceID = managedSpaceID(forSpaceIdentifier: requestedFromSpaceID, manager: manager),
                  let targetSpaceID = managedSpaceID(forSpaceIdentifier: requestedTargetSpaceID, manager: manager) else {
                throw SpaceAPIError.invalidArgument("Missing window move arguments.")
            }
            let pid: Int32
            if let requestedPID = Int32(arguments["pid"] ?? ""), requestedPID > 0 {
                pid = requestedPID
            } else if let windowInfo = SpaceHelper.getWindowInfo(id: windowID) {
                pid = windowInfo.pid
            } else {
                throw SpaceAPIError.operationFailed("Could not resolve the window's process ID.")
            }

            let minimizedHint = arguments["isMinimized"].flatMap { value -> Bool? in
                switch value.lowercased() {
                case "true": return true
                case "false": return false
                default: return nil
                }
            }
            let hiddenHint = arguments["isHidden"].flatMap { value -> Bool? in
                switch value.lowercased() {
                case "true": return true
                case "false": return false
                default: return nil
                }
            }

            return try await performWithAutomaticSpaceReturn(
                command: command,
                arguments: arguments,
                manager: manager
            ) {
                let moved = await WindowActionCoordinator.moveWindow(
                    windowID: windowID,
                    pid: pid,
                    fromSpaceID: fromSpaceID,
                    targetSpaceID: targetSpaceID,
                    wasMinimized: minimizedHint,
                    wasHidden: hiddenHint
                )
                guard moved else { throw SpaceAPIError.operationFailed("Window move failed.") }
                return ""
            }
        default:
            throw SpaceAPIError.unsupportedCommand(command)
        }
    }

    private func performWithAutomaticSpaceReturn(
        command: String,
        arguments: [String: String],
        manager: SpaceManager,
        operation: () async throws -> String
    ) async throws -> String {
        let isWindowOperation = command == "moveWindowNext"
            || command == "moveWindowPrevious"
            || command == "moveWindowToSpace"
            || command == "moveSpecificWindow"
            || (command == "executeWindowAction" && arguments["action"] != "quit")
        guard manager.returnToOriginalAfterBatchMove,
              arguments["deferAutomaticReturn"]?.lowercased() != "true",
              isWindowOperation else {
            return try await operation()
        }

        let originalSpaces = SpaceHelper.getCurrentSpaceIDsByDisplay()
        let sourceSpace = automaticReturnSourceSpace(command: command, arguments: arguments, manager: manager)
        do {
            let result = try await operation()
            await WindowActionCoordinator.waitForMoveToSettle(isFullscreen: sourceSpace?.isFullscreen ?? false)
            await WindowActionCoordinator.restoreOriginalSpaces(originalSpaces, using: manager)
            return result
        } catch {
            await WindowActionCoordinator.waitForMoveToSettle(isFullscreen: sourceSpace?.isFullscreen ?? false)
            await WindowActionCoordinator.restoreOriginalSpaces(originalSpaces, using: manager)
            throw error
        }
    }

    private func automaticReturnSourceSpace(
        command: String,
        arguments: [String: String],
        manager: SpaceManager
    ) -> DesktopSpace? {
        let spaceID: String?
        switch command {
        case "moveSpecificWindow":
            spaceID = arguments["fromSpaceID"].flatMap {
                managedSpaceID(forSpaceIdentifier: $0, manager: manager)
            }
        case "executeWindowAction":
            spaceID = Int(arguments["windowID"] ?? "").flatMap { SpaceHelper.getWindowSpaceID(id: $0) }
        case "moveWindowNext", "moveWindowPrevious", "moveWindowToSpace":
            spaceID = SpaceHelper.getActiveWindowInfo().flatMap { SpaceHelper.getWindowSpaceID(id: $0.id) }
                ?? manager.currentSpaceUUID
        default:
            spaceID = nil
        }
        return manager.spaceNameDict.first(where: { $0.id == spaceID })
    }

    private func moveActiveWindow(toSpaceID targetSpaceID: String, manager: SpaceManager) async throws {
        guard let targetSpace = manager.spaceNameDict.first(where: { $0.id == targetSpaceID }) else {
            throw SpaceAPIError.invalidArgument("Invalid target Space ID.")
        }
        guard !targetSpace.isFullscreen else {
            throw SpaceAPIError.operationFailed("Window moves into fullscreen Spaces are not supported.")
        }
        guard let activeWindow = SpaceHelper.getActiveWindowInfo() else {
            throw SpaceAPIError.operationFailed("Could not identify the active window.")
        }

        let sourceDisplayID = SpaceHelper.getWindowDisplayID(for: activeWindow.frame)
        let sourceSpaceID = sourceDisplayID.flatMap { SpaceHelper.getCurrentSpaceID(for: $0) }
            ?? SpaceHelper.getWindowSpaceID(id: activeWindow.id)
            ?? manager.currentSpaceUUID

        guard manager.spaceNameDict.contains(where: { $0.id == sourceSpaceID }) else {
            throw SpaceAPIError.operationFailed("Could not identify the active window's source Space.")
        }

        let moved = await WindowActionCoordinator.moveWindow(
            windowID: activeWindow.id,
            pid: activeWindow.pid,
            fromSpaceID: sourceSpaceID,
            targetSpaceID: targetSpaceID
        )
        guard moved else {
            throw SpaceAPIError.operationFailed("Window move failed.")
        }
    }

    private func executeWindowAction(windowID: Int, pid: Int32, action: String, manager: SpaceManager) async throws {
        // Quitting an app is process-scoped and does not require its window to
        // be made frontmost. Avoid moving the user's desktop just to terminate
        // an application in another space.
        if action == "quit" {
            guard let app = NSRunningApplication(processIdentifier: pid) else {
                throw SpaceAPIError.operationFailed("Application is no longer running.")
            }
            app.terminate()
            return
        }

        if let spaceID = SpaceHelper.getWindowSpaceID(id: windowID),
           manager.currentSpaceUUID != spaceID,
           let space = manager.spaceNameDict.first(where: { $0.id == spaceID }) {
            manager.switchToSpace(space, forceInstant: true)
            try await Task.sleep(nanoseconds: 600_000_000)
        }

        await exitFullscreenWindowIfNeeded(
            windowID: windowID,
            pid: pid,
            action: action,
            manager: manager
        )

        if action == "hide" {
            NSRunningApplication(processIdentifier: pid)?.hide()
            return
        }

        if action == "restore" {
            NSRunningApplication(processIdentifier: pid)?.unhide()
        }

        var axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
        if axWindow == nil, let app = NSRunningApplication(processIdentifier: pid) {
            app.activate(options: .activateIgnoringOtherApps)
            try await Task.sleep(nanoseconds: 400_000_000)
            axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
        }
        guard let axWindow else { throw SpaceAPIError.operationFailed("Window is no longer accessible.") }

        switch action {
        case "close":
            var closeButtonRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(axWindow, kAXCloseButtonAttribute as CFString, &closeButtonRef) == .success,
                  let closeButton = closeButtonRef,
                  CFGetTypeID(closeButton) == AXUIElementGetTypeID() else {
                throw SpaceAPIError.operationFailed("Window does not expose a close action.")
            }
            AXUIElementPerformAction(closeButton as! AXUIElement, kAXPressAction as CFString)
        case "minimize", "restore":
            AXUIElementSetAttributeValue(
                axWindow,
                kAXMinimizedAttribute as CFString,
                (action == "minimize") as CFTypeRef
            )
        case "enterFullScreen", "exitFullScreen":
            AXUIElementSetAttributeValue(
                axWindow,
                "AXFullScreen" as CFString,
                (action == "enterFullScreen") as CFTypeRef
            )
            try await Task.sleep(nanoseconds: 1_000_000_000)
        default:
            throw SpaceAPIError.invalidArgument("Unsupported window action: \(action)")
        }
    }

    private func exitFullscreenWindowIfNeeded(
        windowID: Int,
        pid: Int32,
        action: String,
        manager: SpaceManager
    ) async {
        guard action == "close" || action == "minimize" || action == "hide",
              let spaceID = SpaceHelper.getWindowSpaceID(id: windowID),
              let space = manager.spaceNameDict.first(where: { $0.id == spaceID }),
              space.isFullscreen else {
            return
        }

        var axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
        if axWindow == nil, let app = NSRunningApplication(processIdentifier: pid) {
            app.activate(options: .activateIgnoringOtherApps)
            try? await Task.sleep(nanoseconds: 400_000_000)
            axWindow = SpaceHelper.getAXWindow(id: windowID, pid: pid)
        }

        if let axWindow {
            AXUIElementSetAttributeValue(axWindow, "AXFullScreen" as CFString, false as CFTypeRef)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
        }
    }

    private func rearrangeSpace(spaceID: String, direction: String, manager: SpaceManager) async throws -> String {
        guard let sourceSpace = manager.spaceNameDict.first(where: { $0.id == spaceID }) else {
            throw SpaceAPIError.invalidArgument("Invalid space ID.")
        }
        let orderedSpaces = manager.spaceNameDict
            .filter { $0.displayID == sourceSpace.displayID && (sourceSpace.isFullscreen || !$0.isFullscreen) }
            .sorted { $0.num < $1.num }
        guard let sourceIndex = orderedSpaces.firstIndex(where: { $0.id == sourceSpace.id }) else {
            throw SpaceAPIError.invalidArgument("Invalid space ID.")
        }

        return try await withCheckedThrowingContinuation { continuation in
            let completion: (SpaceRearrangementService.Result) -> Void = { result in
                switch result {
                case .success:
                    manager.refreshSpaceState()
                    continuation.resume(returning: "")
                case .failure(let message):
                    continuation.resume(throwing: SpaceAPIError.operationFailed(message))
                }
            }

            switch direction.lowercased() {
            case "up":
                guard sourceIndex > 0 else {
                    continuation.resume(throwing: SpaceAPIError.invalidArgument("Space is already first."))
                    return
                }
                SpaceRearrangementService.shared.rearrange(
                    sourceID: spaceID,
                    before: orderedSpaces[sourceIndex - 1].id,
                    orderedSpaceIDs: orderedSpaces.map(\.id),
                    displayID: sourceSpace.displayID,
                    completion: completion
                )
            case "down":
                guard sourceIndex < orderedSpaces.count - 1 else {
                    continuation.resume(throwing: SpaceAPIError.invalidArgument("Space is already last."))
                    return
                }
                if sourceIndex + 2 < orderedSpaces.count {
                    SpaceRearrangementService.shared.rearrange(
                        sourceID: spaceID,
                        before: orderedSpaces[sourceIndex + 2].id,
                        orderedSpaceIDs: orderedSpaces.map(\.id),
                        displayID: sourceSpace.displayID,
                        completion: completion
                    )
                } else {
                    SpaceRearrangementService.shared.rearrangeToEnd(
                        sourceID: spaceID,
                        orderedSpaceIDs: orderedSpaces.map(\.id),
                        displayID: sourceSpace.displayID,
                        completion: completion
                    )
                }
            default:
                continuation.resume(throwing: SpaceAPIError.invalidArgument("Direction must be up or down."))
            }
        }
    }
    
}
