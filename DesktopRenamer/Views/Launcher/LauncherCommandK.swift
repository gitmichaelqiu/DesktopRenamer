import SwiftUI

private enum LauncherSubmenu {
    case actions(window: WindowEntry, fallbackActions: [LauncherCommandKAction])
    case spaceActions(space: SpaceGroup, fallbackActions: [LauncherCommandKAction])
    case launcherOptions
    case renameSpace(space: SpaceGroup)
    case closeSpace(space: SpaceGroup)
    case createSpaceName(display: SpaceCreationDisplay)
    case createSpaceDisplays
    case spaces(
        fallbackSpaces: [SpaceGroup],
        fallbackStagingWindow: WindowEntry?,
        fallbackTitle: String,
        fallbackSourceSpaceID: String?,
        isTargetSpaceSelection: Bool
    )
}

struct LauncherSubmenuOverlay: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager

    @State private var displayedSubmenu: LauncherSubmenu = .spaces(
        fallbackSpaces: [],
        fallbackStagingWindow: nil,
        fallbackTitle: "",
        fallbackSourceSpaceID: nil,
        isTargetSpaceSelection: false
    )
    @State private var displayedSubmenuKey = "none"
    @State private var isPresented = false
    @State private var presentationGeneration = 0

    private var requestedSubmenu: LauncherSubmenu? {
        if let closeSpaceConfirmationTarget = viewModel.closeSpaceConfirmationTarget {
            return .closeSpace(space: closeSpaceConfirmationTarget)
        }
        if let renameTargetSpace = viewModel.renameTargetSpace {
            return .renameSpace(space: renameTargetSpace)
        }
        if viewModel.isSpaceCreationNameMenuOpen,
           let display = viewModel.spaceCreationTargetDisplay {
            return .createSpaceName(display: display)
        }
        if viewModel.isSpaceCreationDisplayMenuOpen {
            return .createSpaceDisplays
        }
        if viewModel.isLauncherOptionsMenuOpen {
            return .launcherOptions
        }
        if let targetWindow = viewModel.commandKTargetWindow {
            return .actions(
                window: targetWindow,
                fallbackActions: viewModel.commandKActions
            )
        }
        if let targetSpace = viewModel.commandKTargetSpace {
            return .spaceActions(
                space: targetSpace,
                fallbackActions: viewModel.commandKActions
            )
        }
        if viewModel.isSpaceMenuOpen {
            return .spaces(
                fallbackSpaces: viewModel.spaceMenuSpaces,
                fallbackStagingWindow: viewModel.stagingWindow,
                fallbackTitle: viewModel.activeCommand?.title ?? String(localized: "Select Space"),
                fallbackSourceSpaceID: viewModel.sourceSpaceIDForMoveWindowSelection,
                isTargetSpaceSelection: viewModel.stagingWindow != nil
            )
        }
        return nil
    }

    private var requestedSubmenuKey: String {
        if let closeSpaceConfirmationTarget = viewModel.closeSpaceConfirmationTarget {
            return "close-space-\(closeSpaceConfirmationTarget.id)"
        }
        if let renameTargetSpace = viewModel.renameTargetSpace {
            return "rename-space-\(renameTargetSpace.id)"
        }
        if viewModel.isSpaceCreationNameMenuOpen,
           let display = viewModel.spaceCreationTargetDisplay {
            return "create-space-name-\(display.id)"
        }
        if viewModel.isSpaceCreationDisplayMenuOpen {
            return "create-space-displays"
        }
        if viewModel.isLauncherOptionsMenuOpen {
            return "launcher-options"
        }
        if let targetWindow = viewModel.commandKTargetWindow {
            return "actions-\(targetWindow.id)"
        }
        if let targetSpace = viewModel.commandKTargetSpace {
            return "space-actions-\(targetSpace.id)"
        }
        return viewModel.isSpaceMenuOpen ? "spaces" : "none"
    }

    var body: some View {
        ZStack {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .allowsHitTesting(isPresented)
                .onTapGesture {
                    if viewModel.commandKTargetWindow != nil {
                        viewModel.commandKTargetWindow = nil
                    } else if viewModel.commandKTargetSpace != nil {
                        viewModel.commandKTargetSpace = nil
                    } else {
                        viewModel.handleEscapeKey()
                    }
                }

            submenuView(for: displayedSubmenu)
                .offset(x: displayedSubmenuHorizontalOffset, y: isPresented ? 0 : 6)
                .opacity(isPresented ? 1 : 0)
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: displayedSubmenuAlignment)
                .allowsHitTesting(isPresented)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            synchronizeSubmenu()
        }
        .onChange(of: requestedSubmenuKey) { _ in
            synchronizeSubmenu()
        }
    }

    private var displayedSubmenuAlignment: Alignment {
        if case .launcherOptions = displayedSubmenu {
            return .bottomLeading
        }
        return .bottomTrailing
    }

    private var displayedSubmenuHorizontalOffset: CGFloat {
        if case .launcherOptions = displayedSubmenu {
            return isPresented ? 0 : -6
        }
        return isPresented ? 0 : 6
    }

    @ViewBuilder
    private func submenuView(for submenu: LauncherSubmenu) -> some View {
        switch submenu {
        case .actions(let window, let fallbackActions):
            LauncherActionMenuView(
                viewModel: viewModel,
                window: window,
                fallbackActions: fallbackActions
            )
        case .spaceActions(let space, let fallbackActions):
            LauncherSpaceActionMenuView(
                viewModel: viewModel,
                space: space,
                fallbackActions: fallbackActions
            )
        case .launcherOptions:
            if let labelManager = AppDelegate.shared.statusBarController?.labelManager {
                LauncherOptionsMenuView(viewModel: viewModel, labelManager: labelManager)
            }
        case .renameSpace(let space):
            LauncherRenameSpaceMenuView(viewModel: viewModel, space: space)
        case .closeSpace(let space):
            LauncherCloseSpaceConfirmationMenuView(viewModel: viewModel, space: space)
        case .createSpaceName(let display):
            LauncherCreateSpaceNameMenuView(viewModel: viewModel, display: display)
        case .createSpaceDisplays:
            LauncherCreateSpaceDisplayMenuView(viewModel: viewModel)
        case .spaces(
            let fallbackSpaces,
            let fallbackStagingWindow,
            let fallbackTitle,
            let fallbackSourceSpaceID,
            let isTargetSpaceSelection
        ):
            LauncherSpaceMenuView(
                viewModel: viewModel,
                spaceManager: spaceManager,
                fallbackSpaces: fallbackSpaces,
                fallbackStagingWindow: fallbackStagingWindow,
                fallbackTitle: fallbackTitle,
                fallbackSourceSpaceID: fallbackSourceSpaceID,
                fallbackIsTargetSpaceSelection: isTargetSpaceSelection
            )
        }
    }

    private func synchronizeSubmenu() {
        guard let requestedSubmenu else {
            presentationGeneration &+= 1
            let generation = presentationGeneration
            let focusDelay: TimeInterval = isPresented ? 0.12 : 0
            if isPresented {
                withAnimation(LauncherAnimation.submenuExit) {
                    isPresented = false
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + focusDelay) { [viewModel] in
                guard generation == presentationGeneration,
                      !viewModel.isSubmenuOpen else {
                    return
                }
                viewModel.finishSubmenuDismissal()
                viewModel.requestCurrentFieldFocus()
            }
            return
        }

        let requestedKey = requestedSubmenuKey
        guard isPresented else {
            displayedSubmenu = requestedSubmenu
            displayedSubmenuKey = requestedKey
            withAnimation(LauncherAnimation.submenu) {
                isPresented = true
            }
            viewModel.requestSubmenuFieldFocus()
            return
        }

        guard displayedSubmenuKey != requestedKey else {
            viewModel.requestSubmenuFieldFocus()
            return
        }

        presentationGeneration &+= 1
        let generation = presentationGeneration
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isPresented = false
            displayedSubmenu = requestedSubmenu
            displayedSubmenuKey = requestedKey
        }

        DispatchQueue.main.async { [viewModel] in
            guard generation == presentationGeneration,
                  viewModel.isSubmenuOpen,
                  displayedSubmenuKey == requestedKey else {
                return
            }
            withAnimation(LauncherAnimation.submenuSwap) {
                isPresented = true
            }
            viewModel.requestSubmenuFieldFocus()
        }
    }
}

