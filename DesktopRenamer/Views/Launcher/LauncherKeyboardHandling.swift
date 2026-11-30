import AppKit

extension LauncherView {
    func handleTextFieldKeyEquivalent(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        guard !viewModel.isLauncherBusy else { return true }
        guard !viewModel.isBottomBarFocused else { return false }

        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let hasCommand = modifiers.contains(.command)
        let hasShift = modifiers.contains(.shift)
        let hasOption = modifiers.contains(.option)
        let hasControl = modifiers.contains(.control)

        if viewModel.activeCommand?.type == .listWindows,
           viewModel.showWindowsWhenLauncherOpens,
           !viewModel.isCommandKPanelOpen,
           viewModel.stagingWindow == nil,
           hasCommand && !hasOption && !hasControl,
           let characters = event.charactersIgnoringModifiers?.lowercased(),
           characters == "t" {
            if hasShift {
                return true
            }
            viewModel.stageSelectedListWindowForMove()
            return true
        }

        if viewModel.activeCommand?.type == .switchToDesktop,
           !viewModel.isCommandKPanelOpen,
           !hasOption && !hasControl && hasCommand && hasShift {
            switch event.keyCode {
            case 126:
                viewModel.rearrangeSelectedDesktop(direction: .up)
                return true
            case 125:
                viewModel.rearrangeSelectedDesktop(direction: .down)
                return true
            default:
                break
            }
        }

        if viewModel.activeCommand?.type == .switchToDesktop,
           !viewModel.isSubmenuOpen,
           hasCommand && !hasShift && !hasOption && !hasControl,
           let chars = event.charactersIgnoringModifiers?.lowercased(), chars == "l" {
            viewModel.toggleSelectedSwitchDesktopSpaceLock()
            return true
        }

        if viewModel.activeCommand?.type == .listWindows,
           !viewModel.isCommandKPanelOpen,
           viewModel.stagingWindow == nil {
            let windows = viewModel.filteredWindows
            let index = viewModel.selectedRowIndex
            if index >= 0 && index < windows.count {
                let window = windows[index]

                if hasCommand && !hasOption && !hasControl {
                    if let chars = event.charactersIgnoringModifiers?.lowercased(), chars.count == 1 {
                        let char = chars.first!

                        if char == "t" {
                            if hasShift {
                                viewModel.moveSelectedListWindowToCurrentDesktop()
                            } else {
                                if viewModel.showWindowsWhenLauncherOpens,
                                   viewModel.stagedMoves[window.id] != nil {
                                    return true
                                }
                                viewModel.stageSelectedListWindowForMove()
                            }
                            return true
                        }
                    }
                }

                // Keep direct window actions in sync with the action menu.
                if hasControl && hasShift && !hasCommand && !hasOption {
                    if let chars = event.charactersIgnoringModifiers?.lowercased(), chars.count == 1 {
                        switch chars.first! {
                        case "w": handleWindowAction(.close, for: window); return true
                        case "m":
                            if viewModel.showWindowsWhenLauncherOpens,
                               viewModel.isWindowMinimizedOrAppHidden(window).minimized {
                                return true
                            }
                            handleWindowAction(.minimize, for: window)
                            return true
                        case "r":
                            if viewModel.showWindowsWhenLauncherOpens {
                                let state = viewModel.isWindowMinimizedOrAppHidden(window)
                                guard state.minimized || state.hidden else { return true }
                            }
                            handleWindowAction(.restore, for: window)
                            return true
                        case "f":
                            let isFS = window.space.isFullscreen
                            handleWindowAction(isFS ? .exitFullScreen : .enterFullScreen, for: window)
                            return true
                        case "h":
                            if viewModel.showWindowsWhenLauncherOpens,
                               viewModel.isWindowMinimizedOrAppHidden(window).hidden {
                                return true
                            }
                            handleWindowAction(.hide, for: window)
                            return true
                        case "q": handleWindowAction(.quit, for: window); return true
                        default: break
                        }
                    }
                }
            }
        }

        if viewModel.activeCommand?.type == .batchMoveWindows,
           !viewModel.isCommandKPanelOpen,
           viewModel.stagingWindow == nil,
           hasControl && hasShift && !hasCommand && !hasOption,
           let chars = event.charactersIgnoringModifiers?.lowercased(),
           chars.count == 1 {
            let items = viewModel.batchMoveSelectableItems
            let index = viewModel.selectedRowIndex
            guard index >= 0, index < items.count,
                  case .unstaged(let window, _) = items[index] else {
                return false
            }

            switch chars.first! {
            case "w":
                viewModel.stageSelectedBatchWindowAction(.close)
            case "r":
                let state = viewModel.isWindowMinimizedOrAppHidden(window)
                guard state.minimized || state.hidden else { return true }
                viewModel.stageSelectedBatchWindowAction(.restore)
            case "m":
                let state = viewModel.isWindowMinimizedOrAppHidden(window)
                guard !state.minimized else { return true }
                viewModel.stageSelectedBatchWindowAction(.minimize)
            case "h":
                let state = viewModel.isWindowMinimizedOrAppHidden(window)
                guard !state.hidden else { return true }
                viewModel.stageSelectedBatchWindowAction(.hide)
            case "f":
                let action: BatchStagedActionType = window.space.isFullscreen ? .exitFullScreen : .enterFullScreen
                viewModel.stageSelectedBatchWindowAction(action)
            case "q":
                viewModel.stageSelectedBatchWindowAction(.quit)
            default:
                return false
            }
            return true
        }

        if viewModel.activeCommand?.type == .switchToDesktop,
           !viewModel.isSubmenuOpen,
           hasCommand && !hasShift && !hasOption && !hasControl,
           let chars = event.charactersIgnoringModifiers?.lowercased(), chars == "r" {
            let spaces = viewModel.filteredSpaces
            let index = viewModel.selectedRowIndex
            if index >= 0 && index < spaces.count {
                let space = spaces[index]
                if !space.isFullscreen {
                    viewModel.showRenameSubmenu(for: space)
                }
            }
            return true
        }

        return false
    }

    private func handleWindowAction(_ action: BatchStagedActionType, for window: WindowEntry) {
        if viewModel.showWindowsWhenLauncherOpens {
            viewModel.stageListWindowAction(window, actionType: action)
        } else {
            viewModel.executeActionImmediately(window: window, actionType: action)
        }
    }
}
