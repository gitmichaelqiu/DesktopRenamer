import AppKit
import Foundation
import SwiftUI

enum LauncherSearchFieldKind {
    case launcher
    case submenu
    case spaceBar
}

@MainActor
extension LauncherViewModel {

    func updateListWindowHover(for windowID: Int, isHovered: Bool) {
        guard activeCommand?.type == .listWindows else { return }

        if isHovered {
            isKeyboardSelection = false
            hoveredListWindowID = windowID
        } else if hoveredListWindowID == windowID {
            hoveredListWindowID = nil
        }
    }

    func clearListWindowHover() {
        hoveredListWindowID = nil
    }

    func finishPointerAction() {
        isKeyboardSelection = false
    }

    func moveMainListSelection(by offset: Int) {
        guard !isLauncherBusy else { return }

        if isBottomBarFocused {
            leaveSpaceBarFocus()
        }

        isKeyboardSelection = true
        selectedRowIndex = min(
            max(selectedRowIndex + offset, 0),
            max(visibleRowsCount - 1, 0)
        )
    }

    func executeNthRowAction(_ index: Int) {
        guard !isLauncherBusy,
              index >= 0 && index < visibleRowsCount else { return }
        isKeyboardSelection = true
        selectedRowIndex = index
        executeRowAction()
    }

    func handleSearchEscape(in field: LauncherSearchFieldKind) {
        guard !isLauncherBusy else { return }

        switch field {
        case .launcher:
            if !searchQuery.isEmpty {
                searchQuery = ""
                return
            }
        case .submenu:
            if !submenuSearchQuery.isEmpty {
                submenuSearchQuery = ""
                return
            }
        case .spaceBar:
            if !spaceBarQuery.isEmpty {
                spaceBarQuery = ""
                return
            }
        }

        handleEscapeKey()
    }
    
    func handleEscapeKey() {
        guard !isLauncherBusy else { return }

        if renameTargetSpace != nil {
            dismissRenameSubmenu()
            restoreCommandKMenuIfNeeded()
        } else if closeSpaceConfirmationTarget != nil {
            cancelCloseSpaceConfirmation()
        } else if isSpaceCreationNameMenuOpen {
            isSpaceCreationNameMenuOpen = false
            if spaceCreationDisplayTargets.count > 1 {
                spaceCreationNamePrefill = renameInputText
            }
            renameInputText = ""
            submenuSearchQuery = ""
            if spaceCreationDisplayTargets.count > 1 {
                isSpaceCreationDisplayMenuOpen = true
            } else {
                spaceCreationNamePrefill = ""
                spaceCreationDisplayTargets = []
                spaceCreationTargetDisplay = nil
                spaceCreationPreferredAnchorSpaceID = nil
                if stagingWindow != nil {
                    isSpaceMenuOpen = true
                    restoreSpaceMenuIfNeeded()
                } else {
                    restoreCommandKMenuIfNeeded()
                }
            }
        } else if isSpaceCreationDisplayMenuOpen {
            isSpaceCreationDisplayMenuOpen = false
            spaceCreationNamePrefill = ""
            spaceCreationDisplayTargets = []
            spaceCreationTargetDisplay = nil
            spaceCreationPreferredAnchorSpaceID = nil
            submenuSearchQuery = ""
            if stagingWindow != nil {
                isSpaceMenuOpen = true
                restoreSpaceMenuIfNeeded()
            } else {
                restoreCommandKMenuIfNeeded()
            }
        } else if isLauncherOptionsMenuOpen {
            isLauncherOptionsMenuOpen = false
            commandKMenuReturnState = nil
        } else if commandKTargetWindow != nil {
            commandKTargetWindow = nil
            commandKMenuReturnState = nil
        } else if commandKTargetSpace != nil {
            commandKTargetSpace = nil
            commandKMenuReturnState = nil
        } else if isBottomBarFocused {
            leaveSpaceBarFocus()
        } else if isSpaceMenuOpen {
            isSpaceMenuOpen = false
            spaceMenuReturnState = nil
            if stagingWindow != nil {
                let stagedWindowID = stagingWindow?.id
                stagingWindow = nil
                selectedListWindowIDAfterStaging = nil
                selectedListWindowIndexAfterStaging = nil
                isStagingForRestoreTo = false
                isExecutingRestoreToImmediately = false
                if activeCommand?.type == .batchMoveWindows, let stagedWindowID {
                    restoreBatchMoveSelection(
                        toWindowID: stagedWindowID,
                        staged: false,
                        preferredIndex: batchMoveLastSelectedIndex
                    )
                } else {
                    selectedRowIndex = batchMoveLastSelectedIndex
                }
                restoreCommandKMenuIfNeeded()
            } else {
                if !restoreCommandKMenuIfNeeded() {
                    returnToRootCommandList()
                }
            }
        } else if stagingWindow != nil {
            let stagedWindowID = stagingWindow?.id
            stagingWindow = nil
            selectedListWindowIDAfterStaging = nil
            selectedListWindowIndexAfterStaging = nil
            isStagingForRestoreTo = false
            isExecutingRestoreToImmediately = false
            spaceMenuReturnState = nil
            if activeCommand?.type == .batchMoveWindows, let stagedWindowID {
                restoreBatchMoveSelection(
                    toWindowID: stagedWindowID,
                    staged: false,
                    preferredIndex: batchMoveLastSelectedIndex
                )
            } else {
                selectedRowIndex = batchMoveLastSelectedIndex
            }
            restoreCommandKMenuIfNeeded()
        } else if activeCommand != nil {
            if showWindowsWhenLauncherOpens && activeCommand?.type == .listWindows {
                closeLauncher()
            } else {
                returnToRootCommandList()
            }
        } else if !searchQuery.isEmpty {
            searchQuery = ""
        } else {
            closeLauncher()
        }
    }

