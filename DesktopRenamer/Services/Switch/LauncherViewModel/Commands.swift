import AppKit
import Foundation
import SwiftUI

@MainActor
extension LauncherViewModel {

    /// Checks whether `query` matches `target` and its cached `pinyin`, supporting pinyin input for CJK-localized strings.
    /// e.g. typing "qiehuan" or "qie huan" matches "切换桌面" (pinyin: qie huan zhuo mian).
    func matchesQuery(_ query: String, target: String, pinyin: String) -> Bool {
        let lowerQuery = query.lowercased()
        if target.lowercased().contains(lowerQuery) { return true }
        let squashedQuery = lowerQuery.replacingOccurrences(of: " ", with: "")
        return pinyin.contains(squashedQuery)
    }

    private func sortCommands(_ commands: [LauncherCommand]) -> [LauncherCommand] {
        let order = manualCommandOrder
        if automaticallyRankCommands {
            return commands.sorted {
                let freqA = getCommandFrequency($0.id)
                let freqB = getCommandFrequency($1.id)
                if freqA != freqB {
                    return freqA > freqB
                }
                let idxA = order.firstIndex(of: $0.id) ?? Int.max
                let idxB = order.firstIndex(of: $1.id) ?? Int.max
                return idxA < idxB
            }
        } else {
            return commands.sorted {
                let idxA = order.firstIndex(of: $0.id) ?? Int.max
                let idxB = order.firstIndex(of: $1.id) ?? Int.max
                return idxA < idxB
            }
        }
    }

    var filteredCommands: [LauncherCommand] {
        let availableCommands = allCommands.filter { command in
            command.type != .arrangeDisplays || launcherDisplayOrderPreviewGroups.count > 1
        }
        let rootCommands = showWindowsWhenLauncherOpens
            ? availableCommands.filter {
                ![
                    LauncherCommandType.toggleActiveLabel,
                    .togglePreviewLabel,
                    .toggleActiveLabelVisibility,
                ].contains($0.type)
            }
            : availableCommands

        if searchQuery.isEmpty {
            return sortCommands(rootCommands)
        } else {
            let query = searchQuery.lowercased()
            let filtered = rootCommands.filter {
                matchesQuery(query, target: $0.title, pinyin: $0.pinyinTitle) ||
                matchesQuery(query, target: $0.subtitle, pinyin: $0.pinyinSubtitle)
            }
            return sortCommands(filtered)
        }
    }
    
    var unfilteredSwitchSpaces: [SpaceGroup] {
        guard let staging = stagingWindow else { return spacesGroupedByDisplay }
        guard !showSourceSpaceInMoveWindowToSubmenu else { return spacesGroupedByDisplay }
        return spacesGroupedByDisplay.filter { $0.id != staging.space.id }
    }

    var unfilteredMoveWindowSpaces: [SpaceGroup] {
        unfilteredSwitchSpaces.filter { !$0.isFullscreen }
    }

