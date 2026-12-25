import Foundation
import AppKit
import SwiftUI

class LauncherNSPanel: NSPanel {
    weak var focusedTextField: FocusTextField?
    weak var launcherTextField: FocusTextField?
    weak var submenuTextField: FocusTextField?
    weak var spaceBarTextField: FocusTextField?

    override var canBecomeKey: Bool {
        return true
    }
    
    override var canBecomeMain: Bool {
        return true
    }

}

private final class LauncherPanelContentView: NSView {
    private let materialView = NSVisualEffectView()
    private let tintView = NSView()

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.cornerRadius = 26
        layer?.masksToBounds = true

        materialView.appearance = nil
        materialView.material = .hudWindow
        materialView.blendingMode = .behindWindow
        materialView.state = .active
        materialView.autoresizingMask = [.width, .height]
        addSubview(materialView)

        tintView.wantsLayer = true
        tintView.autoresizingMask = [.width, .height]
        addSubview(tintView, positioned: .above, relativeTo: materialView)
        updateTintColor()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        materialView.frame = bounds
        tintView.frame = bounds
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateTintColor()
    }

    private func updateTintColor() {
        let appearance = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        let tint = appearance == .darkAqua
            ? NSColor.black.withAlphaComponent(0.64)
            : NSColor.white.withAlphaComponent(0.78)
        tintView.layer?.backgroundColor = tint.cgColor
    }
}

class LauncherWindowController: NSWindowController, NSWindowDelegate {
    static let shared = LauncherWindowController()

    private static let submenuNavigationKeyCodes: Set<UInt16> = [
        36,  // Return
        48,  // Tab
        53,  // Escape
        76,  // Keypad Enter
        123, // Left arrow
        124, // Right arrow
        125, // Down arrow
        126, // Up arrow
    ]

    private static let launcherNumberByKeyCode: [UInt16: Int] = [
        18: 1, 19: 2, 20: 3, 21: 4, 23: 5,
        22: 6, 26: 7, 28: 8, 25: 9,
    ]
    private static let launcherRowNumberKeyCodes: Set<UInt16> = Set(launcherNumberByKeyCode.keys)
    
    let viewModel = LauncherViewModel()
    
    private var flagsChangedMonitor: Any?
    private var keyDownMonitor: Any?
    private var isHiding = false
    private var contentViewsInstalled = false
    private var displayPreviewHostingView: NSHostingView<LauncherDisplayOrderPreviewView>?
    private var displayPreviewResizeTimer: Timer?
    private var appliedDisplayPreviewExtensionHeight: CGFloat = 0
    private var launcherTopEdge: CGFloat?

    private static let displayPreviewResizeDuration = LauncherAnimation.displayReorderDuration
    
