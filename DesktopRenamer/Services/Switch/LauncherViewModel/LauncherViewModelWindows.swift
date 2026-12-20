import AppKit
import Foundation
import SwiftUI

@MainActor
extension LauncherViewModel {

    func spaceDisplaySections(for spaces: [SpaceGroup]) -> [LauncherSpaceDisplaySection] {
        var displayOrder: [String] = []
        var displayNames: [String: String] = [:]
        var rowsByDisplay: [String: [LauncherSpaceDisplayRow]] = [:]

        for (index, space) in spaces.enumerated() {
            let displayID = space.displayID.isEmpty ? "display-name:\(space.displayName)" : space.displayID
            if displayNames[displayID] == nil {
                displayOrder.append(displayID)
                displayNames[displayID] = space.displayName
            }
            rowsByDisplay[displayID, default: []].append(LauncherSpaceDisplayRow(space: space, index: index))
        }

        return displayOrder.compactMap { displayID in
            guard let displayName = displayNames[displayID],
                  let rows = rowsByDisplay[displayID] else {
                return nil
            }
            return LauncherSpaceDisplaySection(
                displayID: displayID,
                displayName: displayName,
                rows: rows
            )
        }
    }

    var spacesGroupedByDisplay: [SpaceGroup] {
        spaceDisplaySections(for: currentSpaces).flatMap { $0.rows.map(\.space) }
    }

    func placeholderSpace(for pendingSpace: PendingSpaceCreation) -> SpaceGroup {
        let lastExistingSpaceNumber = spacesGroupedByDisplay
            .filter { $0.displayID == pendingSpace.display.id && !$0.isFullscreen }
            .map(\.num)
            .max() ?? 0
        let earlierPendingSpaceCount = pendingSpaceCreationsForMove
            .prefix { $0.id != pendingSpace.id }
            .filter { $0.display.id == pendingSpace.display.id }
            .count

        return pendingSpace.placeholderSpace(
            number: lastExistingSpaceNumber + earlierPendingSpaceCount + 1
        )
    }

    var filteredWindows: [WindowEntry] {
        let matchingWindows: [WindowEntry]
        if searchQuery.isEmpty {
            matchingWindows = currentWindows
        } else {
            let query = searchQuery.lowercased()
            matchingWindows = currentWindows.filter {
                matchesQuery(query, target: $0.title, pinyin: $0.pinyinTitle) ||
                matchesQuery(query, target: $0.ownerName, pinyin: $0.pinyinOwnerName) ||
                matchesQuery(query, target: $0.space.name, pinyin: $0.space.pinyinName)
            }
        }

        // A CGWindowID identifies one window, even if the system snapshot
        // reports it more than once. Keep row IDs and their global indices
        // one-to-one so selection and shortcut hints cannot alias later rows.
        var seenWindowIDs = Set<Int>()
        let uniqueMatchingWindows = matchingWindows.filter { window in
            seenWindowIDs.insert(window.id).inserted
        }

        // Keep this order aligned with listWindowsSections, which renders one
        // section per space. Keyboard navigation and row actions use these
        // flattened indices, while the visual selection follows each window ID.
        let spaceOrder = Dictionary(uniqueKeysWithValues: spacesGroupedByDisplay.enumerated().map {
            ($0.element.id, $0.offset)
        })
        let displayOrderedWindows = uniqueMatchingWindows.enumerated()
            .sorted { left, right in
                let leftSpaceOrder = spaceOrder[left.element.space.id] ?? Int.max
                let rightSpaceOrder = spaceOrder[right.element.space.id] ?? Int.max
                return leftSpaceOrder == rightSpaceOrder
                    ? left.offset < right.offset
                    : leftSpaceOrder < rightSpaceOrder
            }
            .map(\.element)

        guard showWindowsWhenLauncherOpens else { return displayOrderedWindows }

        let stagedWindows = displayOrderedWindows
            .filter { stagedMoves[$0.id] != nil }
            .sorted {
                if $0.title != $1.title {
                    return $0.title < $1.title
                }
                return $0.id < $1.id
            }
        let unstagedWindows = displayOrderedWindows.filter { stagedMoves[$0.id] == nil }
        return stagedWindows + unstagedWindows
    }
    
