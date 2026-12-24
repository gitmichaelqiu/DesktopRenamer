import AppKit
import SwiftUI

/// Shared geometry for every launcher row and submenu.
enum LauncherLayout {
    static let launcherWidth: CGFloat = 750
    static let launcherHeight: CGFloat = 475

    static let rowIconSlot: CGFloat = 24
    static let rowHorizontalPadding: CGFloat = 8
    static let rowVerticalPadding: CGFloat = 6
    static let rowSpacing: CGFloat = 10

    static let submenuWidth: CGFloat = 380
    static let submenuPanelPadding: CGFloat = 6
    static let submenuCornerRadius: CGFloat = 16
    static let submenuIconSlot: CGFloat = 18
    static let submenuIconSymbolSize: CGFloat = 15
    static let submenuActionIconSlot: CGFloat = 16
    static let submenuActionIconSymbolSize: CGFloat = 13
    static let submenuHeaderIconSlot: CGFloat = 34
    static let submenuHeaderSpacing: CGFloat = 10
    static let submenuRowContentSpacing: CGFloat = 6
    static let submenuHeaderHorizontalPadding: CGFloat = submenuRowHorizontalPadding
    static let submenuHeaderVerticalPadding: CGFloat = 8
    static let submenuSectionHeaderHeight: CGFloat = 24
    static let submenuSeparatorSpacing: CGFloat = 6
    static let submenuRowHorizontalPadding: CGFloat = 8
    static let submenuRowHeight: CGFloat = 36
    static let submenuRowSpacing: CGFloat = 1
    static let submenuSearchFieldHeight: CGFloat = 24
    static let submenuSearchHorizontalPadding: CGFloat = 8
    static let submenuSearchVerticalPadding: CGFloat = 6
    static let spaceBarFadeWidth: CGFloat = 16

    static let searchBarHeight: CGFloat = 44
    static let searchBarTopPadding: CGFloat = 10
    static let searchBarFadeHeight: CGFloat = searchBarHeight + searchBarTopPadding
    static let searchBarFadeActivationDistance: CGFloat = 8
    static let searchBarFadeScrollExtension: CGFloat = 62
    static let listScrollCoordinateSpace = "launcher-list-scroll"

    static let listTopPadding: CGFloat = 4
    static let listTopPaddingWithSearchOverlay: CGFloat = searchBarFadeHeight + listTopPadding
    static let listBottomPadding: CGFloat = 8
    static let listHorizontalPadding: CGFloat = 8
    static let sectionHeaderSpacing: CGFloat = 10
    static let sectionHeaderBottomPadding: CGFloat = 4

    static let bottomBarCapsulePadding: CGFloat = 4
    static let bottomBarCapsuleSpacing: CGFloat = 8
    static let bottomBarControlHorizontalPadding: CGFloat = 8
    static let bottomBarControlHeight: CGFloat = 28
    static let bottomBarLabelWidth: CGFloat = 56
    static let bottomBarLabelTrailingPadding: CGFloat = 8
    static let displayGroupEdgeFadeDistance: CGFloat = 5
    static let bottomBarHorizontalPadding: CGFloat = 8
    static let bottomBarVerticalPadding: CGFloat = 6
    static let bottomBarHeight: CGFloat = 52
    static let spaceBarTrailingScrollInset: CGFloat = spaceBarFadeWidth + 8
    static let bottomBarScrollClearance: CGFloat = bottomBarHeight + listBottomPadding
    static let listBottomFadeHeight: CGFloat = bottomBarHeight + 24

    static let keycapSide: CGFloat = 18
    static let keycapCornerRadius: CGFloat = 6
    static let commandNumberIndicatorWidth: CGFloat = 18
    static let commandNumberIndicatorHeight: CGFloat = 18
    static let commandNumberIndicatorTrailingGap: CGFloat = 4

    static func commandNumberIndicatorWidth(for number: Int) -> CGFloat {
        max(commandNumberIndicatorWidth, CGFloat(String(number).count) * 7.5 + 8)
    }
}

