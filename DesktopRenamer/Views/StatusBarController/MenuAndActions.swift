import SwiftUI
import Combine
import AppKit

extension StatusBarController {

    func createLockedSpaceImage(baseName: String, font: NSFont) -> NSImage {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let textSize = baseName.size(withAttributes: attributes)
        
        let lockSize = NSSize(width: 9, height: 9)
        let lockImage = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)
        
        let height: CGFloat = 22
        let textY = (height - textSize.height) / 2
        let textRect = NSRect(x: 0, y: textY, width: textSize.width, height: textSize.height)
        
        // Position the lock partially overlapping the text on the top right
        let lockX = textRect.maxX - 4
        let lockY = textRect.maxY - 7
        let lockRect = NSRect(x: lockX, y: lockY, width: lockSize.width, height: lockSize.height)
        
        let width = max(textSize.width, lockRect.maxX + 1)
        let imageSize = NSSize(width: width, height: height)
        
        let combinedImage = NSImage(size: imageSize, flipped: false) { rect in
            // Step 1: Draw the space name text
            baseName.draw(in: textRect, withAttributes: attributes)
            
            // Step 2: Erase a circular boundary around where the lock will be
            let erasePadding: CGFloat = 1.5
            let eraseRect = lockRect.insetBy(dx: -erasePadding, dy: -erasePadding)
            let erasePath = NSBezierPath(ovalIn: eraseRect)
            
            if let context = NSGraphicsContext.current {
                let originalOp = context.compositingOperation
                context.compositingOperation = .destinationOut
                NSColor.white.set()
                erasePath.fill()
                context.compositingOperation = originalOp
            }
            
            // Step 3: Draw the lock SF symbol on top
            if let lockImg = lockImage {
                lockImg.draw(in: lockRect, from: NSRect(origin: .zero, size: lockImg.size), operation: .sourceOver, fraction: 1.0)
            }
            
            return true
        }
        