    var selectedWindowForListWindows: WindowEntry? {
        let windows = filteredWindows
        if let selectedListWindowID,
           let window = windows.first(where: { $0.id == selectedListWindowID }) {
            return window
        }

        let index = selectedRowIndex
        guard index >= 0 && index < windows.count else { return nil }
        return windows[index]
    }

    var selectedListWindowHasStagedAction: Bool {
        guard let window = selectedWindowForListWindows else { return false }
        return stagedMoves[window.id] != nil
    }

    func listWindowIDBelow(_ window: WindowEntry, in windows: [WindowEntry]? = nil) -> Int? {
        let windows = windows ?? filteredWindows
        guard let index = windows.firstIndex(where: { $0.id == window.id }) else { return nil }
        let nextIndex = index + 1
        return windows.indices.contains(nextIndex) ? windows[nextIndex].id : nil
    }

    func selectListWindowAfterStaging(nextWindowID: Int?, fallbackIndex: Int) {
        let windows = filteredWindows
        guard !windows.isEmpty else {
            selectedRowIndex = 0
            selectedListWindowID = nil
            return
        }

        if let nextWindowID,
           let nextIndex = windows.firstIndex(where: { $0.id == nextWindowID }) {
            selectedListWindowID = nextWindowID
            selectedRowIndex = nextIndex
        } else {
            reconcileListWindowsSelection(preferredIndex: fallbackIndex)
        }
    }

    /// Keeps the list's visual selection attached to the selected window as
    /// filtering and WindowServer refreshes change the array's indices.
    func synchronizeSelectedListWindowID() {
        guard stagingWindow == nil else { return }
        guard activeCommand?.type == .listWindows else {
            selectedListWindowID = nil
            return
        }

        let windows = filteredWindows
        selectedListWindowID = windows.indices.contains(selectedRowIndex)
            ? windows[selectedRowIndex].id
            : nil
    }

    func reconcileListWindowsSelection(preferredIndex: Int? = nil) {
        guard stagingWindow == nil else { return }
        guard activeCommand?.type == .listWindows else {
            selectedListWindowID = nil
            return
        }

        let windows = filteredWindows
        guard !windows.isEmpty else {
            selectedRowIndex = 0
            selectedListWindowID = nil
            return
        }

        if let preferredIndex {
            let index = min(max(preferredIndex, 0), windows.count - 1)
            selectedListWindowID = windows[index].id
            selectedRowIndex = index
            return
        }

        if let selectedListWindowID,
           let index = windows.firstIndex(where: { $0.id == selectedListWindowID }) {
            selectedRowIndex = index
        } else {
            selectedRowIndex = min(max(selectedRowIndex, 0), windows.count - 1)
        }
    }
    