private struct LauncherCloseSpaceConfirmationMenuView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let space: SpaceGroup
    private let confirmationActions: [LauncherCommandKAction] = [.confirmCloseSpace, .cancelCloseSpace]
    @Environment(\.colorScheme) private var colorScheme

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        LauncherSubmenuPanel {
            VStack(spacing: 0) {
                LauncherSubmenuHeader {
                    HStack(spacing: LauncherLayout.submenuHeaderSpacing) {
                        LauncherIconSlot(
                            systemName: "xmark.rectangle",
                            tint: colors.textPrimary,
                            symbolSize: LauncherLayout.submenuActionIconSymbolSize,
                            slot: LauncherLayout.submenuHeaderIconSlot
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "Menu.CloseSpaceConfirmation"))
                                .font(LauncherTypography.submenuHeader)
                                .foregroundStyle(colors.textSecondary)
                            Text(space.name)
                                .font(LauncherTypography.rowTitle)
                                .foregroundStyle(colors.textPrimary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 0)
                    }
                }

                LauncherSubmenuSeparator()

                if let closeSpaceError = viewModel.closeSpaceError {
                    Text(closeSpaceError)
                        .font(LauncherTypography.submenuRow)
                        .foregroundStyle(colors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, LauncherLayout.submenuRowHorizontalPadding)
                        .padding(.vertical, LauncherLayout.submenuSearchVerticalPadding)
                }

                ForEach(Array(confirmationActions.enumerated()), id: \.offset) { index, action in
                    CommandKActionRowView(
                        action: action,
                        isSelected: viewModel.commandKSelectedIndex == index,
                        idx: index,
                        shortcutNumber: viewModel.shouldShowCommandNumbersInSubmenu && index < 9
                            ? index + 1 : nil,
                        colors: colors,
                        viewModel: viewModel
                    )
                }
            }
        }
    }
}

