import SwiftUI
import AppKit

struct LauncherView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager = AppDelegate.shared.spaceManager!
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var displayPreviewNamespace
    
    var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        let previewGroupsAbove = viewModel.launcherDisplayOrderPreviewGroupsAboveSelectedDisplay
        let previewGroupsBelow = viewModel.launcherDisplayOrderPreviewGroupsBelowSelectedDisplay
        let previewHeightAbove = LauncherDisplayOrderPreviewLayout.extensionHeight(for: previewGroupsAbove.count)
        let previewHeightBelow = LauncherDisplayOrderPreviewLayout.bottomExtensionHeight(for: previewGroupsBelow.count)
        let baseLauncherHeight = LauncherLayout.launcherHeight

        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    // Header (Typing Bar)
                    HStack(spacing: 0) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(colors.textSecondary)
                            .font(.system(size: 18, weight: .medium))
                            .symbolRenderingMode(.hierarchical)
                            .frame(width: 22, height: 22)
                            .padding(.trailing, 8)
                    
                        if viewModel.activeCommand?.type == .renameCurrentSpace {
                            SearchTextField(
                                text: $viewModel.renameInputText,
                                isDark: colors.isDark,
                                isTypingDisabled: viewModel.isLauncherBusy,
                                isInteractionDisabled: viewModel.isLauncherBusy,
                                onUpArrow: {},
                                onDownArrow: {},
                                onEnter: {
                                    viewModel.executeRowAction()
                                },
                                onEscape: {
                                    viewModel.handleEscapeKey()
                                },
                                onKeyEquivalent: { _ in false },
                                placeholder: NSLocalizedString("New Space Name...", comment: ""),
                                textFieldFont: NSFont.systemFont(ofSize: 20, weight: .regular),
                                textFieldColor: .labelColor,
                                placeholderColor: .placeholderTextColor,
                                usesSingleLineMode: true
                            )
                            .frame(height: 36)
                        } else {
                            SearchTextField(
                                text: $viewModel.searchQuery,
                                isDark: colors.isDark,
                                isTypingDisabled: viewModel.isSubmenuOpen || viewModel.isLauncherBusy,
                                isInteractionDisabled: viewModel.isLauncherBusy,
                                onUpArrow: {
                                    if viewModel.isCommandKPanelOpen {
                                        viewModel.selectPreviousCommandKAction()
                                    } else if viewModel.isSpaceMenuOpen {
                                        viewModel.isKeyboardSelection = true
                                        viewModel.spaceMenuSelectedIndex = max(viewModel.spaceMenuSelectedIndex - 1, 0)
                                    } else {
                                        viewModel.moveMainListSelection(by: -1)
                                    }
                                },
                                onDownArrow: {
                                    if viewModel.isCommandKPanelOpen {
                                        viewModel.selectNextCommandKAction()
                                    } else if viewModel.isSpaceMenuOpen {
                                        viewModel.isKeyboardSelection = true
                                        viewModel.spaceMenuSelectedIndex = min(
                                            viewModel.spaceMenuSelectedIndex + 1,
                                            max(viewModel.spaceMenuSpaces.count - 1, 0)
                                        )
                                    } else {
                                        viewModel.moveMainListSelection(by: 1)
                                    }
                                },
                                onLeftArrow: {
                                    if viewModel.isCommandKPanelOpen || viewModel.isSpaceMenuOpen {
                                        return true
                                    }
                                    if viewModel.isBottomBarFocused {
                                        viewModel.moveSpaceSelection(by: -1)
                                        return true
                                    }
                                    if viewModel.searchQuery.isEmpty {
                                        viewModel.focusSpaceBar(movingBy: -1)
                                        return true
                                    }
                                    return false
                                },
                                onRightArrow: {
                                    if viewModel.isCommandKPanelOpen || viewModel.isSpaceMenuOpen {
                                        return true
                                    }
                                    if viewModel.isBottomBarFocused {
                                        viewModel.moveSpaceSelection(by: 1)
                                        return true
                                    }
                                    if viewModel.searchQuery.isEmpty {
                                        viewModel.focusSpaceBar(movingBy: 1)
                                        return true
                                    }
                                    return false
                                },
                                onEnter: {
                                    if viewModel.isCommandKPanelOpen {
                                        viewModel.executeCommandKAction()
                                    } else if viewModel.isSpaceMenuOpen {
                                        viewModel.executeSpaceMenuSelection()
                                    } else if viewModel.isBottomBarFocused {
                                        viewModel.executeBottomBarSpaceAction()
                                    } else {
                                        viewModel.executeRowAction()
                                    }
                                },
                                onCommandEnter: {
                                    if viewModel.isBottomBarFocused {
                                        return
                                    } else if viewModel.isCommandKPanelOpen {
                                        viewModel.executeCommandKAction()
                                    } else if viewModel.isSpaceMenuOpen {
                                        viewModel.executeSpaceMenuSelection()
                                    } else if !viewModel.stagedMoves.isEmpty {
                                        viewModel.executeBatchMove()
                                    } else if viewModel.activeCommand?.type == .batchMoveWindows {
                                        viewModel.executeBatchMove()
                                    } else if viewModel.activeCommand?.type == .switchToDesktop || viewModel.activeCommand?.type == .moveWindow {
                                        viewModel.executeRowAction()
                                    }
                                },
                                onOptionEnter: {
                                    if viewModel.isCommandKPanelOpen ||
                                        viewModel.isSpaceMenuOpen ||
                                        viewModel.isBottomBarFocused {
                                        return
                                    }
                                },
                                onCommandNumber: { num in
                                    if viewModel.isCommandKPanelOpen {
                                        let actions = viewModel.commandKActions
                                        let index = num - 1
                                        if index >= 0 && index < actions.count {
                                            viewModel.commandKSelectedIndex = index
                                            viewModel.executeCommandKAction()
                                        }
                                    } else if viewModel.isLauncherOptionsMenuOpen {
                                        let options = viewModel.filteredLauncherOptions
                                        let index = num - 1
                                        if options.indices.contains(index) {
                                            viewModel.commandKSelectedIndex = index
                                            viewModel.executeLauncherOptionsSelection(at: index)
                                        }
                                    } else if viewModel.isSpaceMenuOpen {
                                        let index = num - 1
                                        if viewModel.spaceMenuSpaces.indices.contains(index) {
                                            viewModel.spaceMenuSelectedIndex = index
                                            viewModel.executeSpaceMenuSelection()
                                        }
                                    } else {
                                        viewModel.executeNthRowAction(num - 1)
                                    }
                                },
                                onTab: {
                                    if viewModel.isCommandKPanelOpen || viewModel.isSpaceMenuOpen { return }
                                    viewModel.handleTabKey()
                                },
                                onEscape: { viewModel.handleSearchEscape(in: .launcher) },
                                onCommandK: {
                                    guard !viewModel.isBottomBarFocused else { return }
                                    if viewModel.isCommandKPanelOpen {
                                        viewModel.commandKTargetWindow = nil
                                        viewModel.commandKTargetSpace = nil
                                    } else if (viewModel.activeCommand?.type == .batchMoveWindows ||
                                               viewModel.activeCommand?.type == .listWindows ||
                                               viewModel.activeCommand?.type == .switchToDesktop) &&
                                              viewModel.stagingWindow == nil {
                                        viewModel.showCommandKPanel()
                                    }
                                },
                                onKeyEquivalent: { event in
                                    return self.handleTextFieldKeyEquivalent(event)
                                },
                                placeholder: viewModel.activeCommand == nil
                                    ? NSLocalizedString("Search commands...", comment: "")
                                    : NSLocalizedString("Search items...", comment: ""),
                                textFieldFont: NSFont.systemFont(ofSize: 20, weight: .regular),
                                textFieldColor: .labelColor,
                                placeholderColor: .placeholderTextColor,
                                usesSingleLineMode: true
                            )
                            .frame(height: 36)
                        }
                    
                        if viewModel.isLoadingData || viewModel.isRearrangingSpace {
                            ProgressView()
                                .scaleEffect(0.6)
                                .frame(width: 20, height: 20)
                                .transition(.opacity)
                        }
                    }
                    .frame(height: LauncherLayout.searchBarHeight)
                    .padding(.horizontal, 16)
                    .padding(.top, LauncherLayout.searchBarTopPadding)
                    .animation(LauncherAnimation.fade, value: viewModel.isRearrangingSpace)
                    .zIndex(1)

                    ZStack(alignment: .bottom) {
                        Group {
                            if viewModel.activeCommand?.type == .renameCurrentSpace {
                                VStack(spacing: 12) {
                                    Spacer()
                                    Image(systemName: "pencil.line")
                                        .font(.system(size: 28, weight: .light))
                                        .foregroundColor(.secondary)

                                    Text(verbatim: String(localized: "Rename Current Space"))
                                        .font(.body)
                                        .foregroundColor(.primary)

                                    Text(verbatim: String(localized: "Type a new name above and press Enter to save"))
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                    Spacer()
                                }
                                .frame(maxHeight: .infinity)
                                .frame(maxWidth: .infinity)
                            } else if viewModel.isExecutingBatchMove {
                                VStack(spacing: 16) {
                                    ProgressView()
                                        .scaleEffect(1.2)
                                    Text(verbatim: String(localized: "Executing batch window moves..."))
                                        .font(.body)
                                        .foregroundColor(.secondary)
                                }
                                .frame(maxHeight: .infinity)
                                .frame(maxWidth: .infinity)
                            } else if viewModel.isExecutingAction {
                                VStack(spacing: 16) {
                                    ProgressView()
                                        .scaleEffect(1.2)
                                    Text(verbatim: String(localized: "Executing action..."))
                                        .font(.body)
                                        .foregroundColor(.secondary)
                                }
                                .frame(maxHeight: .infinity)
                                .frame(maxWidth: .infinity)
                            } else {
                                ListAreaView(viewModel: viewModel, spaceManager: spaceManager)
                                    .padding(.bottom, previewHeightAbove)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .animation(nil, value: previewHeightAbove)
                                    .allowsHitTesting(!viewModel.isRearrangingSpace)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        VStack(spacing: 0) {
                            Group {
                                if !previewGroupsAbove.isEmpty {
                                    LauncherDisplayOrderPreviewRows(
                                        groups: previewGroupsAbove,
                                        viewModel: viewModel,
                                        spaceManager: spaceManager,
                                        namespace: displayPreviewNamespace,
                                        insertionEdge: .bottom
                                    )
                                    .transition(.opacity)
                                    .padding(.bottom, LauncherDisplayOrderPreviewLayout.rowSpacing)
                                }
                            }
                            .animation(
                                reduceMotion ? nil : LauncherAnimation.displayGroup,
                                value: previewGroupsAbove.map(\.displayID)
                            )
                            .transaction { transaction in
                                if reduceMotion {
                                    transaction.animation = nil
                                }
                            }

                            Group {
                                if viewModel.activeCommand == nil {
                                    SpacesBottomBar(viewModel: viewModel, spaceManager: spaceManager)
                                } else if viewModel.showWindowsWhenLauncherOpens,
                                          viewModel.activeCommand?.type == .listWindows {
                                    SpacesBottomBar(
                                        viewModel: viewModel,
                                        spaceManager: spaceManager,
                                        isWindowManagementMode: true
                                    )
                                } else if viewModel.activeCommand?.type == .batchMoveWindows {
                                    BatchMoveBottomBar(viewModel: viewModel)
                                } else {
                                    CommandBottomBar(viewModel: viewModel)
                                }
                            }
                            .transaction { transaction in
                                if viewModel.shouldKeepLauncherDisplayGroupStationary {
                                    transaction.animation = nil
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                .frame(width: LauncherLayout.launcherWidth, height: baseLauncherHeight)
                .transaction { transaction in
                    if viewModel.shouldKeepLauncherDisplayGroupStationary {
                        transaction.animation = nil
                    }
                }

            }
            .frame(width: LauncherLayout.launcherWidth, height: baseLauncherHeight, alignment: .top)

            LauncherSubmenuOverlay(viewModel: viewModel, spaceManager: spaceManager)
                .frame(width: LauncherLayout.launcherWidth, height: baseLauncherHeight, alignment: .top)
        }
        .frame(width: LauncherLayout.launcherWidth, height: baseLauncherHeight, alignment: .top)
        .onChange(of: previewHeightBelow) { height in
            LauncherWindowController.shared.updateDisplayPreviewWindowHeight(height)
        }
        .onChange(of: spaceManager.currentSpaceUUID) { _ in
            viewModel.scheduleWindowListRefreshForSpaceContextChange()
        }
        .onChange(of: spaceManager.spaceNameDict) { _ in
            viewModel.scheduleWindowListRefreshForSpaceContextChange()
        }
        .onHover { isInside in
            if !isInside {
                viewModel.clearListWindowHover()
            }
        }
    }
}

struct LauncherDisplayOrderExtensionView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var displayPreviewNamespace

    var body: some View {
        let groups = viewModel.launcherDisplayOrderPreviewGroupsBelowSelectedDisplay
        let isVisible = !groups.isEmpty

        LauncherDisplayOrderPreviewRows(
            groups: groups,
            viewModel: viewModel,
            spaceManager: spaceManager,
            namespace: displayPreviewNamespace,
            insertionEdge: .top
        )
        .padding(.top, LauncherDisplayOrderPreviewLayout.rowSpacing)
        .padding(.bottom, LauncherDisplayOrderPreviewLayout.bottomExtensionPadding)
        .opacity(isVisible ? 1 : 0)
        .frame(width: LauncherLayout.launcherWidth, alignment: .topLeading)
        .animation(
            reduceMotion ? nil : LauncherAnimation.displayGroup,
            value: isVisible
        )
        .transaction { transaction in
            if reduceMotion {
                transaction.animation = nil
            }
        }
    }
}

struct ListAreaView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager
    @Environment(\.colorScheme) var colorScheme
    @State private var scrollOffset: CGFloat = 0
    @State private var listScrollState = LauncherListScrollState()
    
    var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    private func selectedListWindowRowID(
        in sections: [ListWindowsSection],
        windowID: Int?
    ) -> String? {
        guard let windowID,
              let item = sections.flatMap(\.items).first(where: { $0.window.id == windowID }) else {
            return nil
        }
        return item.id
    }

    private func revealListWindowIfNeeded(
        rowID: String,
        windowID: Int,
        restoresTop: Bool,
        topVisibleY: CGFloat,
        requiresKeyboardSelection: Bool,
        animates: Bool,
        proxy: ScrollViewProxy
    ) {
        guard viewModel.selectedListWindowID == windowID,
              viewModel.stagingWindow == nil,
              !requiresKeyboardSelection || viewModel.isKeyboardSelection else { return }

        guard let scrollView = listScrollState.scrollView,
              let rowFrame = listScrollState.rowFrames[windowID],
              scrollView.documentView != nil else {
            if animates {
                withAnimation(.easeInOut(duration: 0.12)) {
                    proxy.scrollTo(rowID)
                }
            } else {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    proxy.scrollTo(rowID)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                guard viewModel.selectedListWindowID == windowID,
                      viewModel.stagingWindow == nil,
                      !requiresKeyboardSelection || viewModel.isKeyboardSelection else { return }
                if restoresTop {
                    scrollListToTop(animates: animates)
                } else if let rowFrame = listScrollState.rowFrames[windowID] {
                    adjustListScrollView(toReveal: rowFrame, topVisibleY: topVisibleY, animates: animates)
                }
            }
            return
        }

        if restoresTop {
            scrollListToTop(animates: animates)
            return
        }

        adjustListScrollView(toReveal: rowFrame, topVisibleY: topVisibleY, animates: animates)
    }

    private func scrollListToTop(animates: Bool) {
        guard let scrollView = listScrollState.scrollView,
              let documentView = scrollView.documentView else { return }

        let clipView = scrollView.contentView
        let currentOrigin = clipView.bounds.origin
        let maximumScrollY = max(documentView.frame.height - clipView.bounds.height, 0)
        let targetY = documentView.isFlipped ? 0 : maximumScrollY
        guard abs(targetY - currentOrigin.y) > 0.5 else { return }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = animates ? 0.12 : 0
            clipView.animator().setBoundsOrigin(NSPoint(x: currentOrigin.x, y: targetY))
        } completionHandler: {
            scrollView.reflectScrolledClipView(clipView)
        }
    }

    private func adjustListScrollView(toReveal rowFrame: CGRect, topVisibleY: CGFloat, animates: Bool) {
        guard let scrollView = listScrollState.scrollView,
              let documentView = scrollView.documentView else { return }

        let clipView = scrollView.contentView
        let safeTop = min(max(topVisibleY, 0), clipView.bounds.height)
        let safeBottom = max(safeTop, clipView.bounds.height - LauncherLayout.listBottomFadeHeight)

        let viewportDelta: CGFloat
        if rowFrame.minY < safeTop {
            viewportDelta = safeTop - rowFrame.minY
        } else if rowFrame.maxY > safeBottom {
            viewportDelta = safeBottom - rowFrame.maxY
        } else {
            return
        }

        let currentOrigin = clipView.bounds.origin
        let scrollDelta = documentView.isFlipped ? -viewportDelta : viewportDelta
        let maximumScrollY = max(documentView.frame.height - clipView.bounds.height, 0)
        let targetY = min(max(currentOrigin.y + scrollDelta, 0), maximumScrollY)
        guard abs(targetY - currentOrigin.y) > 0.5 else { return }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = animates ? 0.12 : 0
            clipView.animator().setBoundsOrigin(NSPoint(x: currentOrigin.x, y: targetY))
        } completionHandler: {
            scrollView.reflectScrolledClipView(clipView)
        }
    }

    private func selectedBatchWindowRowID() -> String? {
        guard let windowID = viewModel.selectedBatchWindowID else { return nil }
        return viewModel.batchMoveSelectableItems.first(where: { $0.windowID == windowID })?.id
    }

    var body: some View {
        let currentSpaceIDsByDisplay = SpaceHelper.getCurrentSpaceIDsByDisplay()
        let fadeActivationProgress = min(scrollOffset / LauncherLayout.searchBarFadeActivationDistance, 1)
        let topFadeEnd = LauncherLayout.listTopPaddingWithSearchOverlay
            + LauncherLayout.searchBarFadeScrollExtension * fadeActivationProgress

        VStack(spacing: 0) {
            let showsRootCommands = viewModel.activeCommand == nil || (
                viewModel.isSpaceMenuOpen &&
                (viewModel.activeCommand?.type == .switchToDesktop || viewModel.activeCommand?.type == .moveWindow)
            )

            if showsRootCommands {
                // Main command list
                let commands = viewModel.filteredCommands
                if commands.isEmpty {
                    EmptyResultsView()
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(commands.enumerated()), id: \.element.id) { i, cmd in
                                    let isSelected = !viewModel.isBottomBarFocused && viewModel.selectedRowIndex == i
                                    CommandRowView(
                                        command: cmd,
                                        isSelected: isSelected,
                                        shortcutNumber: viewModel.shouldShowCommandNumbersInMainList && i < 9 ? i + 1 : nil,
                                        ignoresHover: viewModel.shouldIgnoreMainListHover
                                    )
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            viewModel.isKeyboardSelection = true
                                            viewModel.selectedRowIndex = i
                                            viewModel.executeRowAction()
                                            viewModel.finishPointerAction()
                                        }
                                        .id(cmd.id)
                                }
                            }
                            .padding(.horizontal, LauncherLayout.listHorizontalPadding)
                            .padding(.top, LauncherLayout.listTopPaddingWithSearchOverlay)
                            .padding(.bottom, LauncherLayout.bottomBarScrollClearance)
                            .launcherScrollContentPosition()
                        }
                        .scrollIndicators(.hidden)
                        .launcherScrollOffset { scrollOffset = $0 }
                        .onChange(of: viewModel.selectedRowIndex) { index in
                            if viewModel.isKeyboardSelection {
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    guard commands.indices.contains(index) else { return }
                                    proxy.scrollTo(commands[index].id, anchor: .center)
                                }
                            }
                        }
                    }
                }
            } else {
                if viewModel.stagingWindow != nil && !viewModel.isSpaceMenuOpen {
                    // Staging target space selection
                    let spaces = viewModel.filteredMoveWindowSpaces
                    if spaces.isEmpty {
                        EmptyResultsView()
                    } else {
                        let displaySections = viewModel.spaceDisplaySections(for: spaces)
                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVStack(spacing: 0) {
                                    ForEach(Array(displaySections.enumerated()), id: \.element.id) { sectionIndex, section in
                                        if viewModel.shouldShowDisplayNameForSpaces {
                                            ListSectionHeader(
                                                title: section.displayName,
                                                subtitle: "",
                                                isFirst: sectionIndex == 0
                                            )
                                        }

                                        ForEach(section.rows) { row in
                                            let i = row.index
                                            let space = row.space
                                            let isSelected = !viewModel.isBottomBarFocused && viewModel.selectedRowIndex == i
                                            let isCurrent = currentSpaceIDsByDisplay[space.displayID] == space.id
                                            ZStack {
                                                LauncherRightClickContainer(onRightClick: {
                                                    viewModel.selectedRowIndex = i
                                                    viewModel.showCommandKPanel(for: space)
                                                }) {
                                                    SpaceRowView(
                                                        space: space,
                                                        isLocked: spaceManager.lockedSpaceIDs.contains(space.id),
                                                        isSelected: isSelected,
                                                        isCurrent: isCurrent,
                                                        showDisplayName: false,
                                                        shortcutNumber: viewModel.shouldShowCommandNumbersInMainList && i < 9 ? i + 1 : nil,
                                                        ignoresHover: viewModel.shouldIgnoreMainListHover
                                                    )
                                                        .contentShape(Rectangle())
                                                        .onTapGesture {
                                                            viewModel.isKeyboardSelection = true
                                                            viewModel.selectedRowIndex = i
                                                            viewModel.executeRowAction()
                                                            viewModel.finishPointerAction()
                                                        }
                                                }
                                                .frame(maxWidth: .infinity)
                                            }
                                            .frame(maxWidth: .infinity)
                                            .id(space.id)
                                        }
                                    }
                                }
                                .padding(.horizontal, LauncherLayout.listHorizontalPadding)
                                .padding(.top, LauncherLayout.listTopPaddingWithSearchOverlay)
                                .padding(.bottom, LauncherLayout.bottomBarScrollClearance)
                                .launcherScrollContentPosition()
                            }
                            .scrollIndicators(.hidden)
                            .launcherScrollOffset { scrollOffset = $0 }
                            .onChange(of: viewModel.selectedRowIndex) { index in
                                if viewModel.isKeyboardSelection {
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        guard spaces.indices.contains(index) else { return }
                                        proxy.scrollTo(spaces[index].id, anchor: .center)
                                    }
                                }
                            }
                            .onAppear {
                                if spaces.indices.contains(viewModel.selectedRowIndex) {
                                    proxy.scrollTo(spaces[viewModel.selectedRowIndex].id, anchor: .center)
                                }
                            }
                        }
                    }
                } else {
                    switch viewModel.activeCommand?.type {
                    case .switchToDesktop, .moveWindow:
                        let spaces = viewModel.activeCommand?.type == .moveWindow
                            ? viewModel.filteredActiveWindowMoveSpaces
                            : viewModel.filteredSpaces
                        if spaces.isEmpty {
                            EmptyResultsView()
                        } else {
                            let displaySections = viewModel.spaceDisplaySections(for: spaces)
                            ScrollViewReader { proxy in
                                ScrollView {
                                    LazyVStack(spacing: 0) {
                                        ForEach(Array(displaySections.enumerated()), id: \.element.id) { sectionIndex, section in
                                            if viewModel.shouldShowDisplayNameForSpaces {
                                                ListSectionHeader(
                                                    title: section.displayName,
                                                    subtitle: "",
                                                    isFirst: sectionIndex == 0
                                                )
                                            }

                                            ForEach(section.rows) { row in
                                                let i = row.index
                                                let space = row.space
                                                let isSelected = !viewModel.isBottomBarFocused && viewModel.selectedRowIndex == i
                                                let isCurrent = currentSpaceIDsByDisplay[space.displayID] == space.id
                                                ZStack {
                                                    LauncherRightClickContainer(onRightClick: {
                                                        viewModel.selectedRowIndex = i
                                                        viewModel.showCommandKPanel(for: space)
                                                    }) {
                                                        SpaceRowView(
                                                            space: space,
                                                            isLocked: spaceManager.lockedSpaceIDs.contains(space.id),
                                                            isSelected: isSelected,
                                                            isCurrent: isCurrent,
                                                            showDisplayName: false,
                                                            shortcutNumber: viewModel.shouldShowCommandNumbersInMainList && i < 9 ? i + 1 : nil,
                                                            ignoresHover: viewModel.shouldIgnoreMainListHover
                                                        )
                                                            .contentShape(Rectangle())
                                                            .onTapGesture {
                                                                viewModel.isKeyboardSelection = true
                                                                viewModel.selectedRowIndex = i
                                                                viewModel.executeRowAction()
                                                                viewModel.finishPointerAction()
                                                            }
                                                    }
                                                    .frame(maxWidth: .infinity)
                                                }
                                                .frame(maxWidth: .infinity)
                                                .id(space.id)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, LauncherLayout.listHorizontalPadding)
                                    .padding(.top, LauncherLayout.listTopPaddingWithSearchOverlay)
                                    .padding(.bottom, LauncherLayout.bottomBarScrollClearance)
                                    .launcherScrollContentPosition()
                                }
                                .scrollIndicators(.hidden)
                                .launcherScrollOffset { scrollOffset = $0 }
                                .onChange(of: viewModel.selectedRowIndex) { index in
                                    if viewModel.isKeyboardSelection {
                                        withAnimation(.easeInOut(duration: 0.12)) {
                                            guard spaces.indices.contains(index) else { return }
                                            proxy.scrollTo(spaces[index].id, anchor: .center)
                                        }
                                    }
                                }
                                .onAppear {
                                if spaces.indices.contains(viewModel.selectedRowIndex) {
                                    proxy.scrollTo(spaces[viewModel.selectedRowIndex].id, anchor: .center)
                                }
                                }
                            }
                        }
                        
                    case .listWindows:
                        let sections = viewModel.listWindowsSections
                        if sections.isEmpty {
                            EmptyResultsView()
                        } else {
                            ScrollViewReader { proxy in
                                ScrollView {
                                    LazyVStack(alignment: .leading, spacing: 0) {
                                        ForEach(sections) { section in
                                            let isFirst = section.id == sections.first?.id
                                            ListSectionHeader(title: section.title, subtitle: section.subtitle, isFirst: isFirst)
                                            
                                            ForEach(section.items) { item in
                                                let isSelected = !viewModel.isBottomBarFocused
                                                    && viewModel.selectedRowIndex == item.index
                                                let isHovered = viewModel.hoveredListWindowID == item.window.id
                                                let stagedAction = viewModel.stagedMoves[item.window.id]
                                                ZStack {
                                                    LauncherRightClickContainer(onRightClick: {
                                                        viewModel.selectedRowIndex = item.index
                                                        viewModel.showCommandKPanel(isKeyboardInitiated: false)
                                                    }) {
                                                        Group {
                                                            if let stagedAction {
                                                                WindowBatchRowView(
                                                                    window: item.window,
                                                                    isSelected: isSelected,
                                                                    isStaged: true,
                                                                    stagedActionText: stagedAction.actionType.description,
                                                                    shortcutNumber: viewModel.shouldShowCommandNumbersInMainList && item.index < 9 ? item.index + 1 : nil,
                                                                    externalHoverState: isHovered,
                                                                    showsRowSurface: false,
                                                                    ignoresHover: viewModel.shouldIgnoreMainListHover,
                                                                    hoverResetKey: viewModel.stagedMoves.count
                                                                )
                                                            } else {
                                                                WindowRowView(
                                                                    window: item.window,
                                                                    isSelected: isSelected,
                                                                    shortcutNumber: viewModel.shouldShowCommandNumbersInMainList && item.index < 9 ? item.index + 1 : nil
                                                                )
                                                            }
                                                        }
                                                        .contentShape(Rectangle())
                                                        .onTapGesture {
                                                            viewModel.isKeyboardSelection = true
                                                            viewModel.selectedRowIndex = item.index
                                                            viewModel.executeRowAction()
                                                            viewModel.finishPointerAction()
                                                        }
                                                    }
                                                    .frame(maxWidth: .infinity)
                                                }
                                                .frame(maxWidth: .infinity)
                                                .overlay {
                                                    LauncherRowSurfaceBackground(
                                                        isSelected: isSelected,
                                                        isHovered: isHovered && !viewModel.shouldIgnoreMainListHover
                                                    )
                                                    .allowsHitTesting(false)
                                                }
                                                .onHover { isHovered in
                                                    viewModel.updateListWindowHover(
                                                        for: item.window.id,
                                                        isHovered: isHovered
                                                    )
                                                }
                                                .background {
                                                    GeometryReader { geometry in
                                                        Color.clear.preference(
                                                            key: LauncherListWindowFramesPreferenceKey.self,
                                                            value: [
                                                                item.window.id: geometry.frame(
                                                                    in: .named(LauncherLayout.listScrollCoordinateSpace)
                                                                )
                                                            ]
                                                        )
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    .id(viewModel.listWindowsSnapshotRevision)
                                    .padding(.horizontal, LauncherLayout.listHorizontalPadding)
                                    .padding(.top, LauncherLayout.listTopPaddingWithSearchOverlay)
                                    .padding(.bottom, LauncherLayout.listBottomFadeHeight)
                                    .launcherScrollContentPosition()
                                    .background(alignment: .topLeading) {
                                        LauncherScrollViewAccessor { scrollView in
                                            if listScrollState.scrollView !== scrollView {
                                                listScrollState.scrollView = scrollView
                                            }
                                        }
                                        .frame(width: 0, height: 0)
                                    }
                                }
                                .scrollIndicators(.hidden)
                                .launcherScrollOffset { scrollOffset = $0 }
                                .onPreferenceChange(LauncherListWindowFramesPreferenceKey.self) {
                                    listScrollState.rowFrames = $0
                                }
                                .onChange(of: viewModel.listWindowsKeyboardScrollRequest) { _ in
                                    guard viewModel.isKeyboardSelection,
                                          viewModel.stagingWindow == nil,
                                          let windowID = viewModel.selectedListWindowID,
                                          let rowID = selectedListWindowRowID(
                                            in: sections,
                                            windowID: windowID
                                          ) else { return }
                                    let restoresTop = sections.first?.items.first?.window.id == windowID
                                    let animates = listScrollState.shouldAnimateKeyboardScroll()
                                    DispatchQueue.main.async {
                                        revealListWindowIfNeeded(
                                            rowID: rowID,
                                            windowID: windowID,
                                            restoresTop: restoresTop,
                                            topVisibleY: topFadeEnd,
                                            requiresKeyboardSelection: true,
                                            animates: animates,
                                            proxy: proxy
                                        )
                                    }
                                }
                                .onChange(of: viewModel.listWindowsSnapshotRevision) { _ in
                                    guard !viewModel.isBottomBarFocused,
                                          let windowID = viewModel.selectedListWindowID,
                                          let rowID = selectedListWindowRowID(
                                            in: sections,
                                            windowID: windowID
                                          ) else { return }
                                    let restoresTop = sections.first?.items.first?.window.id == windowID
                                    DispatchQueue.main.async {
                                        revealListWindowIfNeeded(
                                            rowID: rowID,
                                            windowID: windowID,
                                            restoresTop: restoresTop,
                                            topVisibleY: topFadeEnd,
                                            requiresKeyboardSelection: false,
                                            animates: true,
                                            proxy: proxy
                                        )
                                    }
                                }
                                .onAppear {
                                    if let windowID = viewModel.selectedListWindowID,
                                       let rowID = selectedListWindowRowID(
                                        in: sections,
                                        windowID: windowID
                                    ) {
                                        let restoresTop = sections.first?.items.first?.window.id == windowID
                                        DispatchQueue.main.async {
                                            revealListWindowIfNeeded(
                                                rowID: rowID,
                                                windowID: windowID,
                                                restoresTop: restoresTop,
                                                topVisibleY: topFadeEnd,
                                                requiresKeyboardSelection: false,
                                                animates: true,
                                                proxy: proxy
                                            )
                                        }
                                    }
                                }
                            }
                        }
                        
                    case .batchMoveWindows:
                        let sections = viewModel.batchMoveSections
                        if sections.isEmpty {
                            EmptyResultsView()
                        } else {
                            ScrollViewReader { proxy in
                                ScrollView {
                                    LazyVStack(alignment: .leading, spacing: 0) {
                                        ForEach(sections) { section in
                                            let isFirst = section.id == sections.first?.id
                                            ListSectionHeader(title: section.title, subtitle: section.subtitle, isFirst: isFirst)
                                            
                                            ForEach(section.items) { item in
                                                let isSelected = !viewModel.isBottomBarFocused && viewModel.selectedRowIndex == item.index
                                                
                                                switch item {
                                                case .staged(let move, _):
                                                    WindowBatchRowView(
                                                        window: move.window,
                                                        isSelected: isSelected,
                                                        isStaged: true,
                                                        stagedActionText: move.actionType.description,
                                                        shortcutNumber: viewModel.shouldShowCommandNumbersInMainList && item.index < 9 ? item.index + 1 : nil,
                                                        ignoresHover: viewModel.shouldIgnoreMainListHover,
                                                        hoverResetKey: viewModel.stagedMoves.count
                                                    )
                                                        .contentShape(Rectangle())
                                                        .onTapGesture {
                                                            viewModel.isKeyboardSelection = true
                                                            viewModel.selectedRowIndex = item.index
                                                            viewModel.executeRowAction()
                                                            viewModel.finishPointerAction()
                                                        }
                                                        .id(item.id)
                                                        
                                                case .unstaged(let window, _):
                                                    LauncherRightClickContainer(onRightClick: {
                                                        viewModel.selectedRowIndex = item.index
                                                        viewModel.showCommandKPanel(isKeyboardInitiated: false)
                                                    }) {
                                                        WindowBatchRowView(
                                                            window: window,
                                                            isSelected: isSelected,
                                                            isStaged: false,
                                                            stagedActionText: "",
                                                            shortcutNumber: viewModel.shouldShowCommandNumbersInMainList && item.index < 9 ? item.index + 1 : nil,
                                                            ignoresHover: viewModel.shouldIgnoreMainListHover,
                                                            hoverResetKey: viewModel.stagedMoves.count
                                                        )
                                                            .contentShape(Rectangle())
                                                            .onTapGesture {
                                                                viewModel.isKeyboardSelection = true
                                                                viewModel.selectedRowIndex = item.index
                                                                viewModel.executeRowAction()
                                                                viewModel.finishPointerAction()
                                                            }
                                                    }
                                                        .id(item.id)
                                                }
                                            }
                                        }
                                    }
                                    .padding(.horizontal, LauncherLayout.listHorizontalPadding)
                                    .padding(.top, LauncherLayout.listTopPaddingWithSearchOverlay)
                                    .padding(.bottom, LauncherLayout.bottomBarScrollClearance)
                                    .launcherScrollContentPosition()
                                }
                                .scrollIndicators(.hidden)
                                .launcherScrollOffset { scrollOffset = $0 }
                                .onChange(of: viewModel.selectedRowIndex) { _ in
                                    guard viewModel.isKeyboardSelection,
                                          viewModel.stagingWindow == nil,
                                          let rowID = selectedBatchWindowRowID() else { return }
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        proxy.scrollTo(rowID, anchor: .center)
                                    }
                                }
                                .onAppear {
                                    DispatchQueue.main.async {
                                        if let rowID = selectedBatchWindowRowID() {
                                            proxy.scrollTo(rowID, anchor: .center)
                                        }
                                    }
                                }
                            }
                        }
                        
                    default:
                        EmptyResultsView()
                    }
                }
            }
        }
        .launcherEdgeFade(topFadeEnd: topFadeEnd, bottom: LauncherLayout.listBottomFadeHeight)
    }
}
