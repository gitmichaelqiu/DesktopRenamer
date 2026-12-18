import AppKit
import Foundation
import SwiftUI

@MainActor
extension LauncherViewModel {

    func setWindowMinimized(_ minimized: Bool, for axWindow: AXUIElement) async -> Bool {
        if let currentState = readWindowMinimizedState(for: axWindow), currentState == minimized {
            return true
        }

        AXUIElementSetAttributeValue(
            axWindow,
            kAXMinimizedAttribute as CFString,
            minimized as CFTypeRef
        )

        // AX setters can return before the window server reflects the new
        // state, or report an error even when the request took effect.
        for _ in 0..<10 {
            if readWindowMinimizedState(for: axWindow) == minimized {
                return true
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        return readWindowMinimizedState(for: axWindow) == minimized
    }

    func setApplicationHidden(_ hidden: Bool, for app: NSRunningApplication) async -> Bool {
        guard app.isHidden != hidden else { return true }

        if hidden {
            _ = app.hide()
        } else {
            _ = app.unhide()
        }

        for _ in 0..<20 {
            if app.isHidden == hidden {
                return true
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        return app.isHidden == hidden
    }

    func minimizeWindow(_ window: WindowEntry) async -> Bool {
        guard let app = NSRunningApplication(processIdentifier: window.pid) else {
            return false
        }

        var axWindow = SpaceHelper.getAXWindow(id: window.id, pid: window.pid)
        let wasAlreadyMinimized = axWindow.flatMap { readWindowMinimizedState(for: $0) } == true
        guard await setApplicationHidden(false, for: app) else { return false }

        if axWindow == nil {
            app.activate(options: .activateIgnoringOtherApps)
            try? await Task.sleep(nanoseconds: 400_000_000)
            axWindow = SpaceHelper.getAXWindow(id: window.id, pid: window.pid)
        }

        guard let axWindow else { return wasAlreadyMinimized }

        let setterReachedState = await setWindowMinimized(true, for: axWindow)
        if let finalState = readWindowMinimizedState(for: axWindow) {
            return finalState
        }
        return setterReachedState || wasAlreadyMinimized
    }

    func readWindowMinimizedState(for axWindow: AXUIElement) -> Bool? {
        var minimizedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            axWindow,
            kAXMinimizedAttribute as CFString,
            &minimizedRef
        ) == .success else {
            return nil
        }
        return minimizedRef as? Bool
    }

    func executeSwitchToDesktop(_ space: SpaceGroup) {
        DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "executeSwitchToDesktop: space=\(space.name) (id=\(space.id))")
        incrementCommandFrequency(LauncherCommandType.switchToDesktop.rawValue)
        guard let manager = AppDelegate.shared.spaceManager,
              let desktopSpace = manager.spaceNameDict.first(where: { $0.id == space.id }) else {
            closeLauncher()
            HUDWindowController.shared.show(
                message: String(localized: "Could not switch to the selected space."),
                style: .failure,
                statusTint: .failure
            )
            return
        }

        manager.switchToSpace(desktopSpace, forceInstant: true)
        closeLauncher()
    }
    
    func executeSwitchToSpaceID(_ spaceID: String) {
        DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "executeSwitchToSpaceID: spaceID=\(spaceID)")
        incrementCommandFrequency(LauncherCommandType.switchToDesktop.rawValue)
        guard let manager = AppDelegate.shared.spaceManager,
              let desktopSpace = manager.spaceNameDict.first(where: { $0.id == spaceID }) else {
            closeLauncher()
            HUDWindowController.shared.show(
                message: String(localized: "Could not switch to the selected space."),
                style: .failure,
                statusTint: .failure
            )
            return
        }

        manager.switchToSpace(desktopSpace, forceInstant: true)
        closeLauncher()
    }
    
    func executeMoveWindow(_ space: SpaceGroup) {
        DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "executeMoveWindow: space=\(space.name) (id=\(space.id))")
        incrementCommandFrequency(LauncherCommandType.moveWindow.rawValue)
        let handled = movePreviouslyActiveWindow(toSpaceID: space.id)
        if !handled {
            closeLauncher()
        }
    }