private struct LauncherCreateSpaceDisplayMenuView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        let displays = viewModel.filteredSpaceCreationDisplays
        LauncherSubmenuPanel {
            VStack(spacing: 0) {
                LauncherSubmenuHeader {
                    LauncherSubmenuTitleHeader(
                        title: String(localized: "Menu.CreateSpace"),
                        color: colors.textSecondary
                    )
                }

                LauncherSubmenuSeparator()

                if displays.isEmpty {
                    Text(String(localized: "No displays connected"))
                        .font(LauncherTypography.submenuRow)
                        .foregroundStyle(colors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, LauncherLayout.submenuRowHorizontalPadding)
                        .frame(height: LauncherLayout.submenuRowHeight)
                } else {
                    LazyVStack(spacing: LauncherLayout.submenuRowSpacing) {
                        ForEach(Array(displays.enumerated()), id: \.element.id) { index, display in
                            LauncherSubmenuRow(
                                isSelected: viewModel.spaceCreationDisplaySelectedIndex == index,
                                commandNumber: viewModel.shouldShowCommandNumbersInSubmenu && index < 9
                                    ? index + 1
                                    : nil,
                                ignoresHover: viewModel.isKeyboardSelection,
                                action: {
                                    viewModel.selectSpaceCreationDisplay(at: index)
                                    viewModel.finishPointerAction()
                                }
                            ) {
                                HStack(spacing: LauncherLayout.submenuRowContentSpacing) {
                                    Image(systemName: "display")
                                        .font(.system(size: LauncherLayout.submenuActionIconSymbolSize, weight: .regular))
                                        .foregroundStyle(colors.textPrimary)
                                        .frame(width: LauncherLayout.submenuIconSlot)

                                    Text(display.name)
                                        .font(LauncherTypography.submenuRow)
                                        .foregroundStyle(colors.textPrimary)
                                        .lineLimit(1)

                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                }

                LauncherSubmenuSeparator()
                LauncherSubmenuSearchField(
                    viewModel: viewModel,
                    kind: .spaceCreationDisplays,
                    placeholder: String(localized: "Search displays...")
                )
            }
        }
        .onChange(of: viewModel.submenuSearchQuery) { _ in
            viewModel.spaceCreationDisplaySelectedIndex = 0
        }
    }
}

struct LauncherOptionsMenuView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var labelManager: SpaceLabelManager
    @Environment(\.colorScheme) private var colorScheme

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        LauncherSubmenuPanel {
            VStack(spacing: 0) {
                LauncherSubmenuHeader {
                    LauncherSubmenuTitleHeader(
                        title: String(localized: "Launcher Options"),
                        color: colors.textSecondary
                    )
                }

                LauncherSubmenuSeparator()

                let items = viewModel.filteredLauncherOptions
                if items.isEmpty {
                    Text(String(localized: "No actions found"))
                        .font(LauncherTypography.submenuRow)
                        .foregroundStyle(colors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, LauncherLayout.submenuRowHorizontalPadding)
                        .frame(height: LauncherLayout.submenuRowHeight)
                } else {
                    LazyVStack(spacing: LauncherLayout.submenuRowSpacing) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            let commandNumber: Int? = viewModel.shouldShowCommandNumbersInSubmenu && index < 9
                                ? index + 1
                                : nil
                            if item == .unifiedLauncher && index > 0 {
                                LauncherSubmenuSeparator()
                            }
                            LauncherSubmenuRow(
                                isSelected: viewModel.commandKSelectedIndex == index,
                                commandNumber: commandNumber,
                                ignoresHover: viewModel.isKeyboardSelection,
                                action: {
                                    viewModel.executeLauncherOptionsSelection(at: index)
                                }
                            ) {
                                HStack(spacing: LauncherLayout.submenuRowContentSpacing) {
                                    Image(systemName: item.systemImage)
                                        .font(.system(size: LauncherLayout.submenuIconSymbolSize, weight: .regular))
                                        .foregroundStyle(colors.textPrimary)
                                        .frame(width: LauncherLayout.submenuIconSlot)

                                    Text(item.title)
                                        .font(LauncherTypography.submenuRow)
                                        .foregroundStyle(colors.textPrimary)
                                        .lineLimit(1)

                                    Spacer(minLength: 0)

                                    Group {
                                        if let isEnabled = viewModel.isLauncherOptionEnabled(item) {
                                            Image(systemName: isEnabled ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 15, weight: .regular))
                                                .foregroundStyle(isEnabled ? colors.greenText : colors.textQuaternary)
                                        } else if item == .unifiedLauncher {
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(colors.textQuaternary)
                                        }
                                    }
                                    .padding(
                                        .trailing,
                                        commandNumber == nil
                                            ? 0
                                            : LauncherLayout.commandNumberIndicatorWidth
                                                + LauncherLayout.commandNumberIndicatorTrailingGap
                                    )
                                }
                            }
                        }
                    }
                }

                LauncherSubmenuSeparator()

                LauncherSubmenuSearchField(
                    viewModel: viewModel,
                    kind: .launcherOptions,
                    placeholder: String(localized: "Search options...")
                )
            }
        }
    }
}

