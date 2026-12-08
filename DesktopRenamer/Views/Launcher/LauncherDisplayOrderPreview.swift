import SwiftUI

struct LauncherDisplayOrderPreview: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    private var groups: [LauncherDisplaySpaceGroup] {
        viewModel.launcherDisplayOrderPreviewGroups
    }

    private var selectedDisplayID: String {
        viewModel.launcherDisplayID ?? spaceManager.currentDisplayID
    }

    private var selectedDisplayIndex: Int {
        groups.firstIndex { $0.displayID == selectedDisplayID } ?? 0
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 3) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    displayRow(group, index: index)
                }
            }
            .padding(.horizontal, LauncherLayout.listHorizontalPadding)
            .padding(.top, LauncherLayout.listTopPaddingWithSearchOverlay)
            .padding(.bottom, LauncherLayout.listBottomFadeHeight)
            .animation(
                reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88),
                value: groups.map(\.displayID)
            )
        }
        .scrollIndicators(.hidden)
        .launcherEdgeFade(
            topFadeEnd: LauncherLayout.listTopPaddingWithSearchOverlay,
            bottom: LauncherLayout.listBottomFadeHeight
        )
    }

    private func displayRow(_ group: LauncherDisplaySpaceGroup, index: Int) -> some View {
        let isSelected = group.displayID == selectedDisplayID
        let focusDistance = min(abs(index - selectedDisplayIndex), 3)
        let rowOpacity = 1 - Double(focusDistance) * 0.12
        let rowShape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        return HStack(alignment: .top, spacing: 10) {
            Text(verbatim: "\(index + 1)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(isSelected ? colors.textPrimary : colors.textTertiary)
                .frame(width: 22, height: 22)
                .background(Circle().fill(isSelected ? colors.rowSelection : colors.controlSurface))

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(verbatim: viewModel.getDisplayName(for: group.displayID))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSelected ? colors.textPrimary : colors.textSecondary)
                        .lineLimit(1)
                }

                LauncherDisplayOrderSpaceFlow(horizontalSpacing: 5, verticalSpacing: 5) {
                    ForEach(group.spaces) { space in
                        Text(verbatim: viewModel.spaceBarDisplayName(for: space, using: spaceManager))
                            .font(.caption)
                            .foregroundStyle(colors.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 230, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(colors.controlSurface)
                            )
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            rowShape.fill(isSelected ? colors.rowSelection : .clear)
        }
        .overlay {
            if isSelected {
                rowShape.stroke(Color.accentColor.opacity(0.32), lineWidth: 1)
            }
        }
        .opacity(rowOpacity)
        .blur(radius: CGFloat(focusDistance) * 0.32)
        .animation(
            reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88),
            value: index
        )
    }
}

private struct LauncherDisplayOrderSpaceFlow: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let availableWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var contentWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + horizontalSpacing + size.width > availableWidth {
                y += rowHeight + verticalSpacing
                x = 0
                rowHeight = 0
            }
            if x > 0 {
                x += horizontalSpacing
            }
            x += size.width
            rowHeight = max(rowHeight, size.height)
            contentWidth = max(contentWidth, x)
        }

        return CGSize(width: min(availableWidth, contentWidth), height: subviews.isEmpty ? 0 : y + rowHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let nextX = x == bounds.minX ? x : x + horizontalSpacing
            if nextX > bounds.minX, nextX + size.width > bounds.maxX {
                y += rowHeight + verticalSpacing
                x = bounds.minX
                rowHeight = 0
            } else if x > bounds.minX {
                x = nextX
            }

            subview.place(
                at: CGPoint(x: x, y: y),
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            x += size.width
            rowHeight = max(rowHeight, size.height)
        }
    }
}
