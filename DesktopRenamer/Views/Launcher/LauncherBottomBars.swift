import SwiftUI

private enum LauncherSpaceBarCoordinateSpace {
    static let viewport = "launcher-space-bar-viewport"
}

private struct LauncherSpaceBarFrames: Equatable {
    var selectedSpaceFrames: [String: CGRect] = [:]
    var badgeProgressBySpaceID: [String: CGFloat] = [:]
    var horizontalOffsetBySpaceID: [String: CGFloat] = [:]
    var viewportWidth: CGFloat = 0
}

private struct LauncherSpaceBarFramesPreferenceKey: PreferenceKey {
    static let defaultValue = LauncherSpaceBarFrames()

    static func reduce(value: inout LauncherSpaceBarFrames, nextValue: () -> LauncherSpaceBarFrames) {
        let nextFrames = nextValue()
        value.selectedSpaceFrames.merge(nextFrames.selectedSpaceFrames) { _, next in next }
        value.badgeProgressBySpaceID.merge(nextFrames.badgeProgressBySpaceID) { _, next in next }
        value.horizontalOffsetBySpaceID.merge(nextFrames.horizontalOffsetBySpaceID) { _, next in next }
        if nextFrames.viewportWidth > 0 {
            value.viewportWidth = nextFrames.viewportWidth
        }
    }
}

/// Drives badge growth and its compensating horizontal reveal from the same
/// interpolated values, including when the capsule content is AppKit-hosted.
private struct LauncherSpaceBarRevealDriver<Content: View>: View, Animatable {
    var badgeProgress: CGFloat
    var horizontalRevealProgress: CGFloat
    let horizontalRevealTargetOffset: CGFloat
    private let content: (CGFloat, CGFloat) -> Content

    init(
        badgeProgress: CGFloat,
        horizontalRevealProgress: CGFloat,
        horizontalRevealTargetOffset: CGFloat,
        @ViewBuilder content: @escaping (CGFloat, CGFloat) -> Content
    ) {
        self.badgeProgress = badgeProgress
        self.horizontalRevealProgress = horizontalRevealProgress
        self.horizontalRevealTargetOffset = horizontalRevealTargetOffset
        self.content = content
    }

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(badgeProgress, horizontalRevealProgress) }
        set {
            badgeProgress = newValue.first
            horizontalRevealProgress = newValue.second
        }
    }

    var body: some View {
        content(badgeProgress, horizontalRevealTargetOffset * horizontalRevealProgress)
            // These values already arrive once per animated presentation frame.
            // Do not start a second implicit animation inside the row or its host.
            .transaction { $0.animation = nil }
    }
}

private enum LauncherSpaceBarScrollTarget {
    static func id(for spaceID: String) -> String {
        "launcher-space-bar-scroll-\(spaceID)"
    }
}

struct BatchMoveBottomBar: View {
    @ObservedObject var viewModel: LauncherViewModel
    @Environment(\.colorScheme) var colorScheme

    private var runBatchActionsLabel: some View {
        HStack(spacing: 4) {
            Text(verbatim: String(localized: "Execute"))
            KeycapView(text: "⌘↵", isSelected: true, isGreenRow: true)
        }
    }