struct LauncherSpaceActionMenuView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let space: SpaceGroup
    let fallbackActions: [LauncherCommandKAction]
    @Environment(\.colorScheme) var colorScheme

    var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    private var actionItems: [ActionMenuItem] {
        let actions = viewModel.commandKTargetSpace == nil
            ? viewModel.filterCommandKActions(fallbackActions, query: viewModel.submenuSearchQuery)
            : viewModel.commandKActions
        return actions.enumerated().map { index, action in
            ActionMenuItem(index: index, action: action)
        }
    }

    private func showsDivider(before item: ActionMenuItem) -> Bool {
        guard item.index > 0,
              case .space(.rename) = item.action else {
            return false
        }
        return true
    }

    private var isLocked: Bool {
        AppDelegate.shared.spaceManager?.lockedSpaceIDs.contains(space.id) == true && !space.isFullscreen
    }

    var body: some View {
        LauncherSubmenuPanel {
            VStack(spacing: 0) {
                LauncherSubmenuHeader {
                    LauncherSubmenuTitleHeader(
                        title: space.name,
                        color: colors.textSecondary,
                        isLocked: isLocked
                    )
                }

                LauncherSubmenuSeparator()

                if actionItems.isEmpty {
                    Text(String(localized: "No actions found"))
                        .font(LauncherTypography.submenuRow)
                        .foregroundStyle(colors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, LauncherLayout.submenuRowHorizontalPadding)
                        .frame(height: LauncherLayout.submenuRowHeight)
                } else {
                    LazyVStack(spacing: LauncherLayout.submenuRowSpacing) {
                        ForEach(actionItems) { item in
                            if showsDivider(before: item) {
                                LauncherSubmenuSeparator()
                            }
                            CommandKActionRowView(
                                action: item.action,
                                isSelected: viewModel.commandKSelectedIndex == item.index,
                                idx: item.index,
                                shortcutNumber: viewModel.shouldShowCommandNumbersInSubmenu && item.index < 9
                                    ? item.index + 1
                                    : nil,
                                colors: colors,
                                viewModel: viewModel
                            )
                        }
                    }
                }

                LauncherSubmenuSeparator()
                LauncherSubmenuSearchField(
                    viewModel: viewModel,
                    kind: .spaceActions,
                    placeholder: String(localized: "Search for actions...")
                )
            }
        }
    }
}

struct LauncherRenameSpaceMenuView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let space: SpaceGroup
    @Environment(\.colorScheme) var colorScheme

    var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        LauncherSubmenuPanel {
            VStack(spacing: 0) {
                LauncherSubmenuHeader {
                    HStack(spacing: LauncherLayout.submenuHeaderSpacing) {
                        LauncherIconSlot(
                            systemName: "pencil",
                            tint: colors.textPrimary,
                            symbolSize: LauncherLayout.submenuActionIconSymbolSize,
                            slot: LauncherLayout.submenuHeaderIconSlot
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "Rename Space"))
                                .font(LauncherTypography.submenuHeader)
                                .foregroundStyle(colors.textSecondary)
                            Text(space.name)
                                .font(LauncherTypography.rowTitle)
                                .foregroundStyle(colors.textPrimary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 0)
                    }
                }

                LauncherSubmenuSeparator()

                SearchTextField(
                    text: $viewModel.renameInputText,
                    isDark: colors.isDark,
                    isTypingDisabled: viewModel.isLauncherBusy,
                    isInteractionDisabled: viewModel.isLauncherBusy,
                    isSubmenuField: true,
                    onUpArrow: {},
                    onDownArrow: {},
                    onLeftArrow: { false },
                    onRightArrow: { false },
                    onEnter: viewModel.executeRenameSubmenu,
                    onCommandEnter: viewModel.executeRenameSubmenu,
                    onTab: {},
                    onEscape: viewModel.handleEscapeKey,
                    onKeyEquivalent: { _ in false },
                    placeholder: String(localized: "New space name..."),
                    textFieldFont: NSFont.systemFont(ofSize: 16, weight: .regular),
                    textFieldColor: colors.isDark ? .white : .black,
                    placeholderColor: .secondaryLabelColor,
                    usesSingleLineMode: true,
                    focusNotificationName: NSNotification.Name("FocusLauncherSubmenuTextField")
                )
                .frame(height: LauncherLayout.submenuSearchFieldHeight)
                .padding(.horizontal, LauncherLayout.submenuSearchHorizontalPadding)
                .padding(.vertical, LauncherLayout.submenuSearchVerticalPadding)

                LauncherSubmenuSeparator()

                HStack(spacing: 4) {
                    Text(String(localized: "Rename"))
                        .font(LauncherTypography.submenuRow)
                        .foregroundStyle(colors.textPrimary)
                    KeycapView(text: "↵", isSelected: false)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, LauncherLayout.submenuRowHorizontalPadding)
                .padding(.vertical, LauncherLayout.submenuSearchVerticalPadding)
            }
        }
    }
}