    var listWindowsSections: [ListWindowsSection] {
        var sections: [ListWindowsSection] = []
        let indexedWindows = filteredWindows.enumerated().map { index, window in
            (index: index, window: window)
        }

        let stagedWindows = showWindowsWhenLauncherOpens
            ? indexedWindows.filter { stagedMoves[$0.window.id] != nil }
            : []
        if !stagedWindows.isEmpty {
            let items = stagedWindows.map {
                ListWindowsItem(window: $0.window, index: $0.index, sectionID: "staged-actions")
            }
            sections.append(ListWindowsSection(
                id: "staged-actions",
                title: String(localized: "Staged Actions"),
                subtitle: String(format: String(localized: "%lld items"), stagedWindows.count),
                items: items
            ))
        }

        let windowsToGroupBySpace = showWindowsWhenLauncherOpens
            ? indexedWindows.filter { stagedMoves[$0.window.id] == nil }
            : indexedWindows

        var includedSpaceIDs = Set<String>()
        var sectionSpaces = spacesGroupedByDisplay.filter {
            includedSpaceIDs.insert($0.id).inserted
        }
        for item in indexedWindows where includedSpaceIDs.insert(item.window.space.id).inserted {
            sectionSpaces.append(item.window.space)
        }

        for space in sectionSpaces {
            let windowsInSpace = windowsToGroupBySpace.filter { $0.window.space.id == space.id }
            if windowsInSpace.isEmpty { continue }

            let sectionID = "space-\(space.id)"
            let items = windowsInSpace.map {
                ListWindowsItem(window: $0.window, index: $0.index, sectionID: sectionID)
            }
            
            sections.append(ListWindowsSection(
                id: sectionID,
                title: shouldShowDisplayNameForSpaces
                    ? "\(space.displayName) · \(space.name)"
                    : space.name,
                subtitle: String(format: space.isFullscreen ? String(localized: "Fullscreen") : String(localized: "%lld windows"), items.count),
                items: items
            ))
        }
        return sections
    }
    
    var visibleRowsCount: Int {
        if isSpaceMenuOpen {
            return spaceMenuSelectableCount
        }

        if activeCommand == nil {
            return filteredCommands.count
        } else {
            if stagingWindow != nil {
                return filteredMoveWindowSpaces.count
            }
            switch activeCommand?.type {
            case .switchToDesktop:
                return filteredSpaces.count
            case .moveWindow:
                return filteredActiveWindowMoveSpaces.count
            case .listWindows:
                return filteredWindows.count
            case .batchMoveWindows:
                return batchMoveSelectableItems.count
            case .renameCurrentSpace:
                return 1
            default:
                return 0
            }
        }
    }

    var spaceMenuSpaces: [SpaceGroup] {
        var candidates: [SpaceGroup]
        if stagingWindow != nil {
            candidates = unfilteredMoveWindowSpaces
            if !isExecutingRestoreToImmediately {
                candidates.append(contentsOf: pendingSpaceCreationsForMove.map(placeholderSpace(for:)))
            }
        } else {
            switch activeCommand?.type {
            case .moveWindow:
                candidates = unfilteredActiveWindowMoveSpaces
            case .switchToDesktop:
                candidates = unfilteredSwitchSpaces
            default:
                candidates = []
            }
        }

        return filterSpaceGroups(candidates, query: submenuSearchQuery)
    }

    var spaceMenuSelectableCount: Int {
        spaceMenuSpaces.count + (stagingWindow == nil ? 0 : 1)
    }

    func executeSpaceMenuSelection() {
        guard !isLauncherBusy else { return }

        let spaces = spaceMenuSpaces
        if stagingWindow != nil, spaceMenuSelectedIndex == spaces.count {
            let prefillName = spaces.isEmpty
                ? submenuSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                : ""
            // Create Space replaces this picker, so retain its row and filter for Escape.
            spaceMenuReturnState = LauncherSpaceMenuReturnState(
                selectedIndex: spaceMenuSelectedIndex,
                searchQuery: submenuSearchQuery
            )
            beginSpaceCreation(prefillName: prefillName)
            if !isSpaceCreationDisplayMenuOpen && !isSpaceCreationNameMenuOpen {
                restoreSpaceMenuIfNeeded()
            }
            return
        }
        guard spaces.indices.contains(spaceMenuSelectedIndex) else { return }
        selectedRowIndex = spaceMenuSelectedIndex
        executeRowAction()
    }
    
