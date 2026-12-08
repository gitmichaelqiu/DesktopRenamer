import AppKit
import SwiftUI

private enum LauncherDisplayOrderOverlayLayout {
    static let size = CGSize(width: 1_120, height: 820)
}

struct LauncherDisplayOrderPreview: View {
    let isVisible: Bool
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

    private var backdropHeight: CGFloat {
        min(max(CGFloat(groups.count) * 70 + 80, 220), 600)
    }

    var body: some View {
        ZStack {
            if isVisible, !groups.isEmpty {
                Ellipse()
                    .fill(Color.black.opacity(colorScheme == .dark ? 0.38 : 0.22))
                    .frame(width: 900, height: backdropHeight)
                    .blur(radius: 78)
                    .transition(.opacity)

                VStack(spacing: 10) {
                    ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                        displayRow(group, index: index)
                    }
                }
                .frame(width: 850)
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(0.74), location: 0.18),
                            .init(color: .black, location: 0.34),
                            .init(color: .black, location: 0.66),
                            .init(color: .black.opacity(0.74), location: 0.82),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .animation(
                    reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88),
                    value: groups.map(\.displayID)
                )
                .transition(.opacity)
            }
        }
        .frame(
            width: LauncherDisplayOrderOverlayLayout.size.width,
            height: LauncherDisplayOrderOverlayLayout.size.height
        )
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: isVisible)
        .allowsHitTesting(false)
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

struct LauncherDisplayOrderOverlayHost: NSViewRepresentable {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager

    func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            LauncherDisplayOrderOverlayController.shared.update(
                isVisible: viewModel.isShowingDisplayOrderPreview,
                viewModel: viewModel,
                spaceManager: spaceManager,
                relativeTo: nsView.window
            )
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: ()) {
        LauncherDisplayOrderOverlayController.shared.dismiss()
    }
}

@MainActor
final class LauncherDisplayOrderOverlayController {
    static let shared = LauncherDisplayOrderOverlayController()

    private var panel: LauncherDisplayOrderOverlayPanel?
    private var hostingView: NSHostingView<LauncherDisplayOrderPreview>?
    private var hideWorkItem: DispatchWorkItem?

    func update(
        isVisible: Bool,
        viewModel: LauncherViewModel,
        spaceManager: SpaceManager,
        relativeTo sourceWindow: NSWindow?
    ) {
        hideWorkItem?.cancel()
        hideWorkItem = nil

        if !isVisible {
            guard let panel, panel.isVisible else { return }
            hostingView?.rootView = LauncherDisplayOrderPreview(
                isVisible: false,
                viewModel: viewModel,
                spaceManager: spaceManager
            )
            let hideWorkItem = DispatchWorkItem { [weak self] in
                self?.panel?.orderOut(nil)
                self?.hideWorkItem = nil
            }
            self.hideWorkItem = hideWorkItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: hideWorkItem)
            return
        }

        guard let sourceWindow, sourceWindow.isVisible else { return }
        let panel = ensurePanel()
        let size = LauncherDisplayOrderOverlayLayout.size
        panel.setFrame(
            NSRect(
                x: sourceWindow.frame.midX - size.width / 2,
                y: sourceWindow.frame.minY + 34 - size.height / 2,
                width: size.width,
                height: size.height
            ),
            display: true
        )
        panel.level = sourceWindow.level
        panel.collectionBehavior = sourceWindow.collectionBehavior

        let rootView = LauncherDisplayOrderPreview(
            isVisible: true,
            viewModel: viewModel,
            spaceManager: spaceManager
        )
        if let hostingView {
            hostingView.rootView = rootView
        } else {
            let hostingView = NSHostingView(rootView: rootView)
            hostingView.frame = NSRect(origin: .zero, size: size)
            hostingView.wantsLayer = true
            hostingView.layer?.backgroundColor = NSColor.clear.cgColor
            hostingView.sizingOptions = []
            panel.contentView = hostingView
            self.hostingView = hostingView
        }

        panel.order(.above, relativeTo: sourceWindow.windowNumber)
    }

    func dismiss() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> LauncherDisplayOrderOverlayPanel {
        if let panel {
            return panel
        }

        let size = LauncherDisplayOrderOverlayLayout.size
        let panel = LauncherDisplayOrderOverlayPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        self.panel = panel
        return panel
    }
}

private final class LauncherDisplayOrderOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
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
