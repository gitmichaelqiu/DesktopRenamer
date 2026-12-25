import AppKit
import Foundation
import SwiftUI

@MainActor
extension LauncherViewModel {

    func executeRowAction() {
        guard !isLauncherBusy else { return }

        let index = selectedRowIndex
        
        if activeCommand == nil {
            // Main menu selection
            let commands = filteredCommands
            guard index >= 0 && index < commands.count else { return }
            let command = commands[index]
            
            if command.hasSubpage {
                rootCommandSelectionID = command.id
                activeCommand = command
                submenuSearchQuery = ""
                // Space selection commands use the same full-page layout as
                // the other launcher commands. The overlay is reserved for
                // nested target selection, such as staging a window move.
                isSpaceMenuOpen = false
                selectedRowIndex = 0
                spaceMenuSelectedIndex = 0
            } else {
                executeSimpleCommand(command.type)
            }
        } else {
            // Subpage selection
            if let staging = stagingWindow {
                // Staging a window to target space
                let spaces = isSpaceMenuOpen ? spaceMenuSpaces : filteredMoveWindowSpaces
                guard index >= 0 && index < spaces.count else { return }
                let space = spaces[index]
                guard !isNonActionableMoveSourceSpace(space) else { return }
                completeStagedWindowMove(staging, to: space)
                return
            }
            
            switch activeCommand?.type {
            case .switchToDesktop:
                let spaces = isSpaceMenuOpen ? spaceMenuSpaces : filteredSpaces
                guard index >= 0 && index < spaces.count else { return }
                executeSwitchToDesktop(spaces[index])
                
            case .moveWindow:
                let spaces = isSpaceMenuOpen ? spaceMenuSpaces : filteredActiveWindowMoveSpaces
                guard index >= 0 && index < spaces.count else { return }
                let space = spaces[index]
                guard !isNonActionableMoveSourceSpace(space) else { return }
                executeMoveWindow(space)
                
            case .listWindows:
                guard let window = selectedWindowForListWindows else { return }
                if showWindowsWhenLauncherOpens && !stagedMoves.isEmpty {
                    if stagedMoves[window.id] != nil {
                        unstageListWindowAction(for: window)
                    } else {
                        stageSelectedListWindowForMove()
                    }
                } else {
                    executeFocusWindow(window)
                }
                
            case .batchMoveWindows:
                let items = batchMoveSelectableItems
                guard index >= 0 && index < items.count else { return }
                let selectedItem = items[index]
                
                switch selectedItem {
                case .staged(let action, _):
                    let originalItems = items
                    stagedMoves.removeValue(forKey: action.window.id)
                    restoreBatchMoveSelection(
                        afterActingOn: index,
                        in: originalItems
                    )
                case .unstaged(let window, _):
                    let previousRowIndex = selectedRowIndex
                    batchMoveLastSelectedIndex = previousRowIndex
                    isStagingForRestoreTo = false
                    submenuSearchQuery = ""
                    stagingWindow = window
                    isSpaceMenuOpen = true
                    spaceMenuSelectedIndex = 0
                    selectedRowIndex = previousRowIndex
                }
                
            case .renameCurrentSpace:
                executeRenameCurrentSpace(renameInputText)
                
            default:
                break
            }
        }
    }

    func completeStagedWindowMove(_ window: WindowEntry, to space: SpaceGroup) {
        if let pendingSpace = pendingSpaceCreationsForMove.first(where: {
            $0.placeholderSpaceID == space.id
        }) {
            completeStagedWindowMove(window, to: space, pendingSpaceCreation: pendingSpace)
            return
        }

        completeStagedWindowMove(window, to: space, pendingSpaceCreation: nil)
    }

    func completeStagedWindowMove(_ window: WindowEntry, to pendingSpace: PendingSpaceCreation) {
        completeStagedWindowMove(
            window,
            to: placeholderSpace(for: pendingSpace),
            pendingSpaceCreation: pendingSpace
        )
    }

    private func completeStagedWindowMove(
        _ window: WindowEntry,
        to space: SpaceGroup,
        pendingSpaceCreation: PendingSpaceCreation?
    ) {
        let (minimized, hidden) = isWindowMinimizedOrAppHidden(window)
        let actionType: BatchStagedActionType = (minimized || hidden)
            ? .restoreTo(targetSpace: space)
            : .move(targetSpace: space)
        let originalItems = batchMoveSelectableItems
        let wasImmediateMove = isExecutingRestoreToImmediately

        if wasImmediateMove {
            isExecutingRestoreToImmediately = false
            executeActionImmediately(window: window, actionType: actionType)
        } else {
            stagedMoves[window.id] = BatchStagedAction(
                window: window,
                actionType: actionType,
                pendingSpaceCreation: pendingSpaceCreation
            )
        }

        stagingWindow = nil
        isSpaceMenuOpen = false
        if wasImmediateMove {
            selectedRowIndex = batchMoveLastSelectedIndex
        } else if showWindowsWhenLauncherOpens {
            selectListWindowAfterStaging(
                nextWindowID: selectedListWindowIDAfterStaging,
                fallbackIndex: selectedListWindowIndexAfterStaging ?? batchMoveLastSelectedIndex
            )
            selectedListWindowIDAfterStaging = nil
            selectedListWindowIndexAfterStaging = nil
        } else {
            restoreBatchMoveSelection(
                afterActingOn: batchMoveLastSelectedIndex,
                in: originalItems
            )
        }
    }
}