    func loadData() {
        dataLoadGeneration &+= 1
        let loadGeneration = dataLoadGeneration

        guard let manager = AppDelegate.shared.spaceManager else {
            isLoadingData = false
            return
        }
        isLoadingData = true
        
        let spaces = manager.spaceNameDict
        var names: [String: String] = [:]
        for s in spaces {
            names[s.id] = manager.getSpaceName(s.id)
        }
        
        var displaySpaceNumbers: [String: Int] = [:]
        let loadedSpaces = spaces.map { space in
            let number: Int
            if space.isFullscreen {
                number = space.num
            } else {
                let nextNumber = displaySpaceNumbers[space.displayID, default: 0] + 1
                displaySpaceNumbers[space.displayID] = nextNumber
                number = nextNumber
            }

            return SpaceGroup(
                id: space.id,
                name: names[space.id] ?? "",
                displayName: getDisplayName(for: space.displayID),
                num: number,
                isFullscreen: space.isFullscreen,
                appPath: space.appPath,
                displayID: space.displayID
            )
        }

        let spaceGroupsByID = Dictionary(uniqueKeysWithValues: loadedSpaces.map { ($0.id, $0) })
        
        // If we are renaming space, pre-fill text
        if activeCommand?.type == .renameCurrentSpace {
            currentSpaces = loadedSpaces
            renameInputText = manager.getSpaceName(manager.currentSpaceUUID)
            isLoadingData = false
            return
        }
        
        // Query windows in background
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            
            let records = SpaceHelper.getWindowRecordsForAllSpaces(spaces: spaces)
            let windows = Self.makeWindowEntries(records, spacesByID: spaceGroupsByID)
            
            DispatchQueue.main.async {
                guard self.dataLoadGeneration == loadGeneration else { return }

                let terminatingPIDs = self.terminatingApplicationPIDs
                self.currentSpaces = loadedSpaces
                self.currentWindows = windows.filter { !terminatingPIDs.contains($0.pid) }
                self.listWindowsSnapshotRevision &+= 1
                if self.activeCommand?.type == .listWindows {
                    // A close or quit can remove the selected window while a
                    // refresh is in flight. Keeping the old index naturally
                    // selects the next window, while clamping selects the
                    // final remaining window when the old one was last.
                    self.selectedRowIndex = min(
                        max(self.selectedRowIndex, 0),
                        max(self.filteredWindows.count - 1, 0)
                    )
                }
                self.terminatingApplicationPIDs = terminatingPIDs.filter {
                    NSRunningApplication(processIdentifier: $0) != nil
                }
                self.isLoadingData = false
            }
        }
    }

    /// SpaceManager reconciles active-space changes asynchronously. If the
    /// launcher opens during that transition, reload its window snapshot after
    /// the related Space publications settle.
    func scheduleWindowListRefreshForSpaceContextChange() {
        guard activeCommand?.type == .listWindows else { return }

        pendingLauncherSpaceRefresh?.cancel()
        pendingLauncherSpaceRefresh = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 200_000_000)
            } catch {
                return
            }

            guard let self,
                  !Task.isCancelled,
                  self.activeCommand?.type == .listWindows else {
                return
            }

            self.pendingLauncherSpaceRefresh = nil
            self.loadData()
        }
    }

    func removeApplicationWindowsFromList(pid: Int32) {
        terminatingApplicationPIDs.insert(pid)
        currentWindows.removeAll { $0.pid == pid }
        selectedRowIndex = min(selectedRowIndex, max(filteredWindows.count - 1, 0))
    }
    
    func getDisplayName(for uuidString: String) -> String {
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { continue }
            let uuidStr = CFUUIDCreateString(nil, uuid) as String
            if uuidStr == uuidString {
                return screen.localizedName
            }
        }
        return "Display"
    }
    
    private nonisolated static func makeWindowEntries(
        _ records: [SpaceAPIWindow],
        spacesByID: [String: SpaceGroup]
    ) -> [WindowEntry] {
        records.compactMap { record in
            guard let space = spacesByID[record.spaceID] else { return nil }
            return WindowEntry(
                id: record.id,
                pid: record.pid,
                ownerName: record.ownerName,
                appPath: record.appPath ?? "",
                title: record.title ?? "",
                space: space,
                spaceIDs: record.spaceIDs,
                isMinimized: record.isMinimized,
                isHidden: record.isHidden
            )
        }
    }
}
