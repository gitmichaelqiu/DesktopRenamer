import AppKit
import Foundation
import SwiftUI

@MainActor
extension LauncherViewModel {

    func executeBatchMove() {
        guard !stagedMoves.isEmpty else { return }
        batchExecutionTask?.cancel()
        isExecutingBatchMove = true
        incrementCommandFrequency(LauncherCommandType.batchMoveWindows.rawValue)
        
        let actions = Array(stagedMoves.values)
        let originalSpaceByDisplay: [String: String] = Dictionary(
            uniqueKeysWithValues: SpaceHelper.getAllDisplayUUIDs().compactMap { displayID in
                guard let spaceID = SpaceHelper.getCurrentSpaceID(for: displayID) else {
                    return nil
                }
                return (displayID, spaceID)
            }
        )
        DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "executeBatchMove: Starting batch move. Actions count=\(actions.count), originalSpaces=\(originalSpaceByDisplay)")

        // Raycast dismisses its action panel before beginning the batch. Keep
        // the native panel out of WindowServer's hit-test stack while the
        // shared synthetic drag module captures each window.
        closeLauncher()
        HUDWindowController.shared.showProgress(
            message: String(localized: "Executing batch window moves..."),
            appIcon: actions.first.flatMap { NSRunningApplication(processIdentifier: $0.window.pid)?.icon }
        )
        
