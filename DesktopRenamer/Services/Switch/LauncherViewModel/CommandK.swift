import AppKit
import Foundation
import SwiftUI

enum LauncherCommandKAction: Equatable {
    case moveWindow
    case moveWindowTo
    case window(BatchStagedActionType)
    case space(LauncherSpaceAction)
    case confirmCloseSpace
    case cancelCloseSpace

    var description: String {
        switch self {
        case .moveWindow:
            return "Move Window"
        case .moveWindowTo:
            return "Move to..."
        case .window(let action):
            return action.description
        case .space(let action):
            return action.description
        case .confirmCloseSpace:
            return String(localized: "Close")
        case .cancelCloseSpace:
            return String(localized: "Cancel")
        }
    }

    var shortcutText: String {
        switch self {
        case .moveWindow:
            return "⌘⇧T"
        case .moveWindowTo:
            return "⌘T"
        case .window(let action):
            switch action {
            case .close: return "⌃⇧W"
            case .minimize, .unminimize: return "⌃⇧M"
            case .hide, .unhide: return "⌃⇧H"
            case .enterFullScreen, .exitFullScreen: return "⌃⇧F"
            case .quit: return "⌃⇧Q"
            case .move, .restoreTo: return ""
            }
        case .space(let action):
            switch action {
            case .movePreviouslyActiveWindow:
                return "⌥↵"
            case .toggleLock:
                return "⌘L"
            case .restoreMovedWindows:
                return "⌘Z"
            case .rename:
                return "⌘R"
            case .close:
                return "⌘W"
            case .createSpace:
                return "⌘N"
            case .moveLeft:
                return "⌘⇧←"
            case .moveRight:
                return "⌘⇧→"
            case .moveUp:
                return "⌘⇧↑"
            case .moveDown:
                return "⌘⇧↓"
            }
        case .confirmCloseSpace, .cancelCloseSpace:
            return ""
        }
    }
}

@MainActor
extension LauncherViewModel {

    func isWindowMinimizedOrAppHidden(_ window: WindowEntry) -> (minimized: Bool, hidden: Bool) {
        var isMin = false
        var isHid = false
        
        if let app = NSRunningApplication(processIdentifier: window.pid) {
            isHid = app.isHidden
        }
        
        if let axWindow = SpaceHelper.getAXWindow(id: window.id, pid: window.pid) {
            var minimizedRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(axWindow, kAXMinimizedAttribute as CFString, &minimizedRef) == .success,
               let isMinimized = minimizedRef as? Bool {
                isMin = isMinimized
            }
        }
        
        // Hiding an app can leave its windows' accessibility minimized state
        // set. Treat hidden as the active state so the launcher offers Unhide
        // and Minimize, rather than presenting both inverse actions.
        return (minimized: isMin && !isHid, hidden: isHid)
    }

    func getAvailableCommandKActions(for window: WindowEntry) -> [BatchStagedActionType] {
        let (minimized, hidden) = isWindowMinimizedOrAppHidden(window)
        let isFS = window.space.isFullscreen
        let fullscreenAction: BatchStagedActionType = isFS ? .exitFullScreen : .enterFullScreen
        
        var actions: [BatchStagedActionType] = []
        actions.append(.close)
        if minimized {
            actions.append(.unminimize)
        }
        if hidden {
            actions.append(.unhide)
        }
        if !minimized {
            actions.append(.minimize)
        }
        if !hidden {
            actions.append(.hide)
        }
        actions.append(fullscreenAction)
        actions.append(.quit)
        
        return actions
    }
    
    var commandKActions: [LauncherCommandKAction] {
        if closeSpaceConfirmationTarget != nil {
            return [.confirmCloseSpace, .cancelCloseSpace]
        }

        if let space = commandKTargetSpace {
            return filterCommandKActions(
                spaceActions(for: space, isHorizontal: isBottomBarFocused),
                query: submenuSearchQuery
            )
        }

        guard let window = commandKTargetWindow else { return [] }
        var available: [LauncherCommandKAction] = []
        if activeCommand?.type == .listWindows,
           !showWindowsWhenLauncherOpens || stagedMoves[window.id] == nil {
            available.append(.moveWindowTo)
            if !showWindowsWhenLauncherOpens {
                available.append(.moveWindow)
            }
        }
        available.append(contentsOf: getAvailableCommandKActions(for: window).map { .window($0) })
        return filterCommandKActions(available, query: submenuSearchQuery)
    }