    @discardableResult
    func restoreCommandKMenuIfNeeded() -> Bool {
        guard let returnState = commandKMenuReturnState else { return false }
        commandKMenuReturnState = nil

        renameTargetSpace = nil
        closeSpaceConfirmationTarget = nil
        closeSpaceError = nil
        isSpaceCreationDisplayMenuOpen = false
        isSpaceCreationNameMenuOpen = false
        spaceCreationDisplayTargets = []
        spaceCreationDisplaySelectedIndex = 0
        spaceCreationTargetDisplay = nil
        spaceCreationPreferredAnchorSpaceID = nil
        spaceCreationNamePrefill = ""
        renameInputText = ""
        isSpaceMenuOpen = false
        commandKTargetWindow = nil
        commandKTargetSpace = nil
        submenuSearchQuery = returnState.searchQuery

        if let targetWindow = returnState.targetWindow {
            commandKTargetWindow = targetWindow
        } else if let targetSpace = returnState.targetSpace {
            commandKTargetSpace = targetSpace
        } else {
            return false
        }

        // Target and query changes reset the index, so restore the same action by identity.
        let actions = commandKActions
        if let selectedAction = returnState.selectedAction,
           let restoredIndex = actions.firstIndex(of: selectedAction) {
            commandKSelectedIndex = restoredIndex
        } else {
            commandKSelectedIndex = actions.isEmpty
                ? 0
                : min(max(returnState.selectedIndex, 0), actions.count - 1)
        }
        isKeyboardSelection = true
        return true
    }

    func restoreSpaceMenuIfNeeded() {
        guard let returnState = spaceMenuReturnState else { return }
        spaceMenuReturnState = nil
        submenuSearchQuery = returnState.searchQuery
        let lastSelectableIndex = max(spaceMenuSelectableCount - 1, 0)
        spaceMenuSelectedIndex = min(max(returnState.selectedIndex, 0), lastSelectableIndex)
        isKeyboardSelection = true
    }

    private func returnToRootCommandList() {
        let commandID = rootCommandSelectionID
        activeCommand = nil

        guard let commandID,
              let index = filteredCommands.firstIndex(where: { $0.id == commandID }) else {
            return
        }
        selectedRowIndex = index
    }

    func toggleLauncherOptionsMenu() {
        guard !isLauncherBusy, stagingWindow == nil else { return }
        if isLauncherOptionsMenuOpen {
            isLauncherOptionsMenuOpen = false
            return
        }

        isBottomBarFocused = false
        commandKMenuReturnState = nil
        spaceMenuReturnState = nil
        dismissRenameSubmenu()
        commandKTargetWindow = nil
        commandKTargetSpace = nil
        isSpaceMenuOpen = false
        submenuSearchQuery = ""
        commandKSelectedIndex = 0
        isLauncherOptionsMenuOpen = true
    }

    func setWindowManagementLauncherEnabled(_ isEnabled: Bool) {
        guard stagingWindow == nil,
              showWindowsWhenLauncherOpens != isEnabled else { return }

        showWindowsWhenLauncherOpens = isEnabled
        commandKMenuReturnState = nil
        spaceMenuReturnState = nil
        rootCommandSelectionID = nil
        isLauncherOptionsMenuOpen = false
        commandKTargetWindow = nil
        commandKTargetSpace = nil
        isSpaceMenuOpen = false
        searchQuery = ""
        submenuSearchQuery = ""
        isBottomBarFocused = false

        if isEnabled {
            activeCommand = allCommands.first(where: { $0.type == .listWindows })
        } else {
            activeCommand = nil
        }
    }