/// Shared typography for the launcher surface, following Raycast's title/trailing-label hierarchy.
enum LauncherTypography {
    static let rowTitle = Font.body
    static let rowTrailing = Font.callout
    static let sectionHeader = Font.subheadline.weight(.medium)
    static let submenuHeader = Font.callout
    static let submenuRow = Font.body
    static let bar = Font.callout.weight(.medium)
    static let keycap = Font.caption
}

/// A fixed-size icon slot keeps symbols and application icons optically aligned.
struct LauncherIconSlot: View {
    private enum Source {
        case symbol(String)
        case image(NSImage)
    }

    private let source: Source
    private let tint: Color
    private let symbolSize: CGFloat
    private let slot: CGFloat

    init(
        systemName: String,
        tint: Color = .primary,
        symbolSize: CGFloat = 17,
        slot: CGFloat = LauncherLayout.rowIconSlot
    ) {
        source = .symbol(systemName)
        self.tint = tint
        self.symbolSize = symbolSize
        self.slot = slot
    }

    init(image: NSImage, slot: CGFloat = LauncherLayout.rowIconSlot) {
        source = .image(image)
        tint = .primary
        symbolSize = 17
        self.slot = slot
    }

    var body: some View {
        Group {
            switch source {
            case .symbol(let name):
                Image(systemName: name)
                    .font(.system(size: symbolSize, weight: .medium))
                    .foregroundStyle(tint)
            case .image(let image):
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
        }
        .frame(width: slot, height: slot)
    }
}

/// The secondary text used for owners, space metadata, and right-side row labels.
struct LauncherTrailingLabel: View {
    let text: String
    let color: Color

    init(_ text: String, color: Color = .secondary) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(LauncherTypography.rowTrailing)
            .foregroundStyle(color)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

/// Raycast-style status label used for window state and staged-action metadata.
struct LauncherStatusLabel: View {
    let text: String
    let color: Color
    let background: Color

    init(text: String, color: Color, background: Color? = nil) {
        self.text = text
        self.color = color
        self.background = background ?? color.opacity(0.15)
    }

    var body: some View {
        Text(text)
            .font(LauncherTypography.rowTrailing)
            .foregroundStyle(color)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: LauncherLayout.keycapCornerRadius, style: .continuous)
                    .fill(background)
            )
    }
}

/// A shared selection/hover background for launcher rows.
struct LauncherRowSurfaceBackground: View {
    let isSelected: Bool
    let isHovered: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let colors = ThemeColors(isDark: colorScheme == .dark)
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(isSelected ? colors.rowSelection : (isHovered ? colors.rowHover : .clear))
    }
}

/// A shared selection/hover surface for the primary launcher lists.
struct LauncherRowSurface: ViewModifier {
    let isSelected: Bool
    let isHovered: Bool

    func body(content: Content) -> some View {
        content.background {
            LauncherRowSurfaceBackground(isSelected: isSelected, isHovered: isHovered)
        }
    }
}

extension View {
    func launcherRowSurface(isSelected: Bool, isHovered: Bool) -> some View {
        modifier(LauncherRowSurface(isSelected: isSelected, isHovered: isHovered))
    }
}

/// Raycast-style outlined keycap chips. Compound shortcuts are split into separate chips.
struct KeycapView: View {
    let text: String
    let isSelected: Bool
    var isGreenRow: Bool = false
    var verticalPadding: CGFloat = 1
    var horizontalPadding: CGFloat = 4
    @Environment(\.colorScheme) var colorScheme

    var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    private var tokens: [String] {
        if text.contains(" ") {
            return text.split(separator: " ").map(String.init)
        }
        if text.count > 1 && text.contains(where: { "⌘⌥⇧⌃".contains($0) }) {
            return text.map(String.init)
        }
        return [text]
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                Text(verbatim: token)
                    .font(LauncherTypography.keycap)
                    .foregroundStyle(isSelected && isGreenRow ? .white : colors.textSecondary)
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, verticalPadding)
                    .frame(minWidth: LauncherLayout.keycapSide, minHeight: LauncherLayout.keycapSide)
                    .background {
                        RoundedRectangle(
                            cornerRadius: LauncherLayout.keycapCornerRadius, style: .continuous
                        )
                        .fill(isSelected && isGreenRow ? Color.white.opacity(0.16) : .clear)
                    }
                    .overlay {
                        RoundedRectangle(
                            cornerRadius: LauncherLayout.keycapCornerRadius, style: .continuous
                        )
                        .stroke(colors.border, lineWidth: 1)
                    }
            }
        }
    }
}