    private func spaceActions(for space: SpaceGroup, isHorizontal: Bool) -> [LauncherCommandKAction] {
        let createSpaceAction: [LauncherCommandKAction] = [.space(.createSpace)]
        let rearrangementActions: [LauncherCommandKAction] = isHorizontal
            ? [.space(.moveLeft), .space(.moveRight)]
            : [.space(.moveUp), .space(.moveDown)]

        guard !space.isFullscreen else { return createSpaceAction + rearrangementActions }

        let isLocked = AppDelegate.shared.spaceManager?.lockedSpaceIDs.contains(space.id) == true
        let movedWindowsCount = AppDelegate.shared.spaceManager?.movedWindowsOriginalSpaces.count ?? 0
        var actions: [LauncherCommandKAction] = [
            .space(.movePreviouslyActiveWindow),
            .space(.toggleLock(isLocked: isLocked)),
            .space(.restoreMovedWindows(count: movedWindowsCount)),
            .space(.rename),
        ]
        if canCloseSpace(space) {
            actions.append(.space(.close))
        }
        actions.append(.space(.createSpace))
        return actions + rearrangementActions
    }

    private func canCloseSpace(_ space: SpaceGroup) -> Bool {
        guard let manager = AppDelegate.shared.spaceManager else { return false }
        let regularSpaces = manager.spaceNameDict.filter {
            $0.displayID == space.displayID && !$0.isFullscreen
        }
        guard regularSpaces.count > 1 else { return false }

        let activeSpaceID = manager.currentSpaceByDisplay[space.displayID]
            ?? (space.displayID == manager.currentDisplayID ? manager.currentSpaceUUID : nil)
        guard let activeSpaceID else { return false }
        return activeSpaceID != space.id
    }

    func filterCommandKActions(_ actions: [LauncherCommandKAction], query: String) -> [LauncherCommandKAction] {
        guard !query.isEmpty else { return actions }
        return actions.filter {
            commandKActionLabel($0).localizedCaseInsensitiveContains(query) ||
            $0.description.localizedCaseInsensitiveContains(query)
        }
    }

    var selectedSwitchDesktopSpace: SpaceGroup? {
        guard activeCommand?.type == .switchToDesktop else { return nil }
        let spaces = filteredSpaces
        guard spaces.indices.contains(selectedRowIndex) else { return nil }
        return spaces[selectedRowIndex]
    }

    func commandKActionLabel(_ action: LauncherCommandKAction) -> String {
        switch action {
        case .moveWindow:
            return NSLocalizedString("Move Window", comment: "")
        case .moveWindowTo:
            return NSLocalizedString("Move to...", comment: "")
        case .window(let action):
            switch action {
            case .close: return NSLocalizedString("Close", comment: "")
            case .minimize: return NSLocalizedString("Minimize", comment: "")
            case .hide: return NSLocalizedString("Hide", comment: "")
            case .unminimize: return NSLocalizedString("Unminimize", comment: "")
            case .unhide: return NSLocalizedString("Unhide", comment: "")
            case .enterFullScreen: return NSLocalizedString("Enter Full Screen", comment: "")
            case .exitFullScreen: return NSLocalizedString("Exit Full Screen", comment: "")
            case .quit: return NSLocalizedString("Quit", comment: "")
            case .restoreTo(let space):
                return space.name.isEmpty
                    ? NSLocalizedString("Restore to...", comment: "")
                    : String(format: NSLocalizedString("Restore to %@", comment: ""), space.name)
            case .move(let space):
                return space.name.isEmpty
                    ? NSLocalizedString("Move to...", comment: "")
                    : String(format: NSLocalizedString("Move to %@", comment: ""), space.name)
            }
        case .space(let action):
            switch action {
            case .movePreviouslyActiveWindow:
                return NSLocalizedString("Move Window", comment: "")
            case .toggleLock(let isLocked):
                return isLocked
                    ? NSLocalizedString("Unlock Space", comment: "")
                    : NSLocalizedString("Lock Space", comment: "")
            case .restoreMovedWindows(let count):
                let title = NSLocalizedString("Restore Moved Windows", comment: "")
                return "\(title) (\(count))"
            case .rename:
                return NSLocalizedString("Rename Space", comment: "")
            case .close:
                return NSLocalizedString("Close Space", comment: "Close a regular desktop Space")
            case .createSpace:
                return NSLocalizedString("Menu.CreateSpace", comment: "Create a new desktop Space")
            case .moveLeft:
                return NSLocalizedString("Move Space Left", comment: "")
            case .moveRight:
                return NSLocalizedString("Move Space Right", comment: "")
            case .moveUp:
                return NSLocalizedString("Move Space Up", comment: "")
            case .moveDown:
                return NSLocalizedString("Move Space Down", comment: "")
            }
        case .confirmCloseSpace:
            return NSLocalizedString("Close", comment: "")
        case .cancelCloseSpace:
            return NSLocalizedString("Cancel", comment: "")
        }
    }
    