    func moveLauncherOptionsSelection(by offset: Int) {
        guard !isLauncherBusy else { return }
        let count = filteredLauncherOptions.count
        guard count > 0 else {
            commandKSelectedIndex = 0
            return
        }

        isKeyboardSelection = true
        commandKSelectedIndex = min(max(commandKSelectedIndex + offset, 0), count - 1)
    }

    func executeLauncherOptionsSelection(at index: Int? = nil) {
        guard !isLauncherBusy else { return }
        let selectedIndex = index ?? commandKSelectedIndex
        guard filteredLauncherOptions.indices.contains(selectedIndex) else { return }
        isKeyboardSelection = true
        commandKSelectedIndex = selectedIndex

        switch filteredLauncherOptions[selectedIndex] {
        case .unifiedLauncher:
            setWindowManagementLauncherEnabled(!showWindowsWhenLauncherOpens)
        case .showActiveLabels:
            AppDelegate.shared.statusBarController?.labelManager.showActiveLabels.toggle()
        case .showPreviewLabels:
            AppDelegate.shared.statusBarController?.labelManager.showPreviewLabels.toggle()
        case .keepActiveLabelVisibleOnDesktop:
            AppDelegate.shared.statusBarController?.labelManager.showOnDesktop.toggle()
        case .reloadSpaceLabels:
            executeSimpleCommand(.reloadLabels)
        }
    }
    
    func handleTabKey() {
        guard !isLauncherBusy else { return }

        if isSubmenuOpen {
            requestSubmenuFieldFocus()
        } else if isBottomBarFocused {
            leaveSpaceBarFocus()
        } else if activeCommand == nil ||
                    (showWindowsWhenLauncherOpens && activeCommand?.type == .listWindows) {
            focusSpaceBar()
        }
    }

    private func leaveSpaceBarFocus() {
        isBottomBarFocused = false
        spaceBarQuery = ""
        requestFocusNotification(named: "FocusLauncherTextField")
    }

    func focusSpaceBar(movingBy offset: Int = 0, isKeyboardInitiated: Bool = true) {
        guard !isLauncherBusy else { return }

        commandKTargetWindow = nil
        commandKTargetSpace = nil
        commandKMenuReturnState = nil
        spaceMenuReturnState = nil
        spaceBarQuery = ""
        isBottomBarFocused = true
        isKeyboardSelection = isKeyboardInitiated
        requestFocusNotification(named: "FocusSpaceBarTextField")

        guard AppDelegate.shared.spaceManager != nil else { return }
        let spaces = filteredDisplaySpaces
        guard !spaces.isEmpty else {
            selectedSpaceIndex = 0
            return
        }

        let currentIndex = spaces.firstIndex(where: { $0.id == launcherCurrentSpaceID }) ?? 0
        selectedSpaceIndex = min(max(currentIndex + offset, 0), spaces.count - 1)
        if offset != 0 {
            spaceSelectionScrollRequest += 1
        }
    }

    func moveSpaceSelection(by offset: Int) {
        guard !isLauncherBusy else { return }

        let spaces = filteredDisplaySpaces
        guard !spaces.isEmpty else {
            selectedSpaceIndex = 0
            return
        }

        selectedSpaceIndex = min(max(selectedSpaceIndex + offset, 0), spaces.count - 1)
        spaceSelectionScrollRequest += 1
    }
    
    func executeBottomBarSpaceAction() {
        guard !isLauncherBusy,
              AppDelegate.shared.spaceManager != nil else { return }
        let spaces = filteredDisplaySpaces
        guard selectedSpaceIndex >= 0 && selectedSpaceIndex < spaces.count else { return }
        let space = spaces[selectedSpaceIndex]

        #if DEBUG
        guard !isSimulatedExternalDisplaySpace(space) else { return }
        #endif

        executeSwitchToSpaceID(space.id)
    }

    func executeSpaceBarNumberShortcut(_ number: Int, movesWindow: Bool) {
        guard !isLauncherBusy,
              isBottomBarFocused,
              !isSubmenuOpen,
              (1...9).contains(number) else {
            return
        }

        let spaces = filteredDisplaySpaces
        let index = number - 1
        guard spaces.indices.contains(index) else { return }
        let space = spaces[index]

        #if DEBUG
        guard !isSimulatedExternalDisplaySpace(space) else { return }
        #endif

        if movesWindow {
            if !movePreviouslyActiveWindow(toSpaceID: space.id) {
                closeLauncher()
            }
        } else {
            executeSwitchToSpaceID(space.id)
        }
    }
    