    /// Spaces that will be created when the staged batch runs. Derive these
    /// from staged actions so removing their final referencing action also
    /// cancels the pending creation.
    var pendingSpaceCreationsForMove: [PendingSpaceCreation] {
        var pendingByID: [UUID: PendingSpaceCreation] = [:]
        for pending in stagedMoves.values.compactMap(\.pendingSpaceCreation) {
            pendingByID[pending.id] = pending
        }
        return pendingByID.values.sorted {
            if $0.createdAt != $1.createdAt {
                return $0.createdAt < $1.createdAt
            }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    private var activeWindowMoveSourceSpaceID: String? {
        guard let previousWindow = previouslyActiveWindow else {
            return nil
        }

        let displayID = SpaceHelper.getWindowDisplayID(for: previousWindow.frame)
        return displayID.flatMap { SpaceHelper.getCurrentSpaceID(for: $0) }
    }

    var sourceSpaceIDForMoveWindowSelection: String? {
        if let stagingWindow {
            return stagingWindow.space.id
        }
        guard activeCommand?.type == .moveWindow else { return nil }
        return activeWindowMoveSourceSpaceID
    }

    func isNonActionableMoveSourceSpace(_ space: SpaceGroup) -> Bool {
        showSourceSpaceInMoveWindowToSubmenu && sourceSpaceIDForMoveWindowSelection == space.id
    }

    var unfilteredActiveWindowMoveSpaces: [SpaceGroup] {
        let spaces = unfilteredMoveWindowSpaces
        guard !showSourceSpaceInMoveWindowToSubmenu,
              let sourceSpaceID = activeWindowMoveSourceSpaceID else {
            return spaces
        }

        return spaces.filter { $0.id != sourceSpaceID }
    }

    func filterSpaceGroups(_ spaces: [SpaceGroup], query: String) -> [SpaceGroup] {
        guard !query.isEmpty else { return spaces }

        let lowerQuery = query.lowercased()
        return spaces.filter {
            matchesQuery(lowerQuery, target: $0.name, pinyin: $0.pinyinName) ||
            matchesQuery(lowerQuery, target: $0.displayName, pinyin: $0.pinyinDisplayName) ||
            "\($0.num)".contains(lowerQuery)
        }
    }

    var filteredSpaces: [SpaceGroup] {
        filterSpaceGroups(unfilteredSwitchSpaces, query: searchQuery)
    }

    var filteredSpaceCreationDisplays: [SpaceCreationDisplay] {
        guard !submenuSearchQuery.isEmpty else { return spaceCreationDisplayTargets }
        return spaceCreationDisplayTargets.filter {
            $0.name.localizedCaseInsensitiveContains(submenuSearchQuery)
        }
    }

    var shouldShowDisplayNameForSpaces: Bool {
        Set(currentSpaces.map(\.displayID)).count > 1
    }

    /// Targets for moving a window must be ordinary desktops. Fullscreen
    /// Spaces belong to the app that owns them and cannot receive an
    /// arbitrary window through the launcher move commands.
    var filteredMoveWindowSpaces: [SpaceGroup] {
        filterSpaceGroups(unfilteredMoveWindowSpaces, query: searchQuery)
    }

    /// The top-level Move Window command operates on the window captured when
    /// the launcher opened, so do not offer its source desktop as a target.
    var filteredActiveWindowMoveSpaces: [SpaceGroup] {
        filterSpaceGroups(unfilteredActiveWindowMoveSpaces, query: searchQuery)
    }
    
    var filteredStagedActions: [BatchStagedAction] {
        let allStaged = stagedMoves.values.sorted {
            if $0.window.title != $1.window.title {
                return $0.window.title < $1.window.title
            }
            return $0.window.id < $1.window.id
        }
        if searchQuery.isEmpty {
            return allStaged
        } else {
            let query = searchQuery.lowercased()
            return allStaged.filter {
                matchesQuery(query, target: $0.window.title, pinyin: $0.window.pinyinTitle) ||
                matchesQuery(query, target: $0.window.ownerName, pinyin: $0.window.pinyinOwnerName) ||
                matchesQuery(query, target: $0.window.space.name, pinyin: $0.window.space.pinyinName)
            }
        }
    }
    
    var filteredUnstagedWindows: [WindowEntry] {
        let allUnstaged = currentWindows.filter { stagedMoves[$0.id] == nil }
        let matchingWindows: [WindowEntry]
        if searchQuery.isEmpty {
            matchingWindows = allUnstaged
        } else {
            let query = searchQuery.lowercased()
            matchingWindows = allUnstaged.filter {
                matchesQuery(query, target: $0.title, pinyin: $0.pinyinTitle) ||
                matchesQuery(query, target: $0.ownerName, pinyin: $0.pinyinOwnerName) ||
                matchesQuery(query, target: $0.space.name, pinyin: $0.space.pinyinName)
            }
        }

        // WindowServer can report the same CGWindowID more than once. Keep
        // batch rows unique so one selected ID cannot highlight multiple rows.
        var seenWindowIDs = Set<Int>()
        return matchingWindows.filter { seenWindowIDs.insert($0.id).inserted }
    }
    
    var batchMoveSelectableItems: [BatchMoveItem] {
        var items: [BatchMoveItem] = []
        
        // 1. Staged items
        let staged = filteredStagedActions
        for (idx, action) in staged.enumerated() {
            items.append(.staged(action: action, index: idx))
        }
        
        // 2. Unstaged items grouped by space
        let unstaged = filteredUnstagedWindows
        var itemIndex = staged.count
        var seenSpaceIDs = Set<String>()
        for space in spacesGroupedByDisplay where seenSpaceIDs.insert(space.id).inserted {
            let spaceWindows = unstaged.filter { $0.space.id == space.id }
            if spaceWindows.isEmpty { continue }
            for window in spaceWindows {
                items.append(.unstaged(window: window, index: itemIndex))
                itemIndex += 1
            }
        }
        
        return items
    }

    /// Keeps the batch list's visual selection tied to the selected window,
    /// even when staging moves that row into a different section.
    func synchronizeSelectedBatchWindowID() {
        guard stagingWindow == nil else { return }
        guard activeCommand?.type == .batchMoveWindows else {
            selectedBatchWindowID = nil
            return
        }

        let items = batchMoveSelectableItems
        selectedBatchWindowID = items.indices.contains(selectedRowIndex)
            ? items[selectedRowIndex].windowID
            : nil
    }

    /// Preserves the selected window when a data refresh or staged-action
    /// mutation changes its index or moves it between sections.
    func reconcileBatchMoveSelection() {
        guard stagingWindow == nil else { return }
        guard activeCommand?.type == .batchMoveWindows else {
            selectedBatchWindowID = nil
            return
        }

        let items = batchMoveSelectableItems
        guard !items.isEmpty else {
            selectedRowIndex = 0
            selectedBatchWindowID = nil
            return
        }

        if let selectedBatchWindowID,
           let index = items.firstIndex(where: { $0.windowID == selectedBatchWindowID }) {
            selectedRowIndex = index
        } else {
            selectedRowIndex = min(max(selectedRowIndex, 0), items.count - 1)
        }
    }

    /// Restores selection after a batch item changes sections or disappears.
    ///
    /// `batchMoveSelectableItems` puts staged windows before unstaged windows,
    /// so the selected row's numeric index is not stable across a mutation.
    /// Follow the next window from the pre-mutation order instead. If the
    /// acted-on window was last, walk backwards to the last surviving window.
    func restoreBatchMoveSelection(
        afterActingOn index: Int,
        in originalItems: [BatchMoveItem]
    ) {
        let items = batchMoveSelectableItems
        guard !items.isEmpty else {
            selectedRowIndex = 0
            return
        }

        guard originalItems.indices.contains(index) else {
            selectedRowIndex = min(max(index, 0), items.count - 1)
            return
        }

        let actedOnWindowID = originalItems[index].windowID
        let followingWindowIDs = originalItems.indices
            .dropFirst(index + 1)
            .map { originalItems[$0].windowID }
        let precedingWindowIDs = originalItems.indices
            .prefix(index)
            .reversed()
            .map { originalItems[$0].windowID }

        for windowID in followingWindowIDs + precedingWindowIDs {
            guard windowID != actedOnWindowID,
                  let nextIndex = items.firstIndex(where: { $0.windowID == windowID }) else {
                continue
            }
            selectedRowIndex = nextIndex
            return
        }

        // The acted-on item is the only surviving item. Keeping the clamped
        // row is the only meaningful selection in that case.
        selectedRowIndex = min(max(index, 0), items.count - 1)
    }

    /// Restores the selected window when leaving a target-space submenu without
    /// changing the batch list.
    func restoreBatchMoveSelection(
        toWindowID windowID: Int,
        staged: Bool,
        preferredIndex: Int
    ) {
        let items = batchMoveSelectableItems
        if let index = items.firstIndex(where: { $0.windowID == windowID && $0.isStaged == staged }) {
            selectedRowIndex = index
            return
        }

        selectedRowIndex = items.isEmpty
            ? 0
            : min(max(preferredIndex, 0), items.count - 1)
    }
    
    var batchMoveSections: [BatchMoveSection] {
        var sections: [BatchMoveSection] = []
        let selectable = batchMoveSelectableItems
        
        // Group staged
        let stagedItems = selectable.filter {
            if case .staged = $0 { return true }
            return false
        }
        if !stagedItems.isEmpty {
            sections.append(BatchMoveSection(
                id: "staged",
                title: String(localized: "Staged Moves (Pending)"),
                subtitle: String(format: String(localized: "%lld items"), stagedItems.count),
                items: stagedItems
            ))
        }
        
        // Group unstaged by space
        let unstagedItems = selectable.filter {
            if case .unstaged = $0 { return true }
            return false
        }
        
        var seenSpaceIDs = Set<String>()
        for space in spacesGroupedByDisplay where seenSpaceIDs.insert(space.id).inserted {
            let spaceItems = unstagedItems.filter {
                if case .unstaged(let window, _) = $0, window.space.id == space.id {
                    return true
                }
                return false
            }
            if !spaceItems.isEmpty {
                sections.append(BatchMoveSection(
                    id: "space-\(space.id)",
                    title: shouldShowDisplayNameForSpaces
                        ? "\(space.displayName) · \(space.name)"
                        : space.name,
                    subtitle: String(format: String(localized: "%lld windows"), spaceItems.count),
                    items: spaceItems
                ))
            }
        }
        
        return sections
    }
}
