import SwiftUI

enum LauncherDisplayOrderPreviewLayout {
    static let rowHeaderHeight: CGFloat = 16
    static let rowHeaderSpacing: CGFloat = 3
    static let displayGroupSpacing: CGFloat = 12
    static let rowHeight = LauncherLayout.bottomBarControlHeight
    static let horizontalFadeWidth = LauncherLayout.spaceBarFadeWidth
    static let bottomExtensionPadding: CGFloat = 10
    // Preview text sits in a taller row than the display-name header below the
    // fixed bar. Shift the upper band to balance their visible, rather than
    // frame-to-frame, spacing.
    static let abovePreviewOpticalOffset: CGFloat = 5.5
    static let spaceBarControlVerticalInset = LauncherLayout.bottomBarVerticalPadding +
        (LauncherLayout.bottomBarHeight - (rowHeight + 2 * LauncherLayout.bottomBarVerticalPadding)) / 2
    static let spaceBarBoundarySpacing = max(displayGroupSpacing - spaceBarControlVerticalInset, 0)
    static let spaceListLeadingInset = LauncherLayout.bottomBarHorizontalPadding +
        LauncherLayout.bottomBarLabelWidth +
        LauncherLayout.bottomBarLabelTrailingPadding +
        LauncherLayout.spaceBarFadeWidth
    static let rowWidth = LauncherLayout.launcherWidth -
        spaceListLeadingInset - LauncherLayout.bottomBarHorizontalPadding
    static let rowContentHeight = rowHeaderHeight + rowHeaderSpacing + rowHeight

    static func extensionHeight(for groupCount: Int) -> CGFloat {
        guard groupCount > 0 else { return 0 }
        return CGFloat(groupCount) * rowContentHeight +
            CGFloat(groupCount - 1) * displayGroupSpacing +
            spaceBarBoundarySpacing
    }

    static func abovePreviewOcclusionHeight(for groupCount: Int) -> CGFloat {
        max(extensionHeight(for: groupCount) - abovePreviewOpticalOffset, 0)
    }

    static func bottomExtensionHeight(for groupCount: Int) -> CGFloat {
        guard groupCount > 0 else { return 0 }
        return extensionHeight(for: groupCount) + bottomExtensionPadding
    }
}

private struct LauncherDisplayOrderPreviewAnimationKey: Equatable {
    let groupsAbove: [String]
    let selectedDisplayID: String
    let groupsBelow: [String]
}