        batchExecutionTask = Task { [weak self] in
            guard let self else { return }
            var failedActions: [BatchStagedAction] = []
            defer {
                self.isExecutingBatchMove = false
                self.stagedMoves.removeAll()
                self.batchExecutionTask = nil
                self.requestLauncherFieldFocus()
            }

            do {
            // Raycast awaits dismissal before it begins the first source-space
            // switch. Give WindowServer the same brief handoff after the
            // native panel is ordered out.
            try await Task.sleep(nanoseconds: 200_000_000)

            // Resolve pending destinations only after batch execution begins.
            // Because they are derived from staged actions, an unstaged final
            // window leaves no pending creation to perform here.
            var pendingByID: [UUID: PendingSpaceCreation] = [:]
            for pending in actions.compactMap(\.pendingSpaceCreation) {
                pendingByID[pending.id] = pending
            }
            let pendingCreations = pendingByID.values.sorted {
                if $0.createdAt != $1.createdAt {
                    return $0.createdAt < $1.createdAt
                }
                return $0.id.uuidString < $1.id.uuidString
            }
            var createdSpacesByPendingID: [UUID: SpaceGroup] = [:]
            for pending in pendingCreations {
                HUDWindowController.shared.showProgress(
                    message: String(format: String(localized: "Creating Space: %@"), pending.name),
                    appIcon: actions.first.flatMap {
                        NSRunningApplication(processIdentifier: $0.window.pid)?.icon
                    }
                )
                do {
                    let preparedSpace = try await self.createAndPrepareSpace(
                        on: pending.display,
                        named: pending.name,
                        placement: .end
                    )
                    createdSpacesByPendingID[pending.id] = preparedSpace.space
                } catch {
                    let dependentActions = actions.filter {
                        $0.pendingSpaceCreation?.id == pending.id
                    }
                    failedActions.append(contentsOf: dependentActions)
                    AppDelegate.shared.spaceManager?.refreshSpaceState()
                    DiagnosticEventLog.shared.record(
                        subsystem: "Launcher",
                        level: "warning",
                        "executeBatchMove: Could not create pending Space name=\(pending.name), display=\(pending.display.id), dependentWindowIDs=\(dependentActions.map { String($0.window.id) }.joined(separator: ",")), error=\(error)"
                    )
                }
            }

            let executableActions: [BatchStagedAction] = actions.compactMap { action in
                guard let pending = action.pendingSpaceCreation else { return action }
                guard let targetSpace = createdSpacesByPendingID[pending.id] else { return nil }

                let resolvedActionType: BatchStagedActionType
                switch action.actionType {
                case .move:
                    resolvedActionType = .move(targetSpace: targetSpace)
                case .restoreTo:
                    resolvedActionType = .restoreTo(targetSpace: targetSpace)
                default:
                    failedActions.append(action)
                    return nil
                }
                return BatchStagedAction(window: action.window, actionType: resolvedActionType)
            }
            if !pendingCreations.isEmpty {
                self.loadData()
            }

            // 1. Filter space-move actions
            let spaceMoveActions = executableActions.filter {
                switch $0.actionType {
                case .move, .restoreTo: return true
                default: return false
                }
            }
            
            // 2. Filter static actions
            let staticActions = executableActions.filter {
                switch $0.actionType {
                case .move, .restoreTo: return false
                default: return true
                }
            }
            
            // 3. Execute space moves one source Space at a time, matching
            // Raycast's batch flow. The window list is a snapshot, so the
            // coordinator still re-resolves each window's source Space
            // against WindowServer immediately before moving it.
            if !spaceMoveActions.isEmpty {
                var sourceOrder: [String] = []
                var actionsBySource: [String: [BatchStagedAction]] = [:]
                for action in spaceMoveActions {
                    let sourceID = action.window.space.id
                    if actionsBySource[sourceID] == nil {
                        sourceOrder.append(sourceID)
                    }
                    actionsBySource[sourceID, default: []].append(action)
                }

                for sourceID in sourceOrder {
                    guard let sourceActions = actionsBySource[sourceID] else { continue }

                    // Give Mission Control the same source-space settle time
                    // as Raycast before the first drag in this group. The
                    // coordinator performs its own authoritative source
                    // resolution for stale window-list entries.
                    if let manager = AppDelegate.shared.spaceManager,
                       let sourceSpace = manager.spaceNameDict.first(where: { $0.id == sourceID }) {
                        if SpaceHelper.getCurrentSpaceID(for: sourceSpace.displayID) != sourceID {
                            manager.switchToSpace(sourceSpace, forceInstant: true, isManual: false)
                        }
                        try await Task.sleep(nanoseconds: 600_000_000)
                    }

                    for action in sourceActions {
                        let targetSpaceID: String

                        self.showBatchActionProgress(for: action)

                        switch action.actionType {
                        case .move(let space):
                            targetSpaceID = space.id
                        case .restoreTo(let space):
                            targetSpaceID = space.id
                        default:
                            continue
                        }

                        DiagnosticEventLog.shared.record(
                            subsystem: "Launcher",
                            level: "info",
                            "executeBatchMove: Move window id=\(action.window.id) from cached space=\(action.window.space.id) to space=\(targetSpaceID)"
                        )
                        let moved = await WindowActionCoordinator.moveWindow(
                            windowID: action.window.id,
                            pid: action.window.pid,
                            fromSpaceID: action.window.space.id,
                            targetSpaceID: targetSpaceID,
                            wasMinimized: action.window.isMinimized,
                            wasHidden: action.window.isHidden
                        )
                        if moved {
                            // Match Raycast's delay between move completion and
                            // the next operation/original-Space restoration.
                            await WindowActionCoordinator.waitForMoveToSettle(
                                isFullscreen: action.window.space.isFullscreen,
                                batch: true
                            )
                        } else {
                            failedActions.append(action)
                            DiagnosticEventLog.shared.record(
                                subsystem: "Launcher",
                                level: "warning",
                                "executeBatchMove: Failed to move window id=\(action.window.id) to space=\(targetSpaceID)"
                            )
                        }
                    }
                }
            }
            
            // 4. Execute other actions (Close, Minimize, Hide, Fullscreen, Quit, Unminimize, Unhide)
            for action in staticActions {
                self.showBatchActionProgress(for: action)
                let windowSpaceID = action.window.space.id
                let isFullscreenWindow = action.window.space.isFullscreen
                let requiresAX = (action.actionType == .close || action.actionType == .minimize || action.actionType == .unminimize || action.actionType == .enterFullScreen || action.actionType == .exitFullScreen || (action.actionType == .hide && isFullscreenWindow))
                
                DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "executeBatchMove: Static action: type=\(action.actionType.description), window id=\(action.window.id), app=\(action.window.ownerName), requiresAX=\(requiresAX)")

                if action.actionType == .quit {
                    self.removeApplicationWindowsFromList(pid: action.window.pid)
                }
                
                // If the target window is on a different space, switch to its space first so AX APIs can access it.
                if requiresAX,
                   let manager = AppDelegate.shared.spaceManager,
                   SpaceHelper.getCurrentSpaceID(for: action.window.space.displayID) != windowSpaceID,
                   let spaceObj = manager.spaceNameDict.first(where: { $0.id == windowSpaceID }) {
                    manager.switchToSpace(spaceObj, forceInstant: true, isManual: false)
                    try await Task.sleep(nanoseconds: 600_000_000) // 0.6s settle time
                }
                
                // Un-fullscreen first if the window is currently fullscreen and the action requires it
                if isFullscreenWindow && (action.actionType == .close || action.actionType == .minimize || action.actionType == .hide) {
                    var axWindow = SpaceHelper.getAXWindow(id: action.window.id, pid: action.window.pid)
                    if axWindow == nil {
                        if let app = NSRunningApplication(processIdentifier: action.window.pid) {
                            app.activate(options: .activateIgnoringOtherApps)
                            try await Task.sleep(nanoseconds: 400_000_000)
                            axWindow = SpaceHelper.getAXWindow(id: action.window.id, pid: action.window.pid)
                        }
                    }
                    if let targetAXWindow = axWindow {
                        AXUIElementSetAttributeValue(targetAXWindow, "AXFullScreen" as CFString, false as CFTypeRef)
                        try await Task.sleep(nanoseconds: 1_200_000_000) // Wait for exit-fullscreen animation to settle
                    }
                }
                
                var actionSucceeded = true
                switch action.actionType {
                case .close:
                    var axWindow = SpaceHelper.getAXWindow(id: action.window.id, pid: action.window.pid)
                    if axWindow == nil {
                        if let app = NSRunningApplication(processIdentifier: action.window.pid) {
                            app.activate(options: .activateIgnoringOtherApps)
                            try await Task.sleep(nanoseconds: 400_000_000)
                            axWindow = SpaceHelper.getAXWindow(id: action.window.id, pid: action.window.pid)
                        }
                    }
                    actionSucceeded = false
                    if let targetAXWindow = axWindow {
                        var closeButtonRef: CFTypeRef?
                        if AXUIElementCopyAttributeValue(targetAXWindow, kAXCloseButtonAttribute as CFString, &closeButtonRef) == .success,
                           let closeButton = closeButtonRef,
                           CFGetTypeID(closeButton) == AXUIElementGetTypeID() {
                            // The Core Foundation type check guarantees this bridge.
                            let closeButtonElement = closeButton as! AXUIElement
                            actionSucceeded = AXUIElementPerformAction(closeButtonElement, kAXPressAction as CFString) == .success
                        }
                    }
                case .minimize:
                    actionSucceeded = await minimizeWindow(action.window)
                case .hide:
                    if let app = NSRunningApplication(processIdentifier: action.window.pid) {
                        actionSucceeded = await setApplicationHidden(true, for: app)
                    } else {
                        actionSucceeded = false
                    }
                case .enterFullScreen:
                    var axWindow = SpaceHelper.getAXWindow(id: action.window.id, pid: action.window.pid)
                    if axWindow == nil {
                        if let app = NSRunningApplication(processIdentifier: action.window.pid) {
                            app.activate(options: .activateIgnoringOtherApps)
                            try await Task.sleep(nanoseconds: 400_000_000)
                            axWindow = SpaceHelper.getAXWindow(id: action.window.id, pid: action.window.pid)
                        }
                    }
                    actionSucceeded = false
                    if let targetAXWindow = axWindow {
                        actionSucceeded = AXUIElementSetAttributeValue(targetAXWindow, "AXFullScreen" as CFString, true as CFTypeRef) == .success
                        try await Task.sleep(nanoseconds: 1_000_000_000)
                    }
                case .exitFullScreen:
                    var axWindow = SpaceHelper.getAXWindow(id: action.window.id, pid: action.window.pid)
                    if axWindow == nil {
                        if let app = NSRunningApplication(processIdentifier: action.window.pid) {
                            app.activate(options: .activateIgnoringOtherApps)
                            try await Task.sleep(nanoseconds: 400_000_000)
                            axWindow = SpaceHelper.getAXWindow(id: action.window.id, pid: action.window.pid)
                        }
                    }
                    actionSucceeded = false
                    if let targetAXWindow = axWindow {
                        actionSucceeded = AXUIElementSetAttributeValue(targetAXWindow, "AXFullScreen" as CFString, false as CFTypeRef) == .success
                        try await Task.sleep(nanoseconds: 1_000_000_000)
                    }
                case .quit:
                    actionSucceeded = NSRunningApplication(processIdentifier: action.window.pid)?.terminate() ?? false
                case .unminimize:
                    if let axWindow = SpaceHelper.getAXWindow(id: action.window.id, pid: action.window.pid) {
                        actionSucceeded = await setWindowMinimized(false, for: axWindow)
                    } else {
                        actionSucceeded = false
                    }
                case .unhide:
                    if let app = NSRunningApplication(processIdentifier: action.window.pid) {
                        actionSucceeded = await setApplicationHidden(false, for: app)
                    } else {
                        actionSucceeded = false
                    }
                default:
                    break
                }
                if !actionSucceeded {
                    failedActions.append(action)
                    DiagnosticEventLog.shared.record(
                        subsystem: "Launcher",
                        level: "warning",
                        "executeBatchMove: Static action failed: type=\(action.actionType.description), window id=\(action.window.id)"
                    )
                }
                try await Task.sleep(nanoseconds: 150_000_000) // 150ms delay between commands
            }
            
            DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "executeBatchMove: Finished batch move execution.")
            if let manager = AppDelegate.shared.spaceManager {
                if manager.returnToOriginalAfterBatchMove {
                    await WindowActionCoordinator.restoreOriginalSpaces(originalSpaceByDisplay, using: manager)
                } else if let lastMoveAction = spaceMoveActions.last {
                    let lastTargetSpaceID: String
                    switch lastMoveAction.actionType {
                    case .move(let space), .restoreTo(let space):
                        lastTargetSpaceID = space.id
                    default:
                        lastTargetSpaceID = ""
                    }
                    if !lastTargetSpaceID.isEmpty,
                       let targetSpace = manager.spaceNameDict.first(where: { $0.id == lastTargetSpaceID }) {
                        manager.switchToSpace(targetSpace, forceInstant: true, isManual: false)
                    }
                }
            }
            