    @ViewBuilder
    private var runBatchActionsControl: some View {
        if #available(macOS 26.0, *) {
            Button {
                viewModel.executeBatchMove()
            } label: {
                runBatchActionsLabel
                    .font(LauncherTypography.bar)
                    .foregroundStyle(.white)
                    .padding(.horizontal, LauncherLayout.bottomBarControlHorizontalPadding)
                    .frame(height: LauncherLayout.bottomBarControlHeight)
            }
            .buttonStyle(.plain)
            .contentShape(Capsule())
            .glassEffect(.regular.interactive().tint(colors.greenActionBackground), in: Capsule())
            .transition(.launcherCapsule)
        } else {
            runBatchActionsLabel
                .modifier(BottomBarCapsule(isSelected: true, isActive: false, isGreen: true, colorScheme: colorScheme))
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.executeBatchMove()
                }
                .transition(.launcherCapsule)
        }
    }

    private var selectedBatchItemPresentationKey: String {
        let items = viewModel.batchMoveSelectableItems
        guard items.indices.contains(viewModel.selectedRowIndex) else {
            return "empty"
        }
        return items[viewModel.selectedRowIndex].isStaged ? "staged" : "unstaged"
    }

    private var hasBatchMoveActionContent: Bool {
        guard !viewModel.isLoadingData else { return false }
        if viewModel.stagingWindow != nil && !viewModel.isSpaceMenuOpen {
            return true
        }

        return viewModel.batchMoveSelectableItems.indices.contains(viewModel.selectedRowIndex) ||
            !viewModel.stagedMoves.isEmpty
    }
    
    var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }
    
    var body: some View {
        HStack(spacing: 8) {
            // Left side: Active command hierarchy matching Raycast look
            HStack(spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: viewModel.activeCommand?.iconName ?? "macwindow.badge.plus")
                        .font(.callout.weight(.medium))
                        .foregroundColor(colors.textPrimary)
                    Text(viewModel.activeCommand?.title ?? String(localized: "Batch Move Windows"))
                        .font(.callout.weight(.medium))
                        .foregroundColor(colors.textSecondary)
                }
                .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme))
                
                if let staging = viewModel.stagingWindow, !viewModel.isSpaceMenuOpen {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(colors.textQuaternary)
                    
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(colors.greenText)
                        Text(String(format: NSLocalizedString("Stage: %@", comment: ""), staging.ownerName))
                            .font(.subheadline)
                            .foregroundColor(colors.textPrimary)
                    }
                    .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme))
                }
            }
            .padding(LauncherLayout.bottomBarCapsulePadding)
            .launcherFrosted(in: Capsule())
            
            Spacer()
            
            // Right side: Context-sensitive actions
            if hasBatchMoveActionContent {
                HStack(spacing: LauncherLayout.bottomBarCapsuleSpacing) {
                    if viewModel.stagingWindow != nil && !viewModel.isSpaceMenuOpen {
                        // Staging target space selection
                        HStack(spacing: 4) {
                            Text(verbatim: String(localized: "Stage"))
                            KeycapView(text: "↵", isSelected: false)
                        }
                        .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            viewModel.executeRowAction()
                        }
                    } else {
                        // Selecting an item in batch move
                        let items = viewModel.batchMoveSelectableItems
                        let index = viewModel.selectedRowIndex

                        if index >= 0 && index < items.count {
                            let selectedItem = items[index]
                            Group {
                                switch selectedItem {
                                case .staged:
                                    HStack(spacing: 8) {
                                        HStack(spacing: 4) {
                                            Text(verbatim: String(localized: "Unstage"))
                                            KeycapView(text: "↵", isSelected: false)
                                        }
                                        .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            viewModel.executeRowAction()
                                        }
                                    }

                                case .unstaged:
                                    HStack(spacing: 8) {
                                        HStack(spacing: 4) {
                                            Text(verbatim: String(localized: "Move to..."))
                                            KeycapView(text: "↵", isSelected: false)
                                        }
                                        .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            viewModel.executeRowAction()
                                        }

                                        HStack(spacing: 4) {
                                            Text(verbatim: String(localized: "Actions"))
                                            KeycapView(text: "⌘K", isSelected: false)
                                        }
                                        .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme))
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            viewModel.showCommandKPanel(isKeyboardInitiated: false)
                                        }
                                    }
                                }
                            }
                            .id(selectedBatchItemPresentationKey)
                            .transition(.launcherCapsule)
                        }

                        // If there are staged moves, show run batch action
                        if !viewModel.stagedMoves.isEmpty {
                            runBatchActionsControl
                        }
                    }
                }
                .padding(LauncherLayout.bottomBarCapsulePadding)
                .launcherFrosted(in: Capsule())
                .clipShape(Capsule())
            }
        }
        .padding(.horizontal, LauncherLayout.bottomBarHorizontalPadding)
        .padding(.vertical, LauncherLayout.bottomBarVerticalPadding)
        .frame(height: LauncherLayout.bottomBarHeight)
        .animation(LauncherAnimation.capsule, value: viewModel.stagingWindow?.id ?? 0)
        .animation(LauncherAnimation.capsule, value: viewModel.stagedMoves.count)
        .animation(LauncherAnimation.capsule, value: selectedBatchItemPresentationKey)
    }
}

private struct LauncherOptionsGlyph: View {
    @Environment(\.colorScheme) private var colorScheme

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Capsule()
                .frame(width: 16, height: 2)
            Capsule()
                .frame(width: 10, height: 2)
        }
        .frame(width: 28, height: 28)
        .foregroundStyle(colors.textSecondary)
        .accessibilityHidden(true)
    }
}