    func showCommandKPanel(isKeyboardInitiated: Bool = true) {
        guard !isBottomBarFocused else { return }

        commandKMenuReturnState = nil
        spaceMenuReturnState = nil
        submenuSearchQuery = ""
        isKeyboardSelection = isKeyboardInitiated
        renameTargetSpace = nil
        commandKTargetWindow = nil
        commandKTargetSpace = nil
        if activeCommand?.type == .listWindows {
            let windows = filteredWindows
            let index = selectedRowIndex
            guard index >= 0 && index < windows.count else { return }
            commandKTargetWindow = windows[index]
            commandKSelectedIndex = 0
        } else if activeCommand?.type == .switchToDesktop {
            let spaces = filteredSpaces
            let index = selectedRowIndex
            guard spaces.indices.contains(index) else { return }
            commandKTargetSpace = spaces[index]
            commandKSelectedIndex = 0
        } else {
            let items = batchMoveSelectableItems
            let index = selectedRowIndex
            guard index >= 0 && index < items.count else { return }
            let selectedItem = items[index]
            
            switch selectedItem {
            case .staged:
                return
            case .unstaged(let window, _):
                commandKTargetWindow = window
                commandKSelectedIndex = 0
            }
        }
    }

    func showCommandKPanel(for space: SpaceGroup, isKeyboardInitiated: Bool = false) {
        commandKMenuReturnState = nil
        spaceMenuReturnState = nil
        submenuSearchQuery = ""
        isKeyboardSelection = isKeyboardInitiated
        renameTargetSpace = nil
        commandKTargetWindow = nil
        commandKTargetSpace = space
        commandKSelectedIndex = 0
    }

    func showCommandKPanel(for desktopSpace: DesktopSpace, isKeyboardInitiated: Bool = false) {
        #if DEBUG
        guard !isSimulatedExternalDisplaySpace(desktopSpace) else { return }
        #endif

        let space = currentSpaces.first(where: {
            $0.id == desktopSpace.id && $0.displayID == desktopSpace.displayID
        }) ?? SpaceGroup(
            id: desktopSpace.id,
            name: AppDelegate.shared.spaceManager?.getSpaceName(desktopSpace.id) ?? desktopSpace.customName,
            displayName: getDisplayName(for: desktopSpace.displayID),
            num: desktopSpace.num,
            isFullscreen: desktopSpace.isFullscreen,
            appPath: desktopSpace.appPath,
            displayID: desktopSpace.displayID
        )
        showCommandKPanel(for: space, isKeyboardInitiated: isKeyboardInitiated)
    }

    func showSelectedSpaceBarActions() {
        guard isBottomBarFocused,
              !isLauncherBusy,
              !isSubmenuOpen,
              let space = selectedSpaceBarSpaceGroup else {
            return
        }

        commandKMenuReturnState = nil
        spaceMenuReturnState = nil
        submenuSearchQuery = ""
        isKeyboardSelection = true
        commandKTargetWindow = nil
        commandKTargetSpace = space
    }

    func renameSelectedSpaceBarSpace() {
        guard isBottomBarFocused,
              !isLauncherBusy,
              !isSubmenuOpen,
              let space = selectedSpaceBarSpaceGroup else {
            return
        }

        showRenameSubmenu(for: space)
    }

