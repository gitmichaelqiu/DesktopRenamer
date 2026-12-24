import Foundation
import AppKit
import SwiftUI

enum DesktopRearrangementDirection {
    case up
    case down
}

#if DEBUG
enum LauncherDisplaySimulation {
    static let displayID = "desktoprenamer.debug.external-display"
    static var isEnabled = false
    static let spaces = [
        DesktopSpace(id: "debug-external-space-1", customName: "Sim Space 1", num: 1, displayID: displayID),
        DesktopSpace(id: "debug-external-space-2", customName: "Sim Space 2", num: 2, displayID: displayID),
        DesktopSpace(id: "debug-external-space-3", customName: "Sim Space 3", num: 3, displayID: displayID),
    ]
}
#endif

enum LauncherOptionItem: String, Identifiable {
    case showPreviewLabels
    case showActiveLabels
    case keepActiveLabelVisibleOnDesktop
    case reloadSpaceLabels
    case unifiedLauncher

    var id: String { rawValue }

    var title: String {
        switch self {
        case .showPreviewLabels:
            return String(localized: "Show Preview Labels")
        case .showActiveLabels:
            return String(localized: "Show Active Space Labels")
        case .keepActiveLabelVisibleOnDesktop:
            return String(localized: "Keep Visible on Desktop")
        case .reloadSpaceLabels:
            return String(localized: "Reload Space Labels")
        case .unifiedLauncher:
            return String(localized: "Use Unified Launcher")
        }
    }

    var systemImage: String {
        switch self {
        case .showPreviewLabels:
            return "appwindow.swipe.rectangle"
        case .showActiveLabels:
            return "rectangle.inset.filled.and.cursorarrow"
        case .keepActiveLabelVisibleOnDesktop:
            return "desktopcomputer"
        case .reloadSpaceLabels:
            return "arrow.clockwise"
        case .unifiedLauncher:
            return "list.bullet"
        }
    }
}

struct LauncherCommandKMenuReturnState {
    let targetWindow: WindowEntry?
    let targetSpace: SpaceGroup?
    let selectedAction: LauncherCommandKAction?
    let selectedIndex: Int
    let searchQuery: String
}

struct LauncherSpaceMenuReturnState {
    let selectedIndex: Int
    let searchQuery: String
}

@MainActor class LauncherViewModel: ObservableObject {
    @AppStorage("com.michaelqiu.desktoprenamer.automaticallyRankCommands") var automaticallyRankCommands: Bool = true
    @AppStorage("com.michaelqiu.desktoprenamer.launcherManualCommandOrder") var launcherManualCommandOrder: String = ""
    @AppStorage("com.michaelqiu.desktoprenamer.showWindowsWhenLauncherOpens") var showWindowsWhenLauncherOpens: Bool = false
    @AppStorage("com.michaelqiu.desktoprenamer.showSourceSpaceInMoveWindowToSubmenu") var showSourceSpaceInMoveWindowToSubmenu: Bool = false

    var manualCommandOrder: [String] {
        if launcherManualCommandOrder.isEmpty {
            return allCommands.map { $0.id }
        }
        let storedIds = launcherManualCommandOrder.components(separatedBy: ",")
        var order = storedIds.filter { id in allCommands.contains(where: { $0.id == id }) }
        for cmd in allCommands {
            if !order.contains(cmd.id) {
                order.append(cmd.id)
            }
        }
        return order
    }

    func moveCommand(at index: Int, direction: Int) {
        var order = manualCommandOrder
        let targetIndex = index + direction
        guard targetIndex >= 0 && targetIndex < order.count else { return }
        order.swapAt(index, targetIndex)
        saveManualCommandOrder(order)
    }

