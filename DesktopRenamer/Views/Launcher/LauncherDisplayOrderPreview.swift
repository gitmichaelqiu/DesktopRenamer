import SwiftUI

struct LauncherDisplayOrderPreview: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager
    @Environment(\.colorScheme) private var colorScheme

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    private var groups: [LauncherDisplaySpaceGroup] {
        viewModel.launcherDisplayOrderPreviewGroups
    }

    private var selectedDisplayID: String {
        viewModel.launcherDisplayID ?? spaceManager.currentDisplayID
    }

    var body: some View {
        let panelShape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.3.group")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(colors.textSecondary)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: String(localized: "Reorder Displays"))
                        .font(.headline)
                        .foregroundStyle(colors.textPrimary)
                    Text(verbatim: String(localized: "Custom"))
                        .font(.caption)
                        .foregroundStyle(colors.textTertiary)
                }

                Spacer()
                Text(verbatim: "\(groups.count)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(colors.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(colors.controlSurface))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Rectangle()
                .fill(colors.separator)
                .frame(height: 1)

            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                        displayRow(group, index: index)
                    }
                }
                .padding(8)
                .animation(.spring(response: 0.34, dampingFraction: 0.88), value: groups.map(\.displayID))
            }
            .frame(maxHeight: 306)
            .scrollIndicators(.hidden)

            Rectangle()
                .fill(colors.separator)
                .frame(height: 1)

            HStack(spacing: 8) {
                Text(verbatim: String(localized: "Move selected display"))
                    .font(.caption)
                    .foregroundStyle(colors.textSecondary)

                Spacer(minLength: 8)

                KeycapView(text: "⌘⇧", isSelected: false, verticalPadding: 0, horizontalPadding: 3)
                KeycapView(text: "↑", isSelected: false, verticalPadding: 0, horizontalPadding: 3)
                Text(verbatim: "/")
                    .font(.caption)
                    .foregroundStyle(colors.textTertiary)
                KeycapView(text: "↓", isSelected: false, verticalPadding: 0, horizontalPadding: 3)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 620)
        .background(colors.bottomBarBg, in: panelShape)
        .launcherFrosted(in: panelShape)
        .overlay {
            panelShape.stroke(colors.border, lineWidth: 1)
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.12), radius: 24, y: 12)
        .padding(20)
        .transition(.opacity.combined(with: .scale(scale: 0.975)))
    }

    private func displayRow(_ group: LauncherDisplaySpaceGroup, index: Int) -> some View {
        let isSelected = group.displayID == selectedDisplayID
        let rowShape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        return HStack(alignment: .top, spacing: 10) {
            Text(verbatim: "\(index + 1)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(isSelected ? colors.textPrimary : colors.textTertiary)
                .frame(width: 22, height: 22)
                .background(Circle().fill(isSelected ? colors.rowSelection : colors.controlSurface))

            VStack(alignment: .leading, spacing: 7) {
                Text(verbatim: viewModel.getDisplayName(for: group.displayID))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected ? colors.textPrimary : colors.textSecondary)
                    .lineLimit(1)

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
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            rowShape.fill(isSelected ? colors.rowSelection : .clear)
        }
        .overlay {
            if isSelected {
                rowShape.stroke(Color.accentColor.opacity(0.45), lineWidth: 1)
            }
        }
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