    init() {
        let panel = LauncherNSPanel(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: LauncherLayout.launcherWidth,
                height: LauncherLayout.launcherHeight
            ),
            styleMask: [.borderless, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.acceptsMouseMovedEvents = true
        // The launcher follows the Space that is active when it is presented.
        // It must not remain attached to the Space where the panel was first
        // created, because activating it there can switch the user's Space.
        panel.collectionBehavior = [
            .moveToActiveSpace,
            .fullScreenAuxiliary,
            .ignoresCycle,
        ]
        
        super.init(window: panel)
        panel.delegate = self
        
        // Setup SwiftUI View
        self.viewModel.onClose = { [weak self] in
            self?.hide()
        }

        flagsChangedMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self = self else { return event }
            let hasCommand = event.modifierFlags.contains(.command)

            self.viewModel.updateCommandModifier(isPressed: hasCommand)
            return event
        }

        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  let panel = self.window as? LauncherNSPanel,
                  panel.isKeyWindow
            else {
                return event
            }

            if self.handleCloseSpaceConfirmationKey(event) {
                return nil
            }

            if self.handleLauncherShortcut(event) {
                return nil
            }

            if self.viewModel.handleCommandKActionShortcut(event) {
                return nil
            }

            let focusedTextField = panel.focusedTextField
            let focusedFieldIsActive = focusedTextField?.window === panel &&
                (panel.firstResponder === focusedTextField || panel.firstResponder === focusedTextField?.currentEditor())
            let submenuFieldIsFocused = focusedFieldIsActive && focusedTextField?.isSubmenuField == true

            if self.viewModel.isSubmenuOpen,
               !submenuFieldIsFocused,
               event.keyCode == 48 {
                self.viewModel.requestSubmenuFieldFocus()
                return nil
            }

            if !focusedFieldIsActive, event.keyCode == 48 {
                if self.viewModel.isSubmenuOpen {
                    self.viewModel.requestSubmenuFieldFocus()
                } else if self.viewModel.activeCommand == nil {
                    self.viewModel.handleTabKey()
                }
                return nil
            }

            if self.viewModel.isSubmenuOpen,
               !submenuFieldIsFocused,
               !Self.submenuNavigationKeyCodes.contains(event.keyCode) {
                return nil
            }

            guard let focusedTextField,
                  focusedFieldIsActive
            else {
                if let preferredTextField = self.preferredTextField(for: panel) {
                    if preferredTextField.makeFirstResponderAndHandleKeyEvent(event, in: panel) {
                        return nil
                    }
                }
                self.viewModel.requestCurrentFieldFocus()
                return event
            }

            return focusedTextField.handleKeyEquivalent(event) ? nil : event
        }
    }

    private func installContentViewsIfNeeded() -> Bool {
        guard !contentViewsInstalled else { return true }
        guard let panel = window as? LauncherNSPanel,
              let appDelegate = AppDelegate.shared,
              let spaceManager = appDelegate.spaceManager else {
            return false
        }

        let contentView = LauncherPanelContentView(frame: NSRect(
            x: 0,
            y: 0,
            width: LauncherLayout.launcherWidth,
            height: LauncherLayout.launcherHeight
        ))
        contentView.autoresizingMask = [.width, .height]

        let launcherView = LauncherView(viewModel: self.viewModel)
        let hostingView = NSHostingView(rootView: launcherView)
        hostingView.frame = NSRect(
            x: 0,
            y: 0,
            width: LauncherLayout.launcherWidth,
            height: LauncherLayout.launcherHeight
        )
        // Keep the original launcher at a fixed origin and size while the
        // panel grows below it to reveal the display preview.
        hostingView.autoresizingMask = []
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.sizingOptions = []

        let previewView = LauncherDisplayOrderPreviewView(
            viewModel: self.viewModel,
            spaceManager: spaceManager
        )
        let previewHostingView = NSHostingView(rootView: previewView)
        previewHostingView.frame = NSRect(
            x: 0,
            y: 0,
            width: LauncherLayout.launcherWidth,
            height: LauncherLayout.launcherHeight
        )
        previewHostingView.autoresizingMask = []
        previewHostingView.wantsLayer = true
        previewHostingView.layer?.backgroundColor = NSColor.clear.cgColor
        previewHostingView.layer?.masksToBounds = true
        previewHostingView.sizingOptions = []

        // Keep both preview bands in one SwiftUI tree so matched display rows
        // retain their identity while crossing the fixed space bar.
        contentView.addSubview(previewHostingView, positioned: .above, relativeTo: nil)
        contentView.addSubview(hostingView, positioned: .above, relativeTo: previewHostingView)
        panel.contentView = contentView
        displayPreviewHostingView = previewHostingView
        contentViewsInstalled = true
        return true
    }

    private func handleCloseSpaceConfirmationKey(_ event: NSEvent) -> Bool {
        guard viewModel.closeSpaceConfirmationTarget != nil else { return false }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers.subtracting([.numericPad, .function, .capsLock]).isEmpty else { return false }

        switch event.keyCode {
        case 126:
            viewModel.selectPreviousCommandKAction()
        case 125:
            viewModel.selectNextCommandKAction()
        case 36, 76:
            viewModel.executeCommandKAction()
        case 53:
            guard !viewModel.isClosingSpace else { return true }
            viewModel.cancelCloseSpaceConfirmation()
        default:
            return false
        }
        return true
    }

    private func preferredTextField(for panel: LauncherNSPanel) -> FocusTextField? {
        let textField: FocusTextField?
        if viewModel.isSubmenuOpen {
            textField = panel.submenuTextField
        } else if viewModel.isBottomBarFocused {
            textField = panel.spaceBarTextField
        } else {
            textField = panel.launcherTextField
        }

        guard let textField, textField.window === panel else { return nil }
        return textField
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        displayPreviewResizeTimer?.invalidate()
        if let monitor = flagsChangedMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = keyDownMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }
    
    func show() {
        guard let panel = window as? LauncherNSPanel,
              installContentViewsIfNeeded() else {
            return
        }
        restoreBaseLauncherFrame()
        let traceID = SpaceHelper.debugTraceID()
        SpaceHelper.debugTrace(
            traceID,
            "launcher show begin visible=\(panel.isVisible), key=\(panel.isKeyWindow), windowSpaces=\(SpaceHelper.getWindowCurrentSpaces(windowID: panel.windowNumber).sorted()), live=\(SpaceHelper.debugFormatSpaceMap(SpaceHelper.getCurrentSpaceIDsByDisplay())), collectionBehavior=\(panel.collectionBehavior.rawValue)"
        )
        
        // Capture previously active window before we activate the launcher and take focus
        viewModel.previouslyActiveWindow = SpaceHelper.getActiveWindowInfo()
        
        // Center on screen with cursor
        centerOnActiveScreen()
        // Reset state
        viewModel.resetForPresentation()
        viewModel.prepareDisplayContextForPresentation(cursorDisplayID: SpaceHelper.getCursorDisplayID())
        if viewModel.showWindowsWhenLauncherOpens,
           let windowsCommand = viewModel.allCommands.first(where: { $0.type == .listWindows }) {
            viewModel.activeCommand = windowsCommand
        }
        
        // A nonactivating panel can become key for text input without making
        // DesktopRenamer the active application. Activating the app here can
        // make WindowServer select the Space where this panel was last shown.
        panel.makeKeyAndOrderFront(nil)
        SpaceHelper.debugTrace(
            traceID,
            "launcher show end visible=\(panel.isVisible), key=\(panel.isKeyWindow), windowSpaces=\(SpaceHelper.getWindowCurrentSpaces(windowID: panel.windowNumber).sorted()), live=\(SpaceHelper.debugFormatSpaceMap(SpaceHelper.getCurrentSpaceIDsByDisplay()))"
        )
        
        // Post a notification to force focus
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self,
                  self.window?.isVisible == true,
                  !self.viewModel.isBottomBarFocused,
                  !self.viewModel.isSubmenuOpen else { return }
            self.viewModel.requestLauncherFieldFocus()
        }
    }
    
    func hide() {
        guard !isHiding else { return }
        isHiding = true
        defer { isHiding = false }

        let traceID = SpaceHelper.debugTraceID()
        let panel = window
        SpaceHelper.debugTrace(
            traceID,
            "launcher hide begin visible=\(panel?.isVisible ?? false), key=\(panel?.isKeyWindow ?? false), windowSpaces=\(panel.map { SpaceHelper.getWindowCurrentSpaces(windowID: $0.windowNumber).sorted() } ?? []), live=\(SpaceHelper.debugFormatSpaceMap(SpaceHelper.getCurrentSpaceIDsByDisplay()))"
        )
        viewModel.dismissDisplayOrderPreview()
        window?.orderOut(nil)
        viewModel.resetForPresentation()
        viewModel.updateCommandModifier(isPressed: false)
        restoreBaseLauncherFrame()
        viewModel.previouslyActiveWindow = nil
        SpaceHelper.debugTrace(
            traceID,
            "launcher hide end visible=\(panel?.isVisible ?? false), key=\(panel?.isKeyWindow ?? false), windowSpaces=\(panel.map { SpaceHelper.getWindowCurrentSpaces(windowID: $0.windowNumber).sorted() } ?? []), live=\(SpaceHelper.debugFormatSpaceMap(SpaceHelper.getCurrentSpaceIDsByDisplay()))"
        )
    }

    private func handleLauncherShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }

        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let characters = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let isCommandKShortcut = event.keyCode == 40 || characters == "k"
        let isSpaceBarFocused = viewModel.isBottomBarFocused || isSpaceBarTextFieldFirstResponder

        if isSpaceBarFocused,
           !viewModel.isSubmenuOpen,
           viewModel.canReorderLauncherDisplayGroups,
           modifiers.contains(.command),
           modifiers.contains(.shift),
           modifiers.subtracting([.command, .shift, .numericPad, .function]).isEmpty,
           (event.keyCode == 126 || event.keyCode == 125) {
            viewModel.moveFocusedDisplayGroupInCustomOrder(by: event.keyCode == 126 ? -1 : 1)
            return true
        }

        if event.keyCode == 43,
           modifiers.contains(.command),
           !modifiers.contains(.option),
           !modifiers.contains(.control) {
            hide()
            AppDelegate.shared.statusBarController?.openSettingsWindow(
                tab: modifiers.contains(.shift) ? .launcher : .general
            )
            return true
        }

        let isCommandOnlyShortcut = modifiers.contains(.command) &&
            modifiers.subtracting([.command, .numericPad, .function]).isEmpty

        if isSpaceBarFocused,
           !viewModel.isSubmenuOpen,
           modifiers.contains(.command),
           modifiers.subtracting([.command, .option, .numericPad, .function]).isEmpty,
           let number = Self.launcherShortcutNumber(for: event) {
            viewModel.executeSpaceBarNumberShortcut(
                number,
                movesWindow: modifiers.contains(.option)
            )
            return true
        }

        if isSpaceBarFocused, isCommandOnlyShortcut, isCommandKShortcut {
            if viewModel.isCommandKPanelOpen {
                viewModel.commandKTargetWindow = nil
                viewModel.commandKTargetSpace = nil
                return true
            }

            guard !viewModel.isSubmenuOpen else { return true }
            viewModel.showSelectedSpaceBarActions()
            return true
        }

        if isSpaceBarFocused, isCommandOnlyShortcut, characters == "r" {
            if viewModel.commandKTargetSpace != nil {
                return false
            }

            guard !viewModel.isSubmenuOpen else { return true }
            viewModel.renameSelectedSpaceBarSpace()
            return true
        }

        // The space bar owns its own keyboard interactions. Consume launcher
        // action shortcuts here before they can reach launcher action handlers.
        if isSpaceBarFocused, shouldIgnoreLauncherShortcutWhileSpaceBarFocused(event) {
            return true
        }

        if isCommandKShortcut,
           modifiers.contains(.command),
           modifiers.contains(.shift),
           modifiers.subtracting([.command, .shift, .numericPad, .function]).isEmpty,
           (viewModel.activeCommand == nil || viewModel.activeCommand?.type == .listWindows ||
            viewModel.isLauncherOptionsMenuOpen),
           viewModel.stagingWindow == nil {
            viewModel.toggleLauncherOptionsMenu()
            return true
        }

        let isSpaceRearrangementShortcut = viewModel.activeCommand?.type == .switchToDesktop &&
            !viewModel.isSubmenuOpen &&
            !modifiers.contains(.option) && !modifiers.contains(.control) &&
            modifiers.contains(.command) && modifiers.contains(.shift) &&
            (event.keyCode == 126 || event.keyCode == 125)

        if isSpaceRearrangementShortcut {
            viewModel.rearrangeSelectedDesktop(direction: event.keyCode == 126 ? .up : .down)
            return true
        }

        guard !viewModel.isLauncherBusy else { return true }

        guard modifiers.contains(.command),
              modifiers.subtracting([.command, .numericPad, .function]).isEmpty else {
            return false
        }

        if isCommandKShortcut {
            if viewModel.isLauncherOptionsMenuOpen {
                guard (viewModel.activeCommand?.type == .batchMoveWindows ||
                       viewModel.activeCommand?.type == .listWindows ||
                       viewModel.activeCommand?.type == .switchToDesktop),
                      viewModel.stagingWindow == nil else {
                    return true
                }

                viewModel.isLauncherOptionsMenuOpen = false
                viewModel.showCommandKPanel()
                return true
            }

            if viewModel.isCommandKPanelOpen {
                viewModel.commandKTargetWindow = nil
                viewModel.commandKTargetSpace = nil
                return true
            }

            guard (viewModel.activeCommand?.type == .batchMoveWindows ||
                   viewModel.activeCommand?.type == .listWindows ||
                   viewModel.activeCommand?.type == .switchToDesktop),
                  viewModel.stagingWindow == nil,
                  !viewModel.isSubmenuOpen else {
                return false
            }
            viewModel.showCommandKPanel()
            return true
        }

        guard let number = Self.launcherShortcutNumber(for: event),
              (1...9).contains(number) else {
            return false
        }

        if viewModel.isCommandKPanelOpen {
            let index = number - 1
            guard viewModel.commandKActions.indices.contains(index) else { return true }
            viewModel.commandKSelectedIndex = index
            viewModel.executeCommandKAction()
        } else if viewModel.isLauncherOptionsMenuOpen {
            let index = number - 1
            guard viewModel.filteredLauncherOptions.indices.contains(index) else { return true }
            viewModel.commandKSelectedIndex = index
            viewModel.executeLauncherOptionsSelection(at: index)
        } else if viewModel.isSpaceMenuOpen {
            let index = number - 1
            guard index < viewModel.spaceMenuSelectableCount else { return true }
            viewModel.spaceMenuSelectedIndex = index
            viewModel.executeSpaceMenuSelection()
        } else {
            viewModel.executeNthRowAction(number - 1)
        }
        return true
    }

    private static func launcherShortcutNumber(for event: NSEvent) -> Int? {
        if let number = launcherNumberByKeyCode[event.keyCode] {
            return number
        }

        guard let characters = event.charactersIgnoringModifiers,
              characters.count == 1,
              let number = Int(characters),
              (1...9).contains(number) else {
            return nil
        }
        return number
    }

    private var isSpaceBarTextFieldFirstResponder: Bool {
        guard let panel = window as? LauncherNSPanel,
              let textField = panel.spaceBarTextField,
              textField.window === panel else {
            return false
        }

        return panel.firstResponder === textField ||
            panel.firstResponder === textField.currentEditor()
    }

    private func shouldIgnoreLauncherShortcutWhileSpaceBarFocused(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let characters = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let hasCommand = modifiers.contains(.command)
        let hasShift = modifiers.contains(.shift)
        let hasOption = modifiers.contains(.option)
        let hasControl = modifiers.contains(.control)

        if hasCommand && !hasOption && !hasControl {
            let isCommandNumber = Self.launcherRowNumberKeyCodes.contains(event.keyCode) ||
                (characters.count == 1 && Int(characters).map { (1...9).contains($0) } == true)
            let canTargetSpaceActions = viewModel.commandKTargetSpace != nil ||
                (viewModel.isBottomBarFocused && !viewModel.isSubmenuOpen)
            let spaceRearrangementKeyCodes = viewModel.isBottomBarFocused ? [123, 124] : [125, 126]
            let isSpaceActionShortcut = canTargetSpaceActions &&
                ((["l", "z", "r"].contains(characters) && !hasShift) ||
                 (hasShift && spaceRearrangementKeyCodes.contains(Int(event.keyCode))))
            let isWindowOrMenuAction = ["k", "t", "l", "r"].contains(characters) && !isSpaceActionShortcut
            let isSpaceRearrangement = hasShift && [123, 124, 125, 126].contains(Int(event.keyCode)) &&
                !isSpaceActionShortcut

            if isCommandNumber || isWindowOrMenuAction || isSpaceRearrangement {
                return true
            }
        }

        let hasOnlyControlAndShift = hasControl && hasShift && !hasCommand && !hasOption &&
            modifiers.subtracting([.control, .shift, .numericPad, .function]).isEmpty
        return hasOnlyControlAndShift && ["w", "m", "r", "f", "h", "q"].contains(characters)
    }
    
    func toggle() {
        if window?.isVisible == true {
            hide()
        } else {
            show()
        }
    }
    
    private func centerOnActiveScreen() {
        guard let panel = window else { return }
        
        // Find screen with cursor
        let cursorPoint = NSEvent.mouseLocation
        let screens = NSScreen.screens
        let mouseScreen = screens.first(where: { NSMouseInRect(cursorPoint, $0.frame, false) }) ?? NSScreen.main ?? screens.first
        
        guard let screen = mouseScreen else { return }
        
        let screenFrame = screen.visibleFrame
        let windowFrame = panel.frame
        
        let x = screenFrame.origin.x + (screenFrame.width - windowFrame.width) / 2
        // Spotlight placement: 65% up the screen height
        let proposedY = screenFrame.origin.y + (screenFrame.height - windowFrame.height) * 0.65
        let displayScale = max(screen.backingScaleFactor, 1)
        let y = (proposedY * displayScale).rounded() / displayScale
        
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        launcherTopEdge = panel.frame.maxY
    }

    func updateDisplayPreviewWindowHeight(_ height: CGFloat) {
        animateDisplayPreviewExtensionHeight(to: height)
    }

    private func restoreBaseLauncherFrame() {
        displayPreviewResizeTimer?.invalidate()
        displayPreviewResizeTimer = nil
        setDisplayPreviewExtensionHeightImmediately(0)
    }

    private func animateDisplayPreviewExtensionHeight(to height: CGFloat) {
        let targetHeight = max(0, height)
        displayPreviewResizeTimer?.invalidate()
        displayPreviewResizeTimer = nil

        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            setDisplayPreviewExtensionHeightImmediately(targetHeight)
            return
        }

        let startingHeight = appliedDisplayPreviewExtensionHeight
        guard abs(targetHeight - startingHeight) > 0.25 else { return }

        guard window?.isVisible == true, launcherTopEdge != nil else {
            setDisplayPreviewExtensionHeightImmediately(targetHeight)
            return
        }

        let startTime = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }

            let elapsed = ProcessInfo.processInfo.systemUptime - startTime
            let progress = min(max(elapsed / Self.displayPreviewResizeDuration, 0), 1)
            let remainingProgress = 1 - progress
            let easedProgress = 1 - (remainingProgress * remainingProgress * remainingProgress)
            let interpolatedHeight = startingHeight +
                CGFloat(easedProgress) * (targetHeight - startingHeight)

            self.setDisplayPreviewExtensionHeightImmediately(interpolatedHeight)

            if progress >= 1 {
                timer.invalidate()
                self.displayPreviewResizeTimer = nil
                self.setDisplayPreviewExtensionHeightImmediately(targetHeight)
            }
        }
        displayPreviewResizeTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func setDisplayPreviewExtensionHeightImmediately(_ height: CGFloat) {
        guard let panel = window else { return }
        let targetHeight = max(0, height)
        let displayScale = max(panel.backingScaleFactor, 1)
        let alignedExtensionHeight = (targetHeight * displayScale).rounded() / displayScale
        guard abs(alignedExtensionHeight - appliedDisplayPreviewExtensionHeight) > 0.25 / displayScale else {
            return
        }

        var frame = panel.frame
        frame.size.height = LauncherLayout.launcherHeight + alignedExtensionHeight
        frame.origin.y = (launcherTopEdge ?? panel.frame.maxY) - frame.size.height
        // Update the panel in small steps instead of using AppKit's whole-window
        // animation. This keeps the top edge fixed while the bottom extension
        // and its background grow or shrink together.
        panel.setFrame(frame, display: true, animate: false)
        displayPreviewHostingView?.frame = NSRect(
            x: 0,
            y: 0,
            width: frame.width,
            height: LauncherLayout.launcherHeight + alignedExtensionHeight
        )
        appliedDisplayPreviewExtensionHeight = alignedExtensionHeight
    }
    
    // NSWindowDelegate method: Auto-hide when focus is lost
    func windowDidResignKey(_ notification: Notification) {
        hide()
    }
}