    func moveCommand(id sourceID: String, before targetID: String) {
        var order = manualCommandOrder
        guard sourceID != targetID,
              let sourceIndex = order.firstIndex(of: sourceID),
              let targetIndex = order.firstIndex(of: targetID) else { return }

        order.remove(at: sourceIndex)
        let insertionIndex = order.firstIndex(of: targetID) ?? targetIndex
        order.insert(sourceID, at: insertionIndex)
        saveManualCommandOrder(order)
    }

    func moveCommandToEnd(id sourceID: String) {
        var order = manualCommandOrder
        guard let sourceIndex = order.firstIndex(of: sourceID), sourceIndex < order.count - 1 else { return }

        let source = order.remove(at: sourceIndex)
        order.append(source)
        saveManualCommandOrder(order)
    }

    private func saveManualCommandOrder(_ order: [String]) {
        launcherManualCommandOrder = order.joined(separator: ",")
        objectWillChange.send()
    }

    @Published var searchQuery: String = "" {
        didSet {
            isKeyboardSelection = true
            selectedRowIndex = 0
            isBottomBarFocused = false
        }
    }
    @Published var submenuSearchQuery: String = "" {
        didSet {
            spaceMenuSelectedIndex = 0
            commandKSelectedIndex = 0
            isKeyboardSelection = true
        }
    }
    @Published var spaceBarQuery: String = "" {
        didSet {
            selectedSpaceIndex = 0
            isKeyboardSelection = true
            ensureSelectedDisplayGroupMatchesSpaceBarQuery()
            if isBottomBarFocused {
                spaceSelectionScrollRequest += 1
            }
        }
    }
    @Published var selectedRowIndex: Int = 0 {
        didSet {
            synchronizeSelectedBatchWindowID()
            synchronizeSelectedListWindowID()
            if activeCommand?.type == .listWindows,
               stagingWindow == nil,
               isKeyboardSelection {
                listWindowsKeyboardScrollRequest &+= 1
            }
        }
    }
    @Published var listWindowsKeyboardScrollRequest: Int = 0
    @Published var hoveredListWindowID: Int?
    var selectedBatchWindowID: Int?
    @Published var selectedListWindowID: Int?
    var selectedListWindowIDAfterStaging: Int?
    var selectedListWindowIndexAfterStaging: Int?
    // Keep the root command identity while a command page is open. The
    // visible root order can change when command ranking is updated, so an
    // index alone cannot reliably restore the selected command.
    var rootCommandSelectionID: String?
    @Published var activeCommand: LauncherCommand? = nil {
        willSet {
            if activeCommand?.type == .batchMoveWindows && newValue?.type != .batchMoveWindows {
                batchExecutionTask?.cancel()
            }
            if activeCommand?.type == .batchMoveWindows && newValue?.type != .batchMoveWindows {
                stagedMoves.removeAll()
            }
        }
        didSet {
            if activeCommand?.type != .listWindows {
                hoveredListWindowID = nil
                pendingLauncherSpaceRefresh?.cancel()
                pendingLauncherSpaceRefresh = nil
            }
            searchQuery = ""
            selectedRowIndex = 0
            isKeyboardSelection = true
            isBottomBarFocused = false
            if activeCommand?.type != .switchToDesktop {
                pendingRearrangementDirections.removeAll()
            }
            if activeCommand != nil {
                loadData()
            }
        }
    }
    
    @Published var currentSpaces: [SpaceGroup] = []
    @Published var currentWindows: [WindowEntry] = [] {
        didSet {
            reconcileListWindowsSelection()
            reconcileBatchMoveSelection()
        }
    }
    @Published var listWindowsSnapshotRevision: Int = 0
    var dataLoadGeneration: UInt64 = 0
    var pendingLauncherSpaceRefresh: Task<Void, Never>?
    @Published var isLoadingData: Bool = false
    @Published var isKeyboardSelection: Bool = false
    @Published var isRearrangingSpace: Bool = false
    @Published var isExecutingAction: Bool = false
    var rearrangementRecoveryWorkItem: DispatchWorkItem?
    var pendingRearrangementDirections: [DesktopRearrangementDirection] = []
    