private struct LauncherCreateSpaceNameMenuView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let display: SpaceCreationDisplay
    @Environment(\.colorScheme) private var colorScheme

    private var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    var body: some View {
        LauncherSubmenuPanel {
            VStack(spacing: 0) {
                LauncherSubmenuHeader {
                    HStack(spacing: LauncherLayout.submenuHeaderSpacing) {
                        LauncherIconSlot(
                            systemName: "plus.square.on.square",
                            tint: colors.textPrimary,
                            symbolSize: LauncherLayout.submenuActionIconSymbolSize,
                            slot: LauncherLayout.submenuHeaderIconSlot
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "Menu.CreateSpace"))
                                .font(LauncherTypography.submenuHeader)
                                .foregroundStyle(colors.textSecondary)
                            Text(display.name)
                                .font(LauncherTypography.rowTitle)
                                .foregroundStyle(colors.textPrimary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 0)
                    }
                }

                LauncherSubmenuSeparator()

                SearchTextField(
                    text: $viewModel.renameInputText,
                    isDark: colors.isDark,
                    isTypingDisabled: viewModel.isLauncherBusy,
                    isInteractionDisabled: viewModel.isLauncherBusy,
                    isSubmenuField: true,
                    onUpArrow: {},
                    onDownArrow: {},
                    onLeftArrow: { false },
                    onRightArrow: { false },
                    onEnter: viewModel.executeCreateSpaceSubmenu,
                    onCommandEnter: viewModel.executeCreateSpaceSubmenu,
                    onTab: {},
                    onEscape: viewModel.handleEscapeKey,
                    onKeyEquivalent: { _ in false },
                    placeholder: String(localized: "New space name..."),
                    textFieldFont: NSFont.systemFont(ofSize: 16, weight: .regular),
                    textFieldColor: colors.isDark ? .white : .black,
                    placeholderColor: .secondaryLabelColor,
                    usesSingleLineMode: true,
                    focusNotificationName: NSNotification.Name("FocusLauncherSubmenuTextField")
                )
                .frame(height: LauncherLayout.submenuSearchFieldHeight)
                .padding(.horizontal, LauncherLayout.submenuSearchHorizontalPadding)
                .padding(.vertical, LauncherLayout.submenuSearchVerticalPadding)

                LauncherSubmenuSeparator()

                HStack(spacing: 4) {
                    Text(String(localized: "Create"))
                        .font(LauncherTypography.submenuRow)
                        .foregroundStyle(colors.textPrimary)
                    KeycapView(text: "↵", isSelected: false)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, LauncherLayout.submenuRowHorizontalPadding)
                .padding(.vertical, LauncherLayout.submenuSearchVerticalPadding)
            }
        }
    }
}

struct LauncherActionMenuView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let window: WindowEntry
    let fallbackActions: [LauncherCommandKAction]
    @Environment(\.colorScheme) var colorScheme
    
    var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    private var actionItems: [ActionMenuItem] {
        let actions = viewModel.commandKTargetWindow == nil
            ? viewModel.filterCommandKActions(fallbackActions, query: viewModel.submenuSearchQuery)
            : viewModel.commandKActions
        return actions.enumerated().map { index, action in
            ActionMenuItem(index: index, action: action)
        }
    }

    private func showsDivider(before item: ActionMenuItem) -> Bool {
        guard item.index > 0,
              case .window = item.action else {
            return false
        }

        let previousAction = actionItems[item.index - 1].action
        if case .window = previousAction {
            return false
        }
        return true
    }
    
    var body: some View {
        LauncherSubmenuPanel {
            VStack(spacing: 0) {
                LauncherSubmenuHeader {
                    LauncherSubmenuWindowHeader(window: window)
                }

                LauncherSubmenuSeparator()

                if actionItems.isEmpty {
                    Text(String(localized: "No actions found"))
                        .font(LauncherTypography.submenuRow)
                        .foregroundStyle(colors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, LauncherLayout.submenuRowHorizontalPadding)
                        .frame(height: LauncherLayout.submenuRowHeight)
                } else {
                    LazyVStack(spacing: LauncherLayout.submenuRowSpacing) {
                        ForEach(actionItems) { item in
                            if showsDivider(before: item) {
                                LauncherSubmenuSeparator()
                            }
                            CommandKActionRowView(
                                action: item.action,
                                isSelected: viewModel.commandKSelectedIndex == item.index,
                                idx: item.index,
                                shortcutNumber: viewModel.shouldShowCommandNumbersInSubmenu && item.index < 9
                                    ? item.index + 1
                                    : nil,
                                colors: colors,
                                viewModel: viewModel
                            )
                        }
                    }
                }

                LauncherSubmenuSeparator()
                LauncherSubmenuSearchField(
                    viewModel: viewModel,
                    kind: .actions,
                    placeholder: String(localized: "Search for actions...")
                )
            }
        }
    }
}