/// A compact Raycast-style command number that floats over the row's trailing content.
struct LauncherCommandNumberIndicator: View {
    let number: Int
    var representsSpaceNumber: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: LauncherLayout.keycapCornerRadius, style: .continuous)

        ZStack {
            shape
                .fill(colors.controlSurface)
                .overlay {
                    shape.stroke(
                        Color.black.opacity(colors.isDark ? 0.16 : 0.10),
                        lineWidth: 0.5
                    )
                }

            Text(verbatim: "\(number)")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(colors.textPrimary)
        }
        .frame(
            width: LauncherLayout.commandNumberIndicatorWidth(for: number),
            height: LauncherLayout.commandNumberIndicatorHeight
        )
        .compositingGroup()
        .accessibilityLabel(
            representsSpaceNumber
                ? Text(String(format: String(localized: "Space %lld"), number))
                : Text("Command \(number)")
        )
    }
}

/// Positions command numbers over the existing trailing labels without changing row layout.
struct LauncherCommandNumberOverlay: ViewModifier {
    let number: Int?
    let trailingPadding: CGFloat
    let indicatorOpacity: Double
    let representsSpaceNumber: Bool

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .trailing) {
                if let number {
                    LauncherCommandNumberIndicator(
                        number: number,
                        representsSpaceNumber: representsSpaceNumber
                    )
                        .padding(.trailing, trailingPadding)
                        .opacity(indicatorOpacity)
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    func launcherCommandNumberOverlay(
        _ number: Int?,
        trailingPadding: CGFloat = LauncherLayout.rowHorizontalPadding,
        indicatorOpacity: Double = 1,
        representsSpaceNumber: Bool = false
    ) -> some View {
        modifier(
            LauncherCommandNumberOverlay(
                number: number,
                trailingPadding: trailingPadding,
                indicatorOpacity: indicatorOpacity,
                representsSpaceNumber: representsSpaceNumber
            )
        )
    }
}

/// Hosts an eligible launcher row in a small AppKit bridge so a right mouse
/// click can open the existing Cmd+K submenu without adding a second menu.
struct LauncherRightClickContainer<Content: View>: NSViewRepresentable {
    private let content: Content
    private let onRightClick: () -> Void

    init(
        onRightClick: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.content = content()
        self.onRightClick = onRightClick
    }

    func makeNSView(context: Context) -> LauncherRightClickHostingView {
        LauncherRightClickHostingView(
            rootView: AnyView(content),
            onRightClick: onRightClick
        )
    }

    func updateNSView(_ nsView: LauncherRightClickHostingView, context: Context) {
        nsView.onRightClick = onRightClick
        nsView.rootView = AnyView(content)
        nsView.configureTransparency()
    }
}

final class LauncherRightClickHostingView: NSHostingView<AnyView> {
    var onRightClick: () -> Void

    required init(rootView: AnyView) {
        onRightClick = {}
        super.init(rootView: rootView)
        configureTransparency()
    }

    init(rootView: AnyView, onRightClick: @escaping () -> Void) {
        self.onRightClick = onRightClick
        super.init(rootView: rootView)
        configureTransparency()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick()
    }

    override var isOpaque: Bool { false }

    func configureTransparency() {
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
    }
}

/// Shared header layout for the Cmd+K actions menu and all space-selection submenus.
struct LauncherSubmenuHeader<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, LauncherLayout.submenuHeaderHorizontalPadding)
            .padding(.vertical, LauncherLayout.submenuHeaderVerticalPadding)
    }
}

