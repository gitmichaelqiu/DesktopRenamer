import SwiftUI

struct SpaceEditView: View {
    @ObservedObject var spaceManager: SpaceManager
    @EnvironmentObject var navigationState: SettingsNavigationState
    @Environment(\.isSettingsPreRendering) private var isPreRendering
    
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SettingsSection("Display Arrangement") {
                        SettingsRow("Display order", helperText: displayOrderHelperText) {
                            Picker(
                                "Display order",
                                selection: Binding(
                                    get: { spaceManager.displayOrderMode },
                                    set: { spaceManager.setDisplayOrderMode($0) }
                                )
                            ) {
                                Text("Automatic").tag(DisplayOrderMode.automatic)
                                Text("Custom").tag(DisplayOrderMode.custom)
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(width: 140)
                        }
                    }

                    if spaceManager.displayOrderMode == .custom {
                        SettingsSection(nil) {
                            VStack(spacing: 0) {
                                HStack(spacing: 10) {
                                    Color.clear.frame(width: 16)
                                    Text("#").frame(width: 30, alignment: .leading)
                                    Color.clear.frame(width: 20)
                                    Text("Display")
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)

                                Divider()

                                if customDisplayRows.isEmpty {
                                    Text("No displays connected")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(10)
                                } else {
                                    displayOrderRows(customDisplayRows)
                                }
                            }
                            .settingsVisibilityTransition()
                        }
                        .settingsVisibilityTransition()
                    }

                    SettingsSection("Space Arrangement") {
                        SettingsRow(
                            "Keep full-screen spaces next to source desktop"
                        ) {
                            Toggle("", isOn: $spaceManager.autoRearrangeFullscreenSpaces)
                                .toggleStyle(.switch)
                                .labelsHidden()
                        }
                    }

                    if spaceManager.spaceNameDict.isEmpty {
                        emptyStateView
                            .settingsVisibilityTransition()
                    } else {
                        ForEach(groupedDisplayIDs, id: \.self) { displayID in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(resolveDisplayName(for: displayID))
                                    .font(.headline)
                                    .padding(.leading, 4)
                                
                                spacesStack(for: displayID)
                                    .cornerRadius(8)
                            }
                            .settingsVisibilityTransition()
                        }
                    }
                }
                .padding()
                .padding(.bottom, 40)
            }
        }
        .settingsVisibilityAnimation(for: spaceManager.spaceNameDict)
        .settingsVisibilityAnimation(for: spaceManager.displayOrderMode)
        .settingsVisibilityAnimation(for: spaceManager.customDisplayOrder)
        .settingsVisibilityAnimation(for: spaceManager.connectedDisplayUUIDs)
        .onAppear {
            navigationState.register(title: "Settings.Spaces.Edit.Name", tab: .space, keywords: ["rename", "name", "title", "label", "custom", "edit"])
            navigationState.register(title: "Settings.Spaces.Edit.Actions", tab: .space, keywords: ["reorder", "arrange", "display", "monitor", "position"])
        }
        .onDisappear {
            if !isPreRendering {
                navigationState.unregister(title: "Settings.Spaces.Edit.Name", tab: .space)
                navigationState.unregister(title: "Settings.Spaces.Edit.Actions", tab: .space)
            }
        }
        .environment(\.settingsTab, .space)
    }
    
    private var groupedDisplayIDs: [String] {
        let ids = Array(Set(spaceManager.spaceNameDict.map { $0.displayID }))
        return spaceManager.displayIDsInPreferredOrder(ids)
    }

    private var customDisplayRows: [DisplayArrangementItem] {
        let connectedIDs = spaceManager.connectedDisplayUUIDs
        return spaceManager.customDisplayOrder.compactMap { displayID in
            guard connectedIDs.contains(
                DisplayOrderResolver.canonicalDisplayID(displayID)
            ) else {
                return nil
            }
            return DisplayArrangementItem(id: displayID, name: resolveDisplayName(for: displayID))
        }
    }

    private var displayOrderHelperText: LocalizedStringKey {
        "Automatic sorts by screen position. In Custom mode, drag connected displays to reorder them. New displays go to the end; disconnected displays keep their saved place."
    }

    private func displayOrderRows(_ displays: [DisplayArrangementItem]) -> some View {
        ReorderableSettingsList(
            items: displays,
            rowContent: { display, context in
                displayOrderRow(for: display, index: context.index, isLast: context.isLast)
            },
            dragPreview: { display in
                displayOrderDragPreview(for: display)
            },
            moveBefore: { sourceID, targetID in
                spaceManager.moveCustomDisplay(sourceID, before: targetID)
            },
            moveToEnd: { sourceID in
                spaceManager.moveCustomDisplayToEnd(sourceID)
            }
        )
    }

    private func displayOrderRow(
        for display: DisplayArrangementItem,
        index: Int,
        isLast: Bool
    ) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "line.3.horizontal")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(width: 16)
                    .accessibilityLabel("Drag to rearrange")
                Text("\(index + 1)")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.primary)
                    .frame(width: 30, alignment: .leading)
                Image(systemName: "display")
                    .font(.system(size: 14))
                    .foregroundStyle(.primary)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(display.name)
                    .font(.body)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 36)

            if !isLast {
                Divider().padding(.leading, 12)
            }
        }
    }

    private func displayOrderDragPreview(for display: DisplayArrangementItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(width: 16)
            Image(systemName: "display")
                .font(.system(size: 14))
                .foregroundStyle(.primary)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(display.name)
                .font(.body)
                .fontWeight(.medium)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minWidth: 320, minHeight: 36, alignment: .leading)
        .contentShape(.dragPreview, Rectangle())
    }
    
    private func resolveDisplayName(for displayID: String) -> String {
        // Handle "Main" legacy identifier.
        if displayID == "Main" { return "Main Display" }
        
        // Attempt to match screen by UUID.
        for screen in NSScreen.screens {
            if let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                let cgsID = screenNumber.uint32Value
                if let uuidRef = CGDisplayCreateUUIDFromDisplayID(cgsID) {
                    let uuid = uuidRef.takeRetainedValue()
                    if let uuidStr = CFUUIDCreateString(nil, uuid) as String? {
                        // Check if the input is a UUID and it matches this screen
                        if uuidStr.caseInsensitiveCompare(displayID) == .orderedSame {
                            return screen.localizedName
                        }
                    }
                }
            }
        }
        
        // Fallback for legacy "Name (ID)" format.
        if displayID.contains("(") && displayID.contains(")") {
             if let lastParenIndex = displayID.lastIndex(of: "(") {
                return String(displayID[..<lastParenIndex]).trimmingCharacters(in: .whitespaces)
            }
        }
        
        return displayID
    }
    
    private func spaces(for displayID: String) -> [DesktopSpace] {
        // Filter to regular desktops only; fullscreen apps are excluded from manual editing.
        return spaceManager.spaceNameDict
            .filter { $0.displayID == displayID && !$0.isFullscreen }
            .sorted { $0.num < $1.num }
    }
    
    private func spacesStack(for displayID: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Color.clear.frame(width: 16)
                Text("#").frame(width: 30, alignment: .leading)
                Text(NSLocalizedString("Settings.Spaces.Edit.Name", comment: ""))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id("Settings.Spaces.Edit.Name")
                Text(NSLocalizedString("Settings.Spaces.Edit.Actions", comment: ""))
                    .frame(width: 40, alignment: .trailing)
                    .id("Settings.Spaces.Edit.Actions")
            }
            .font(.caption)
            .foregroundColor(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            
            Divider()
            
            let displaySpaces = spaces(for: displayID)
            
            if displaySpaces.isEmpty {
                Text("No editable spaces (fullscreen only)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(10)
                    .settingsVisibilityTransition()
            } else {
                spaceRows(displaySpaces)
                    .settingsVisibilityTransition()
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(SettingsSectionStyle.backgroundColor.opacity(0.6))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.regularMaterial))
        )
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "macwindow").font(.system(size: 48)).foregroundColor(.secondary)
            Text(NSLocalizedString("Settings.Spaces.Edit.Empty.Title", comment: "")).font(.headline)
            Text(NSLocalizedString("Settings.Spaces.Edit.Empty.Hint", comment: "")).font(.body).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding()
    }
    
    private func spaceNumberView(for space: DesktopSpace) -> some View {
        Text(spaceNumberText(for: space))
            .font(.system(.body, design: .monospaced))
            .foregroundColor(isCurrentSpace(space) ? .accentColor : .primary)
            .fontWeight(isCurrentSpace(space) ? .bold : .regular)
    }
    
    private func spaceNameEditor(for space: DesktopSpace) -> some View {
        TextField(
            defaultName(for: space),
            text: Binding(
                get: { spaceManager.spaceNameDict.first(where: { $0.id == space.id })?.customName ?? space.customName },
                set: { newValue in 
                    let sanitized = newValue.replacingOccurrences(of: "~", with: "")
                    updateSpaceName(space, sanitized) 
                }
            )
        )
        .textFieldStyle(.roundedBorder)
    }
    
    private func actionButtons(for space: DesktopSpace) -> some View {
        HStack(spacing: 4) {
            lockButton(for: space)
        }
        .buttonStyle(.borderless)
    }

    private func lockButton(for space: DesktopSpace) -> some View {
        let isLocked = spaceManager.lockedSpaceIDs.contains(space.id)
        return Button(action: {
            spaceManager.toggleLockSpace(space.id)
        }) {
            Image(systemName: isLocked ? "lock.fill" : "lock.open")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(isLocked ? .accentColor : .secondary)
                .frame(width: 16, height: 16)
        }
        .disabled(space.isFullscreen)
        .help(isLocked ? "Unlock space" : "Lock current space")
    }
    
    private func spaceNumberText(for space: DesktopSpace) -> String {
        isCurrentSpace(space) ? "[\(space.num)]" : "\(space.num)"
    }
    
    private func defaultName(for space: DesktopSpace) -> String {
        String(format: NSLocalizedString("Space.DefaultName", comment: ""), space.num)
    }
    
    private func isCurrentSpace(_ space: DesktopSpace) -> Bool {
        space.id == spaceManager.currentSpaceUUID
    }
    
    
    private func updateSpaceName(_ space: DesktopSpace, _ newName: String) {
        spaceManager.renameSpace(space.id, to: newName)
    }

    private func spaceRows(_ spaces: [DesktopSpace]) -> some View {
        ReorderableSettingsList(
            items: spaces,
            rowContent: { space, context in
                spaceRow(for: space, isLast: context.isLast)
            },
            dragPreview: { space in
                dragPreview(for: space)
            },
            moveBefore: { sourceID, targetID in
                guard let target = spaces.first(where: { $0.id == targetID }) else { return false }
                return rearrange(sourceID, before: target, in: spaces)
            },
            moveToEnd: { sourceID in
                rearrangeToEnd(sourceID, in: spaces)
            }
        )
    }

    private func spaceRow(for space: DesktopSpace, isLast: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "line.3.horizontal")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(width: 16)
                    .accessibilityLabel("Drag to rearrange")
                spaceNumberView(for: space).frame(width: 30, alignment: .leading)
                spaceNameEditor(for: space).frame(maxWidth: .infinity)
                actionButtons(for: space).frame(width: 20, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            if !isLast {
                Divider().padding(.leading, 12)
            }
        }
    }

    private func dragPreview(for space: DesktopSpace) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(width: 16)
            Text(spaceNumberText(for: space))
                .font(.system(.body, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 30, alignment: .leading)
            Text(space.customName.isEmpty ? defaultName(for: space) : space.customName)
                .font(.body)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minWidth: 320, alignment: .leading)
        .contentShape(.dragPreview, Rectangle())
    }

    private func rearrange(_ sourceID: String, before target: DesktopSpace, in spaces: [DesktopSpace]) -> Bool {
        SpaceRearrangementService.shared.rearrange(
            sourceID: sourceID,
            before: target.id,
            orderedSpaceIDs: spaces.map(\.id),
            displayID: target.displayID
        ) { result in
            if case .success = result {
                spaceManager.refreshSpaceState()
            }
        }
        return true
    }

    private func rearrangeToEnd(_ sourceID: String, in spaces: [DesktopSpace]) {
        SpaceRearrangementService.shared.rearrangeToEnd(
            sourceID: sourceID,
            orderedSpaceIDs: spaces.map(\.id),
            displayID: spaces.first?.displayID
        ) { result in
            if case .success = result {
                spaceManager.refreshSpaceState()
            }
        }
    }
}

private struct DisplayArrangementItem: Identifiable {
    let id: String
    let name: String
}