        combinedImage.isTemplate = true
        return combinedImage
    }
    
    func updateStatusBarTitle(
        forDisplayID displayID: String? = nil,
        preferReconciledSpace: Bool = false
    ) {
        if let button = StatusBarController.statusItem.button {
            let titleDisplayID = normalizedDisplayIDForMenu(
                displayID
                    ?? displayIDAtStatusMenuPointer()
                    ?? menuDisplayID
                    ?? spaceManager.currentDisplayID
            )
            let reconciledSpaceID = spaceManager.currentSpaceByDisplay[titleDisplayID].flatMap { spaceID in
                spaceManager.spaceNameDict.contains(where: {
                    $0.id == spaceID && isSpace($0, onMenuDisplayID: titleDisplayID)
                }) ? spaceID : nil
            }
            let titleSpaceID = (preferReconciledSpace ? reconciledSpaceID : nil)
                ?? currentSpaceIDForMenuDisplay(titleDisplayID)
                ?? spaceManager.currentSpaceUUID
            let name = spaceManager.getSpaceName(titleSpaceID)
            let baseName = name.isEmpty ? " " : name
            
            if spaceManager.lockedSpaceIDs.contains(titleSpaceID) {
                let font = button.font ?? NSFont.menuBarFont(ofSize: 0)
                let lockedImage = createLockedSpaceImage(baseName: baseName, font: font)
                button.attributedTitle = NSAttributedString(string: "")
                button.title = ""
                button.image = lockedImage
            } else {
                button.image = nil
                button.attributedTitle = NSAttributedString(string: "")
                button.title = baseName
            }
        }
    }
    
    func lockedMenuTitle(_ base: String) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: 0)
        let attrStr = NSMutableAttributedString(string: base, attributes: [.font: font])
        let attach = NSTextAttachment()
        attach.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)
        let h = font.capHeight * 0.85
        attach.bounds = CGRect(x: 0, y: -font.descender * 0.5, width: h, height: h)
        attrStr.append(NSAttributedString(attachment: attach))
        return attrStr
    }

    func rebuildMenu() {
        rebuildMenu(forDisplayID: menuDisplayID ?? spaceManager.currentDisplayID)
    }

    func rebuildMenu(forDisplayID displayID: String, in existingMenu: NSMenu? = nil) {
        let menu = existingMenu ?? NSMenu()
        menu.removeAllItems()
        menu.delegate = self
        let displayID = normalizedDisplayIDForMenu(displayID)
        menuDisplayID = displayID

        // Display-scoped space list for the menu.
        let currentDisplaySpaces = spaceManager.spaceNameDict
            .filter { isSpace($0, onMenuDisplayID: displayID) }
            .sorted { $0.num < $1.num }
        let menuCurrentSpaceID = currentSpaceIDForMenuDisplay(displayID)
        
        if !currentDisplaySpaces.isEmpty {
            let item = NSMenuItem(title: NSLocalizedString("Switch to... (press ⌥ for more)", comment: ""), action: nil, keyEquivalent: "")
            menu.addItem(item)

            // Alternate menu items for window movement.
            let altItem = NSMenuItem(title: NSLocalizedString("Move window to...", comment: ""), action: nil, keyEquivalent: "")
            altItem.isAlternate = true
            altItem.keyEquivalentModifierMask = .option
            menu.addItem(altItem)

            for space in currentDisplaySpaces {
                let name = spaceManager.getSpaceName(space.id)
                let locked = spaceManager.lockedSpaceIDs.contains(space.id)
                let label = locked ? lockedMenuTitle(name) : NSAttributedString(string: name, attributes: [.font: NSFont.menuFont(ofSize: 0)])
                let moveLabel = locked ? lockedMenuTitle("\u{2192} \(name)") : NSAttributedString(string: "\u{2192} \(name)", attributes: [.font: NSFont.menuFont(ofSize: 0)])

                let item = NSMenuItem(title: "", action: #selector(selectSpace(_:)), keyEquivalent: "")
                item.attributedTitle = label
                item.target = self
                item.representedObject = space.id

                if space.id == menuCurrentSpaceID {
                    item.state = .on
                } else {
                    item.state = .off
                }

                menu.addItem(item)

                // Alternate item for window movement.
                let altItem = NSMenuItem(title: "", action: #selector(moveWindowToSpace(_:)), keyEquivalent: "")
                altItem.attributedTitle = moveLabel
                altItem.target = self
                altItem.representedObject = space.id
                altItem.isAlternate = true
                altItem.keyEquivalentModifierMask = .option
                altItem.state = item.state
                menu.addItem(altItem)
            }
            menu.addItem(NSMenuItem.separator())
        }

        let isCurrentFullscreen = menuCurrentSpaceID.flatMap { currentSpaceID in
            spaceManager.spaceNameDict.first(where: { $0.id == currentSpaceID })?.isFullscreen
        } ?? false

        // Keep ⌘N available for the launcher; the menu uses ⌘⇧N.
        let create = NSMenuItem(
            title: NSLocalizedString("Menu.CreateSpace", comment: "Create a new desktop Space"),
            action: #selector(createSpaceFromMenu),
            keyEquivalent: "n"
        )
        create.keyEquivalentModifierMask = [.command, .shift]
        create.target = self
        create.image = NSImage(systemSymbolName: "plus.rectangle", accessibilityDescription: nil)
        create.isEnabled = !isCreatingSpace && !isNamingSpace
        menu.addItem(create)

        let rename = NSMenuItem(
            title: NSLocalizedString("Menu.RenameCurrentSpace", comment: ""),
            action: nil,
            keyEquivalent: "r"
        )
        rename.image = NSImage(systemSymbolName: "pencil.line", accessibilityDescription: nil)

        let isRenameUnavailable = menuCurrentSpaceID.map {
            spaceManager.getSpaceNum($0) == 0
        } ?? true
        if isRenameUnavailable || isCurrentFullscreen {
            rename.isEnabled = false
        } else {
            rename.isEnabled = true
            rename.target = self
            rename.action = #selector(renameCurrentSpace)
        }
        self.renameItem = rename
        menu.addItem(rename)

        let closeSpace = NSMenuItem(
            title: NSLocalizedString("Menu.CloseSpace", comment: "Close a regular desktop Space"),
            action: #selector(openCloseSpacePopover),
            keyEquivalent: "w"
        )
        closeSpace.keyEquivalentModifierMask = [.command, .shift]
        closeSpace.target = self
        closeSpace.image = NSImage(systemSymbolName: "xmark.rectangle", accessibilityDescription: nil)
        closeSpace.isEnabled = spaceManager.spaceAPI != nil && !closableSpaces(onMenuDisplayID: displayID).isEmpty
        menu.addItem(closeSpace)
        
        let allLocked = spaceManager.spaceNameDict.allSatisfy { $0.isFullscreen || spaceManager.lockedSpaceIDs.contains($0.id) }
        let isLocked = menuCurrentSpaceID.map { spaceManager.lockedSpaceIDs.contains($0) } ?? false

        let lockItem = NSMenuItem(
            title: isLocked ? NSLocalizedString("Unlock Current Space", comment: "") : NSLocalizedString("Lock Current Space", comment: ""),
            action: isCurrentFullscreen || menuCurrentSpaceID == nil ? nil : #selector(toggleLockCurrentSpace),
            keyEquivalent: "l"
        )
        lockItem.target = self
        lockItem.state = isLocked ? .on : .off
        lockItem.image = NSImage(systemSymbolName: isLocked ? "lock" : "lock.open", accessibilityDescription: nil)
        lockItem.isEnabled = !isCurrentFullscreen
        menu.addItem(lockItem)

        let lockAllItem = NSMenuItem(
            title: allLocked ? NSLocalizedString("Unlock All", comment: "") : NSLocalizedString("Lock All", comment: ""),
            action: #selector(toggleLockAllSpaces),
            keyEquivalent: "l"
        )
        lockAllItem.target = self
        lockAllItem.image = NSImage(systemSymbolName: allLocked ? "lock.open" : "lock", accessibilityDescription: nil)
        lockAllItem.isAlternate = true
        lockAllItem.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(lockAllItem)

        let movedCount = spaceManager.movedWindowsOriginalSpaces.count
        let restoreItem = NSMenuItem(
            title: String(format: NSLocalizedString("Restore Windows Moved by Lock (%d)", comment: ""), movedCount),
            action: #selector(restoreAllMovedWindows),
            keyEquivalent: "z"
        )
        restoreItem.target = self
        restoreItem.image = NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: nil)
        restoreItem.keyEquivalentModifierMask = .command
        restoreItem.isEnabled = movedCount > 0
        menu.addItem(restoreItem)

        let cleanItem = NSMenuItem(
            title: String(format: NSLocalizedString("Clean Restoration Queues (%d)", comment: ""), movedCount),
            action: #selector(cleanQueues),
            keyEquivalent: "z"
        )
        cleanItem.target = self
        cleanItem.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
        cleanItem.isAlternate = true
        cleanItem.keyEquivalentModifierMask = [.command, .option]
        cleanItem.isEnabled = movedCount > 0
        menu.addItem(cleanItem)

        menu.addItem(NSMenuItem.separator())
    
        let showPreviewLabels = NSMenuItem(title: NSLocalizedString("Menu.ShowPreviewLabels", comment: "Toggle preview labels"), action: #selector(togglePreviewLabelsFromMenu), keyEquivalent: "p")
        showPreviewLabels.target = self
        showPreviewLabels.state = labelManager.showPreviewLabels ? .on : .off
        showPreviewLabels.image = NSImage(systemSymbolName: "appwindow.swipe.rectangle", accessibilityDescription: nil)
        self.showPreviewLabelsMenuItem = showPreviewLabels
        menu.addItem(showPreviewLabels)
        
        let showActiveLabels = NSMenuItem(title: NSLocalizedString("Menu.ShowActiveLabels", comment: "Toggle active labels"), action: #selector(toggleActiveLabelsFromMenu), keyEquivalent: "a")
        showActiveLabels.target = self
        showActiveLabels.state = labelManager.showActiveLabels ? .on : .off
        showActiveLabels.image = NSImage(systemSymbolName: "rectangle.inset.filled.and.cursorarrow", accessibilityDescription: nil)
        self.showActiveLabelsMenuItem = showActiveLabels
        menu.addItem(showActiveLabels)

        if labelManager.showActiveLabels {
            let showOnDesktop = NSMenuItem(
                title: NSLocalizedString("Show on Desktop", comment: ""),
                action: #selector(toggleShowOnDesktop),
                keyEquivalent: "d"
            )
            showOnDesktop.target = self
            showOnDesktop.state = labelManager.showOnDesktop ? .on : .off
            showOnDesktop.image = NSImage(systemSymbolName: "desktopcomputer", accessibilityDescription: nil)
            menu.addItem(showOnDesktop)
        }

        let reloadLabels = NSMenuItem(
            title: NSLocalizedString("Reload Space Labels", comment: "Reload Space Label Windows to fix glitches"),
            action: #selector(reloadLabelsFromMenu),
            keyEquivalent: "r"
        )
        reloadLabels.target = self
        reloadLabels.keyEquivalentModifierMask = [.command, .shift]
        reloadLabels.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        menu.addItem(reloadLabels)
        
        menu.addItem(NSMenuItem.separator())
        
        let launcherItem = NSMenuItem(title: NSLocalizedString("Launcher...", comment: ""), action: #selector(openLauncher), keyEquivalent: "")
        launcherItem.image = NSImage(systemSymbolName: "command", accessibilityDescription: nil)
        launcherItem.target = self
        menu.addItem(launcherItem)
        
        let settingsItem = NSMenuItem(title: NSLocalizedString("Menu.Settings", comment: ""), action: #selector(openSettingsWindow), keyEquivalent: ",")
        settingsItem.image = NSImage(systemSymbolName: "gear", accessibilityDescription: nil)
        settingsItem.target = self
        menu.addItem(settingsItem)

        #if DEBUG
        let debugHUDItem = NSMenuItem(title: "Debug", action: nil, keyEquivalent: "")
        let debugHUDMenu = NSMenu()
        let simulatedDisplayItem = NSMenuItem(
            title: "Simulate External Display",
            action: #selector(toggleSimulatedExternalDisplay(_:)),
            keyEquivalent: ""
        )
        simulatedDisplayItem.target = self
        simulatedDisplayItem.state = LauncherDisplaySimulation.isEnabled ? .on : .off
        debugHUDMenu.addItem(simulatedDisplayItem)
        debugHUDMenu.addItem(NSMenuItem.separator())
        let closeSpaceItem = NSMenuItem(title: "Close Space", action: nil, keyEquivalent: "")
        let closeSpaceMenu = NSMenu()
        let debugSpaces = spaceManager.spaceNameDict.sorted {
            if $0.displayID != $1.displayID {
                return $0.displayID.localizedStandardCompare($1.displayID) == .orderedAscending
            }
            return $0.num < $1.num
        }
        if debugSpaces.isEmpty {
            let emptyItem = NSMenuItem(title: "No Spaces available", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            closeSpaceMenu.addItem(emptyItem)
        } else {
            for space in debugSpaces {
                let normalizedSpaceDisplayID = normalizedDisplayIDForMenu(space.displayID)
                let displayName = NSScreen.screens.first(where: {
                    self.displayID(for: $0)?.caseInsensitiveCompare(normalizedSpaceDisplayID) == .orderedSame
                })?.localizedName ?? space.displayID
                let location = space.isFullscreen ? "Fullscreen" : "Desktop \(space.num)"
                let title = "\(spaceManager.getSpaceName(space.id)) — \(displayName) · \(location)"
                let item = NSMenuItem(
                    title: title,
                    action: #selector(closeSpaceFromDebugMenu(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = space.id
                closeSpaceMenu.addItem(item)
            }
        }
        closeSpaceItem.submenu = closeSpaceMenu
        debugHUDMenu.addItem(closeSpaceItem)
        debugHUDMenu.addItem(NSMenuItem.separator())
        let previewItem = NSMenuItem(title: "Show HUD preview", action: #selector(showHUDPreview), keyEquivalent: "")
        previewItem.target = self
        debugHUDMenu.addItem(previewItem)
        let hoverPreviewItem = NSMenuItem(title: "Show hovered HUD preview", action: #selector(showHoveredHUDPreview), keyEquivalent: "")
        hoverPreviewItem.target = self
        debugHUDMenu.addItem(hoverPreviewItem)
        let successPreviewItem = NSMenuItem(title: "Show green success HUD preview", action: #selector(showGreenStatusHUDPreview), keyEquivalent: "")
        successPreviewItem.target = self
        debugHUDMenu.addItem(successPreviewItem)
        let failurePreviewItem = NSMenuItem(title: "Show red failure HUD preview", action: #selector(showRedStatusHUDPreview), keyEquivalent: "")
        failurePreviewItem.target = self
        debugHUDMenu.addItem(failurePreviewItem)
        debugHUDMenu.addItem(NSMenuItem.separator())
        let dismissHUDItem = NSMenuItem(title: "Hide HUD", action: #selector(hideHUDPreview), keyEquivalent: "")
        dismissHUDItem.target = self
        debugHUDMenu.addItem(dismissHUDItem)
        debugHUDItem.submenu = debugHUDMenu
        menu.addItem(debugHUDItem)
        #endif
        
        menu.addItem(NSMenuItem.separator())
        
        let quitItem = NSMenuItem(title: NSLocalizedString("Menu.Quit", comment: ""), action: #selector(quitApp), keyEquivalent: "q")
        quitItem.image = NSImage(systemSymbolName: "xmark.rectangle", accessibilityDescription: nil)
        quitItem.target = self
        menu.addItem(quitItem)

        StatusBarController.statusItem.menu = menu
    }

    private func currentSpaceIDForMenuDisplay(_ displayID: String) -> String? {
        let displayID = normalizedDisplayIDForMenu(displayID)
        if let liveSpaceID = SpaceHelper.getCurrentSpaceID(for: displayID),
           spaceManager.spaceNameDict.contains(where: {
               $0.id == liveSpaceID && isSpace($0, onMenuDisplayID: displayID)
           }) {
            return liveSpaceID
        }
        if let cachedSpaceID = spaceManager.currentSpaceByDisplay[displayID],
           spaceManager.spaceNameDict.contains(where: {
               $0.id == cachedSpaceID && isSpace($0, onMenuDisplayID: displayID)
           }) {
            return cachedSpaceID
        }
        if let globalSpace = spaceManager.spaceNameDict.first(where: {
            $0.id == spaceManager.currentSpaceUUID &&
            isSpace($0, onMenuDisplayID: displayID)
        }) {
            return globalSpace.id
        }
        return nil
    }

    private func isSpace(_ space: DesktopSpace, onMenuDisplayID displayID: String) -> Bool {
        space.displayID == displayID ||
            (displayID == SpaceHelper.getMainDisplayUUID() && space.displayID == "Main")
    }

    private func normalizedDisplayIDForMenu(_ displayID: String) -> String {
        if displayID.uppercased() == "MAIN" {
            return SpaceHelper.getMainDisplayUUID() ?? displayID
        }
        return displayID.uppercased()
    }

    func displayIDAtStatusMenuPointer() -> String? {
        let pointerLocation = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointerLocation) }),
              let screenID = displayID(for: screen) else {
            return nil
        }
        return screenID
    }

    private func displayID(for screen: NSScreen?) -> String? {
        guard let screen,
              let screenNumber = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
              ] as? NSNumber else {
            return nil
        }
        return SpaceHelper.displayUUID(for: screenNumber.uint32Value)
    }

    private func updateStatusMenuDisplay(_ menu: NSMenu) {
        guard let attachedMenu = StatusBarController.statusItem.menu,
              menu === attachedMenu else {
            return
        }

        let displayID = normalizedDisplayIDForMenu(
            displayIDAtStatusMenuPointer() ??
                displayID(for: StatusBarController.statusItem.button?.window?.screen) ??
                spaceManager.currentDisplayID
        )
        updateStatusBarTitle(forDisplayID: displayID)
        guard displayID != menuDisplayID else { return }
        rebuildMenu(forDisplayID: displayID, in: menu)
    }
    
    @objc private func openLauncher() {
        LauncherWindowController.shared.show()
    }

    #if DEBUG
    @objc private func showHUDPreview() {
        HUDWindowController.shared.showDebugPreview()
    }

    @objc private func showHoveredHUDPreview() {
        HUDWindowController.shared.showDebugPreview(hovered: true)
    }

    @objc private func showGreenStatusHUDPreview() {
        HUDWindowController.shared.showDebugPreview(statusTint: .success)
    }

    @objc private func showRedStatusHUDPreview() {
        HUDWindowController.shared.showDebugPreview(statusTint: .failure)
    }

    @objc private func hideHUDPreview() {
        HUDWindowController.shared.hideDebugPreview()
    }

    @objc private func toggleSimulatedExternalDisplay(_ sender: NSMenuItem) {
        let isEnabled = !LauncherDisplaySimulation.isEnabled
        LauncherWindowController.shared.viewModel.setSimulatedExternalDisplayEnabled(isEnabled)
        sender.state = isEnabled ? .on : .off
    }

    @objc private func closeSpaceFromDebugMenu(_ sender: NSMenuItem) {
        guard let spaceID = sender.representedObject as? String else { return }

        Task { @MainActor [weak self] in
            guard let self else { return }
            guard let spaceAPI = self.spaceManager.spaceAPI else {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Could not close Space"
                alert.informativeText = "SpaceAPI is unavailable."
                alert.addButton(withTitle: "OK")
                alert.runModal()
                return
            }

            do {
                // Use the shared command path so debug attempts exercise the same guards and cleanup.
                _ = try await spaceAPI.executeCommand("closeSpace", arguments: ["spaceID": spaceID])
                HUDWindowController.shared.show(message: String(localized: "Space closed."), style: .success)
            } catch {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Could not close Space"
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
        }
    }
    #endif
    
    @objc func selectSpace(_ sender: NSMenuItem) {
        guard let spaceID = sender.representedObject as? String else { return }
        if let space = spaceManager.spaceNameDict.first(where: { $0.id == spaceID }) {
            if spaceID == currentSpaceIDForMenuDisplay(space.displayID) { return }
            spaceManager.switchToSpace(space, forceInstant: gestureManager.switchDuration <= 0)
        }
    }
    
    @objc func moveWindowToSpace(_ sender: NSMenuItem) {
        guard let spaceID = sender.representedObject as? String else { return }
        spaceManager.moveActiveWindowToSpace(id: spaceID)
    }

    @objc func createSpaceFromMenu() {
        guard !isCreatingSpace, !isNamingSpace else { return }
        let connectedDisplays = SpaceCreationService.connectedDisplays()
        let targetDisplayID = normalizedDisplayIDForMenu(
            menuDisplayID ?? spaceManager.currentDisplayID
        )
        let targetDisplay = connectedDisplays.first { $0.id == targetDisplayID }
        guard let targetDisplay else {
            return
        }
        guard let button = StatusBarController.statusItem.button else { return }

        isNamingSpace = true
        StatusBarController.statusItem.menu?.cancelTracking()
        let createSpacePopover = RenameViewController(
            initialName: "",
            placeholder: NSLocalizedString("New space name...", comment: ""),
            detailText: targetDisplay.name,
            keepsPopoverOpenForEmptyName: true,
            onCommit: { [weak self] spaceName in
                guard let self else { return }
                self.isNamingSpace = false
                self.startCreatingSpace(on: targetDisplay, named: spaceName)
            },
            completion: { [weak self] in
                self?.popover.performClose(nil)
            }
        )
        popover.contentViewController = createSpacePopover
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    @objc func openCloseSpacePopover() {
        let displayID = normalizedDisplayIDForMenu(menuDisplayID ?? spaceManager.currentDisplayID)
        let spaces = closableSpaces(onMenuDisplayID: displayID)
        guard !spaces.isEmpty,
              spaceManager.spaceAPI != nil,
              let button = StatusBarController.statusItem.button else {
            return
        }

        StatusBarController.statusItem.menu?.cancelTracking()
        popover.contentViewController = NSHostingController(
            rootView: StatusBarCloseSpacePopoverView(
                spaceManager: spaceManager,
                spaces: spaces,
                onCancel: { [weak self] in
                    self?.popover.performClose(nil)
                },
                onCompletion: { [weak self] in
                    HUDWindowController.shared.show(
                        message: String(localized: "Space closed."),
                        style: .success
                    )
                    self?.popover.performClose(nil)
                }
            )
        )
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func closableSpaces(onMenuDisplayID displayID: String) -> [DesktopSpace] {
        // Match the close command's backend guards before presenting a target.
        let spaces = spaceManager.spaceNameDict
            .filter { isSpace($0, onMenuDisplayID: displayID) }
            .sorted { $0.num < $1.num }
        let regularSpaces = spaces.filter { !$0.isFullscreen }
        guard regularSpaces.count > 1,
              let activeSpaceID = currentSpaceIDForMenuDisplay(displayID) else {
            return []
        }
        return regularSpaces.filter { $0.id != activeSpaceID }
    }

    private func startCreatingSpace(on targetDisplay: SpaceCreationDisplay, named spaceName: String) {
        isCreatingSpace = true
        rebuildMenu(forDisplayID: targetDisplay.id)

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isCreatingSpace = false
                self.rebuildMenu()
            }

            do {
                let createdSpaceID = try await SpaceCreationService.shared.createSpace(on: targetDisplay)
                let managedSpaceID = String(createdSpaceID)
                self.spaceManager.refreshSpaceState()
                var didSynchronizeSpace = false
                for _ in 0..<50 {
                    if self.spaceManager.spaceNameDict.contains(where: { $0.id == managedSpaceID }) {
                        self.spaceManager.renameSpace(managedSpaceID, to: spaceName)
                        didSynchronizeSpace = true
                        break
                    }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                guard didSynchronizeSpace else {
                    throw SpaceCreationService.Failure.creationUnconfirmed(spaceID: createdSpaceID)
                }
                HUDWindowController.shared.show(
                    message: String(localized: "Space created."),
                    style: .success
                )
            } catch {
                self.spaceManager.refreshSpaceState()
                let message: String
                var canOpenPermissionSettings = false
                switch error {
                case SpaceCreationService.Failure.accessibilityRequired:
                    let permissionName = String(localized: PermissionManager.accessibilityPermissionLabel)
                    message = String(
                        format: String(localized: "Allow DesktopRenamer access to %@ in System Settings to create a Space."),
                        permissionName
                    )
                    canOpenPermissionSettings = true
                case SpaceCreationService.Failure.controlsUnavailable:
                    message = String(localized: "Mission Control's add Space control could not be reached.")
                case SpaceCreationService.Failure.snapshotUnavailable:
                    message = String(localized: "The current Space layout could not be read.")
                case SpaceCreationService.Failure.creationUnconfirmed:
                    message = String(localized: "The Space may have been created. Check the Space list before trying again.")
                case SpaceCreationService.Failure.operationInProgress:
                    message = String(localized: "Another Space creation is in progress.")
                default:
                    message = String(localized: "The Space could not be created.")
                }
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = String(localized: "Could not create a Space")
                alert.informativeText = message
                if canOpenPermissionSettings {
                    alert.addButton(withTitle: String(localized: "Open Settings"))
                    alert.addButton(withTitle: String(localized: "Cancel"))
                    if alert.runModal() == .alertFirstButtonReturn {
                        PermissionManager.shared.openSystemSettings(type: "Privacy_Accessibility")
                    }
                } else {
                    alert.addButton(withTitle: String(localized: "OK"))
                    alert.runModal()
                }
            }
        }
    }
    
    @objc private func toggleLockCurrentSpace() {
        guard let currentSpaceID = currentSpaceIDForMenuDisplay(menuDisplayID ?? spaceManager.currentDisplayID) else {
            return
        }
        spaceManager.toggleLockSpace(currentSpaceID)
        updateStatusBarTitle(forDisplayID: menuDisplayID)
        rebuildMenu()
    }

    @objc private func toggleLockAllSpaces() {
        spaceManager.toggleLockAllSpaces()
        rebuildMenu()
    }

    @objc func restoreAllMovedWindows() {
        spaceManager.restoreAllMovedWindows()
    }

    @objc func cleanQueues() {
        spaceManager.cleanMovedWindows()
        rebuildMenu()
    }

    @objc func renameCurrentSpace() {
        guard let currentSpaceID = currentSpaceIDForMenuDisplay(menuDisplayID ?? spaceManager.currentDisplayID),
              spaceManager.getSpaceNum(currentSpaceID) != 0 else {
            return
        }
        guard let button = StatusBarController.statusItem.button else { return }
        StatusBarController.statusItem.menu?.cancelTracking()
        let renameVC = RenameViewController(spaceManager: spaceManager, spaceID: currentSpaceID) { [weak self] in
            guard let self else { return }
            self.popover.performClose(nil)
            self.updateStatusBarTitle(forDisplayID: self.menuDisplayID)
        }
        popover.contentViewController = renameVC
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }
    
    @objc private func toggleActiveLabelsFromMenu() {
        labelManager.toggleActiveLabels()
        rebuildMenu()
    }

    @objc private func togglePreviewLabelsFromMenu() {
        labelManager.togglePreviewLabels()
        rebuildMenu()
    }

    @objc private func toggleShowOnDesktop() {
        labelManager.toggleShowOnDesktop()
        rebuildMenu()
    }

    @objc private func reloadLabelsFromMenu() {
        labelManager.reloadAllWindows()
    }
        
    @objc func openSettingsWindow() {
        openSettingsWindow(tab: .general)
    }

    func openSettingsWindow(tab: SettingsTab? = nil) {
        labelManager.beginSettingsWindowPresentation()

        if let windowController = settingsWindowController {
            if let window = windowController.window {
                configureSettingsWindow(window)
            }
            windowController.showWindow(nil)
            let window = windowController.window
            // Put the all-Spaces Settings window on screen before activating
            // the application. Activating a menu-bar app first can make
            // WindowServer choose one of the label windows' Spaces.
            NSApp.activate(ignoringOtherApps: true)
            window?.makeKeyAndOrderFront(nil)
            completeSettingsWindowActivationWhenReady(for: window)
            if let tab {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .settingsTabRequested, object: tab)
                }
            }
            return
        }
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: defaultSettingsWindowWidth, height: defaultSettingsWindowHeight),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        
        window.identifier = NSUserInterfaceItemIdentifier("SettingsWindow")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        // Don't nil the toolbar — NavigationSplitView on macOS 14+ creates its
        // own internal toolbar, and SwiftUI's toolbar(removing: .sidebarToggle)
        // modifier needs it to exist in order to suppress the toggle.
        window.center()
        window.minSize = NSSize(width: defaultSettingsWindowWidth, height: defaultSettingsWindowHeight)
        configureSettingsWindow(window)
        window.level = .normal
        
        // Initialize host controller with required managers and optional tab.
        let settingsVC = SettingsHostingController(
            spaceManager: spaceManager,
            labelManager: labelManager,
            hotkeyManager: hotkeyManager,
            gestureManager: gestureManager,
            initialTab: tab
        )
        window.contentViewController = settingsVC
        
        let windowController = NSWindowController(window: window)
        windowController.window?.delegate = self
        settingsWindowController = windowController
        
        NotificationCenter.default.addObserver(self, selector: #selector(settingsWindowWillClose), name: NSWindow.willCloseNotification, object: window)

        // Keep the menu-bar app accessory-only while presenting Settings. The
        // activation-policy transition itself changes screen parameters and
        // can make WindowServer select a Space before this all-Spaces window
        // is visible.
        windowController.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        completeSettingsWindowActivationWhenReady(for: window)
    }

    private func completeSettingsWindowActivationWhenReady(for window: NSWindow?) {
        guard let window else { return }

        DispatchQueue.main.async { [weak self, weak window] in
            guard window?.isKeyWindow == true else { return }
            window?.makeFirstResponder(nil)
            self?.labelManager.completeSettingsWindowActivation()
        }
    }

    private func configureSettingsWindow(_ window: NSWindow) {
        // Settings is opened from a menu-bar-only app. Keeping the window tied
        // to the Space where it was first shown makes activating the app from
        // another Space bring that old Space to the front. Let the window join
        // every Space so opening Settings never changes the user's desktop.
        window.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .participatesInCycle,
        ]
    }
    
    @objc private func settingsWindowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.labelManager.endSettingsWindowPresentation()
            self?.spaceManager.resumeDeferredScreenParameterRefreshIfNeeded()
        }
        settingsWindowController = nil
    }
    
    @objc private func quitApp() { NSApplication.shared.terminate(nil) }
    
    static func toggleStatusBar() {
        StatusBarController.isStatusBarHidden.toggle()
        StatusBarController.statusItem.isVisible = !StatusBarController.isStatusBarHidden
    }
}

private struct StatusBarCloseSpacePopoverView: View {
    @ObservedObject var spaceManager: SpaceManager
    let spaces: [DesktopSpace]
    let onCancel: () -> Void
    let onCompletion: () -> Void

    @State private var selectedSpaceID: String?
    @State private var isClosing = false
    @State private var errorMessage: String?

    private var selectedSpace: DesktopSpace? {
        spaces.first { $0.id == selectedSpaceID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let selectedSpace {
                Text(String(localized: "Menu.CloseSpaceConfirmation"))
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)

                Text(spaceManager.getSpaceName(selectedSpace.id))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Button(String(localized: "Cancel"), action: onCancel)
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(String(localized: "Close")) {
                        close(selectedSpace)
                    }
                    .keyboardShortcut(.defaultAction)
                    .tint(.red)
                    .disabled(isClosing)
                }
            } else {
                Text(String(localized: "Menu.ChooseSpaceToClose"))
                    .font(.headline)

                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(spaces) { space in
                            Button {
                                errorMessage = nil
                                selectedSpaceID = space.id
                            } label: {
                                HStack(spacing: 10) {
                                    Text(String(space.num))
                                        .font(.system(.body, design: .rounded).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(minWidth: 22, alignment: .trailing)
                                    Text(spaceManager.getSpaceName(space.id))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 220)

                HStack {
                    Spacer()
                    Button(String(localized: "Cancel"), action: onCancel)
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(16)
        .frame(width: 310)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func close(_ space: DesktopSpace) {
        guard !isClosing,
              let spaceAPI = spaceManager.spaceAPI else {
            errorMessage = String(localized: "Menu.CloseSpaceFailed")
            return
        }

        isClosing = true
        errorMessage = nil
        Task { @MainActor in
            defer { isClosing = false }
            do {
                _ = try await spaceAPI.executeCommand("closeSpace", arguments: ["spaceID": space.id])
                onCompletion()
            } catch {
                DiagnosticEventLog.shared.record(
                    subsystem: "StatusBar",
                    level: "warning",
                    "Could not close Space \(space.id): \(error.localizedDescription)"
                )
                errorMessage = String(localized: "Menu.CloseSpaceFailed")
            }
        }
    }
}

extension StatusBarController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        updateStatusMenuDisplay(menu)
    }

    func menuWillOpen(_ menu: NSMenu) {
        updateStatusMenuDisplay(menu)
    }
}