struct LauncherSpaceMenuView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var spaceManager: SpaceManager
    let fallbackSpaces: [SpaceGroup]
    let fallbackStagingWindow: WindowEntry?
    let fallbackTitle: String
    let fallbackSourceSpaceID: String?
    let fallbackIsTargetSpaceSelection: Bool
    @Environment(\.colorScheme) var colorScheme

    var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    private var spaces: [SpaceGroup] {
        viewModel.isSpaceMenuOpen
            ? viewModel.spaceMenuSpaces
            : viewModel.filterSpaceGroups(fallbackSpaces, query: viewModel.submenuSearchQuery)
    }

    private var showsDisplayName: Bool {
        viewModel.shouldShowDisplayNameForSpaces
    }

    private var title: String {
        viewModel.activeCommand?.title ?? fallbackTitle
    }

    private var stagingWindow: WindowEntry? {
        viewModel.stagingWindow ?? fallbackStagingWindow
    }

    private var sourceSpaceID: String? {
        stagingWindow?.space.id ?? fallbackSourceSpaceID
    }

    private func isSourceSpace(_ space: SpaceGroup) -> Bool {
        viewModel.showSourceSpaceInMoveWindowToSubmenu && sourceSpaceID == space.id
    }

    private var isTargetSpaceSelection: Bool {
        fallbackIsTargetSpaceSelection || stagingWindow != nil
    }

    private var showsCreateSpaceRow: Bool {
        isTargetSpaceSelection && stagingWindow != nil
    }

    var body: some View {
        LauncherSubmenuPanel {
            VStack(alignment: .leading, spacing: 0) {
                LauncherSubmenuHeader {
                    if let stagingWindow {
                        LauncherSubmenuWindowHeader(window: stagingWindow)
                    } else {
                        LauncherSubmenuTitleHeader(title: title, color: colors.textSecondary)
                    }
                }

                LauncherSubmenuSeparator()

                if spaces.isEmpty && !showsCreateSpaceRow {
                    Text(String(localized: "No spaces found"))
                        .font(LauncherTypography.submenuRow)
                        .foregroundStyle(colors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, LauncherLayout.submenuRowHorizontalPadding)
                        .frame(height: LauncherLayout.submenuRowHeight)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: LauncherLayout.submenuRowSpacing) {
                                if spaces.isEmpty {
                                    Text(String(localized: "No spaces found"))
                                        .font(LauncherTypography.submenuRow)
                                        .foregroundStyle(colors.textSecondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, LauncherLayout.submenuRowHorizontalPadding)
                                        .frame(height: LauncherLayout.submenuRowHeight)
                                } else {
                                    ForEach(viewModel.spaceDisplaySections(for: spaces)) { section in
                                        if showsDisplayName {
                                            LauncherSubmenuSectionHeader(title: section.displayName, colors: colors)
                                        }

                                        ForEach(section.rows) { row in
                                            let space = row.space
                                            let index = row.index
                                            let showsSpaceNumberBadge = viewModel.showSourceSpaceInMoveWindowToSubmenu &&
                                                (isTargetSpaceSelection || viewModel.activeCommand?.type == .moveWindow) &&
                                                viewModel.shouldShowCommandNumbersInSubmenu
                                            LauncherSpaceMenuRow(
                                                space: space,
                                                isLocked: spaceManager.lockedSpaceIDs.contains(space.id),
                                                isSelected: viewModel.spaceMenuSelectedIndex == index,
                                                isSourceSpace: isSourceSpace(space),
                                                isCurrent: SpaceHelper.getCurrentSpaceID(for: space.displayID) == space.id,
                                                shortcutNumber: index + 1,
                                                showShortcut: viewModel.shouldShowCommandNumbersInSubmenu && index < 9,
                                                spaceNumberBadge: showsSpaceNumberBadge ? space.num : nil,
                                                showDisplayName: false,
                                                colors: colors,
                                                ignoresHover: viewModel.isKeyboardSelection,
                                                action: {
                                                    guard !viewModel.isLauncherBusy,
                                                          !viewModel.isNonActionableMoveSourceSpace(space) else { return }
                                                    viewModel.isKeyboardSelection = true
                                                    viewModel.spaceMenuSelectedIndex = index
                                                    viewModel.executeSpaceMenuSelection()
                                                    viewModel.finishPointerAction()
                                                }
                                            )
                                            .id(space.id)
                                        }
                                    }
                                }

                                if showsCreateSpaceRow {
                                    let index = spaces.count
                                    LauncherSubmenuRow(
                                        isSelected: viewModel.spaceMenuSelectedIndex == index,
                                        commandNumber: viewModel.shouldShowCommandNumbersInSubmenu && index < 9
                                            ? index + 1
                                            : nil,
                                        ignoresHover: viewModel.isKeyboardSelection,
                                        action: {
                                            guard !viewModel.isLauncherBusy else { return }
                                            viewModel.isKeyboardSelection = true
                                            viewModel.spaceMenuSelectedIndex = index
                                            viewModel.executeSpaceMenuSelection()
                                            viewModel.finishPointerAction()
                                        }
                                    ) {
                                        HStack(spacing: LauncherLayout.submenuRowContentSpacing) {
                                            Image(systemName: "plus.rectangle")
                                                .font(.system(size: LauncherLayout.submenuActionIconSymbolSize, weight: .regular))
                                                .foregroundStyle(colors.textPrimary)
                                                .frame(width: LauncherLayout.submenuIconSlot)

                                            Text(String(localized: "Menu.CreateSpace"))
                                                .font(LauncherTypography.submenuRow)
                                                .foregroundStyle(colors.textPrimary)
                                                .lineLimit(1)

                                            Spacer(minLength: 0)

                                            KeycapView(
                                                text: "⌘N",
                                                isSelected: viewModel.spaceMenuSelectedIndex == index
                                            )
                                            .padding(
                                                .trailing,
                                                viewModel.shouldShowCommandNumbersInSubmenu && index < 9
                                                    ? LauncherLayout.commandNumberIndicatorWidth
                                                        + LauncherLayout.commandNumberIndicatorTrailingGap
                                                    : 0
                                            )
                                        }
                                    }
                                    .id("create-space-row")
                                }
                            }
                        }
                        .frame(height: spaceMenuHeight)
                        .scrollIndicators(.hidden)
                        .onAppear {
                            scrollToSelectedSpace(in: proxy)
                        }
                        .onChange(of: viewModel.spaceMenuSelectedIndex) { index in
                            withAnimation(.easeInOut(duration: 0.12)) {
                                scrollToSelectedSpace(in: proxy)
                            }
                        }
                        .onChange(of: spaces.count) { count in
                            guard viewModel.spaceMenuSelectedIndex >= count else { return }
                            viewModel.spaceMenuSelectedIndex = max(count - 1, 0)
                        }
                    }
                }

                LauncherSubmenuSeparator()
                LauncherSubmenuSearchField(
                    viewModel: viewModel,
                    kind: .spaces,
                    placeholder: isTargetSpaceSelection
                        ? String(localized: "Search target space...")
                        : String(localized: "Search spaces...")
                )
            }
        }
        .onChange(of: viewModel.submenuSearchQuery) { _ in
            viewModel.spaceMenuSelectedIndex = 0
        }
    }

    private func scrollToSelectedSpace(in proxy: ScrollViewProxy) {
        if showsCreateSpaceRow,
           viewModel.spaceMenuSelectedIndex == spaces.count {
            proxy.scrollTo("create-space-row", anchor: .center)
        } else if spaces.indices.contains(viewModel.spaceMenuSelectedIndex) {
            proxy.scrollTo(spaces[viewModel.spaceMenuSelectedIndex].id, anchor: .center)
        }
    }

    private var spaceMenuHeight: CGFloat {
        let includesEmptyMessage = spaces.isEmpty
        let rowCount = CGFloat(
            spaces.count + (showsCreateSpaceRow ? 1 : 0) + (includesEmptyMessage ? 1 : 0)
        )
        let headerCount = showsDisplayName
            ? CGFloat(viewModel.spaceDisplaySections(for: spaces).count)
            : 0
        let itemCount = rowCount + headerCount
        let contentHeight = rowCount * LauncherLayout.submenuRowHeight
            + headerCount * LauncherLayout.submenuSectionHeaderHeight
            + max(itemCount - 1, 0) * LauncherLayout.submenuRowSpacing
        return min(max(contentHeight, LauncherLayout.submenuRowHeight), 300)
    }
}