struct LauncherDisplayOrderPreviewView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var displayGroups: [LauncherDisplaySpaceGroup] {
        viewModel.launcherDisplayOrderPreviewGroups
    }

    private func previewRowOffset(groupIndex: Int, selectedIndex: Int) -> CGFloat {
        if groupIndex < selectedIndex {
            let distanceFromSelected = selectedIndex - groupIndex
            return LauncherLayout.launcherHeight - LauncherLayout.bottomBarHeight -
                LauncherDisplayOrderPreviewLayout.spaceBarBoundarySpacing -
                CGFloat(distanceFromSelected) * LauncherDisplayOrderPreviewLayout.rowContentHeight -
                CGFloat(distanceFromSelected - 1) * LauncherDisplayOrderPreviewLayout.displayGroupSpacing +
                LauncherDisplayOrderPreviewLayout.abovePreviewOpticalOffset
        }

        let distanceBelowSelected = groupIndex - selectedIndex - 1
        return LauncherLayout.launcherHeight +
            LauncherDisplayOrderPreviewLayout.spaceBarBoundarySpacing +
            CGFloat(distanceBelowSelected) *
                (LauncherDisplayOrderPreviewLayout.rowContentHeight +
                    LauncherDisplayOrderPreviewLayout.displayGroupSpacing)
    }

    private func rowTransition(groupIndex: Int, selectedIndex: Int) -> AnyTransition {
        guard !viewModel.isReorderingLauncherDisplayGroup else { return .identity }
        let insertionOffset: CGFloat = groupIndex < selectedIndex ? 8 : -8
        return .offset(CGSize(width: 0, height: insertionOffset))
            .combined(with: .opacity)
    }

    var body: some View {
        let groupsAbove = viewModel.launcherDisplayOrderPreviewGroupsAboveSelectedDisplay
        let groupsBelow = viewModel.launcherDisplayOrderPreviewGroupsBelowSelectedDisplay
        let selectedDisplayID = viewModel.launcherDisplayID ?? spaceManager.currentDisplayID
        let selectedIndex = displayGroups.firstIndex { $0.displayID == selectedDisplayID } ?? 0
        // Keep the selected display's partition in the key. A flattened order
        // stays identical when focus crosses a display boundary, which skips
        // the edge-shadow count animation even though the preview sides change.
        let animationKey = LauncherDisplayOrderPreviewAnimationKey(
            groupsAbove: groupsAbove.map(\.displayID),
            selectedDisplayID: selectedDisplayID,
            groupsBelow: groupsBelow.map(\.displayID)
        )

        ZStack(alignment: .topLeading) {
            ForEach(Array(displayGroups.enumerated()), id: \.element.displayID) { groupIndex, group in
                if viewModel.shouldShowDisplayOrderPreview && groupIndex != selectedIndex {
                    LauncherDisplayOrderPreviewGroupRow(
                        group: group,
                        viewModel: viewModel,
                        spaceManager: spaceManager
                    )
                    .offset(
                        x: LauncherDisplayOrderPreviewLayout.spaceListLeadingInset,
                        y: previewRowOffset(groupIndex: groupIndex, selectedIndex: selectedIndex)
                    )
                    .transition(rowTransition(groupIndex: groupIndex, selectedIndex: selectedIndex))
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .frame(width: LauncherLayout.launcherWidth, alignment: .topLeading)
        .overlay {
            LauncherDisplayOrderPreviewEdgeShadows(
                aboveCount: CGFloat(groupsAbove.count),
                belowCount: CGFloat(groupsBelow.count)
            )
            .animation(
                reduceMotion ? nil : LauncherAnimation.displayReorder,
                value: animationKey
            )
        }
        .animation(
            reduceMotion ? nil : LauncherAnimation.displayReorder,
            value: animationKey
        )
        .transaction { transaction in
            if reduceMotion {
                transaction.animation = nil
            }
        }
        .allowsHitTesting(false)
    }
}

private struct LauncherDisplayOrderPreviewEdgeShadows: View, Animatable {
    var aboveCount: CGFloat
    var belowCount: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(aboveCount, belowCount) }
        set {
            aboveCount = newValue.first
            belowCount = newValue.second
        }
    }

    var body: some View {
        GeometryReader { _ in
            ZStack {
                edgeShadow(for: aboveCount)
                    .frame(width: LauncherDisplayOrderPreviewLayout.rowWidth, height: Self.shadowHeight)
                    .position(
                        x: LauncherDisplayOrderPreviewLayout.spaceListLeadingInset +
                            LauncherDisplayOrderPreviewLayout.rowWidth / 2,
                        y: LauncherLayout.launcherHeight - LauncherLayout.bottomBarHeight -
                            Self.shadowHeight / 2
                    )

                edgeShadow(for: belowCount)
                    .frame(width: LauncherDisplayOrderPreviewLayout.rowWidth, height: Self.shadowHeight)
                    .position(
                        x: LauncherDisplayOrderPreviewLayout.spaceListLeadingInset +
                            LauncherDisplayOrderPreviewLayout.rowWidth / 2,
                        y: LauncherLayout.launcherHeight + Self.shadowHeight / 2
                    )
            }
        }
        .allowsHitTesting(false)
    }

    private func edgeShadow(for displayCount: CGFloat) -> some View {
        let maximumOpacity: CGFloat = colorScheme == .dark ? 0.06 : 0.1
        let displayOpacity = min(max(displayCount / 2, 0), 1) * maximumOpacity
        let shadowColor = Color.black.opacity(displayOpacity)

        return LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: shadowColor.opacity(0.35), location: 0.24),
                .init(color: shadowColor.opacity(0.85), location: 0.5),
                .init(color: shadowColor.opacity(0.35), location: 0.76),
                .init(color: .clear, location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.06),
                    .init(color: .black, location: 0.94),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }

    private static let shadowHeight: CGFloat = 28
}

