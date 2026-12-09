import AppKit
import SwiftUI

private enum LauncherDisplayOrderOverlayLayout {
    static let rowHeaderHeight: CGFloat = 14
    static let rowHeaderSpacing: CGFloat = 3
    static let rowSpacing: CGFloat = 10
    static let verticalPadding: CGFloat = 14
    static let rowHeight = LauncherLayout.bottomBarControlHeight
    static let horizontalFadeWidth = LauncherLayout.spaceBarFadeWidth
    static let rowStep = rowHeaderHeight + rowHeaderSpacing + rowHeight + rowSpacing
    static let rowContentHeight = rowHeaderHeight + rowHeaderSpacing + rowHeight

    static func contentHeight(for groupCount: Int) -> CGFloat {
        CGFloat(groupCount) * rowContentHeight + CGFloat(max(groupCount - 1, 0)) * rowSpacing
    }

    static func size(for groupCount: Int, launcherWidth: CGFloat) -> CGSize {
        CGSize(
            width: launcherWidth,
            height: contentHeight(for: groupCount) + verticalPadding * 2
        )
    }
}

struct LauncherDisplayOrderPreview: View {
    let isVisible: Bool
    let anchorRect: CGRect
    let panelOrigin: CGPoint
    let panelSize: CGSize
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var groups: [LauncherDisplaySpaceGroup] {
        viewModel.launcherDisplayGroups
    }

    private var selectedDisplayID: String {
        viewModel.launcherDisplayID ?? spaceManager.currentDisplayID
    }

    private var groupStackHeight: CGFloat {
        LauncherDisplayOrderOverlayLayout.contentHeight(for: groups.count)
    }

    private var groupStackTop: CGFloat {
        LauncherDisplayOrderOverlayLayout.verticalPadding
    }

    private var groupStackLeading: CGFloat {
        anchorRect.minX - panelOrigin.x
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ScrollViewReader { scrollProxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: LauncherDisplayOrderOverlayLayout.rowSpacing) {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                            LauncherDisplayOrderPreviewGroupRow(
                                group: group,
                                index: index,
                                isSelectedDisplay: group.displayID == selectedDisplayID,
                                viewModel: viewModel,
                                spaceManager: spaceManager
                            )
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.trailing, 6)
                }
                .frame(width: anchorRect.width, height: groupStackHeight, alignment: .topLeading)
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(
                            gradient: Gradient(colors: [.clear, .black]),
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: LauncherDisplayOrderOverlayLayout.horizontalFadeWidth)

                        Rectangle().fill(Color.black)

                        LinearGradient(
                            gradient: Gradient(colors: [.black, .clear]),
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: LauncherDisplayOrderOverlayLayout.horizontalFadeWidth)
                    }
                }
                .onAppear {
                    scrollToRelevantSpace(using: scrollProxy, animated: false)
                }
                .onChange(of: viewModel.selectedSpaceIndex) { _ in
                    guard viewModel.isBottomBarFocused else { return }
                    scrollToRelevantSpace(using: scrollProxy, animated: true)
                }
                .onChange(of: viewModel.launcherDisplayID) { _ in
                    scrollToRelevantSpace(using: scrollProxy, animated: true)
                }
                .onChange(of: groups.map(\.displayID)) { _ in
                    scrollToRelevantSpace(using: scrollProxy, animated: true)
                }
                .offset(x: groupStackLeading, y: groupStackTop)
                .animation(
                    reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88),
                    value: groups.map(\.displayID)
                )
            }
        }
        .frame(width: panelSize.width, height: panelSize.height)
        .launcherBackground(cornerRadius: 26)
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.12),
            radius: 18,
            x: 0,
            y: 7
        )
        .opacity(isVisible ? 1 : 0)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: isVisible)
        .allowsHitTesting(false)
    }

    private func scrollToRelevantSpace(using proxy: ScrollViewProxy, animated: Bool) {
        let spaces = viewModel.filteredDisplaySpaces
        let selectedSpaceID = viewModel.isBottomBarFocused && spaces.indices.contains(viewModel.selectedSpaceIndex)
            ? spaces[viewModel.selectedSpaceIndex].id
            : viewModel.launcherCurrentSpaceID
        guard let selectedSpaceID else { return }

        let anchor: UnitPoint = viewModel.isBottomBarFocused ? .center : .leading
        if animated {
            withAnimation(.easeOut(duration: 0.16)) {
                proxy.scrollTo(selectedSpaceID, anchor: anchor)
            }
        } else {
            proxy.scrollTo(selectedSpaceID, anchor: anchor)
        }
    }
}