private struct LauncherSpaceMenuRow: View {
    let space: SpaceGroup
    let isLocked: Bool
    let isSelected: Bool
    let isSourceSpace: Bool
    let isCurrent: Bool
    let shortcutNumber: Int
    let showShortcut: Bool
    let spaceNumberBadge: Int?
    let showDisplayName: Bool
    let colors: ThemeColors
    let ignoresHover: Bool
    let action: () -> Void

    private var numberBadge: Int? {
        spaceNumberBadge ?? (showShortcut ? shortcutNumber : nil)
    }

    private var numberBadgeWidth: CGFloat {
        guard let numberBadge else { return 0 }
        return LauncherLayout.commandNumberIndicatorWidth(for: numberBadge)
    }

    private var showsSeparateCommandShortcut: Bool {
        guard let spaceNumberBadge, showShortcut else { return false }
        return spaceNumberBadge != shortcutNumber
    }

    private var metadata: String {
        if space.isFullscreen {
            return showDisplayName
                ? String(format: String(localized: "%@ · Fullscreen"), space.displayName)
                : String(localized: "Fullscreen")
        }

        return showDisplayName
            ? String(format: String(localized: "%@ · Space %lld"), space.displayName, space.num)
            : String(format: String(localized: "Space %lld"), space.num)
    }