/// Shared heading for Space operations that show an action and its target.
struct LauncherSubmenuDetailHeader: View {
    let systemName: String
    let title: String
    let detail: String
    @Environment(\.colorScheme) private var colorScheme

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        LauncherSubmenuHeader {
            HStack(spacing: LauncherLayout.submenuHeaderSpacing) {
                LauncherIconSlot(
                    systemName: systemName,
                    tint: colors.textPrimary,
                    symbolSize: LauncherLayout.submenuActionIconSymbolSize,
                    slot: LauncherLayout.submenuHeaderIconSlot
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(LauncherTypography.submenuHeader)
                        .foregroundStyle(colors.textSecondary)
                    Text(detail)
                        .font(LauncherTypography.rowTitle)
                        .foregroundStyle(colors.textPrimary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
        }
    }
}

/// The canonical window heading shared by Cmd+K actions and move-to-space menus.
struct LauncherSubmenuWindowHeader: View {
    let window: WindowEntry
    @Environment(\.colorScheme) private var colorScheme

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        HStack(spacing: LauncherLayout.submenuHeaderSpacing) {
            LauncherIconSlot(
                image: NSWorkspace.shared.icon(forFile: window.appPath),
                slot: LauncherLayout.submenuHeaderIconSlot
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(window.title.isEmpty ? String(localized: "(No Title)") : window.title)
                    .font(LauncherTypography.rowTitle)
                    .foregroundStyle(colors.textPrimary)
                    .lineLimit(1)

                LauncherTrailingLabel(window.ownerName, color: colors.textSecondary)
            }

            Spacer(minLength: 0)
        }
    }
}

/// A text-only submenu heading for space selection modes without a source window.
struct LauncherSubmenuTitleHeader: View {
    let title: String
    let color: Color
    var isLocked: Bool = false

    var body: some View {
        LauncherSpaceName(name: title, isLocked: isLocked)
            .font(LauncherTypography.submenuHeader)
            .foregroundStyle(color)
            .truncationMode(.tail)
    }
}

/// Displays a space label with a small lock badge raised over its trailing edge.
struct LauncherSpaceName: View {
    let name: String
    let isLocked: Bool

    var body: some View {
        Text(name)
            .lineLimit(1)
            .mask(alignment: .topTrailing) {
                Rectangle()
                    .overlay(alignment: .topTrailing) {
                        if isLocked {
                            Circle()
                                .fill(.black)
                                .frame(width: 12, height: 12)
                                .offset(x: 5.5, y: -3.5)
                                .blendMode(.destinationOut)
                        }
                    }
                    .compositingGroup()
            }
            .overlay(alignment: .topTrailing) {
                if isLocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9))
                        .frame(width: 9, height: 9)
                        .fixedSize()
                        .offset(x: 4, y: -2)
                }
            }
            .padding(.trailing, isLocked ? 6 : 0)
    }
}

struct LauncherSpaceBarEdgeFade: ViewModifier {
    let groupIndex: Int
    let selectedDisplayGroupIndex: CGFloat
    let rowHeight: CGFloat
    let viewportHeight: CGFloat
    let fadeDistance: CGFloat
    let fadeAnimation: Animation?

    func body(content: Content) -> some View {
        let rowOrigin = (CGFloat(groupIndex) - selectedDisplayGroupIndex) * rowHeight

        content
            .mask {
                let edgeMask = LauncherSpaceBarEdgeFadeMask(
                    rowOrigin: rowOrigin,
                    rowHeight: rowHeight,
                    viewportHeight: viewportHeight,
                    fadeDistance: fadeDistance
                )

                if let fadeAnimation {
                    edgeMask
                        .transaction { transaction in
                            transaction.animation = fadeAnimation
                            transaction.disablesAnimations = false
                        }
                        .animation(fadeAnimation, value: rowOrigin)
                } else {
                    edgeMask
                }
            }
    }
}

private struct LauncherSpaceBarEdgeFadeMask: View, Animatable {
    var rowOrigin: CGFloat
    let rowHeight: CGFloat
    let viewportHeight: CGFloat
    let fadeDistance: CGFloat

    var animatableData: CGFloat {
        get { rowOrigin }
        set { rowOrigin = newValue }
    }