struct SpacesBottomBar: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var isWindowManagementMode: Bool = false

    @State private var latestSpaceBarFrames = LauncherSpaceBarFrames()
    @State private var spaceBarNumberRevealProgress: CGFloat = 0
    @State private var spaceBarHorizontalRevealProgress: CGFloat = 0
    @State private var spaceBarHorizontalRevealTargetOffset: CGFloat = 0
    @State private var isWaitingForRevealGeometry = false

    private let labelWidth = LauncherLayout.bottomBarLabelWidth

    @ViewBuilder
    private var runBatchActionsControl: some View {
        let label = HStack(spacing: 4) {
            Text(verbatim: String(localized: "Execute"))
            KeycapView(text: "⌘↵", isSelected: true, isGreenRow: true)
        }

        if #available(macOS 26.0, *) {
            Button {
                viewModel.executeBatchMove()
            } label: {
                label
                    .font(LauncherTypography.bar)
                    .foregroundStyle(.white)
                    .padding(.horizontal, LauncherLayout.bottomBarControlHorizontalPadding)
                    .frame(height: LauncherLayout.bottomBarControlHeight)
            }
            .buttonStyle(.plain)
            .contentShape(Capsule())
            .glassEffect(.regular.interactive().tint(colors.greenActionBackground), in: Capsule())
            .transition(.launcherCapsule)
        } else {
            label
                .modifier(BottomBarCapsule(isSelected: true, isActive: false, isGreen: true, colorScheme: colorScheme))
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.executeBatchMove()
                }
                .transition(.launcherCapsule)
        }
    }
    
    var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    private var launcherOptionsButton: some View {
        Button {
            viewModel.toggleLauncherOptionsMenu()
        } label: {
            LauncherOptionsGlyph()
                .frame(
                    width: LauncherLayout.bottomBarControlHeight,
                    height: LauncherLayout.bottomBarControlHeight
                )
                .padding(LauncherLayout.bottomBarCapsulePadding)
                .contentShape(Circle())
                .launcherFrosted(in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Launcher Options"))
        .frame(width: labelWidth, height: LauncherLayout.bottomBarControlHeight, alignment: .leading)
        .padding(.trailing, 8)
        .transition(.launcherCapsule)
    }

    private var spaceBarScrollTargetID: String? {
        let spaces = viewModel.filteredDisplaySpaces
        let selectedSpaceID: String?
        if viewModel.isBottomBarFocused,
           spaces.indices.contains(viewModel.selectedSpaceIndex) {
            selectedSpaceID = spaces[viewModel.selectedSpaceIndex].id
        } else {
            selectedSpaceID = viewModel.launcherCurrentSpaceID
        }

        return selectedSpaceID
    }

    private func regularScrollTargetID(for spaceID: String) -> String {
        viewModel.filteredDisplaySpaces.last?.id == spaceID
            ? LauncherSpaceBarScrollTarget.id(for: spaceID)
            : spaceID
    }

    private var commandNumberBadgeSlotWidth: CGFloat {
        LauncherLayout.commandNumberIndicatorTrailingGap + LauncherLayout.commandNumberIndicatorWidth
    }

    private func requiredRevealOffset(
        for spaceID: String,
        in frames: LauncherSpaceBarFrames
    ) -> CGFloat? {
        let spaces = viewModel.filteredDisplaySpaces
        guard let selectedIndex = spaces.firstIndex(where: { $0.id == spaceID }) else {
            return nil
        }

        // Badges before the selected capsule push it right; its own badge
        // expands its trailing edge when it is among the first nine spaces.
        let badgeCount = min(selectedIndex + 1, 9)
        let totalBadgeWidth = CGFloat(badgeCount) * commandNumberBadgeSlotWidth
        guard let frame = frames.selectedSpaceFrames[spaceID],
              frames.viewportWidth > 0 else {
            return nil
        }

        let presentedProgress = frames.badgeProgressBySpaceID[spaceID] ?? 0
        let presentedOffset = frames.horizontalOffsetBySpaceID[spaceID] ?? 0
        let baseTrailingEdge = frame.maxX + presentedOffset - totalBadgeWidth * presentedProgress
        let projectedTrailingEdge = baseTrailingEdge + totalBadgeWidth
        let safeTrailingEdge = frames.viewportWidth - LauncherLayout.spaceBarTrailingScrollInset
        return max(0, projectedTrailingEdge - safeTrailingEdge)
    }

    private func setRevealTargetOffset(_ offset: CGFloat) {
        guard abs(spaceBarHorizontalRevealTargetOffset - offset) > 0.25 else { return }

        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            spaceBarHorizontalRevealTargetOffset = offset
        }
    }

    @discardableResult
    private func updateRevealTargetForCurrentSelection(
        using frames: LauncherSpaceBarFrames
    ) -> Bool {
        guard viewModel.shouldShowCommandNumbersInSpaceBar,
              let selectedSpaceID = spaceBarScrollTargetID,
              let offset = requiredRevealOffset(for: selectedSpaceID, in: frames) else {
            return false
        }

        setRevealTargetOffset(offset)
        return true
    }

    private func updateHorizontalRevealForCurrentSelection(
        using frames: LauncherSpaceBarFrames,
        animation: Animation?
    ) {
        let shouldRevealSelectedSpace = updateRevealTargetForCurrentSelection(using: frames)
        isWaitingForRevealGeometry = viewModel.shouldShowCommandNumbersInSpaceBar &&
            spaceBarScrollTargetID != nil &&
            !shouldRevealSelectedSpace

        withAnimation(reduceMotion ? nil : animation) {
            spaceBarHorizontalRevealProgress = shouldRevealSelectedSpace ? 1 : 0
        }
    }

    private func animateSpaceBarReveal(
        showingNumbers: Bool,
        using frames: LauncherSpaceBarFrames? = nil
    ) {
        let revealsSelectedSpace = showingNumbers &&
            spaceBarScrollTargetID != nil

        if revealsSelectedSpace {
            guard updateRevealTargetForCurrentSelection(using: frames ?? latestSpaceBarFrames) else {
                isWaitingForRevealGeometry = true
                return
            }
        } else if showingNumbers {
            setRevealTargetOffset(0)
        }

        isWaitingForRevealGeometry = false
        withAnimation(reduceMotion ? nil : LauncherAnimation.spaceBarNumberReveal) {
            spaceBarNumberRevealProgress = showingNumbers ? 1 : 0
            spaceBarHorizontalRevealProgress = revealsSelectedSpace ? 1 : 0
        }
    }
    
    var body: some View {
        HStack(spacing: 0) {
            if viewModel.isBottomBarFocused {
                ZStack(alignment: .leading) {
                    HStack(spacing: 2) {
                        if viewModel.spaceBarQuery.isEmpty {
                            (Text("Search", comment: "Label shown before the space search input when the space bar is focused.")
                                + Text(verbatim: ":"))
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        SearchTextField(
                            text: $viewModel.spaceBarQuery,
                            isDark: colors.isDark,
                            onUpArrow: {
                                viewModel.moveLauncherDisplayGroup(by: -1)
                            },
                            onDownArrow: {
                                viewModel.moveLauncherDisplayGroup(by: 1)
                            },
                            onLeftArrow: {
                                viewModel.moveSpaceSelection(by: -1)
                                return true
                            },
                            onRightArrow: {
                                viewModel.moveSpaceSelection(by: 1)
                                return true
                            },
                            onEnter: {
                                viewModel.executeBottomBarSpaceAction()
                            },
                            onCommandEnter: {},
                            onOptionEnter: {},
                            onTab: {
                                viewModel.handleTabKey()
                            },
                            onEscape: { viewModel.handleSearchEscape(in: .spaceBar) },
                            onKeyEquivalent: { _ in false },
                            placeholder: "",
                            textFieldFont: NSFont.systemFont(ofSize: 13, weight: .regular),
                            textFieldColor: viewModel.spaceBarQuery.isEmpty
                                ? NSColor.clear
                                : NSColor.secondaryLabelColor.withAlphaComponent(0.65),
                            placeholderColor: NSColor.clear,
                            usesSingleLineMode: true,
                            textFieldLineBreakMode: .byTruncatingHead,
                            focusNotificationName: NSNotification.Name("FocusSpaceBarTextField")
                        )
                        .frame(width: viewModel.spaceBarQuery.isEmpty ? 4 : labelWidth)
                    }
                    .font(.subheadline)
                    .foregroundColor(colors.textTertiary)
                }
                .padding(.leading, LauncherLayout.bottomBarControlHorizontalPadding)
                .frame(width: labelWidth, height: 28, alignment: .leading)
                .padding(.trailing, LauncherLayout.bottomBarLabelTrailingPadding)
                .transition(.launcherCapsule)
            } else {
                launcherOptionsButton
            }
            
            // Scrollable spaces list
            ScrollViewReader { scrollProxy in
                let displayGroups = viewModel.launcherDisplayGroups
                let selectedDisplayID = viewModel.launcherDisplayID ?? spaceManager.currentDisplayID
                let selectedDisplayGroupIndex = displayGroups.firstIndex {
                    $0.displayID == selectedDisplayID
                } ?? 0
                let displayGroupOffset = -CGFloat(selectedDisplayGroupIndex) * LauncherLayout.bottomBarControlHeight
                let isCoordinatingDisplayPreview = viewModel.shouldShowDisplayOrderPreview ||
                    viewModel.isReorderingLauncherDisplayGroup
                let edgeFadeAnimation: Animation? = {
                    // The pinned bar swaps its visible row immediately during focus navigation.
                    // Interpolating that row's edge mask from the previous display can blank it.
                    guard !reduceMotion, viewModel.isReorderingLauncherDisplayGroup else {
                        return nil
                    }
                    return LauncherAnimation.displayReorder
                }()

                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(displayGroups.enumerated()), id: \.element.id) { groupIndex, group in
                            let isFocusedDisplayGroup = group.displayID == selectedDisplayID
                            let focusAnimation: Animation? = {
                                guard !reduceMotion else { return nil }
                                return isCoordinatingDisplayPreview
                                    ? LauncherAnimation.displayReorder
                                    : LauncherAnimation.displayGroupFocus
                            }()

                            LauncherSpaceBarRevealDriver(
                                badgeProgress: isFocusedDisplayGroup ? spaceBarNumberRevealProgress : 0,
                                horizontalRevealProgress: isFocusedDisplayGroup ? spaceBarHorizontalRevealProgress : 0,
                                horizontalRevealTargetOffset: isFocusedDisplayGroup
                                    ? spaceBarHorizontalRevealTargetOffset
                                    : 0
                            ) { badgeLayoutProgress, groupRevealOffset in
                                let groupBadgeWidth = CGFloat(min(group.spaces.count, 9)) *
                                    commandNumberBadgeSlotWidth * badgeLayoutProgress

                                HStack(spacing: 8) {
                                    ForEach(Array(group.spaces.enumerated()), id: \.element.id) { i, space in
                                        let isCurrent = space.id == viewModel.launcherCurrentSpaceID
                                        let isSpaceSelected = viewModel.isBottomBarFocused &&
                                            isFocusedDisplayGroup &&
                                            i == viewModel.selectedSpaceIndex
                                        let name = viewModel.spaceBarDisplayName(for: space, using: spaceManager)
                                        #if DEBUG
                                        let isSimulatedSpace = viewModel.isSimulatedExternalDisplaySpace(space)
                                        #else
                                        let isSimulatedSpace = false
                                        #endif
                                        let isLocked = spaceManager.lockedSpaceIDs.contains(space.id) && !space.isFullscreen

                                        let spaceRow = LauncherRightClickContainer(onRightClick: {
                                            guard !isSimulatedSpace else { return }
                                            viewModel.selectedSpaceIndex = i
                                            viewModel.showCommandKPanel(for: space, isKeyboardInitiated: false)
                                        }) {
                                            Button(action: {
                                                guard !isSimulatedSpace else { return }
                                                let isOptionPressed = NSEvent.modifierFlags.contains(.option)
                                                if isOptionPressed {
                                                    let handled = viewModel.movePreviouslyActiveWindow(toSpaceID: space.id)
                                                    if !handled {
                                                        viewModel.closeLauncher()
                                                    }
                                                } else {
                                                    viewModel.executeSwitchToSpaceID(space.id)
                                                }
                                            }) {
                                                HStack(spacing: 0) {
                                                    LauncherSpaceName(name: name, isLocked: isLocked)

                                                    if i < 9 {
                                                        HStack(spacing: 0) {
                                                            Color.clear
                                                                .frame(width: LauncherLayout.commandNumberIndicatorTrailingGap)

                                                            LauncherCommandNumberIndicator(number: i + 1)
                                                                .scaleEffect(
                                                                    0.88 + 0.12 * badgeLayoutProgress,
                                                                    anchor: .leading
                                                                )
                                                                .opacity(badgeLayoutProgress)
                                                        }
                                                        .frame(width: commandNumberBadgeSlotWidth, alignment: .leading)
                                                        .frame(
                                                            width: commandNumberBadgeSlotWidth * badgeLayoutProgress,
                                                            alignment: .leading
                                                        )
                                                        .clipped()
                                                        .accessibilityHidden(
                                                            !viewModel.shouldShowCommandNumbersInSpaceBar ||
                                                                !isFocusedDisplayGroup
                                                        )
                                                        .allowsHitTesting(false)
                                                    }
                                                }
                                                .fixedSize(horizontal: true, vertical: false)
                                                .modifier(
                                                    BottomBarCapsule(
                                                        isSelected: isSpaceSelected,
                                                        isActive: isCurrent,
                                                        colorScheme: colorScheme,
                                                        isHoverEnabled: !viewModel.isKeyboardSelection,
                                                        isPrimaryAction: isWindowManagementMode
                                                    )
                                                )
                                                .font(isWindowManagementMode ? .callout.weight(.semibold) : LauncherTypography.bar)
                                                .foregroundColor(isWindowManagementMode ? colors.textPrimary : nil)
                                            }
                                            .buttonStyle(PlainButtonStyle())
                                            .focusable(false)
                                            .help(
                                                isSimulatedSpace
                                                    ? "Simulated display space for preview only."
                                                    : String(localized: "Click to switch, Option+Click to move active window.")
                                            )
                                        }
                                        .background {
                                            if isSpaceSelected {
                                                GeometryReader { targetGeometry in
                                                    Color.clear.preference(
                                                        key: LauncherSpaceBarFramesPreferenceKey.self,
                                                        value: LauncherSpaceBarFrames(
                                                            selectedSpaceFrames: [
                                                                space.id: targetGeometry.frame(
                                                                    in: .named(LauncherSpaceBarCoordinateSpace.viewport)
                                                                )
                                                            ],
                                                            badgeProgressBySpaceID: [
                                                                space.id: badgeLayoutProgress
                                                            ],
                                                            horizontalOffsetBySpaceID: [
                                                                space.id: groupRevealOffset
                                                            ]
                                                        )
                                                    )
                                                }
                                            }
                                        }

                                        if i < group.spaces.count - 1 {
                                            spaceRow.id(space.id)
                                        } else {
                                            spaceRow
                                        }
                                    }

                                    if let lastSpace = group.spaces.last {
                                        // Keep regular selection scrolling clear of the right fade.
                                        HStack(spacing: 0) {
                                            Color.clear
                                                .frame(
                                                    width: max(
                                                        0,
                                                        LauncherLayout.spaceBarFadeWidth -
                                                            LauncherLayout.bottomBarCapsuleSpacing
                                                    ),
                                                    height: LauncherLayout.bottomBarControlHeight
                                                )
                                                .id(LauncherSpaceBarScrollTarget.id(for: lastSpace.id))
                                        }
                                        .allowsHitTesting(false)
                                    }
                                }
                                .fixedSize(horizontal: true, vertical: false)
                                // Apply the vertical display fade before the negative trailing
                                // inset below reduces layout bounds during badge expansion.
                                .modifier(
                                    LauncherSpaceBarEdgeFade(
                                        groupIndex: groupIndex,
                                        selectedDisplayGroupIndex: CGFloat(selectedDisplayGroupIndex),
                                        rowHeight: LauncherLayout.bottomBarControlHeight,
                                        viewportHeight: LauncherLayout.bottomBarControlHeight,
                                        fadeDistance: LauncherLayout.displayGroupEdgeFadeDistance,
                                        fadeAnimation: edgeFadeAnimation
                                    )
                                )
                                .offset(x: -groupRevealOffset)
                                .padding(.leading, LauncherLayout.spaceBarFadeWidth)
                                .padding(
                                    .trailing,
                                    viewModel.isBottomBarFocused && isFocusedDisplayGroup
                                        ? LauncherLayout.spaceBarTrailingScrollInset
                                        : 6
                                )
                                // The shared reveal progress widens the capsules; this negative
                                // trailing inset keeps the scrollable row's total width constant.
                                .padding(.trailing, -groupBadgeWidth)
                                .frame(height: LauncherLayout.bottomBarControlHeight, alignment: .leading)
                                .opacity(isFocusedDisplayGroup ? 1 : 0.68)
                                .blur(radius: isFocusedDisplayGroup ? 0 : 2.2)
                                .animation(
                                    focusAnimation,
                                    value: isFocusedDisplayGroup
                                )
                            }
                        }
                    }
                    .offset(y: displayGroupOffset)
                    .animation(
                        !reduceMotion && !viewModel.shouldKeepLauncherDisplayGroupStationary
                            ? LauncherAnimation.displayGroup
                            : nil,
                        value: selectedDisplayGroupIndex
                    )
                    .transaction { transaction in
                        if viewModel.isReorderingLauncherDisplayGroup {
                            transaction.animation = nil
                        }
                    }
                }
                .coordinateSpace(name: LauncherSpaceBarCoordinateSpace.viewport)
                .frame(height: LauncherLayout.bottomBarControlHeight, alignment: .top)
                .clipped()
                .mask(
                    HStack(spacing: 0) {
                        // Keep the leading fade, but place the first Space
                        // beyond it so its selected capsule stays fully clear.
                        LinearGradient(
                            gradient: Gradient(colors: [.clear, .black]),
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: LauncherLayout.spaceBarFadeWidth)

                        Rectangle()
                            .fill(Color.black)
                        
                        // Right fade edge
                        LinearGradient(
                            gradient: Gradient(colors: [.black, .clear]),
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: LauncherLayout.spaceBarFadeWidth)
                    }
                )
                .background {
                    LauncherSpaceListScrollWheelHandler { direction in
                        viewModel.moveLauncherDisplayGroup(by: direction, isKeyboardInitiated: false)
                    }
                    .allowsHitTesting(false)
                }
                .background {
                    GeometryReader { viewportGeometry in
                        Color.clear.preference(
                            key: LauncherSpaceBarFramesPreferenceKey.self,
                            value: LauncherSpaceBarFrames(viewportWidth: viewportGeometry.size.width)
                        )
                    }
                }
                .onPreferenceChange(LauncherSpaceBarFramesPreferenceKey.self) { frames in
                    latestSpaceBarFrames = frames
                    if isWaitingForRevealGeometry {
                        animateSpaceBarReveal(
                            showingNumbers: viewModel.shouldShowCommandNumbersInSpaceBar,
                            using: frames
                        )
                    } else if viewModel.shouldShowCommandNumbersInSpaceBar,
                              spaceBarScrollTargetID != nil {
                        // Keep the reveal destination current as badge widths, viewport
                        // geometry, and the underlying scroll position settle together.
                        _ = updateRevealTargetForCurrentSelection(using: frames)
                    }
                }
                .onAppear {
                    let isShowingNumbers = viewModel.shouldShowCommandNumbersInSpaceBar
                    let selectedSpaceID = spaceBarScrollTargetID
                    let hasSelectedSpace = selectedSpaceID != nil

                    if isShowingNumbers && hasSelectedSpace,
                       updateRevealTargetForCurrentSelection(using: latestSpaceBarFrames) {
                        spaceBarNumberRevealProgress = 1
                        spaceBarHorizontalRevealProgress = 1
                        isWaitingForRevealGeometry = false
                    } else if isShowingNumbers && hasSelectedSpace {
                        spaceBarNumberRevealProgress = 0
                        spaceBarHorizontalRevealProgress = 0
                        isWaitingForRevealGeometry = true
                    } else if isShowingNumbers {
                        spaceBarNumberRevealProgress = 1
                        spaceBarHorizontalRevealProgress = 0
                        setRevealTargetOffset(0)
                        isWaitingForRevealGeometry = false
                    } else if let currentSpaceID = viewModel.launcherCurrentSpaceID {
                        spaceBarNumberRevealProgress = 0
                        spaceBarHorizontalRevealProgress = 0
                        setRevealTargetOffset(0)
                        isWaitingForRevealGeometry = false
                        scrollProxy.scrollTo(regularScrollTargetID(for: currentSpaceID))
                    } else {
                        spaceBarNumberRevealProgress = 0
                        spaceBarHorizontalRevealProgress = 0
                        setRevealTargetOffset(0)
                        isWaitingForRevealGeometry = false
                    }
                }
                .onChange(of: viewModel.shouldShowCommandNumbersInSpaceBar) { isShowing in
                    animateSpaceBarReveal(showingNumbers: isShowing)
                }
                .onChange(of: viewModel.launcherDisplayID) { _ in
                    let spaces = viewModel.filteredDisplaySpaces
                    let selectedSpaceID = viewModel.isBottomBarFocused && spaces.indices.contains(viewModel.selectedSpaceIndex)
                        ? spaces[viewModel.selectedSpaceIndex].id
                        : viewModel.launcherCurrentSpaceID
                    let displaySelectionAnimation = isCoordinatingDisplayPreview
                        ? LauncherAnimation.displayReorder
                        : LauncherAnimation.displayGroup
                    if let selectedSpaceID {
                        if viewModel.shouldShowCommandNumbersInSpaceBar {
                            updateHorizontalRevealForCurrentSelection(
                                using: latestSpaceBarFrames,
                                animation: displaySelectionAnimation
                            )
                            withAnimation(reduceMotion ? nil : displaySelectionAnimation) {
                                scrollProxy.scrollTo(regularScrollTargetID(for: selectedSpaceID))
                            }
                        } else {
                            isWaitingForRevealGeometry = false
                            withAnimation(reduceMotion ? nil : displaySelectionAnimation) {
                                spaceBarHorizontalRevealProgress = 0
                                scrollProxy.scrollTo(regularScrollTargetID(for: selectedSpaceID))
                            }
                        }
                    }
                }
                .onChange(of: spaceManager.currentSpaceUUID) { _ in
                    viewModel.refreshLauncherCurrentSpace()
                    if viewModel.shouldShowCommandNumbersInSpaceBar,
                       spaceBarScrollTargetID != nil {
                        updateHorizontalRevealForCurrentSelection(
                            using: latestSpaceBarFrames,
                            animation: .easeInOut(duration: 0.15)
                        )
                        if let selectedSpaceID = spaceBarScrollTargetID {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
                                scrollProxy.scrollTo(regularScrollTargetID(for: selectedSpaceID))
                            }
                        }
                    } else if let currentSpaceID = viewModel.launcherCurrentSpaceID {
                        isWaitingForRevealGeometry = false
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
                            spaceBarHorizontalRevealProgress = 0
                            scrollProxy.scrollTo(regularScrollTargetID(for: currentSpaceID))
                        }
                    }
                }
                .onChange(of: viewModel.spaceSelectionScrollRequest) { _ in
                    let selectedIndex = viewModel.selectedSpaceIndex
                    if viewModel.isBottomBarFocused {
                        let spaces = viewModel.filteredDisplaySpaces
                        if selectedIndex >= 0 && selectedIndex < spaces.count {
                            let spaceID = spaces[selectedIndex].id
                            if viewModel.shouldShowCommandNumbersInSpaceBar {
                                updateHorizontalRevealForCurrentSelection(
                                    using: latestSpaceBarFrames,
                                    animation: .easeInOut(duration: 0.15)
                                )
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
                                    scrollProxy.scrollTo(regularScrollTargetID(for: spaceID))
                                }
                            } else {
                                isWaitingForRevealGeometry = false
                                // A nil anchor leaves visible capsules in place and
                                // scrolls only the minimum distance if selection clips.
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
                                    spaceBarHorizontalRevealProgress = 0
                                    scrollProxy.scrollTo(regularScrollTargetID(for: spaceID))
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            // Actions Overlay (No longer overlapping, placed in-line)
            HStack(spacing: 8) {
                // Right side action indicators
                HStack(spacing: LauncherLayout.bottomBarCapsuleSpacing) {
                    if isWindowManagementMode && !viewModel.isBottomBarFocused {
                        if viewModel.stagingWindow != nil && !viewModel.isSpaceMenuOpen {
                            HStack(spacing: 4) {
                                Text(verbatim: String(localized: "Move"))
                                KeycapView(text: "↵", isSelected: false)
                            }
                            .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.executeRowAction()
                            }
                            .transition(.launcherCapsule)
                        } else {
                            HStack(spacing: LauncherLayout.bottomBarCapsuleSpacing) {
                                if viewModel.stagedMoves.isEmpty {
                                    HStack(spacing: 4) {
                                        Text(verbatim: String(localized: "Focus"))
                                        KeycapView(text: "↵", isSelected: false)
                                    }
                                    .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        viewModel.executeRowAction()
                                    }
                                    .transition(.launcherCapsule)
                                } else if viewModel.selectedListWindowHasStagedAction {
                                    HStack(spacing: 4) {
                                        Text(verbatim: String(localized: "Unstage"))
                                        KeycapView(text: "↵", isSelected: false)
                                    }
                                    .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        viewModel.executeRowAction()
                                    }
                                    .transition(.launcherCapsule)
                                } else {
                                    HStack(spacing: 4) {
                                        Text(verbatim: String(localized: "Move to..."))
                                        KeycapView(text: "↵", isSelected: false)
                                    }
                                    .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        viewModel.executeRowAction()
                                    }
                                    .transition(.launcherCapsule)
                                }

                                if !viewModel.selectedListWindowHasStagedAction {
                                    HStack(spacing: 4) {
                                        Text(verbatim: String(localized: "Actions"))
                                        KeycapView(text: "⌘K", isSelected: false)
                                    }
                                    .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        viewModel.showCommandKPanel(isKeyboardInitiated: false)
                                    }
                                    .transition(.launcherCapsule)
                                }
                            }
                            .transition(.launcherCapsule)
                        }
                    } else if !viewModel.isBottomBarFocused {
                        HStack(spacing: 4) {
                            Text(LocalizedStringKey("Action"))
                            KeycapView(text: "↵", isSelected: false)
                        }
                        .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            viewModel.executeRowAction()
                        }
                        .transition(.launcherCapsule)

                        Button(action: {
                            viewModel.focusSpaceBar(isKeyboardInitiated: false)
                        }) {
                            HStack(spacing: 4) {
                                Text(LocalizedStringKey("Switch Space"))
                                KeycapView(text: "⇥", isSelected: false)
                            }
                            .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme))
                        }
                        .buttonStyle(PlainButtonStyle())
                        .transition(.launcherCapsule)
                    }
                    
                    if viewModel.isBottomBarFocused {
                        Group {
                            HStack(spacing: 4) {
                                Text(LocalizedStringKey("Switch Space"))
                                KeycapView(text: "↵", isSelected: false)
                            }
                            .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.executeBottomBarSpaceAction()
                            }

                            HStack(spacing: 4) {
                                Text(verbatim: String(localized: "Actions"))
                                KeycapView(text: "⌘K", isSelected: false)
                            }
                            .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.showSelectedSpaceBarActions()
                            }
                        }
                        .transition(.launcherCapsule)
                    }

                    if !viewModel.stagedMoves.isEmpty && !viewModel.isBottomBarFocused {
                        runBatchActionsControl
                    }
                }
                .padding(LauncherLayout.bottomBarCapsulePadding)
                .clipShape(Capsule())
                .launcherFrosted(in: Capsule())
            }
            .padding(.leading, 12)
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, LauncherLayout.bottomBarHorizontalPadding)
        .padding(.vertical, LauncherLayout.bottomBarVerticalPadding)
        .frame(height: LauncherLayout.bottomBarHeight)
        .animation(LauncherAnimation.capsule, value: viewModel.isBottomBarFocused)
        .animation(LauncherAnimation.capsule, value: viewModel.stagedMoves.count)
        .animation(LauncherAnimation.capsule, value: viewModel.selectedListWindowHasStagedAction)
    }
}