    @Published var showCommandNumbers: Bool = false
    @Published var isBottomBarFocused: Bool = false
    @Published var selectedSpaceIndex: Int = 0
    @Published var spaceSelectionScrollRequest: Int = 0
    @Published private(set) var launcherDisplayID: String?
    @Published private(set) var launcherCurrentSpaceID: String?
    @Published private(set) var isShowingDisplayOrderPreview = false
    @Published private(set) var isShowingCommandDisplayOrderPreview = false
    @Published private(set) var isReorderingLauncherDisplayGroup = false
    private var displayOrderPreviewDismissTask: Task<Void, Never>?
    private var displayOrderReorderTask: Task<Void, Never>?
    private var commandNumberRevealTask: Task<Void, Never>?
    private var commandModifierIsPressed = false
    private var commandModifierWasPressedWithSpaceBarFocus = false
    var focusRequestWorkItem: DispatchWorkItem?
    var focusRequestID = 0

    var shouldShowDisplayOrderPreview: Bool {
        isShowingDisplayOrderPreview ||
            (isShowingCommandDisplayOrderPreview && isBottomBarFocused && !isSubmenuOpen)
    }

    var shouldKeepLauncherDisplayGroupStationary: Bool {
        shouldShowDisplayOrderPreview || isReorderingLauncherDisplayGroup
    }

    private static let commandNumberRevealDelay: UInt64 = 400_000_000

    var launcherDisplayOrderPreviewGroupsAboveSelectedDisplay: [LauncherDisplaySpaceGroup] {
        guard shouldShowDisplayOrderPreview,
              let manager = AppDelegate.shared.spaceManager else { return [] }
        let groups = launcherDisplayOrderPreviewGroups
        let selectedDisplayID = launcherDisplayID ?? manager.currentDisplayID
        let selectedIndex = groups.firstIndex { $0.displayID == selectedDisplayID } ?? 0
        return Array(groups.prefix(selectedIndex))
    }

    var launcherDisplayOrderPreviewGroupsBelowSelectedDisplay: [LauncherDisplaySpaceGroup] {
        guard shouldShowDisplayOrderPreview,
              let manager = AppDelegate.shared.spaceManager else { return [] }
        let groups = launcherDisplayOrderPreviewGroups
        let selectedDisplayID = launcherDisplayID ?? manager.currentDisplayID
        let selectedIndex = groups.firstIndex { $0.displayID == selectedDisplayID } ?? 0
        return Array(groups.dropFirst(selectedIndex + 1))
    }

    var launcherDisplayOrderPreviewHeightBelowSelectedDisplay: CGFloat {
        LauncherDisplayOrderPreviewLayout.bottomExtensionHeight(
            for: launcherDisplayOrderPreviewGroupsBelowSelectedDisplay.count
        )
    }