    var body: some View {
        LinearGradient(
            gradient: Gradient(stops: edgeFadeStops()),
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func edgeFadeStops() -> [Gradient.Stop] {
        guard rowHeight > 0, viewportHeight > 0, fadeDistance > 0 else {
            return opaqueStops
        }

        let fadeProgress = min(max(abs(rowOrigin) / fadeDistance, 0), 1)
        guard fadeProgress > 0 else { return opaqueStops }

        let isLeavingThroughTop = rowOrigin < 0
        let edgePositions = isLeavingThroughTop
            ? [CGFloat.zero, fadeDistance]
            : [viewportHeight - fadeDistance, viewportHeight]
        var localPositions = [CGFloat.zero, rowHeight]
        localPositions.append(contentsOf: edgePositions.compactMap { edgePosition in
            let localPosition = edgePosition - rowOrigin
            return localPosition > 0 && localPosition < rowHeight ? localPosition : nil
        })
        localPositions.sort()

        var uniquePositions: [CGFloat] = []
        for position in localPositions {
            if uniquePositions.last.map({ abs($0 - position) < 0.0001 }) != true {
                uniquePositions.append(position)
            }
        }

        return uniquePositions.map { localPosition in
            let viewportPosition = rowOrigin + localPosition
            let visibility = isLeavingThroughTop
                ? min(max(viewportPosition / fadeDistance, 0), 1)
                : min(max((viewportHeight - viewportPosition) / fadeDistance, 0), 1)
            let easedVisibility = visibility * visibility * (3 - 2 * visibility)
            let blendedVisibility = 1 - fadeProgress * (1 - easedVisibility)

            return .init(
                color: .black.opacity(Double(blendedVisibility)),
                location: localPosition / rowHeight
            )
        }
    }

    private var opaqueStops: [Gradient.Stop] {
        [
            .init(color: .black, location: 0),
            .init(color: .black, location: 1)
        ]
    }

}

/// A separator with explicit clearance so the first selected row cannot touch the line.
struct LauncherSubmenuSeparator: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let colors = ThemeColors(isDark: colorScheme == .dark)
        Rectangle()
            .fill(colors.separator)
            .frame(height: 1)
            .padding(.vertical, LauncherLayout.submenuSeparatorSpacing)
    }
}

/// The filter field belongs to the open submenu, leaving the root query untouched.
enum LauncherSubmenuSearchKind {
    case actions
    case spaceActions
    case spaces
    case spaceCreationDisplays
    case launcherOptions
}

