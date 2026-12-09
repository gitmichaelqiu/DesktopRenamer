import SwiftUI

enum LauncherDisplayOrderPreviewLayout {
    static let rowHeaderHeight: CGFloat = 16
    static let rowHeaderSpacing: CGFloat = 3
    static let rowSpacing: CGFloat = 6
    static let rowHeight = LauncherLayout.bottomBarControlHeight
    static let horizontalFadeWidth = LauncherLayout.spaceBarFadeWidth
    static let bottomExtensionPadding: CGFloat = 10
    static let spaceListLeadingInset = LauncherLayout.bottomBarHorizontalPadding +
        LauncherLayout.bottomBarLabelWidth +
        LauncherLayout.bottomBarLabelTrailingPadding +
        LauncherLayout.spaceBarFadeWidth
    static let rowWidth = LauncherLayout.launcherWidth -
        spaceListLeadingInset - LauncherLayout.bottomBarHorizontalPadding
    static let rowContentHeight = rowHeaderHeight + rowHeaderSpacing + rowHeight

    static func extensionHeight(for groupCount: Int) -> CGFloat {
        guard groupCount > 0 else { return 0 }
        return CGFloat(groupCount) * (rowContentHeight + rowSpacing)
    }

    static func bottomExtensionHeight(for groupCount: Int) -> CGFloat {
        guard groupCount > 0 else { return 0 }
        return extensionHeight(for: groupCount) + bottomExtensionPadding
    }
}

struct LauncherDisplayOrderPreviewRows: View {
    let groups: [LauncherDisplaySpaceGroup]
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager
    let namespace: Namespace.ID
    let insertionEdge: Edge
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var insertionOffset: CGFloat {
        switch insertionEdge {
        case .top:
            return -8
        case .bottom:
            return 8
        default:
            return 0
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LauncherDisplayOrderPreviewLayout.rowSpacing) {
            ForEach(groups) { group in
                LauncherDisplayOrderPreviewGroupRow(
                    group: group,
                    viewModel: viewModel,
                    spaceManager: spaceManager
                )
                .matchedGeometryEffect(id: group.displayID, in: namespace)
                .transition(
                    .offset(CGSize(width: 0, height: insertionOffset))
                        .combined(with: .opacity)
                )
            }
        }
        .padding(.leading, LauncherDisplayOrderPreviewLayout.spaceListLeadingInset)
        .padding(.trailing, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(
            reduceMotion ? nil : LauncherAnimation.displayGroup,
            value: groups.map(\.displayID)
        )
        .allowsHitTesting(false)
    }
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

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: LauncherLayout.bottomBarCapsuleSpacing) {
                    ForEach(Array(group.spaces.enumerated()), id: \.element.id) { spaceIndex, space in
                        spaceCapsule(space, at: spaceIndex)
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
        }
        .frame(
            width: LauncherDisplayOrderPreviewLayout.rowWidth,
            height: LauncherDisplayOrderPreviewLayout.rowContentHeight,
            alignment: .topLeading
        )
    }

    private func spaceCapsule(_ space: DesktopSpace, at spaceIndex: Int) -> some View {
        let isCurrent = spaceManager.currentSpaceByDisplay[group.displayID] == space.id
        let isLocked = spaceManager.lockedSpaceIDs.contains(space.id) && !space.isFullscreen
        let name = viewModel.spaceBarDisplayName(for: space, using: spaceManager)

        return HStack(spacing: LauncherLayout.commandNumberIndicatorTrailingGap) {
            LauncherSpaceName(name: name, isLocked: isLocked)

            if viewModel.shouldShowCommandNumbersInSpaceBar && spaceIndex < 9 {
                LauncherCommandNumberIndicator(number: spaceIndex + 1)
            }
        }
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