    @discardableResult
    func handleCommandKActionShortcut(_ event: NSEvent) -> Bool {
        guard !isLauncherBusy, event.type == .keyDown else {
            return false
        }

        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let characters = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if isSpaceMenuOpen,
           stagingWindow != nil,
           !isCommandKPanelOpen,
           !isSpaceCreationDisplayMenuOpen,
           !isSpaceCreationNameMenuOpen,
           modifiers.contains(.command),
           modifiers.subtracting([.command, .numericPad, .function]).isEmpty,
           characters == "n" {
            spaceMenuSelectedIndex = spaceMenuSpaces.count
            executeSpaceMenuSelection()
            return true
        }

        let directSpace = commandKTargetSpace == nil && isBottomBarFocused && !isSubmenuOpen
        if let space = commandKTargetSpace ?? (directSpace ? selectedSpaceBarSpaceGroup : nil) {
            if modifiers.subtracting([.command, .numericPad, .function]).isEmpty,
               modifiers.contains(.command),
               characters == "n" {
                if directSpace {
                    beginSpaceCreation(relativeTo: space)
                } else {
                    executeSpaceActionFromCommandKMenu(.createSpace, for: space)
                }
                return true
            }

            let availableActions = directSpace
                ? spaceActions(for: space, isHorizontal: true)
                : commandKActions
            let spaceActions = availableActions.compactMap { item -> LauncherSpaceAction? in
                guard case .space(let action) = item else { return nil }
                return action
            }
            let action: LauncherSpaceAction?
            if modifiers.subtracting([.option, .numericPad, .function]).isEmpty,
               modifiers.contains(.option),
               [36, 76].contains(event.keyCode) {
                action = spaceActions.first { $0 == .movePreviouslyActiveWindow }
            } else {
                let hasCommand = modifiers.contains(.command)
                let hasShift = modifiers.contains(.shift)
                guard modifiers.subtracting([.command, .shift, .numericPad, .function]).isEmpty,
                      hasCommand else {
                    return false
                }

                if characters == "l" && !hasShift {
                    action = spaceActions.first {
                        if case .toggleLock = $0 { return true }
                        return false
                    }
                } else if characters == "z" && !hasShift {
                    action = spaceActions.first {
                        if case .restoreMovedWindows = $0 { return true }
                        return false
                    }
                } else if characters == "r" && !hasShift {
                    action = spaceActions.first { $0 == .rename }
                } else if characters == "w" && !hasShift {
                    action = spaceActions.first { $0 == .close }
                } else if hasShift && event.keyCode == (isBottomBarFocused ? 123 : 126) {
                    let direction: LauncherSpaceAction = isBottomBarFocused ? .moveLeft : .moveUp
                    action = spaceActions.first { $0 == direction }
                } else if hasShift && event.keyCode == (isBottomBarFocused ? 124 : 125) {
                    let direction: LauncherSpaceAction = isBottomBarFocused ? .moveRight : .moveDown
                    action = spaceActions.first { $0 == direction }
                } else {
                    return false
                }
            }

            guard let action else { return false }
            isKeyboardSelection = true
            if directSpace {
                executeSpaceAction(action, for: space)
            } else {
                guard let index = commandKActions.firstIndex(of: .space(action)) else { return false }
                commandKSelectedIndex = index
                executeCommandKAction()
            }
            return true
        }

        guard commandKTargetWindow != nil else { return false }
        let action: LauncherCommandKAction?

        if modifiers.subtracting([.command, .shift, .numericPad, .function]).isEmpty,
           modifiers.contains(.command),
           characters == "t" {
            if modifiers.contains(.shift) {
                guard !showWindowsWhenLauncherOpens else { return true }
                action = .moveWindow
            } else {
                action = .moveWindowTo
            }
        } else if modifiers.subtracting([.control, .shift, .numericPad, .function]).isEmpty,
                  modifiers.contains(.control),
                  modifiers.contains(.shift) {
            guard let window = commandKTargetWindow else { return false }
            switch characters {
            case "w": action = .window(.close)
            case "m":
                let state = isWindowMinimizedOrAppHidden(window)
                action = .window(state.minimized ? .unminimize : .minimize)
            case "h":
                let state = isWindowMinimizedOrAppHidden(window)
                action = .window(state.hidden ? .unhide : .hide)
            case "f":
                action = .window(window.space.isFullscreen ? .exitFullScreen : .enterFullScreen)
            case "q": action = .window(.quit)
            default: return false
            }
        } else {
            return false
        }

        guard let action,
              let index = commandKActions.firstIndex(of: action) else {
            return false
        }
        isKeyboardSelection = true
        commandKSelectedIndex = index
        executeCommandKAction()
        return true
    }
    
    func selectPreviousCommandKAction() {
        guard !isLauncherBusy else { return }

        let count = commandKActions.count
        if count > 0 {
            isKeyboardSelection = true
            let currentIndex = min(max(commandKSelectedIndex, 0), count - 1)
            commandKSelectedIndex = max(currentIndex - 1, 0)
        }
    }
    
    func selectNextCommandKAction() {
        guard !isLauncherBusy else { return }

        let count = commandKActions.count
        if count > 0 {
            isKeyboardSelection = true
            let currentIndex = min(max(commandKSelectedIndex, 0), count - 1)
            commandKSelectedIndex = min(currentIndex + 1, count - 1)
        }
    }
    
