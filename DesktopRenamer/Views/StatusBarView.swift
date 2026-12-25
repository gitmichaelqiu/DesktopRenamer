import SwiftUI
import Combine
import AppKit

class StatusBarController: NSObject {
    @ObservedObject var spaceManager: SpaceManager
    static var statusItem: NSStatusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var popover: NSPopover
    var cancellables = Set<AnyCancellable>()
    var settingsWindowController: NSWindowController?
    var isCreatingSpace = false
    var isNamingSpace = false
    var menuDisplayID: String?
    private var isPresentingSpaceAPIAccessRequest = false
    
    var renameItem: NSMenuItem?
    var showActiveLabelsMenuItem: NSMenuItem?
    var showPreviewLabelsMenuItem: NSMenuItem?
    
    static let isStatusBarHiddenKey = "isStatusBarHidden"
    static var isStatusBarHidden: Bool {
        get { UserDefaults.standard.bool(forKey: isStatusBarHiddenKey) }
        set { UserDefaults.standard.set(newValue, forKey: isStatusBarHiddenKey) }
    }
    
    let labelManager: SpaceLabelManager
    let hotkeyManager: HotkeyManager
    let gestureManager: GestureManager
    
    // Initialization and configuration.
    init(spaceManager: SpaceManager, hotkeyManager: HotkeyManager, gestureManager: GestureManager) {
        self.spaceManager = spaceManager
        self.labelManager = SpaceLabelManager(spaceManager: spaceManager)
        self.hotkeyManager = hotkeyManager
        self.gestureManager = gestureManager
        
        popover = NSPopover()
        popover.behavior = .transient
        
        super.init()

        popover.delegate = self
        
        rebuildMenu()
        updateStatusBarTitle()
        StatusBarController.statusItem.isVisible = !StatusBarController.isStatusBarHidden
        
        setupObservers()
        observeSpaceAPIAccessRequests()
    }
    
    deinit {
        NSApp.setActivationPolicy(.accessory)
    }
    
    private func setupObservers() {
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let displayID = self.displayIDAtStatusMenuPointer()
                    ?? self.spaceManager.currentDisplayID
                self.updateStatusBarTitle(forDisplayID: displayID)
            }
            .store(in: &cancellables)

        spaceManager.$currentSpaceUUID
            .receive(on: DispatchQueue.main)
            .sink { [weak self] spaceId in
                self?.updateStatusBarTitle()
                self?.rebuildMenu()
                if let name = self?.spaceManager.getSpaceName(spaceId) {
                    self?.labelManager.updateLabel(for: spaceId, name: name)
                }
            }
            .store(in: &cancellables)