    @discardableResult
    func stageSelectedListWindowForMove() -> Bool {
        guard activeCommand?.type == .listWindows,
              stagingWindow == nil,
              let window = selectedWindowForListWindows,
              !showWindowsWhenLauncherOpens || stagedMoves[window.id] == nil else {
            return false
        }

        let previousRowIndex = selectedRowIndex
        batchMoveLastSelectedIndex = previousRowIndex
        if showWindowsWhenLauncherOpens {
            let windows = filteredWindows
            selectedListWindowIDAfterStaging = listWindowIDBelow(window, in: windows)
            selectedListWindowIndexAfterStaging = previousRowIndex
        }
        submenuSearchQuery = ""
        stagingWindow = window
        isSpaceMenuOpen = true
        spaceMenuSelectedIndex = 0
        isExecutingRestoreToImmediately = !showWindowsWhenLauncherOpens
        selectedRowIndex = previousRowIndex
        return true
    }

    /// Matches Raycast's Move to Current Desktop action. The target must be
    /// the current Space on the selected window's display, not the first
    /// current Space returned across all displays.
    func moveSelectedListWindowToCurrentDesktop() {
        guard let window = selectedWindowForListWindows,
              let manager = AppDelegate.shared.spaceManager,
              let targetSpaceID = SpaceHelper.getCurrentSpaceID(for: window.space.displayID),
              let targetSpace = manager.spaceNameDict.first(where: { $0.id == targetSpaceID }) else {
            return
        }

        guard !targetSpace.isFullscreen else {
            DiagnosticEventLog.shared.record(
                subsystem: "Launcher",
                level: "warning",
                "moveSelectedListWindowToCurrentDesktop: current Space \(targetSpaceID) is fullscreen"
            )
            return
        }

        guard window.space.id != targetSpace.id else {
            DiagnosticEventLog.shared.record(
                subsystem: "Launcher",
                level: "info",
                "moveSelectedListWindowToCurrentDesktop: window \(window.id) is already on \(targetSpaceID)"
            )
            return
        }

        incrementCommandFrequency(LauncherCommandType.listWindows.rawValue)
        moveListWindow(window, to: targetSpace, using: manager)
    }

    private func moveListWindow(_ window: WindowEntry, to targetSpace: DesktopSpace, using manager: SpaceManager) {
        let originalSpaces = manager.returnToOriginalAfterBatchMove
            ? SpaceHelper.getCurrentSpaceIDsByDisplay()
            : [:]
        let appName = window.ownerName.isEmpty ? window.title : window.ownerName
        let targetSpaceName = launcherSpaceName(for: targetSpace)

        isExecutingAction = true
        closeLauncher()

        Task { @MainActor in
            defer {
                self.isExecutingAction = false
                self.requestLauncherFieldFocus()
            }

            try? await Task.sleep(nanoseconds: 200_000_000)
            let moved = await WindowActionCoordinator.moveWindow(
                windowID: window.id,
                pid: window.pid,
                fromSpaceID: window.space.id,
                targetSpaceID: targetSpace.id,
                wasMinimized: window.isMinimized,
                wasHidden: window.isHidden
            )

            guard moved else {
                HUDWindowController.shared.show(
                    message: String(format: String(localized: "Could not move %@ to %@"), appName, targetSpaceName),
                    style: .failure,
                    appIcon: NSRunningApplication(processIdentifier: window.pid)?.icon,
                    statusTint: .failure
                )
                return
            }
            if manager.returnToOriginalAfterBatchMove {
                await WindowActionCoordinator.waitForMoveToSettle(
                    isFullscreen: window.space.isFullscreen
                )
                await WindowActionCoordinator.restoreOriginalSpaces(originalSpaces, using: manager)
            }
            HUDWindowController.shared.show(
                message: String(format: String(localized: "Moved %@ to %@"), appName, targetSpaceName),
                style: .success,
                appIcon: NSRunningApplication(processIdentifier: window.pid)?.icon
            )
        }
    }
    
    @discardableResult
    func movePreviouslyActiveWindow(toSpaceID spaceID: String) -> Bool {
        guard let prevWindow = previouslyActiveWindow else {
            DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "warning", "movePreviouslyActiveWindow: previouslyActiveWindow is nil")
            return false
        }
        