private struct LauncherDisplayOrderPreviewGroupRow: View {
    let group: LauncherDisplaySpaceGroup
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager
    @Environment(\.colorScheme) private var colorScheme

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LauncherDisplayOrderPreviewLayout.rowHeaderSpacing) {
            // Keep the display name outside the space-list mask so its first
            // character stays fully legible at the launcher edge.
            Text(verbatim: viewModel.getDisplayName(for: group.displayID))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(colors.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.leading, LauncherLayout.bottomBarControlHorizontalPadding)
                .frame(
                    width: LauncherDisplayOrderPreviewLayout.rowWidth,
                    height: LauncherDisplayOrderPreviewLayout.rowHeaderHeight,
                    alignment: .leading
                )

            ScrollViewReader { scrollProxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: LauncherLayout.bottomBarCapsuleSpacing) {
                        ForEach(group.spaces) { space in
                            spaceCapsule(space)
                                .id(space.id)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .frame(
                    width: LauncherDisplayOrderPreviewLayout.rowWidth,
                    height: LauncherDisplayOrderPreviewLayout.rowHeight,
                    alignment: .leading
                )
                .mask {
                    HStack(spacing: 0) {
                        Rectangle().fill(Color.black)

                        LinearGradient(
                            gradient: Gradient(colors: [.black, .clear]),
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: LauncherDisplayOrderPreviewLayout.horizontalFadeWidth)
                    }
                }
                .onAppear {
                    scrollCurrentSpaceIntoView(using: scrollProxy)
                }
                .onChange(of: currentSpaceID) { _ in
                    scrollCurrentSpaceIntoView(using: scrollProxy)
                }
                .onChange(of: group.spaces.map(\.id)) { _ in
                    scrollCurrentSpaceIntoView(using: scrollProxy)
                }
            }
        }
        .frame(
            width: LauncherDisplayOrderPreviewLayout.rowWidth,
            height: LauncherDisplayOrderPreviewLayout.rowContentHeight,
            alignment: .topLeading
        )
    }

    private var currentSpaceID: String? {
        guard let currentSpaceID = spaceManager.currentSpaceByDisplay[group.displayID],
              group.spaces.contains(where: { $0.id == currentSpaceID }) else {
            return nil
        }
        return currentSpaceID
    }

    private func scrollCurrentSpaceIntoView(using proxy: ScrollViewProxy) {
        guard let currentSpaceID else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            proxy.scrollTo(currentSpaceID, anchor: .center)
        }
    }

    private func spaceCapsule(_ space: DesktopSpace) -> some View {
        let isCurrent = spaceManager.currentSpaceByDisplay[group.displayID] == space.id
        let isLocked = spaceManager.lockedSpaceIDs.contains(space.id) && !space.isFullscreen
        let name = viewModel.spaceBarDisplayName(for: space, using: spaceManager)

        return LauncherSpaceName(name: name, isLocked: isLocked)
            .fixedSize(horizontal: true, vertical: false)
            .modifier(
                BottomBarCapsule(
                    isSelected: false,
                    isActive: isCurrent,
                    colorScheme: colorScheme,
                    isHoverEnabled: false,
                    inactiveTextColor: colors.textPrimary
                )
            )
            .font(LauncherTypography.bar)
            .foregroundStyle(colors.textPrimary)
    }
}