    func closeLauncher() {
        cancelPendingFocusRequest()
        batchExecutionTask?.cancel()
        searchQuery = ""
        submenuSearchQuery = ""
        spaceBarQuery = ""
        selectedRowIndex = 0
        activeCommand = nil
        stagingWindow = nil
        commandKTargetWindow = nil
        commandKTargetSpace = nil
        closeSpaceConfirmationTarget = nil
        closeSpaceError = nil
        isClosingSpace = false
        renameTargetSpace = nil
        isSpaceCreationDisplayMenuOpen = false
        isSpaceCreationNameMenuOpen = false
        spaceCreationDisplayTargets = []
        spaceCreationDisplaySelectedIndex = 0
        spaceCreationTargetDisplay = nil
        spaceCreationPreferredAnchorSpaceID = nil
        spaceCreationNamePrefill = ""
        isLauncherOptionsMenuOpen = false
        renameInputText = ""
        isSpaceMenuOpen = false
        spaceMenuSelectedIndex = 0
        isBottomBarFocused = false
        selectedListWindowIDAfterStaging = nil
        selectedListWindowIndexAfterStaging = nil
        commandKMenuReturnState = nil
        spaceMenuReturnState = nil
        onClose?()
    }

    func resetForPresentation() {
        cancelPendingFocusRequest()
        hoveredListWindowID = nil
        searchQuery = ""
        submenuSearchQuery = ""
        spaceBarQuery = ""
        selectedRowIndex = 0
        selectedSpaceIndex = 0
        rootCommandSelectionID = nil
        activeCommand = nil
        stagingWindow = nil
        selectedListWindowIDAfterStaging = nil
        selectedListWindowIndexAfterStaging = nil
        isSpaceMenuOpen = false
        spaceMenuSelectedIndex = 0
        isBottomBarFocused = false
        isStagingForRestoreTo = false
        isExecutingRestoreToImmediately = false
        commandKTargetWindow = nil
        commandKTargetSpace = nil
        closeSpaceConfirmationTarget = nil
        closeSpaceError = nil
        isClosingSpace = false
        renameTargetSpace = nil
        isSpaceCreationDisplayMenuOpen = false
        isSpaceCreationNameMenuOpen = false
        spaceCreationDisplayTargets = []
        spaceCreationDisplaySelectedIndex = 0
        spaceCreationTargetDisplay = nil
        spaceCreationPreferredAnchorSpaceID = nil
        spaceCreationNamePrefill = ""
        isLauncherOptionsMenuOpen = false
        renameInputText = ""
        commandKSelectedIndex = 0
        commandKMenuReturnState = nil
        spaceMenuReturnState = nil
    }

    func requestLauncherFieldFocus() {
        requestFocusNotification(named: "FocusLauncherTextField")
    }

    func finishSubmenuDismissal() {
        guard !isSubmenuOpen, !isCreatingSpace else { return }

        submenuSearchQuery = ""
        renameInputText = ""
        spaceMenuSelectedIndex = 0
        commandKSelectedIndex = 0
        commandKMenuReturnState = nil
        spaceMenuReturnState = nil
    }

    func requestSubmenuFieldFocus() {
        requestFocusNotification(named: "FocusLauncherSubmenuTextField")
    }

    func requestSpaceBarFocus() {
        requestFocusNotification(named: "FocusSpaceBarTextField")
    }

    func requestCurrentFieldFocus() {
        if isSubmenuOpen {
            requestSubmenuFieldFocus()
        } else if isBottomBarFocused {
            requestSpaceBarFocus()
        } else {
            requestLauncherFieldFocus()
        }
    }

    private func requestFocusNotification(named name: String) {
        focusRequestID &+= 1
        let requestID = focusRequestID
        focusRequestWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            self?.postFocusNotification(named: name, requestID: requestID, attempt: 0)
        }
        focusRequestWorkItem = workItem
        DispatchQueue.main.async(execute: workItem)
    }

    private func postFocusNotification(named name: String, requestID: Int, attempt: Int) {
        guard focusRequestID == requestID else { return }
        NotificationCenter.default.post(name: NSNotification.Name(name), object: nil)

        guard attempt < 3 else {
            focusRequestWorkItem = nil
            return
        }

        let retry = DispatchWorkItem { [weak self] in
            self?.postFocusNotification(named: name, requestID: requestID, attempt: attempt + 1)
        }
        focusRequestWorkItem = retry
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016, execute: retry)
    }

    private func cancelPendingFocusRequest() {
        focusRequestID &+= 1
        focusRequestWorkItem?.cancel()
        focusRequestWorkItem = nil
    }
}