            let failedOperationCount = failedActions.count
            let completedOperationCount = actions.count - failedOperationCount
            if failedOperationCount == 0 {
                HUDWindowController.shared.show(
                    message: String(format: String(localized: "Completed %lld operation(s)"), completedOperationCount),
                    style: .success,
                    statusTint: .success
                )
            } else {
                HUDWindowController.shared.show(
                    message: String(format: String(localized: "Completed %lld operation(s), skipped %lld"), completedOperationCount, failedOperationCount),
                    style: .warning,
                    statusTint: .failure,
                    actionDetails: failedActions.map(makeHUDActionDetail(for:))
                )
            }
            self.closeLauncher()
            } catch {
                DiagnosticEventLog.shared.record(
                    subsystem: "Launcher",
                    level: "info",
                    "executeBatchMove: Cancelled or interrupted (\(error))."
                )
                if let manager = AppDelegate.shared.spaceManager {
                    await WindowActionCoordinator.restoreOriginalSpaces(originalSpaceByDisplay, using: manager)
                }
                HUDWindowController.shared.show(
                    message: String(localized: "Batch operations cancelled."),
                    style: .failure
                )
            }
        }
    }

    private func showBatchActionProgress(for action: BatchStagedAction) {
        let appName = action.window.ownerName.isEmpty ? action.window.title : action.window.ownerName
        let message: String

        switch action.actionType {
        case .move(let targetSpace), .restoreTo(let targetSpace):
            message = String(format: String(localized: "Moving %@ to %@"), appName, targetSpace.name)
        case .close:
            message = String(format: String(localized: "Closing %@"), appName)
        case .minimize:
            message = String(format: String(localized: "Minimizing %@"), appName)
        case .hide:
            message = String(format: String(localized: "Hiding %@"), appName)
        case .enterFullScreen:
            message = String(format: String(localized: "Entering Full Screen for %@"), appName)
        case .exitFullScreen:
            message = String(format: String(localized: "Exiting Full Screen for %@"), appName)
        case .quit:
            message = String(format: String(localized: "Quitting %@"), appName)
        case .unminimize:
            message = String(format: String(localized: "Unminimizing %@"), appName)
        case .unhide:
            message = String(format: String(localized: "Unhiding %@"), appName)
        }

        HUDWindowController.shared.showProgress(
            message: message,
            appIcon: NSRunningApplication(processIdentifier: action.window.pid)?.icon
        )
    }

    private func makeHUDActionDetail(for action: BatchStagedAction) -> HUDActionDetail {
        let appName = action.window.ownerName.isEmpty ? action.window.title : action.window.ownerName
        let windowTitle = action.window.title
        let subject = !windowTitle.isEmpty && windowTitle != appName
            ? String(format: String(localized: "%@: %@"), appName, windowTitle)
            : appName
        let actionName: String

        switch action.actionType {
        case .move(let targetSpace):
            actionName = String(format: String(localized: "Move to %@"), targetSpace.name)
        case .restoreTo(let targetSpace):
            actionName = String(format: String(localized: "Restore to %@"), targetSpace.name)
        case .close:
            actionName = String(localized: "Close")
        case .minimize:
            actionName = String(localized: "Minimize")
        case .hide:
            actionName = String(localized: "Hide")
        case .enterFullScreen:
            actionName = String(localized: "Enter Full Screen")
        case .exitFullScreen:
            actionName = String(localized: "Exit Full Screen")
        case .quit:
            actionName = String(localized: "Quit")
        case .unminimize:
            actionName = String(localized: "Unminimize")
        case .unhide:
            actionName = String(localized: "Unhide")
        }

        return HUDActionDetail(
            text: String(format: String(localized: "%@ — %@ failed"), subject, actionName),
            appIcon: NSRunningApplication(processIdentifier: action.window.pid)?.icon
        )
    }

}