    func updateCommandModifier(isPressed: Bool) {
        guard commandModifierIsPressed != isPressed else { return }
        commandModifierIsPressed = isPressed

        commandNumberRevealTask?.cancel()
        commandNumberRevealTask = nil

        guard isPressed else {
            commandModifierWasPressedWithSpaceBarFocus = false
            showCommandNumbers = false
            withAnimation(.easeInOut(duration: 0.22)) {
                isShowingCommandDisplayOrderPreview = false
            }
            return
        }

        commandModifierWasPressedWithSpaceBarFocus = isBottomBarFocused && !isSubmenuOpen
        guard !showCommandNumbers else { return }

        commandNumberRevealTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.commandNumberRevealDelay)
            guard !Task.isCancelled, let self else { return }
            self.showCommandNumbers = true
            let shouldShowPreview =
                self.commandModifierWasPressedWithSpaceBarFocus &&
                self.isBottomBarFocused &&
                !self.isSubmenuOpen &&
                self.launcherDisplayOrderPreviewGroups.count > 1
            withAnimation(.easeInOut(duration: 0.22)) {
                self.isShowingCommandDisplayOrderPreview = shouldShowPreview
            }
            self.commandNumberRevealTask = nil
        }
    }
    
    // For batch window moves
    @Published var stagedMoves: [Int: BatchStagedAction] = [:]
    @Published var stagingWindow: WindowEntry? = nil
    @Published var isExecutingBatchMove: Bool = false
    var batchExecutionTask: Task<Void, Never>?
    
    // Command K Panel Overlay State
    @Published var commandKTargetWindow: WindowEntry? = nil {
        didSet {
            if commandKTargetWindow != nil {
                commandKSelectedIndex = 0
            }
        }
    }
    @Published var commandKTargetSpace: SpaceGroup? = nil {
        didSet {
            if commandKTargetSpace != nil {
                commandKSelectedIndex = 0
            }
        }
    }
    @Published var closeSpaceConfirmationTarget: SpaceGroup?
    @Published var closeSpaceError: String?
    @Published var isClosingSpace = false
    @Published var renameTargetSpace: SpaceGroup? = nil
    @Published var isSpaceMenuOpen: Bool = false
    @Published var isSpaceCreationDisplayMenuOpen: Bool = false
    @Published var isSpaceCreationNameMenuOpen: Bool = false
    @Published var spaceCreationDisplayTargets: [SpaceCreationDisplay] = []
    @Published var spaceCreationDisplaySelectedIndex: Int = 0
    @Published var spaceCreationTargetDisplay: SpaceCreationDisplay?
    @Published var spaceCreationPreferredAnchorSpaceID: String?
    var spaceCreationNamePrefill = ""
    @Published var isCreatingSpace: Bool = false
    @Published var isLauncherOptionsMenuOpen: Bool = false
    @Published var spaceMenuSelectedIndex: Int = 0
    @Published var commandKSelectedIndex: Int = 0
    // Keep the parent action menu state while a command opens a nested picker or editor.
    var commandKMenuReturnState: LauncherCommandKMenuReturnState?
    // Keep the target picker state while Create Space temporarily replaces it.
    var spaceMenuReturnState: LauncherSpaceMenuReturnState?
    @Published var isStagingForRestoreTo: Bool = false
    @Published var isExecutingRestoreToImmediately: Bool = false

    var isCommandKPanelOpen: Bool {
        commandKTargetWindow != nil || commandKTargetSpace != nil || closeSpaceConfirmationTarget != nil
    }

    var isSubmenuOpen: Bool {
        isCommandKPanelOpen || isSpaceMenuOpen || isSpaceCreationDisplayMenuOpen || isSpaceCreationNameMenuOpen || isLauncherOptionsMenuOpen || renameTargetSpace != nil
    }

    var filteredLauncherOptions: [LauncherOptionItem] {
        var options: [LauncherOptionItem] = []
        if showWindowsWhenLauncherOpens {
            options.append(contentsOf: [.showPreviewLabels, .showActiveLabels])
            if AppDelegate.shared.statusBarController?.labelManager.showActiveLabels == true {
                options.append(.keepActiveLabelVisibleOnDesktop)
            }
        }
        // The classic root list already has Reload Space Labels as an action.
        if showWindowsWhenLauncherOpens {
            options.append(.reloadSpaceLabels)
        }
        if stagingWindow == nil {
            options.append(.unifiedLauncher)
        }

        let query = submenuSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return options }
        return options.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    func isLauncherOptionEnabled(_ option: LauncherOptionItem) -> Bool? {
        switch option {
        case .unifiedLauncher:
            return showWindowsWhenLauncherOpens
        case .reloadSpaceLabels:
            return nil
        case .showActiveLabels:
            return AppDelegate.shared.statusBarController?.labelManager.showActiveLabels
        case .showPreviewLabels:
            return AppDelegate.shared.statusBarController?.labelManager.showPreviewLabels
        case .keepActiveLabelVisibleOnDesktop:
            return AppDelegate.shared.statusBarController?.labelManager.showOnDesktop
        }
    }

    var isLauncherBusy: Bool {
        isRearrangingSpace || isExecutingBatchMove || isExecutingAction || isCreatingSpace || isClosingSpace
    }

    var shouldShowCommandNumbersInMainList: Bool {
        showCommandNumbers && !isSubmenuOpen && !isBottomBarFocused
    }

    var shouldShowCommandNumbersInSubmenu: Bool {
        showCommandNumbers && isSubmenuOpen
    }

    var shouldShowCommandNumbersInSpaceBar: Bool {
        showCommandNumbers && isBottomBarFocused && !isSubmenuOpen
    }

    var shouldIgnoreMainListHover: Bool {
        isKeyboardSelection || isSubmenuOpen
    }
    
    // Captured active window before launcher gains focus
    @Published var previouslyActiveWindow: (id: Int, pid: Int32, frame: CGRect)? = nil
    
    // For space renaming
    @Published var renameInputText: String = ""
    var batchMoveLastSelectedIndex: Int = 0

    var launcherDisplayGroups: [LauncherDisplaySpaceGroup] {
        guard let manager = AppDelegate.shared.spaceManager else { return [] }
        let query = spaceBarQuery

        return launcherDisplayGroupIDs(using: manager).compactMap { displayID in
            let spaces = launcherDisplaySpaces(using: manager, displayID: displayID)
            let filteredSpaces = query.isEmpty
                ? spaces
                : spaces.filter { spaceBarDisplayName(for: $0, using: manager).localizedCaseInsensitiveContains(query) }
            guard !filteredSpaces.isEmpty else { return nil }
            return LauncherDisplaySpaceGroup(displayID: displayID, spaces: filteredSpaces)
        }
    }

    var launcherDisplayOrderPreviewGroups: [LauncherDisplaySpaceGroup] {
        guard let manager = AppDelegate.shared.spaceManager else { return [] }
        #if DEBUG
        let displayIDs = launcherDisplayGroupIDs(using: manager).filter {
            $0 != LauncherDisplaySimulation.displayID
        }
        #else
        let displayIDs = launcherDisplayGroupIDs(using: manager)
        #endif

        return displayIDs.compactMap { displayID in
            let spaces = launcherDisplaySpaces(using: manager, displayID: displayID)
            guard !spaces.isEmpty else { return nil }
            return LauncherDisplaySpaceGroup(displayID: displayID, spaces: spaces)
        }
    }

    var filteredDisplaySpaces: [DesktopSpace] {
        guard let manager = AppDelegate.shared.spaceManager else { return [] }
        let displayID = launcherDisplayID ?? manager.currentDisplayID
        return launcherDisplayGroups.first(where: { $0.displayID == displayID })?.spaces ?? []
    }

    func spaceBarDisplayName(for space: DesktopSpace, using manager: SpaceManager) -> String {
        #if DEBUG
        if isSimulatedExternalDisplaySpace(space) {
            return space.customName
        }
        #endif
        return manager.getSpaceName(space.id)
    }

    #if DEBUG
    var isSimulatedExternalDisplayEnabled: Bool {
        LauncherDisplaySimulation.isEnabled
    }

    func isSimulatedExternalDisplaySpace(_ space: DesktopSpace) -> Bool {
        space.displayID == LauncherDisplaySimulation.displayID
    }

    func setSimulatedExternalDisplayEnabled(_ isEnabled: Bool) {
        guard LauncherDisplaySimulation.isEnabled != isEnabled else { return }
        LauncherDisplaySimulation.isEnabled = isEnabled

        if !isEnabled,
           launcherDisplayID == LauncherDisplaySimulation.displayID,
           let manager = AppDelegate.shared.spaceManager {
            let targetDisplayID = SpaceHelper.getCursorDisplayID().flatMap { displayID in
                manager.spaceNameDict.contains { $0.displayID == displayID } ? displayID : nil
            } ?? manager.currentDisplayID
            selectLauncherDisplayGroup(targetDisplayID)
        }

        ensureSelectedDisplayGroupMatchesSpaceBarQuery()
        objectWillChange.send()
    }
    #endif

    var selectedSpaceBarSpaceGroup: SpaceGroup? {
        let spaces = filteredDisplaySpaces
        guard spaces.indices.contains(selectedSpaceIndex) else { return nil }

        let selectedSpace = spaces[selectedSpaceIndex]
        return currentSpaces.first {
            $0.id == selectedSpace.id && $0.displayID == selectedSpace.displayID
        }
    }

    func prepareDisplayContextForPresentation(cursorDisplayID: String?) {
        guard let manager = AppDelegate.shared.spaceManager else { return }
        let cursorDisplayHasSpaces = cursorDisplayID.map { displayID in
            manager.spaceNameDict.contains { $0.displayID == displayID }
        } ?? false
        if cursorDisplayHasSpaces {
            launcherDisplayID = cursorDisplayID
        } else {
            launcherDisplayID = manager.currentDisplayID
        }
        refreshLauncherCurrentSpace()
        ensureSelectedDisplayGroupMatchesSpaceBarQuery()
    }

    func refreshLauncherCurrentSpace() {
        guard let manager = AppDelegate.shared.spaceManager else { return }
        guard let launcherDisplayID else {
            launcherCurrentSpaceID = manager.currentSpaceUUID
            return
        }

        #if DEBUG
        if isSimulatedExternalDisplayEnabled,
           launcherDisplayID == LauncherDisplaySimulation.displayID {
            launcherCurrentSpaceID = LauncherDisplaySimulation.spaces.first?.id
            return
        }
        #endif

        let displaySpaceIDs = Set(manager.spaceNameDict.filter { $0.displayID == launcherDisplayID }.map(\.id))
        launcherCurrentSpaceID = SpaceHelper.getCurrentSpaceID(for: launcherDisplayID)
            .flatMap { displaySpaceIDs.contains($0) ? $0 : nil }
            ?? manager.currentSpaceByDisplay[launcherDisplayID].flatMap {
                displaySpaceIDs.contains($0) ? $0 : nil
            }
            ?? (displaySpaceIDs.contains(manager.currentSpaceUUID) ? manager.currentSpaceUUID : nil)
    }

    func moveLauncherDisplayGroup(by offset: Int, isKeyboardInitiated: Bool = true) {
        guard offset != 0,
              !isLauncherBusy,
              let manager = AppDelegate.shared.spaceManager else {
            return
        }

        let displayIDs = launcherDisplayGroups.map(\.displayID)
        guard displayIDs.count > 1 else { return }

        let currentDisplayID = launcherDisplayID ?? manager.currentDisplayID
        guard let currentIndex = displayIDs.firstIndex(of: currentDisplayID) else { return }
        let destinationIndex = min(max(currentIndex + offset, 0), displayIDs.count - 1)
        guard destinationIndex != currentIndex else { return }

        cancelDisplayOrderReorderForFocusNavigation()
        if isKeyboardInitiated {
            isKeyboardSelection = true
        }
        selectLauncherDisplayGroup(displayIDs[destinationIndex])
    }

    private func cancelDisplayOrderReorderForFocusNavigation() {
        guard isReorderingLauncherDisplayGroup else { return }
        displayOrderReorderTask?.cancel()
        displayOrderReorderTask = nil
        isReorderingLauncherDisplayGroup = false
    }

    var canReorderLauncherDisplayGroups: Bool {
        AppDelegate.shared.spaceManager?.displayOrderMode == .custom
    }

    func moveFocusedDisplayGroupInCustomOrder(by offset: Int) {
        guard offset != 0,
              !isLauncherBusy,
              !isSubmenuOpen,
              let manager = AppDelegate.shared.spaceManager,
              manager.displayOrderMode == .custom else {
            return
        }

        let selectedDisplayID = launcherDisplayID ?? manager.currentDisplayID
        displayOrderReorderTask?.cancel()
        isReorderingLauncherDisplayGroup = true
        var didMove = false
        withAnimation(LauncherAnimation.displayReorder) {
            didMove = manager.moveCustomDisplay(selectedDisplayID, by: offset)
            if didMove {
                isShowingDisplayOrderPreview = true
            }
        }
        guard didMove else {
            isReorderingLauncherDisplayGroup = false
            return
        }
        scheduleDisplayOrderPreviewDismissal()
        displayOrderReorderTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let self else { return }
            self.isReorderingLauncherDisplayGroup = false
            self.displayOrderReorderTask = nil
        }
    }

    func dismissDisplayOrderPreview() {
        displayOrderPreviewDismissTask?.cancel()
        displayOrderPreviewDismissTask = nil
        guard isShowingDisplayOrderPreview else { return }
        withAnimation(.easeInOut(duration: 0.22)) {
            isShowingDisplayOrderPreview = false
        }
    }

    private func scheduleDisplayOrderPreviewDismissal() {
        displayOrderPreviewDismissTask?.cancel()

        displayOrderPreviewDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeInOut(duration: 0.22)) {
                self.isShowingDisplayOrderPreview = false
            }
            self.displayOrderPreviewDismissTask = nil
        }
    }

    private func ensureSelectedDisplayGroupMatchesSpaceBarQuery() {
        guard let manager = AppDelegate.shared.spaceManager,
              let firstGroup = launcherDisplayGroups.first else {
            return
        }

        let selectedDisplayID = launcherDisplayID ?? manager.currentDisplayID
        guard !launcherDisplayGroups.contains(where: { $0.displayID == selectedDisplayID }) else { return }
        selectLauncherDisplayGroup(firstGroup.displayID)
    }

    private func launcherDisplayGroupIDs(using manager: SpaceManager) -> [String] {
        var seenDisplayIDs = Set<String>()
        var displayIDs = manager.spaceNameDict.compactMap { space -> String? in
            guard !space.displayID.isEmpty,
                  seenDisplayIDs.insert(space.displayID).inserted else {
                return nil
            }
            return space.displayID
        }
        displayIDs = manager.displayIDsInPreferredOrder(displayIDs)
        #if DEBUG
        if isSimulatedExternalDisplayEnabled {
            displayIDs.append(LauncherDisplaySimulation.displayID)
        }
        #endif
        return displayIDs
    }

    private func selectLauncherDisplayGroup(_ displayID: String) {
        guard launcherDisplayID != displayID else { return }

        launcherDisplayID = displayID
        refreshLauncherCurrentSpace()

        let spaces = filteredDisplaySpaces
        selectedSpaceIndex = spaces.firstIndex { $0.id == launcherCurrentSpaceID } ?? 0
    }

    private func launcherDisplaySpaces(using manager: SpaceManager, displayID: String) -> [DesktopSpace] {
        #if DEBUG
        if isSimulatedExternalDisplayEnabled,
           displayID == LauncherDisplaySimulation.displayID {
            return LauncherDisplaySimulation.spaces
        }
        #endif

        let displaySpaces = manager.spaceNameDict.filter { $0.displayID == displayID }
        let locallyOrderedSpaces = currentSpaces.filter { $0.displayID == displayID }
        let displaySpaceIDs = Set(displaySpaces.map(\.id))

        guard Set(locallyOrderedSpaces.map(\.id)) == displaySpaceIDs else {
            return displaySpaces.sorted { $0.num < $1.num }
        }

        // Use the launcher's local ordering until SpaceManager publishes the rearrangement.
        let spacesByID = Dictionary(uniqueKeysWithValues: displaySpaces.map { ($0.id, $0) })
        return locallyOrderedSpaces.compactMap { spacesByID[$0.id] }
    }
    
    var onClose: (() -> Void)?

    var terminatingApplicationPIDs = Set<Int32>()
    
    let allCommands: [LauncherCommand] = [
        LauncherCommand(type: .switchToDesktop, title: NSLocalizedString("Switch Desktop", comment: ""), subtitle: NSLocalizedString("Select a desktop to switch to", comment: ""), iconName: "rectangle.dock", hasSubpage: true),
        LauncherCommand(type: .arrangeDisplays, title: NSLocalizedString("Arrange Displays", comment: ""), subtitle: NSLocalizedString("Enable Custom order; select a display with ↑/↓, then reorder with ⌘⇧↑/↓", comment: ""), iconName: "display.2", hasSubpage: false),
        LauncherCommand(type: .moveWindow, title: NSLocalizedString("Move Window", comment: ""), subtitle: NSLocalizedString("Move the active window to a selected space", comment: ""), iconName: "macwindow.and.cursorarrow", hasSubpage: true),
        LauncherCommand(type: .listWindows, title: NSLocalizedString("List Windows", comment: ""), subtitle: NSLocalizedString("Search and manage open application windows", comment: ""), iconName: "macwindow", hasSubpage: true),
        LauncherCommand(type: .batchMoveWindows, title: NSLocalizedString("Manage Windows", comment: ""), subtitle: NSLocalizedString("Stage and execute window operations across desktops", comment: ""), iconName: "macwindow.on.rectangle", hasSubpage: true),
        LauncherCommand(type: .createSpace, title: NSLocalizedString("Menu.CreateSpace", comment: "Create a new desktop Space"), subtitle: NSLocalizedString("Create a new desktop", comment: ""), iconName: "plus.rectangle", hasSubpage: false),
        LauncherCommand(type: .renameCurrentSpace, title: NSLocalizedString("Rename Current Space", comment: ""), subtitle: NSLocalizedString("Rename the current space to a new label", comment: ""), iconName: "pencil", hasSubpage: true),
        LauncherCommand(type: .reloadLabels, title: NSLocalizedString("Reload Space Labels", comment: ""), subtitle: NSLocalizedString("Force refresh all space name labels on displays", comment: ""), iconName: "arrow.clockwise", hasSubpage: false),
        LauncherCommand(type: .toggleActiveLabel, title: NSLocalizedString("Toggle Active Space Label", comment: ""), subtitle: NSLocalizedString("Show or hide the active space label overlay", comment: ""), iconName: "rectangle.inset.filled.and.cursorarrow", hasSubpage: false),
        LauncherCommand(type: .togglePreviewLabel, title: NSLocalizedString("Toggle Preview Space Label", comment: ""), subtitle: NSLocalizedString("Show or hide the preview space labels overlay", comment: ""), iconName: "appwindow.swipe.rectangle", hasSubpage: false),
        LauncherCommand(type: .toggleActiveLabelVisibility, title: NSLocalizedString("Toggle Active Space Label Visibility", comment: ""), subtitle: NSLocalizedString("Pin space label on desktop or hide on apps", comment: ""), iconName: "eye", hasSubpage: false)
    ]
    
    func getCommandFrequency(_ id: String) -> Int {
        let frequencies = UserDefaults.standard.dictionary(forKey: "LauncherCommandFrequency") as? [String: Int] ?? [:]
        return frequencies[id] ?? 0
    }
    
    func incrementCommandFrequency(_ id: String) {
        var frequencies = UserDefaults.standard.dictionary(forKey: "LauncherCommandFrequency") as? [String: Int] ?? [:]
        frequencies[id] = (frequencies[id] ?? 0) + 1
        UserDefaults.standard.set(frequencies, forKey: "LauncherCommandFrequency")
        objectWillChange.send()
    }
}