private struct LauncherDisplayOrderPreviewGroupRow: View {
    let group: LauncherDisplaySpaceGroup
    let index: Int
    let isSelectedDisplay: Bool
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager
    @Environment(\.colorScheme) private var colorScheme

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LauncherDisplayOrderOverlayLayout.rowHeaderSpacing) {
            Text(verbatim: "\(index + 1) · \(viewModel.getDisplayName(for: group.displayID))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(colors.textPrimary.opacity(0.78))
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.leading, LauncherDisplayOrderOverlayLayout.horizontalFadeWidth)
                .frame(height: LauncherDisplayOrderOverlayLayout.rowHeaderHeight, alignment: .leading)

            HStack(spacing: LauncherLayout.bottomBarCapsuleSpacing) {
                ForEach(Array(group.spaces.enumerated()), id: \.element.id) { spaceIndex, space in
                    spaceCapsule(space, at: spaceIndex)
                        .id(space.id)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.leading, LauncherDisplayOrderOverlayLayout.horizontalFadeWidth)
            .frame(height: LauncherDisplayOrderOverlayLayout.rowHeight, alignment: .leading)
        }
    }

    private func spaceCapsule(_ space: DesktopSpace, at spaceIndex: Int) -> some View {
        let currentSpaceID = isSelectedDisplay
            ? viewModel.launcherCurrentSpaceID
            : spaceManager.currentSpaceByDisplay[group.displayID]
        let isCurrent = currentSpaceID == space.id
        let isSpaceSelected = isSelectedDisplay &&
            viewModel.isBottomBarFocused &&
            spaceIndex == viewModel.selectedSpaceIndex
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
                isSelected: isSpaceSelected,
                isActive: isCurrent,
                colorScheme: colorScheme,
                isHoverEnabled: false
            )
        )
        .font(LauncherTypography.bar)
        .foregroundStyle(colors.textPrimary.opacity(isSpaceSelected || isCurrent ? 1 : 0.84))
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
            guard let window = nsView.window else { return }
            let windowRect = nsView.convert(nsView.bounds, to: nil)
            let anchorRect = window.convertToScreen(windowRect)

            LauncherDisplayOrderOverlayController.shared.update(
                isVisible: viewModel.isShowingDisplayOrderPreview,
                anchorRect: anchorRect,
                viewModel: viewModel,
                spaceManager: spaceManager,
                relativeTo: window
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
        anchorRect: CGRect,
        viewModel: LauncherViewModel,
        spaceManager: SpaceManager,
        relativeTo sourceWindow: NSWindow?
    ) {
        hideWorkItem?.cancel()
        hideWorkItem = nil

        if !isVisible {
            guard let panel, panel.isVisible else { return }
            hostingView?.rootView = makeRootView(
                isVisible: false,
                anchorRect: anchorRect,
                panelOrigin: panel.frame.origin,
                panelSize: panel.frame.size,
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

        guard let sourceWindow, sourceWindow.isVisible, anchorRect.width > 0 else { return }
        let groupCount = viewModel.launcherDisplayGroups.count
        guard groupCount > 0 else {
            panel?.orderOut(nil)
            return
        }
        let size = LauncherDisplayOrderOverlayLayout.size(
            for: groupCount,
            launcherWidth: sourceWindow.frame.width
        )
        let panel = ensurePanel(initialSize: size)
        let groups = viewModel.launcherDisplayGroups
        let selectedDisplayID = viewModel.launcherDisplayID ?? spaceManager.currentDisplayID
        let selectedDisplayIndex = groups.firstIndex { $0.displayID == selectedDisplayID } ?? 0
        let selectedSpaceListTop = LauncherDisplayOrderOverlayLayout.verticalPadding +
            CGFloat(selectedDisplayIndex) * LauncherDisplayOrderOverlayLayout.rowStep +
            LauncherDisplayOrderOverlayLayout.rowHeaderHeight +
            LauncherDisplayOrderOverlayLayout.rowHeaderSpacing
        let panelMaxY = anchorRect.maxY + selectedSpaceListTop

        let frame = NSRect(
            x: sourceWindow.frame.minX,
            y: panelMaxY - size.height,
            width: size.width,
            height: size.height
        )
        panel.setFrame(frame, display: true)
        panel.level = sourceWindow.level
        panel.collectionBehavior = sourceWindow.collectionBehavior

        let rootView = makeRootView(
            isVisible: true,
            anchorRect: anchorRect,
            panelOrigin: frame.origin,
            panelSize: size,
            viewModel: viewModel,
            spaceManager: spaceManager
        )
        if let hostingView {
            hostingView.rootView = rootView
            hostingView.frame = NSRect(origin: .zero, size: size)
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

    private func makeRootView(
        isVisible: Bool,
        anchorRect: CGRect,
        panelOrigin: CGPoint? = nil,
        panelSize: CGSize? = nil,
        viewModel: LauncherViewModel,
        spaceManager: SpaceManager
    ) -> LauncherDisplayOrderPreview {
        let groups = viewModel.launcherDisplayGroups
        let resolvedSize = panelSize ?? panel?.frame.size ?? LauncherDisplayOrderOverlayLayout.size(
            for: groups.count,
            launcherWidth: 750
        )
        let resolvedOrigin = panelOrigin ?? panel?.frame.origin ?? CGPoint(
            x: anchorRect.midX - resolvedSize.width / 2,
            y: 0
        )
        return LauncherDisplayOrderPreview(
            isVisible: isVisible,
            anchorRect: anchorRect,
            panelOrigin: resolvedOrigin,
            panelSize: resolvedSize,
            viewModel: viewModel,
            spaceManager: spaceManager
        )
    }

    private func ensurePanel(initialSize: CGSize) -> LauncherDisplayOrderOverlayPanel {
        if let panel {
            return panel
        }

        let panel = LauncherDisplayOrderOverlayPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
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