        // SpaceManager publishes the per-display map after it has reconciled
        // the WindowServer snapshot. Refresh from that settled state as well
        // as from the earlier active-space notification above; the global
        // currentSpaceUUID can remain unchanged when another display switches.
        spaceManager.$currentSpaceByDisplay
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusBarTitle(preferReconciledSpace: true)
            }
            .store(in: &cancellables)

        spaceManager.$currentDisplayID
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusBarTitle(preferReconciledSpace: true)
            }
            .store(in: &cancellables)
        
        spaceManager.$spaceNameDict
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusBarTitle()
                self?.rebuildMenu()
            }
            .store(in: &cancellables)
        
        labelManager.$showActiveLabels
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.rebuildMenu()
            }
            .store(in: &cancellables)

        labelManager.$showPreviewLabels
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.rebuildMenu()
            }
            .store(in: &cancellables)
            
        spaceManager.$movedWindowsOriginalSpaces
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.rebuildMenu()
            }
            .store(in: &cancellables)
            
        spaceManager.$lockedSpaceIDs
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusBarTitle()
                self?.rebuildMenu()
            }
            .store(in: &cancellables)

        labelManager.$showOnDesktop
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.rebuildMenu()
            }
            .store(in: &cancellables)
    }

    private func observeSpaceAPIAccessRequests() {
        guard let accessController = spaceManager.spaceAPI?.accessController else { return }
        accessController.accessRequestDidArrive = { [weak self] in
            Task { @MainActor [weak self] in
                self?.presentSpaceAPIAccessRequest()
            }
        }
        if accessController.pendingApprovalRequest != nil {
            presentSpaceAPIAccessRequest()
        }
    }

    @MainActor
    private func presentSpaceAPIAccessRequest() {
        guard !isPresentingSpaceAPIAccessRequest else { return }
        guard let accessController = spaceManager.spaceAPI?.accessController,
              let request = accessController.pendingApprovalRequest else { return }
        let requestingApplication = request.client
        isPresentingSpaceAPIAccessRequest = true
        defer { isPresentingSpaceAPIAccessRequest = false }

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = String(
            format: NSLocalizedString("%@ would like to use SpaceAPI.", comment: ""),
            requestingApplication.name
        )
        alert.informativeText = NSLocalizedString("Choose the access level to grant.", comment: "")
        alert.icon = spaceAPIAccessRequestIcon(for: requestingApplication.applicationPath)
        let showsReadWriteOption = request.requestedAccess != .read
        if showsReadWriteOption {
            alert.addButton(withTitle: NSLocalizedString("Read & Write", comment: ""))
        }
        alert.addButton(withTitle: NSLocalizedString("Read Only", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Don't Allow", comment: ""))
        alert.buttons.first?.keyEquivalent = "\r"
        alert.buttons.last?.keyEquivalent = "\u{1b}"
        alert.window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        let accessLevel: SpaceAPIClientAccessLevel?
        switch response {
        case .alertFirstButtonReturn:
            accessLevel = showsReadWriteOption ? .fullAccess : .readOnly
        case .alertSecondButtonReturn:
            accessLevel = showsReadWriteOption ? .readOnly : .noAccess
        case .alertThirdButtonReturn:
            accessLevel = .noAccess
        default:
            accessLevel = nil
        }
        accessController.resolvePendingApproval(with: accessLevel)
    }

    @MainActor
    func presentSensitiveActionRequest(
        action: SpaceAPISensitiveAction,
        client: SpaceAPIApprovedClient?,
        arguments: [String: String]
    ) -> SpaceAPISensitiveDecision {
        guard let client else { return .deny }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.icon = spaceAPIAccessRequestIcon(for: client.applicationPath)
        var targetDetailContainer: NSView?
        switch action {
        case .closeSpaces:
            let identifier = arguments["spaceID"] ?? ""
            let space = spaceManager.spaceNameDict.first { $0.id == identifier || $0.spaceAPIID == identifier }
            let name = space.map { spaceManager.getSpaceName($0.id) } ?? identifier
            alert.messageText = String(format: NSLocalizedString("%@ wants to close a Space.", comment: ""), client.name)
            alert.informativeText = String(format: NSLocalizedString("Space: %@", comment: ""), name)
        case .closeWindowsAndQuitApps:
            let pid = Int32(arguments["pid"] ?? "")
            let targetApp = pid.flatMap { NSRunningApplication(processIdentifier: $0) }
            let appName = targetApp?.localizedName ?? pid.map(String.init) ?? "?"
            if arguments["action"] == "quit" {
                alert.messageText = String(format: NSLocalizedString("%@ wants to quit an application.", comment: ""), client.name)
                alert.informativeText = appName
            } else {
                alert.messageText = String(format: NSLocalizedString("%@ wants to close a window.", comment: ""), client.name)
                let windowID = arguments["windowID"] ?? "?"
                var title: String?
                if let id = UInt32(windowID), let pid,
                   let windows = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
                   let window = windows.first,
                   (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid {
                    title = window[kCGWindowName as String] as? String
                }
                alert.informativeText = String(
                    format: NSLocalizedString("Window %@ in %@", comment: ""),
                    title.flatMap { $0.isEmpty ? nil : $0 } ?? windowID, appName
                )
            }
            if let icon = targetApp?.icon {
                let iconView = NSImageView(image: icon)
                iconView.imageScaling = .scaleProportionallyUpOrDown
                iconView.widthAnchor.constraint(equalToConstant: 28).isActive = true
                iconView.heightAnchor.constraint(equalToConstant: 28).isActive = true
                let label = NSTextField(labelWithString: alert.informativeText)
                label.lineBreakMode = .byTruncatingTail
                label.toolTip = alert.informativeText
                label.widthAnchor.constraint(lessThanOrEqualToConstant: 280).isActive = true
                let detail = NSStackView(views: [iconView, label])
                detail.orientation = .horizontal
                detail.alignment = .centerY
                detail.spacing = 8
                let container = NSView(frame: NSRect(origin: .zero, size: detail.fittingSize))
                detail.translatesAutoresizingMaskIntoConstraints = false
                container.addSubview(detail)
                NSLayoutConstraint.activate([
                    detail.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                    detail.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                    detail.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor),
                ])
                alert.accessoryView = container
                targetDetailContainer = container
                alert.informativeText = ""
            }
        }

        let allowButton = alert.addButton(withTitle: NSLocalizedString("Allow", comment: ""))
        let denyButton = alert.addButton(withTitle: NSLocalizedString("Deny", comment: ""))
        allowButton.keyEquivalent = ""
        denyButton.keyEquivalent = "\r"
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = String(
            format: NSLocalizedString("Remember this choice for %@", comment: ""), client.name
        )
        alert.suppressionButton?.state = .off
        alert.window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let targetDetailContainer {
            alert.layout()
            if let content = alert.window.contentView, let checkbox = alert.suppressionButton {
                let checkboxFrame = checkbox.convert(checkbox.bounds, to: content)
                let width = content.bounds.width - 2 * checkboxFrame.minX
                if width > 0 {
                    targetDetailContainer.setFrameSize(NSSize(width: width, height: targetDetailContainer.frame.height))
                    alert.layout()
                }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        let remember = alert.suppressionButton?.state == .on
        switch response {
        case .alertFirstButtonReturn: return remember ? .alwaysAllow : .allow
        case .alertSecondButtonReturn: return remember ? .alwaysDeny : .deny
        default: return .deny
        }
    }

    @MainActor
    func presentAppleScriptAccessRequest(
        for requestingApplication: SpaceAPIApprovedClient
    ) -> SpaceAPIClientAccessLevel? {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = String(
            format: NSLocalizedString("%@ would like to use AppleScript with DesktopRenamer.", comment: ""),
            requestingApplication.name
        )
        alert.informativeText = NSLocalizedString("Choose the access level to grant.", comment: "")
        alert.icon = spaceAPIAccessRequestIcon(for: requestingApplication.applicationPath)
        alert.addButton(withTitle: NSLocalizedString("Read Only", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Read & Write", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Don't Allow", comment: ""))
        alert.buttons.first?.keyEquivalent = "\r"
        alert.buttons.last?.keyEquivalent = "\u{1b}"
        alert.window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return .readOnly
        case .alertSecondButtonReturn:
            return .fullAccess
        case .alertThirdButtonReturn:
            return .noAccess
        default:
            return nil
        }
    }

    private func spaceAPIAccessRequestIcon(for applicationPath: String) -> NSImage {
        let canvasSize = NSSize(width: 64, height: 64)
        let clientIconSize: CGFloat = 56
        let icon = NSWorkspace.shared.icon(forFile: applicationPath)
        let image = NSImage(size: canvasSize)
        image.lockFocus()
        icon.draw(
            in: NSRect(x: 0, y: canvasSize.height - clientIconSize, width: clientIconSize, height: clientIconSize),
            from: .zero,
            operation: .sourceOver,
            fraction: 1
        )

        if let desktopRenamerIcon = NSApp.applicationIconImage {
            let badgeSize = clientIconSize / 2
            desktopRenamerIcon.draw(
                in: NSRect(
                    x: canvasSize.width - badgeSize - 4,
                    y: 7,
                    width: badgeSize,
                    height: badgeSize
                ),
                from: .zero,
                operation: .sourceOver,
                fraction: 1
            )
        }

        image.unlockFocus()
        return image
    }
}

extension StatusBarController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(createSpaceFromMenu) {
            return !isCreatingSpace && !isNamingSpace
        }

        if menuItem.action == #selector(openCloseSpacePopover) {
            let displayID = normalizedDisplayIDForMenu(menuDisplayID ?? spaceManager.currentDisplayID)
            return spaceManager.spaceAPI != nil && closableCurrentSpace(onMenuDisplayID: displayID) != nil
        }

        if menuItem.action == #selector(moveWindowToSpace(_:)) {
            // Fullscreen source and target spaces are intentionally left enabled.
            // SpaceManager performs the safe no-op for fullscreen targets and exits
            // fullscreen before moving from a fullscreen source.
            return true
        }

        if menuItem.action == #selector(restoreAllMovedWindows) ||
           menuItem.action == #selector(cleanQueues) {
            return spaceManager.movedWindowsOriginalSpaces.count > 0
        }

        return true
    }
}

extension StatusBarController: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        guard isNamingSpace else { return }
        isNamingSpace = false
    }
}

extension StatusBarController: NSWindowDelegate {
    func windowDidBecomeKey(_ notification: Notification) {
        guard notification.object as? NSWindow == settingsWindowController?.window else { return }
        labelManager.completeSettingsWindowActivation()
    }

    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow == settingsWindowController?.window {
            DispatchQueue.main.async { [weak self] in
                self?.labelManager.endSettingsWindowPresentation()
                self?.spaceManager.resumeDeferredScreenParameterRefreshIfNeeded()
            }
            settingsWindowController = nil
        }
    }
}