struct LauncherSubmenuSearchField: View {
    @ObservedObject var viewModel: LauncherViewModel
    let kind: LauncherSubmenuSearchKind
    let placeholder: String
    @Environment(\.colorScheme) private var colorScheme

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        SearchTextField(
            text: $viewModel.submenuSearchQuery,
            isDark: colors.isDark,
            isTypingDisabled: viewModel.isLauncherBusy,
            isInteractionDisabled: viewModel.isLauncherBusy,
            isSubmenuField: true,
            onUpArrow: selectPrevious,
            onDownArrow: selectNext,
            onLeftArrow: { false },
            onRightArrow: { false },
            onEnter: executeSelection,
            onCommandEnter: executeSelection,
            onCommandNumber: executeNumberedSelection,
            onTab: {},
            onEscape: { viewModel.handleSearchEscape(in: .submenu) },
            onKeyEquivalent: { _ in false },
            placeholder: placeholder,
            textFieldFont: NSFont.systemFont(ofSize: 14, weight: .regular),
            textFieldColor: .labelColor,
            placeholderColor: .secondaryLabelColor,
            usesSingleLineMode: true,
            focusNotificationName: NSNotification.Name("FocusLauncherSubmenuTextField")
        )
        .frame(height: LauncherLayout.submenuSearchFieldHeight)
        .padding(.horizontal, LauncherLayout.submenuSearchHorizontalPadding)
        .padding(.vertical, LauncherLayout.submenuSearchVerticalPadding)
    }

    private func selectPrevious() {
        guard !viewModel.isLauncherBusy else { return }

        switch kind {
        case .actions, .spaceActions:
            viewModel.selectPreviousCommandKAction()
        case .spaces:
            viewModel.isKeyboardSelection = true
            viewModel.spaceMenuSelectedIndex = max(viewModel.spaceMenuSelectedIndex - 1, 0)
        case .spaceCreationDisplays:
            viewModel.isKeyboardSelection = true
            viewModel.spaceCreationDisplaySelectedIndex = max(viewModel.spaceCreationDisplaySelectedIndex - 1, 0)
        case .launcherOptions:
            viewModel.moveLauncherOptionsSelection(by: -1)
        }
    }

    private func selectNext() {
        guard !viewModel.isLauncherBusy else { return }

        switch kind {
        case .actions, .spaceActions:
            viewModel.selectNextCommandKAction()
        case .spaces:
            viewModel.isKeyboardSelection = true
            viewModel.spaceMenuSelectedIndex = min(
                viewModel.spaceMenuSelectedIndex + 1,
                max(viewModel.spaceMenuSelectableCount - 1, 0)
            )
        case .spaceCreationDisplays:
            viewModel.isKeyboardSelection = true
            viewModel.spaceCreationDisplaySelectedIndex = min(
                viewModel.spaceCreationDisplaySelectedIndex + 1,
                max(viewModel.filteredSpaceCreationDisplays.count - 1, 0)
            )
        case .launcherOptions:
            viewModel.moveLauncherOptionsSelection(by: 1)
        }
    }

    private func executeSelection() {
        guard !viewModel.isLauncherBusy else { return }

        viewModel.isKeyboardSelection = true
        switch kind {
        case .actions, .spaceActions:
            viewModel.executeCommandKAction()
        case .spaces:
            viewModel.executeSpaceMenuSelection()
        case .spaceCreationDisplays:
            viewModel.selectSpaceCreationDisplay(at: viewModel.spaceCreationDisplaySelectedIndex)
        case .launcherOptions:
            viewModel.executeLauncherOptionsSelection()
        }
    }

    private func executeNumberedSelection(_ number: Int) {
        guard !viewModel.isLauncherBusy else { return }

        let index = number - 1
        viewModel.isKeyboardSelection = true
        switch kind {
        case .actions, .spaceActions:
            guard viewModel.commandKActions.indices.contains(index) else { return }
            viewModel.commandKSelectedIndex = index
            viewModel.executeCommandKAction()
        case .spaces:
            guard index < viewModel.spaceMenuSelectableCount else { return }
            viewModel.spaceMenuSelectedIndex = index
            viewModel.executeSpaceMenuSelection()
        case .spaceCreationDisplays:
            viewModel.selectSpaceCreationDisplay(at: index)
        case .launcherOptions:
            guard viewModel.filteredLauncherOptions.indices.contains(index) else { return }
            viewModel.commandKSelectedIndex = index
            viewModel.executeLauncherOptionsSelection(at: index)
        }
    }

}

/// Shared frosted panel chrome for every launcher submenu.
struct LauncherSubmenuPanel<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(LauncherLayout.submenuPanelPadding)
            .frame(width: LauncherLayout.submenuWidth)
            .launcherFrosted(
                in: RoundedRectangle(
                    cornerRadius: LauncherLayout.submenuCornerRadius, style: .continuous
                )
            )
    }
}

/// Shared selectable row chrome for submenu items.
struct LauncherSubmenuRow<Content: View>: View {
    let isSelected: Bool
    let commandNumber: Int?
    let commandNumberRepresentsSpace: Bool
    let ignoresHover: Bool
    let contentOpacity: Double
    let action: () -> Void
    private let content: Content
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    init(
        isSelected: Bool,
        commandNumber: Int? = nil,
        commandNumberRepresentsSpace: Bool = false,
        ignoresHover: Bool = false,
        contentOpacity: Double = 1,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.isSelected = isSelected
        self.commandNumber = commandNumber
        self.commandNumberRepresentsSpace = commandNumberRepresentsSpace
        self.ignoresHover = ignoresHover
        self.contentOpacity = contentOpacity
        self.action = action
        self.content = content()
    }

    var body: some View {
        let colors = ThemeColors(isDark: colorScheme == .dark)
        Button(action: action) {
            content
                .opacity(contentOpacity)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, LauncherLayout.submenuRowHorizontalPadding)
                .frame(height: LauncherLayout.submenuRowHeight, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSelected ? colors.rowSelection : (isHovered && !ignoresHover ? colors.rowHover : .clear))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .launcherCommandNumberOverlay(
            commandNumber,
            trailingPadding: LauncherLayout.submenuRowHorizontalPadding,
            indicatorOpacity: contentOpacity,
            representsSpaceNumber: commandNumberRepresentsSpace
        )
        .onHover {
            isHovered = $0
        }
    }
}