    func executeCommandKAction() {
        guard !isLauncherBusy else { return }
        let available = commandKActions
        guard commandKSelectedIndex >= 0 && commandKSelectedIndex < available.count else { return }
        let action = available[commandKSelectedIndex]

        if closeSpaceConfirmationTarget != nil {
            switch action {
            case .confirmCloseSpace:
                confirmCloseSpace()
            case .cancelCloseSpace:
                cancelCloseSpaceConfirmation()
            default:
                return
            }
            return
        }

        if let space = commandKTargetSpace {
            guard case .space(let spaceAction) = action else {
                commandKTargetSpace = nil
                return
            }
            executeSpaceActionFromCommandKMenu(spaceAction, for: space)
            return
        }

        guard let window = commandKTargetWindow else { return }
        
        DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "executeCommandKAction: window=\(window.title) (id=\(window.id)), action=\(action.description)")
        let isListWindows = activeCommand?.type == .listWindows
        switch action {
        case .moveWindow:
            guard isListWindows else { return }
            commandKTargetWindow = nil
            moveSelectedListWindowToCurrentDesktop()
        case .moveWindowTo:
            guard isListWindows else { return }
            let returnState = commandKMenuReturnStateForCurrentMenu()
            guard stageSelectedListWindowForMove() else { return }
            // Clear the action target only after the target-space state is
            // ready, so the overlay transitions directly to the space menu.
            commandKTargetWindow = nil
            commandKMenuReturnState = returnState
        case .window(let actionType):
            commandKTargetWindow = nil
            if isListWindows {
                if showWindowsWhenLauncherOpens {
                    stageListWindowAction(window, actionType: actionType)
                } else {
                    executeActionImmediately(window: window, actionType: actionType)
                }
            } else {
                let originalItems = batchMoveSelectableItems
                let originalIndex = selectedRowIndex
                stagedMoves[window.id] = BatchStagedAction(window: window, actionType: actionType)
                restoreBatchMoveSelection(
                    afterActingOn: originalIndex,
                    in: originalItems
                )
            }
        case .space:
            break
        case .confirmCloseSpace, .cancelCloseSpace:
            break
        }
    }

    private func commandKMenuReturnStateForCurrentMenu() -> LauncherCommandKMenuReturnState? {
        guard isCommandKPanelOpen else { return nil }
        let actions = commandKActions
        let selectedAction = actions.indices.contains(commandKSelectedIndex)
            ? actions[commandKSelectedIndex]
            : nil
        return LauncherCommandKMenuReturnState(
            targetWindow: commandKTargetWindow,
            targetSpace: commandKTargetSpace,
            selectedAction: selectedAction,
            selectedIndex: commandKSelectedIndex,
            searchQuery: submenuSearchQuery
        )
    }

    private func executeSpaceActionFromCommandKMenu(_ action: LauncherSpaceAction, for space: SpaceGroup) {
        let returnsToMenu = action == .rename || action == .createSpace || action == .close
        let returnState = returnsToMenu ? commandKMenuReturnStateForCurrentMenu() : nil
        commandKTargetSpace = nil
        executeSpaceAction(action, for: space)

        guard let returnState else {
            commandKMenuReturnState = nil
            return
        }

        commandKMenuReturnState = returnState
        let didOpenNestedSubmenu = renameTargetSpace != nil ||
            closeSpaceConfirmationTarget != nil ||
            isSpaceCreationDisplayMenuOpen ||
            isSpaceCreationNameMenuOpen
        if !didOpenNestedSubmenu {
            restoreCommandKMenuIfNeeded()
        }
    }

    private func executeSpaceAction(_ action: LauncherSpaceAction, for space: SpaceGroup) {
        guard let manager = AppDelegate.shared.spaceManager else { return }

        switch action {
        case .toggleLock:
            guard !space.isFullscreen else { return }
            _ = manager.toggleLockSpace(space.id)
            loadData()
            requestCurrentFieldFocus()
        case .restoreMovedWindows:
            manager.restoreAllMovedWindows()
            closeLauncher()
        case .rename:
            showRenameSubmenu(for: space)
        case .close:
            commandKSelectedIndex = 0
            isKeyboardSelection = true
            closeSpaceConfirmationTarget = space
            closeSpaceError = nil
        case .createSpace:
            beginSpaceCreation(relativeTo: space)
        case .moveLeft:
            rearrangeSpaceBarSpace(space, direction: .up)
        case .moveRight:
            rearrangeSpaceBarSpace(space, direction: .down)
        case .moveUp:
            rearrangeSelectedDesktop(direction: .up)
        case .moveDown:
            rearrangeSelectedDesktop(direction: .down)
        case .movePreviouslyActiveWindow:
            if !movePreviouslyActiveWindow(toSpaceID: space.id) {
                closeLauncher()
            }
        }
    }

    func cancelCloseSpaceConfirmation() {
        guard !isClosingSpace else { return }
        closeSpaceConfirmationTarget = nil
        closeSpaceError = nil
        restoreCommandKMenuIfNeeded()
    }

    private func confirmCloseSpace() {
        guard let space = closeSpaceConfirmationTarget,
              let spaceAPI = AppDelegate.shared.spaceManager?.spaceAPI else {
            closeSpaceError = String(localized: "Menu.CloseSpaceFailed")
            return
        }

        isClosingSpace = true
        closeSpaceError = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isClosingSpace = false }
            do {
                _ = try await spaceAPI.executeCommand("closeSpace", arguments: ["spaceID": space.id])
                self.closeLauncher()
            } catch {
                DiagnosticEventLog.shared.record(
                    subsystem: "Launcher",
                    level: "warning",
                    "Could not close Space \(space.id): \(error.localizedDescription)"
                )
                self.closeSpaceError = String(localized: "Menu.CloseSpaceFailed")
            }
        }
    }

    func stageListWindowAction(_ window: WindowEntry, actionType: BatchStagedActionType) {
        guard activeCommand?.type == .listWindows, showWindowsWhenLauncherOpens else { return }
        let windows = filteredWindows
        let originalIndex = windows.firstIndex(where: { $0.id == window.id }) ?? selectedRowIndex
        let nextWindowID = listWindowIDBelow(window, in: windows)
        stagedMoves[window.id] = BatchStagedAction(window: window, actionType: actionType)
        selectListWindowAfterStaging(
            nextWindowID: nextWindowID,
            fallbackIndex: originalIndex
        )
    }

    func unstageSelectedListWindowAction() {
        guard let window = selectedWindowForListWindows,
              stagedMoves[window.id] != nil else {
            return
        }
        unstageListWindowAction(for: window)
    }

    func unstageListWindowAction(for window: WindowEntry) {
        guard activeCommand?.type == .listWindows,
              showWindowsWhenLauncherOpens,
              stagedMoves[window.id] != nil else {
            return
        }

        let previousIndex = filteredWindows.firstIndex(where: { $0.id == window.id }) ?? selectedRowIndex
        stagedMoves.removeValue(forKey: window.id)
        selectedListWindowID = nil
        reconcileListWindowsSelection(preferredIndex: previousIndex)
    }

    /// Raycast stages window actions from the Manage Windows action panel.
    /// Keep the native launcher's direct Control+Shift shortcuts on that same
    /// staging path instead of executing a background window immediately.
    func stageSelectedBatchWindowAction(_ actionType: BatchStagedActionType) {
        guard activeCommand?.type == .batchMoveWindows,
              stagingWindow == nil,
              selectedRowIndex >= 0,
              selectedRowIndex < batchMoveSelectableItems.count else {
            return
        }

        let item = batchMoveSelectableItems[selectedRowIndex]
        guard case .unstaged(let window, _) = item else { return }
        let originalItems = batchMoveSelectableItems
        let originalIndex = selectedRowIndex
        stagedMoves[window.id] = BatchStagedAction(window: window, actionType: actionType)
        restoreBatchMoveSelection(
            afterActingOn: originalIndex,
            in: originalItems
        )
    }
    
    func executeActionImmediately(window: WindowEntry, actionType: BatchStagedActionType) {
        guard !isLauncherBusy else { return }

        switch actionType {
        case .move(let space), .restoreTo(let space):
            guard !space.isFullscreen else {
                DiagnosticEventLog.shared.record(
                    subsystem: "Launcher",
                    level: "warning",
                    "executeActionImmediately: refusing to move window \(window.id) into fullscreen Space \(space.id)"
                )
                return
            }
        default:
            break
        }

        let windowDisplayID = window.space.displayID
        let originalSpaceUUID = SpaceHelper.getCurrentSpaceID(for: windowDisplayID)
        let originalSpacesByDisplay: [String: String] = {
            guard actionType != .quit,
                  let manager = AppDelegate.shared.spaceManager,
                  manager.returnToOriginalAfterBatchMove else {
                return [:]
            }
            return SpaceHelper.getCurrentSpaceIDsByDisplay()
        }()
        DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "executeActionImmediately: window=\(window.title) (id=\(window.id)), actionType=\(actionType.description), display=\(windowDisplayID), originalSpaceUUID=\(originalSpaceUUID ?? "nil")")

        if actionType == .quit {
            removeApplicationWindowsFromList(pid: window.pid)
        }

        let movesWindow = switch actionType {
        case .move, .restoreTo:
            true
        default:
            false
        }
        let appName = window.ownerName.isEmpty ? window.title : window.ownerName

        isExecutingAction = true

        if movesWindow {
            // The native launcher is still ordered above the selected window
            // when this action comes from the list-window submenu. Order it
            // out before the synthetic drag, otherwise the drag can start on
            // the launcher panel instead of the target window.
            closeLauncher()
        }
        
        Task { @MainActor in
            defer {
                self.isExecutingAction = false
                self.requestLauncherFieldFocus()
            }

            if movesWindow {
                // Let WindowServer finish removing the panel from the hit-test
                // stack before the move coordinator captures the drag point.
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            let windowSpaceID = window.space.id
            let isFullscreenWindow = window.space.isFullscreen
            var moveSucceeded = true
            let requiresAX = (actionType == .close || actionType == .minimize || actionType == .unminimize || actionType == .unhide || actionType == .enterFullScreen || actionType == .exitFullScreen || (actionType == .hide && isFullscreenWindow))
            DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "executeActionImmediately: Task started. requiresAX=\(requiresAX), isFullscreenWindow=\(isFullscreenWindow)")
            
            // If the target window is on a different space, switch to its space first so AX APIs can access it.
            if requiresAX,
               let manager = AppDelegate.shared.spaceManager,
               SpaceHelper.getCurrentSpaceID(for: windowDisplayID) != windowSpaceID,
               let spaceObj = manager.spaceNameDict.first(where: { $0.id == windowSpaceID }) {
                manager.switchToSpace(spaceObj, forceInstant: true, isManual: false)
                try? await Task.sleep(nanoseconds: 600_000_000) // 0.6s settle time
            }
            
            // Un-fullscreen first if the window is currently fullscreen and the action requires it
            if isFullscreenWindow && (actionType == .close || actionType == .minimize || actionType == .hide) {
                var axWindow = SpaceHelper.getAXWindow(id: window.id, pid: window.pid)
                if axWindow == nil {
                    if let app = NSRunningApplication(processIdentifier: window.pid) {
                        app.activate(options: .activateIgnoringOtherApps)
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        axWindow = SpaceHelper.getAXWindow(id: window.id, pid: window.pid)
                    }
                }
                if let targetAXWindow = axWindow {
                    AXUIElementSetAttributeValue(targetAXWindow, "AXFullScreen" as CFString, false as CFTypeRef)
                    try? await Task.sleep(nanoseconds: 1_200_000_000) // Wait for exit-fullscreen animation to settle
                }
            }
            
            switch actionType {
            case .close:
                var axWindow = SpaceHelper.getAXWindow(id: window.id, pid: window.pid)
                if axWindow == nil {
                    if let app = NSRunningApplication(processIdentifier: window.pid) {
                        app.activate(options: .activateIgnoringOtherApps)
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        axWindow = SpaceHelper.getAXWindow(id: window.id, pid: window.pid)
                    }
                }
                if let targetAXWindow = axWindow {
                    var closeButtonRef: CFTypeRef?
                    if AXUIElementCopyAttributeValue(targetAXWindow, kAXCloseButtonAttribute as CFString, &closeButtonRef) == .success,
                       let closeButton = closeButtonRef,
                       CFGetTypeID(closeButton) == AXUIElementGetTypeID() {
                        AXUIElementPerformAction(closeButton as! AXUIElement, kAXPressAction as CFString)
                    }
                }
            case .minimize:
                moveSucceeded = await minimizeWindow(window)
            case .hide:
                if let app = NSRunningApplication(processIdentifier: window.pid) {
                    moveSucceeded = await setApplicationHidden(true, for: app)
                } else {
                    moveSucceeded = false
                }
            case .enterFullScreen:
                var axWindow = SpaceHelper.getAXWindow(id: window.id, pid: window.pid)
                if axWindow == nil {
                    if let app = NSRunningApplication(processIdentifier: window.pid) {
                        app.activate(options: .activateIgnoringOtherApps)
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        axWindow = SpaceHelper.getAXWindow(id: window.id, pid: window.pid)
                    }
                }
                if let targetAXWindow = axWindow {
                    AXUIElementSetAttributeValue(targetAXWindow, "AXFullScreen" as CFString, true as CFTypeRef)
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            case .exitFullScreen:
                var axWindow = SpaceHelper.getAXWindow(id: window.id, pid: window.pid)
                if axWindow == nil {
                    if let app = NSRunningApplication(processIdentifier: window.pid) {
                        app.activate(options: .activateIgnoringOtherApps)
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        axWindow = SpaceHelper.getAXWindow(id: window.id, pid: window.pid)
                    }
                }
                if let targetAXWindow = axWindow {
                    AXUIElementSetAttributeValue(targetAXWindow, "AXFullScreen" as CFString, false as CFTypeRef)
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            case .quit:
                if let app = NSRunningApplication(processIdentifier: window.pid) {
                    app.terminate()
                }
            case .unminimize:
                moveSucceeded = await WindowActionCoordinator.restoreAndFocusWindow(
                    windowID: window.id,
                    pid: window.pid,
                    spaceID: windowSpaceID,
                    wasMinimized: window.isMinimized
                )
            case .unhide:
                moveSucceeded = await WindowActionCoordinator.restoreAndFocusWindow(
                    windowID: window.id,
                    pid: window.pid,
                    spaceID: windowSpaceID,
                    wasMinimized: window.isMinimized
                )
            case .restoreTo(let space):
                moveSucceeded = await WindowActionCoordinator.moveWindow(
                    windowID: window.id,
                    pid: window.pid,
                    fromSpaceID: window.space.id,
                    targetSpaceID: space.id,
                    wasMinimized: window.isMinimized,
                    wasHidden: window.isHidden
                )
                if moveSucceeded {
                    await WindowActionCoordinator.waitForMoveToSettle(
                        isFullscreen: isFullscreenWindow
                    )
                }
            case .move(let space):
                if window.space.id != space.id {
                    moveSucceeded = await WindowActionCoordinator.moveWindow(
                        windowID: window.id,
                        pid: window.pid,
                        fromSpaceID: window.space.id,
                        targetSpaceID: space.id,
                        wasMinimized: window.isMinimized,
                        wasHidden: window.isHidden
                    )
                    if moveSucceeded {
                        await WindowActionCoordinator.waitForMoveToSettle(
                            isFullscreen: isFullscreenWindow
                        )
                    }
                }
            }

            guard moveSucceeded else {
                DiagnosticEventLog.shared.record(
                    subsystem: "Launcher",
                    level: "warning",
                    "executeActionImmediately: move failed; leaving original Spaces untouched for window \(window.id)"
                )
                HUDWindowController.shared.show(
                    message: commandKActionMessage(
                        for: actionType,
                        appName: appName,
                        succeeded: false
                    ),
                    style: .failure,
                    statusTint: .failure
                )
                return
            }
            
            // Return to original space after actions that needed a temporary switch.
            // Quitting an app does not require visiting its space, so preserve the
            // user's current space for quit actions.
            if actionType != .quit,
               actionType != .unminimize,
               actionType != .unhide,
               let manager = AppDelegate.shared.spaceManager,
               manager.returnToOriginalAfterBatchMove {
                if !originalSpacesByDisplay.isEmpty {
                    await WindowActionCoordinator.restoreOriginalSpaces(originalSpacesByDisplay, using: manager)
                } else if let originalUUID = originalSpaceUUID,
                          let targetSpace = manager.spaceNameDict.first(where: {
                              $0.id == originalUUID && $0.displayID == windowDisplayID
                          }),
                          SpaceHelper.getCurrentSpaceID(for: windowDisplayID) != originalUUID {
                    manager.switchToSpace(targetSpace, forceInstant: true, isManual: false)
                }
            }

            HUDWindowController.shared.show(
                message: commandKActionMessage(
                    for: actionType,
                    appName: appName,
                    succeeded: true
                ),
                style: .success
            )
            
            await MainActor.run {
                self.loadData()
            }
        }
    }

    private func commandKActionMessage(
        for actionType: BatchStagedActionType,
        appName: String,
        succeeded: Bool
    ) -> String {
        switch actionType {
        case .move(let space), .restoreTo(let space):
            if succeeded {
                return String(format: String(localized: "Moved %@ to %@"), appName, space.name)
            }
            return String(format: String(localized: "Could not move %@ to %@"), appName, space.name)
        case .close:
            if succeeded {
                return String(format: String(localized: "Closed %@"), appName)
            }
            return String(format: String(localized: "Could not close %@"), appName)
        case .minimize:
            if succeeded {
                return String(format: String(localized: "Minimized %@"), appName)
            }
            return String(format: String(localized: "Could not minimize %@"), appName)
        case .hide:
            if succeeded {
                return String(format: String(localized: "Hidden %@"), appName)
            }
            return String(format: String(localized: "Could not hide %@"), appName)
        case .enterFullScreen:
            if succeeded {
                return String(format: String(localized: "Entered Full Screen for %@"), appName)
            }
            return String(format: String(localized: "Could not enter Full Screen for %@"), appName)
        case .exitFullScreen:
            if succeeded {
                return String(format: String(localized: "Exited Full Screen for %@"), appName)
            }
            return String(format: String(localized: "Could not exit Full Screen for %@"), appName)
        case .quit:
            if succeeded {
                return String(format: String(localized: "Quit %@"), appName)
            }
            return String(format: String(localized: "Could not quit %@"), appName)
        case .unminimize:
            if succeeded {
                return String(format: String(localized: "Unminimized %@"), appName)
            }
            return String(format: String(localized: "Could not unminimize %@"), appName)
        case .unhide:
            if succeeded {
                return String(format: String(localized: "Unhidden %@"), appName)
            }
            return String(format: String(localized: "Could not unhide %@"), appName)
        }
    }
}
