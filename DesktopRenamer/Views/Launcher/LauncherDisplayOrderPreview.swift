import SwiftUI

enum LauncherDisplayOrderPreviewLayout {
    static let rowHeaderHeight: CGFloat = 16
    static let rowHeaderSpacing: CGFloat = 3
    static let rowSpacing: CGFloat = 6
    static let rowHeight = LauncherLayout.bottomBarControlHeight
    static let horizontalFadeWidth = LauncherLayout.spaceBarFadeWidth
    static let spaceListLeadingInset = LauncherLayout.bottomBarHorizontalPadding + 64 +
        (2 * LauncherLayout.bottomBarControlHorizontalPadding)
    static let rowContentHeight = rowHeaderHeight + rowHeaderSpacing + rowHeight

    static func extensionHeight(for groupCount: Int) -> CGFloat {
        guard groupCount > 0 else { return 0 }
        return CGFloat(groupCount) * (rowContentHeight + rowSpacing)
    }
}

struct LauncherDisplayOrderPreviewRows: View {
    let groups: [LauncherDisplaySpaceGroup]
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: LauncherDisplayOrderPreviewLayout.rowSpacing) {
                ForEach(groups) { group in
                    LauncherDisplayOrderPreviewGroupRow(
                        group: group,
                        viewModel: viewModel,
                        spaceManager: spaceManager
                    )
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.trailing, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mask {
            VStack(spacing: LauncherDisplayOrderPreviewLayout.rowSpacing) {
                ForEach(groups) { _ in
                    VStack(spacing: LauncherDisplayOrderPreviewLayout.rowHeaderSpacing) {
                        Rectangle().fill(Color.black)
                            .frame(height: LauncherDisplayOrderPreviewLayout.rowHeaderHeight)

                        HStack(spacing: 0) {
                            LinearGradient(
                                gradient: Gradient(colors: [.clear, .black]),
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: LauncherDisplayOrderPreviewLayout.horizontalFadeWidth)

                            Rectangle().fill(Color.black)

                            LinearGradient(
                                gradient: Gradient(colors: [.black, .clear]),
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: LauncherDisplayOrderPreviewLayout.horizontalFadeWidth)
                        }
                        .frame(height: LauncherDisplayOrderPreviewLayout.rowHeight)
                    }
                }
            }
        }
        .padding(.leading, LauncherDisplayOrderPreviewLayout.spaceListLeadingInset)
        .transaction { transaction in
            transaction.animation = nil
        }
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
            Text(verbatim: viewModel.getDisplayName(for: group.displayID))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(colors.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(height: LauncherDisplayOrderPreviewLayout.rowHeaderHeight, alignment: .leading)
                .padding(.leading, LauncherLayout.bottomBarControlHorizontalPadding)

            HStack(spacing: LauncherLayout.bottomBarCapsuleSpacing) {
                ForEach(Array(group.spaces.enumerated()), id: \.element.id) { spaceIndex, space in
                    spaceCapsule(space, at: spaceIndex)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(height: LauncherDisplayOrderPreviewLayout.rowHeight, alignment: .leading)
        }
        .frame(height: LauncherDisplayOrderPreviewLayout.rowContentHeight, alignment: .topLeading)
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