        let displayID = SpaceHelper.getWindowDisplayID(for: prevWindow.frame)
        let currentSpaceID = displayID.flatMap { SpaceHelper.getCurrentSpaceID(for: $0) }
        let assignedSpaceIDs = SpaceHelper.getWindowCurrentSpaces(windowID: prevWindow.id)
        let fromSpaceIDStr = currentSpaceID.flatMap { assignedSpaceIDs.contains($0) ? $0 : nil }
            ?? SpaceHelper.getWindowSpaceID(id: prevWindow.id)
            ?? currentSpaceID

        guard let fromSpaceIDStr else {
            DiagnosticEventLog.shared.record(
                subsystem: "Launcher",
                level: "warning",
                "movePreviouslyActiveWindow: could not resolve source Space for window \(prevWindow.id), assigned=\(assignedSpaceIDs.sorted()), current=\(currentSpaceID ?? "nil")"
            )
            return false
        }
        DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "movePreviouslyActiveWindow: window=\(prevWindow.id), fromSpace=\(fromSpaceIDStr), targetSpace=\(spaceID)")
        
        guard let manager = AppDelegate.shared.spaceManager,
              manager.spaceNameDict.contains(where: { $0.id == fromSpaceIDStr }),
              let targetSpace = manager.spaceNameDict.first(where: { $0.id == spaceID }),
              !targetSpace.isFullscreen else {
            DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "warning", "movePreviouslyActiveWindow: source or target Space is no longer available, source=\(fromSpaceIDStr), target=\(spaceID)")
            return false
        }

        if spaceID == fromSpaceIDStr {
            print("Launcher: Window \(prevWindow.id) is already on space \(spaceID). No move needed.")
            return false
        }

        let originalSpaces = manager.returnToOriginalAfterBatchMove
            ? SpaceHelper.getCurrentSpaceIDsByDisplay()
            : [:]

        DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "movePreviouslyActiveWindow: moving window \(prevWindow.id) from space \(fromSpaceIDStr) to space \(spaceID)")

        let sourceSpaceIsFullscreen = manager.spaceNameDict.first {
            $0.id == fromSpaceIDStr
        }?.isFullscreen ?? false
        let appName = NSRunningApplication(processIdentifier: prevWindow.pid)?.localizedName
            ?? String(localized: "Window")
        let appIcon = NSRunningApplication(processIdentifier: prevWindow.pid)?.icon
        let targetSpaceName = launcherSpaceName(for: targetSpace)

        isExecutingAction = true
        closeLauncher()

        Task { @MainActor in
            defer {
                self.isExecutingAction = false
                self.requestLauncherFieldFocus()
            }

            try? await Task.sleep(nanoseconds: 200_000_000)
            let moved = await WindowActionCoordinator.moveWindow(
                windowID: prevWindow.id,
                pid: prevWindow.pid,
                fromSpaceID: fromSpaceIDStr,
                targetSpaceID: spaceID
            )

            guard moved else {
                HUDWindowController.shared.show(
                    message: String(format: String(localized: "Could not move %@ to %@"), appName, targetSpaceName),
                    style: .failure,
                    appIcon: appIcon,
                    statusTint: .failure
                )
                return
            }
            if manager.returnToOriginalAfterBatchMove {
                await WindowActionCoordinator.waitForMoveToSettle(
                    isFullscreen: sourceSpaceIsFullscreen
                )
                await WindowActionCoordinator.restoreOriginalSpaces(originalSpaces, using: manager)
            }
            HUDWindowController.shared.show(
                message: String(format: String(localized: "Moved %@ to %@"), appName, targetSpaceName),
                style: .success,
                appIcon: appIcon
            )
        }
        return true
    }
    
    func executeFocusWindow(_ window: WindowEntry) {
        DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "executeFocusWindow: window=\(window.title) (id=\(window.id), pid=\(window.pid))")
        incrementCommandFrequency(LauncherCommandType.listWindows.rawValue)
        isExecutingAction = true
        closeLauncher()

        Task { @MainActor in
            defer {
                self.isExecutingAction = false
                self.requestLauncherFieldFocus()
            }

            let focused = await WindowActionCoordinator.restoreAndFocusWindow(
                windowID: window.id,
                pid: window.pid,
                spaceID: window.space.id,
                wasMinimized: window.isMinimized
            )
            let message: String
            if focused {
                message = String(format: String(localized: "Switched to %@"), window.title)
            } else {
                message = String(format: String(localized: "Could not focus %@"), window.title)
            }
            HUDWindowController.shared.show(
                message: message,
                style: focused ? .success : .failure,
                appIcon: NSRunningApplication(processIdentifier: window.pid)?.icon
            )
        }
    }
    
    func executeRenameCurrentSpace(_ newName: String) {
        DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "executeRenameCurrentSpace: newName=\(newName)")
        incrementCommandFrequency(LauncherCommandType.renameCurrentSpace.rawValue)
        if let manager = AppDelegate.shared.spaceManager {
            manager.renameSpace(manager.currentSpaceUUID, to: newName)
        }
        closeLauncher()
        HUDWindowController.shared.showAfterLauncherDismissal(
            message: String(format: String(localized: "Renamed space to \"%@\""), newName),
            style: .success
        )
    }

    func beginSpaceCreation(relativeTo space: SpaceGroup? = nil) {
        guard !isLauncherBusy else { return }

        incrementCommandFrequency(LauncherCommandType.createSpace.rawValue)
        let displays = SpaceCreationService.connectedDisplays()
        guard !displays.isEmpty else {
            HUDWindowController.shared.show(
                message: String(localized: "The connected displays could not be identified."),
                style: .failure
            )
            return
        }

        spaceCreationDisplayTargets = displays
        spaceCreationDisplaySelectedIndex = 0
        spaceCreationTargetDisplay = nil
        spaceCreationPreferredAnchorSpaceID = (space ?? (isBottomBarFocused ? selectedSpaceBarSpaceGroup : nil))?.id
        submenuSearchQuery = ""
        isKeyboardSelection = true
        if displays.count > 1 {
            isSpaceCreationDisplayMenuOpen = true
            return
        }

        showSpaceCreationNamePrompt(for: displays[0])
    }

    func selectSpaceCreationDisplay(at index: Int) {
        guard !isLauncherBusy,
              filteredSpaceCreationDisplays.indices.contains(index) else { return }
        isKeyboardSelection = true
        spaceCreationDisplaySelectedIndex = index
        showSpaceCreationNamePrompt(for: filteredSpaceCreationDisplays[index])
    }

    private func showSpaceCreationNamePrompt(for display: SpaceCreationDisplay) {
        isSpaceCreationDisplayMenuOpen = false
        spaceCreationTargetDisplay = display
        if !managerSpaceID(spaceCreationPreferredAnchorSpaceID, belongsTo: display.id) {
            spaceCreationPreferredAnchorSpaceID = nil
        }
        renameInputText = ""
        submenuSearchQuery = ""
        isSpaceCreationNameMenuOpen = true
    }

    private func managerSpaceID(_ spaceID: String?, belongsTo displayID: String) -> Bool {
        guard let spaceID else { return false }
        return AppDelegate.shared.spaceManager?.spaceNameDict.contains {
            $0.id == spaceID && $0.displayID == displayID
        } == true
    }

    func executeCreateSpaceSubmenu() {
        guard !isLauncherBusy,
              isSpaceCreationNameMenuOpen,
              let display = spaceCreationTargetDisplay else {
            return
        }

        let name = renameInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        isSpaceCreationNameMenuOpen = false
        submenuSearchQuery = ""
        let preferredAnchorSpaceID = spaceCreationPreferredAnchorSpaceID
        let anchorSpaceID = managerSpaceID(preferredAnchorSpaceID, belongsTo: display.id)
            ? preferredAnchorSpaceID
            : SpaceHelper.getCurrentSpaceID(for: display.id)
        createSpace(on: display, named: name, after: anchorSpaceID)
    }

    private func createSpace(on display: SpaceCreationDisplay, named name: String, after anchorSpaceID: String?) {
        isSpaceCreationDisplayMenuOpen = false
        isSpaceCreationNameMenuOpen = false
        submenuSearchQuery = ""
        isCreatingSpace = true

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isCreatingSpace = false }

            do {
                let managedSpaceID = try await SpaceCreationService.shared.createSpace(on: display)
                guard let manager = AppDelegate.shared.spaceManager else { return }
                let managedID = String(managedSpaceID)
                var createdSpace: DesktopSpace?
                manager.refreshSpaceState()
                for _ in 0..<50 {
                    if let space = manager.spaceNameDict.first(where: { $0.id == managedID }) {
                        createdSpace = space
                        break
                    }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }

                guard let createdSpace else {
                    DiagnosticEventLog.shared.record(
                        subsystem: "Launcher",
                        level: "warning",
                        "Created Space was not synchronized into SpaceManager: id=\(managedID), knownIDs=\(manager.spaceNameDict.map(\.id).joined(separator: ","))"
                    )
                    HUDWindowController.shared.show(
                        message: String(localized: "The Space was created, but DesktopRenamer has not synchronized it yet."),
                        style: .failure
                    )
                    return
                }

                manager.renameSpace(managedID, to: name)
                let createdDisplayID = createdSpace.displayID
                let placement = await self.placeCreatedSpace(
                    managedID,
                    after: anchorSpaceID,
                    on: createdDisplayID,
                    using: manager
                )
                if case .failure(let message) = placement {
                    DiagnosticEventLog.shared.record(
                        subsystem: "Launcher",
                        level: "warning",
                        "Created Space was named but could not be placed beside its anchor: id=\(managedID), anchor=\(anchorSpaceID ?? "nil"), error=\(message)"
                    )
                    HUDWindowController.shared.show(
                        message: String(localized: "The Space was created and named, but its position could not be updated."),
                        style: .failure
                    )
                }

                manager.refreshSpaceState()
                if case .success = placement {
                    await self.waitForSpaceOrderRefresh(
                        on: createdDisplayID,
                        expectedSpaceID: managedID,
                        after: anchorSpaceID,
                        using: manager
                    )
                }

                self.spaceCreationDisplayTargets = []
                self.spaceCreationTargetDisplay = nil
                self.spaceCreationPreferredAnchorSpaceID = nil
                self.renameInputText = ""
                self.loadData()

                guard let updatedSpace = manager.spaceNameDict.first(where: { $0.id == managedID }) else {
                    return
                }
                let target = SpaceGroup(
                    id: managedID,
                    name: manager.getSpaceName(managedID),
                    displayName: self.getDisplayName(for: updatedSpace.displayID),
                    num: updatedSpace.num,
                    isFullscreen: false,
                    appPath: updatedSpace.appPath,
                    displayID: updatedSpace.displayID
                )
                if let stagingWindow = self.stagingWindow {
                    self.completeStagedWindowMove(stagingWindow, to: target)
                } else {
                    self.requestCurrentFieldFocus()
                }
            } catch {
                self.isSpaceCreationNameMenuOpen = false
                self.spaceCreationDisplayTargets = []
                self.spaceCreationTargetDisplay = nil
                self.spaceCreationPreferredAnchorSpaceID = nil
                self.renameInputText = ""
                AppDelegate.shared.spaceManager?.refreshSpaceState()
                HUDWindowController.shared.show(
                    message: self.spaceCreationFailureMessage(for: error),
                    style: .failure
                )
                self.requestCurrentFieldFocus()
            }
        }
    }

    private func placeCreatedSpace(
        _ spaceID: String,
        after anchorSpaceID: String?,
        on displayID: String,
        using manager: SpaceManager
    ) async -> SpaceRearrangementService.Result {
        let orderedSpaceIDs = manager.spaceNameDict
            .filter { $0.displayID == displayID }
            .map(\.id)
        guard let sourceIndex = orderedSpaceIDs.firstIndex(of: spaceID),
              let anchorSpaceID,
              let anchorIndex = orderedSpaceIDs.firstIndex(of: anchorSpaceID) else {
            return .failure(String(localized: "The current Space could not be identified."))
        }

        if sourceIndex == anchorIndex + 1 {
            return .success
        }

        if anchorIndex + 1 < orderedSpaceIDs.count {
            let nextSpaceID = orderedSpaceIDs[anchorIndex + 1]
            guard nextSpaceID != spaceID else { return .success }
            return await withCheckedContinuation { continuation in
                SpaceRearrangementService.shared.rearrange(
                    sourceID: spaceID,
                    before: nextSpaceID,
                    orderedSpaceIDs: orderedSpaceIDs,
                    displayID: displayID
                ) { result in
                    continuation.resume(returning: result)
                }
            }
        }

        return await withCheckedContinuation { continuation in
            SpaceRearrangementService.shared.rearrangeToEnd(
                sourceID: spaceID,
                orderedSpaceIDs: orderedSpaceIDs,
                displayID: displayID
            ) { result in
                continuation.resume(returning: result)
            }
        }
    }

    private func waitForSpaceOrderRefresh(
        on displayID: String,
        expectedSpaceID: String,
        after anchorSpaceID: String?,
        using manager: SpaceManager
    ) async {
        for _ in 0..<20 {
            let orderedIDs = manager.spaceNameDict
                .filter { $0.displayID == displayID }
                .map(\.id)
            if let anchorSpaceID,
               let anchorIndex = orderedIDs.firstIndex(of: anchorSpaceID),
               orderedIDs.indices.contains(anchorIndex + 1),
               orderedIDs[anchorIndex + 1] == expectedSpaceID {
                return
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private func spaceCreationFailureMessage(for error: Error) -> String {
        switch error {
        case SpaceCreationService.Failure.accessibilityRequired:
            let permissionName = String(localized: PermissionManager.accessibilityPermissionLabel)
            return String(
                format: String(localized: "Allow DesktopRenamer access to %@ in System Settings to create a Space."),
                permissionName
            )
        case SpaceCreationService.Failure.controlsUnavailable:
            return String(localized: "Mission Control's add Space control could not be reached.")
        case SpaceCreationService.Failure.snapshotUnavailable:
            return String(localized: "The current Space layout could not be read.")
        case SpaceCreationService.Failure.creationUnconfirmed:
            return String(localized: "The Space may have been created. Check the Space list before trying again.")
        case SpaceCreationService.Failure.operationInProgress:
            return String(localized: "Another Space creation is in progress.")
        default:
            return String(localized: "The Space could not be created.")
        }
    }

    private func launcherSpaceName(for space: DesktopSpace) -> String {
        guard !space.customName.isEmpty else {
            return String(format: String(localized: "Space %lld"), space.num)
        }
        return space.customName
    }

    func showRenameSubmenu(for space: SpaceGroup) {
        guard !space.isFullscreen else { return }
        renameInputText = space.name
        submenuSearchQuery = ""
        isKeyboardSelection = true
        renameTargetSpace = space
    }

    func dismissRenameSubmenu() {
        renameTargetSpace = nil
    }

    func executeRenameSubmenu() {
        guard !isLauncherBusy,
              let space = renameTargetSpace,
              let manager = AppDelegate.shared.spaceManager else {
            return
        }

        let newName = renameInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty else { return }

        manager.renameSpace(space.id, to: newName)
        dismissRenameSubmenu()
        loadData()
        if let stagingWindow {
            let renamedSpace = SpaceGroup(
                id: space.id,
                name: newName,
                displayName: space.displayName,
                num: space.num,
                isFullscreen: space.isFullscreen,
                appPath: space.appPath,
                displayID: space.displayID
            )
            completeStagedWindowMove(stagingWindow, to: renamedSpace)
            return
        }
        requestCurrentFieldFocus()
    }

    func toggleSelectedSwitchDesktopSpaceLock() {
        guard !isLauncherBusy,
              activeCommand?.type == .switchToDesktop,
              !isSubmenuOpen,
              let manager = AppDelegate.shared.spaceManager else {
            return
        }

        let spaces = filteredSpaces
        guard spaces.indices.contains(selectedRowIndex) else { return }
        let space = spaces[selectedRowIndex]
        guard !space.isFullscreen else { return }

        _ = manager.toggleLockSpace(space.id)
        loadData()
        requestLauncherFieldFocus()
    }
}