    var body: some View {
        LauncherSubmenuRow(
            isSelected: isSelected,
            commandNumber: numberBadge,
            commandNumberRepresentsSpace: spaceNumberBadge != nil,
            ignoresHover: ignoresHover,
            contentOpacity: isSourceSpace ? 0.55 : 1,
            action: action
        ) {
            HStack(spacing: LauncherLayout.submenuRowContentSpacing) {
                if isCurrent {
                    Circle()
                        .stroke(Color.blue, lineWidth: 2)
                        .frame(
                            width: LauncherLayout.submenuActionIconSymbolSize,
                            height: LauncherLayout.submenuActionIconSymbolSize
                        )
                } else {
                    LauncherIconSlot(
                        systemName: "rectangle.dock",
                        tint: colors.textPrimary,
                        symbolSize: LauncherLayout.submenuActionIconSymbolSize,
                        slot: LauncherLayout.submenuActionIconSlot
                    )
                }

                LauncherSpaceName(
                    name: space.name,
                    isLocked: isLocked && !space.isFullscreen
                )
                .font(LauncherTypography.submenuRow)
                .foregroundStyle(colors.textPrimary)
                .layoutPriority(1)

                Spacer(minLength: LauncherLayout.submenuRowContentSpacing)

                LauncherTrailingLabel(
                    metadata,
                    color: colors.textSecondary
                )
                .padding(
                    .trailing,
                    numberBadge == nil
                        ? 0
                        : showsSeparateCommandShortcut
                            ? LauncherLayout.submenuRowContentSpacing
                            : numberBadgeWidth + LauncherLayout.commandNumberIndicatorTrailingGap
                )

                if showsSeparateCommandShortcut {
                    KeycapView(text: "⌘\(shortcutNumber)", isSelected: isSelected)
                        .padding(
                            .trailing,
                            numberBadgeWidth + LauncherLayout.commandNumberIndicatorTrailingGap
                        )
                }
            }
        }
    }
}

private struct ActionMenuItem: Identifiable {
    let index: Int
    let action: LauncherCommandKAction

    var id: String {
        "\(index)-\(action.description)"
    }
}

struct CommandKActionRowView: View {
    let action: LauncherCommandKAction
    let isSelected: Bool
    let idx: Int
    let shortcutNumber: Int?
    let colors: ThemeColors
    @ObservedObject var viewModel: LauncherViewModel
    
    var body: some View {
        LauncherSubmenuRow(
            isSelected: isSelected,
            commandNumber: shortcutNumber,
            ignoresHover: viewModel.isKeyboardSelection,
            action: {
                guard !viewModel.isLauncherBusy else { return }
                viewModel.commandKSelectedIndex = idx
                viewModel.executeCommandKAction()
                viewModel.finishPointerAction()
            }
        ) {
            HStack(spacing: LauncherLayout.submenuRowContentSpacing) {
                LauncherIconSlot(
                    systemName: getIconName(for: action),
                    tint: colors.textPrimary,
                    symbolSize: LauncherLayout.submenuActionIconSymbolSize,
                    slot: LauncherLayout.submenuActionIconSlot
                )

                Text(viewModel.commandKActionLabel(action))
                    .font(LauncherTypography.submenuRow)
                    .foregroundStyle(colors.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if !action.shortcutText.isEmpty {
                    KeycapView(text: action.shortcutText, isSelected: isSelected)
                        .padding(
                            .trailing,
                            shortcutNumber == nil
                                ? 0
                                : LauncherLayout.commandNumberIndicatorWidth
                                    + LauncherLayout.commandNumberIndicatorTrailingGap
                        )
                }
            }
        }
    }
    
    private func getIconName(for action: LauncherCommandKAction) -> String {
        switch action {
        case .moveWindow: return "arrow.right"
        case .moveWindowTo: return "arrow.right.square"
        case .confirmCloseSpace: return "xmark"
        case .cancelCloseSpace: return "arrow.uturn.backward"
        case .window(let action):
            switch action {
            case .close: return "xmark"
            case .minimize: return "minus"
            case .hide: return "eye.slash"
            case .unminimize: return "arrow.up.forward.square"
            case .unhide: return "eye"
            case .enterFullScreen: return "arrow.up.left.and.arrow.down.right"
            case .exitFullScreen: return "arrow.down.right.and.arrow.up.left"
            case .quit: return "power"
            case .restoreTo: return "arrow.forward.square"
            case .move: return "arrow.right.square"
            }
        case .space(let action):
            switch action {
            case .movePreviouslyActiveWindow:
                return "arrow.right"
            case .toggleLock:
                return "lock"
            case .restoreMovedWindows:
                return "arrow.uturn.backward"
            case .rename:
                return "pencil"
            case .close:
                return "xmark.rectangle"
            case .createSpace:
                return "plus.rectangle"
            case .moveLeft:
                return "arrow.left"
            case .moveRight:
                return "arrow.right"
            case .moveUp:
                return "arrow.up"
            case .moveDown:
                return "arrow.down"
            }
        }
    }
    
}
