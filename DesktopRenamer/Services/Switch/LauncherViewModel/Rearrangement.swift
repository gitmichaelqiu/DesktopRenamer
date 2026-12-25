import AppKit
import Foundation
import SwiftUI

@MainActor
extension LauncherViewModel {

    func rearrangeSelectedDesktop(direction: DesktopRearrangementDirection) {
        guard activeCommand?.type == .switchToDesktop,
              stagingWindow == nil else { return }

        if isRearrangingSpace {
            pendingRearrangementDirections.append(direction)
            return
        }

        guard !isLauncherBusy else { return }

        let spaces = filteredSpaces
        guard selectedRowIndex >= 0,
              selectedRowIndex < spaces.count,
              let sourceSpace = currentSpaces.first(where: { $0.id == spaces[selectedRowIndex].id }) else { return }

        rearrangeSpace(sourceSpace, direction: direction, preservesSpaceBarSelection: false)
    }

    func rearrangeSpaceBarSpace(_ space: SpaceGroup, direction: DesktopRearrangementDirection) {
        guard isBottomBarFocused, !isLauncherBusy else { return }
        rearrangeSpace(space, direction: direction, preservesSpaceBarSelection: true)
    }

    private func rearrangeSpace(
        _ sourceSpace: SpaceGroup,
        direction: DesktopRearrangementDirection,
        preservesSpaceBarSelection: Bool
    ) {
        guard let manager = AppDelegate.shared.spaceManager else { return }

        let orderedSpaces = currentSpaces.filter { $0.displayID == sourceSpace.displayID }
        guard let sourceIndex = orderedSpaces.firstIndex(where: { $0.id == sourceSpace.id }) else { return }

        let sourceID = sourceSpace.id
        let orderedIDs = orderedSpaces.map(\.id)
        let completion: (SpaceRearrangementService.Result) -> Void = { [weak self] result in
            guard let self = self else { return }
            self.rearrangementRecoveryWorkItem?.cancel()
            self.rearrangementRecoveryWorkItem = nil
            self.isRearrangingSpace = false
            self.requestCurrentFieldFocus()
            guard case .success = result else {
                if case .failure(let message) = result {
                    HUDWindowController.shared.show(message: message, style: .failure, statusTint: .failure)
                }
                self.pendingRearrangementDirections.removeAll()
                return
            }

            let reorderedIDs = self.expectedOrder(
                from: orderedIDs,
                sourceIndex: sourceIndex,
                direction: direction
            )
            withAnimation(.easeInOut(duration: 0.2)) {
                self.applyLocalSpaceOrder(orderedIDs: reorderedIDs, displayID: sourceSpace.displayID)
                if preservesSpaceBarSelection {
                    self.selectedSpaceIndex = self.filteredDisplaySpaces.firstIndex { $0.id == sourceID }
                        ?? self.selectedSpaceIndex
                    self.spaceSelectionScrollRequest += 1
                } else {
                    self.selectedRowIndex = self.filteredSpaces.firstIndex { $0.id == sourceID }
                        ?? self.selectedRowIndex
                }
            }
            manager.refreshSpaceState()
            self.startNextQueuedRearrangement()
        }

        isRearrangingSpace = true
        scheduleRearrangementRecovery(for: manager)
        switch direction {
        case .up:
            guard sourceIndex > 0 else {
                finishBoundaryRearrangement()
                return
            }
            SpaceRearrangementService.shared.rearrange(
                sourceID: sourceID,
                before: orderedIDs[sourceIndex - 1],
                orderedSpaceIDs: orderedIDs,
                displayID: sourceSpace.displayID,
                completion: completion
            )
        case .down:
            guard sourceIndex < orderedIDs.count - 1 else {
                finishBoundaryRearrangement()
                return
            }
            if sourceIndex + 2 < orderedIDs.count {
                SpaceRearrangementService.shared.rearrange(
                    sourceID: sourceID,
                    before: orderedIDs[sourceIndex + 2],
                    orderedSpaceIDs: orderedIDs,
                    displayID: sourceSpace.displayID,
                    completion: completion
                )
            } else {
                SpaceRearrangementService.shared.rearrangeToEnd(
                    sourceID: sourceID,
                    orderedSpaceIDs: orderedIDs,
                    displayID: sourceSpace.displayID,
                    completion: completion
                )
            }
        }
    }

    private func startNextQueuedRearrangement() {
        guard activeCommand?.type == .switchToDesktop,
              let nextDirection = pendingRearrangementDirections.first else { return }

        pendingRearrangementDirections.removeFirst()
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.activeCommand?.type == .switchToDesktop else { return }
            self.rearrangeSelectedDesktop(direction: nextDirection)
        }
    }

    private func scheduleRearrangementRecovery(for manager: SpaceManager) {
        rearrangementRecoveryWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self, weak manager] in
            guard let self = self, self.isRearrangingSpace else { return }
            DiagnosticEventLog.shared.record(
                subsystem: "Launcher",
                level: "warning",
                "Rearrangement verification timed out; unlocking launcher"
            )
            self.isRearrangingSpace = false
            self.pendingRearrangementDirections.removeAll()
            self.requestCurrentFieldFocus()
            manager?.refreshSpaceState()
            HUDWindowController.shared.show(
                message: String(localized: "Space rearrangement timed out."),
                style: .failure,
                statusTint: .failure
            )
        }
        rearrangementRecoveryWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: workItem)
    }

    private func finishRearrangementRecovery() {
        rearrangementRecoveryWorkItem?.cancel()
        rearrangementRecoveryWorkItem = nil
        isRearrangingSpace = false
        pendingRearrangementDirections.removeAll()
        requestCurrentFieldFocus()
    }

    private func finishBoundaryRearrangement() {
        rearrangementRecoveryWorkItem?.cancel()
        rearrangementRecoveryWorkItem = nil
        isRearrangingSpace = false
        requestCurrentFieldFocus()
        startNextQueuedRearrangement()
    }

    private func expectedOrder(
        from orderedIDs: [String],
        sourceIndex: Int,
        direction: DesktopRearrangementDirection
    ) -> [String] {
        var result = orderedIDs
        let sourceID = result.remove(at: sourceIndex)
        let destinationIndex: Int
        switch direction {
        case .up:
            destinationIndex = sourceIndex - 1
        case .down:
            destinationIndex = min(sourceIndex + 1, result.count)
        }
        result.insert(sourceID, at: destinationIndex)
        return result
    }

    private func applyLocalSpaceOrder(orderedIDs: [String], displayID: String) {
        let spaceByID = Dictionary(uniqueKeysWithValues: currentSpaces.map { ($0.id, $0) })
        let includesFullscreenSpaces = orderedIDs.contains { spaceByID[$0]?.isFullscreen == true }
        let displayIndices = currentSpaces.indices
            .filter {
                currentSpaces[$0].displayID == displayID
                    && (includesFullscreenSpaces || !currentSpaces[$0].isFullscreen)
            }
        var desktopNumber = 0

        for (index, spaceID) in orderedIDs.enumerated() {
            guard index < displayIndices.count,
                  let space = spaceByID[spaceID] else { continue }

            let number: Int
            if space.isFullscreen {
                number = space.num
            } else {
                desktopNumber += 1
                number = desktopNumber
            }

            currentSpaces[displayIndices[index]] = SpaceGroup(
                id: space.id,
                name: space.name,
                displayName: space.displayName,
                num: number,
                isFullscreen: space.isFullscreen,
                appPath: space.appPath,
                displayID: space.displayID
            )
        }
    }
    
    func executeSimpleCommand(_ type: LauncherCommandType) {
        DiagnosticEventLog.shared.record(subsystem: "Launcher", level: "info", "executeSimpleCommand: \(type.rawValue)")
        switch type {
        case .arrangeDisplays:
            incrementCommandFrequency(type.rawValue)
            guard let manager = AppDelegate.shared.spaceManager,
                  launcherDisplayOrderPreviewGroups.count > 1 else {
                closeLauncher()
                return
            }

            manager.setDisplayOrderMode(.custom)
            focusSpaceBar()

        case .reloadLabels:
            incrementCommandFrequency(type.rawValue)
            if let labelManager = AppDelegate.shared.statusBarController?.labelManager {
                labelManager.reloadAllWindows()
            }
            closeLauncher()
            HUDWindowController.shared.showAfterLauncherDismissal(
                message: NSLocalizedString("Space Labels Reloaded", comment: ""),
                style: .info,
                systemImage: "arrow.clockwise.circle.fill"
            )

        case .toggleActiveLabel:
            incrementCommandFrequency(type.rawValue)
            if let labelManager = AppDelegate.shared.statusBarController?.labelManager {
                labelManager.showActiveLabels.toggle()
                let isEnabled = labelManager.showActiveLabels
                let status = isEnabled ? String(localized: "Enabled") : String(localized: "Disabled")
                let msg = String(format: String(localized: "Active Space Label: %@"), status)
                let icon = isEnabled ? "checkmark.circle.fill" : "xmark.circle.fill"
                closeLauncher()
                HUDWindowController.shared.showAfterLauncherDismissal(
                    message: msg,
                    style: isEnabled ? .success : .failure,
                    messageCategory: .success,
                    systemImage: icon
                )
            } else {
                closeLauncher()
            }

        case .togglePreviewLabel:
            incrementCommandFrequency(type.rawValue)
            if let labelManager = AppDelegate.shared.statusBarController?.labelManager {
                labelManager.showPreviewLabels.toggle()
                let isEnabled = labelManager.showPreviewLabels
                let status = isEnabled ? String(localized: "Enabled") : String(localized: "Disabled")
                let msg = String(format: String(localized: "Preview Space Labels: %@"), status)
                let icon = isEnabled ? "checkmark.circle.fill" : "xmark.circle.fill"
                closeLauncher()
                HUDWindowController.shared.showAfterLauncherDismissal(
                    message: msg,
                    style: isEnabled ? .success : .failure,
                    messageCategory: .success,
                    systemImage: icon
                )
            } else {
                closeLauncher()
            }

        case .toggleActiveLabelVisibility:
            incrementCommandFrequency(type.rawValue)
            if let labelManager = AppDelegate.shared.statusBarController?.labelManager {
                labelManager.showOnDesktop.toggle()
                let isEnabled = labelManager.showOnDesktop
                let status = isEnabled ? String(localized: "Enabled") : String(localized: "Disabled")
                let msg = String(format: String(localized: "Keep visible on desktop: %@"), status)
                let icon = isEnabled ? "checkmark.circle.fill" : "xmark.circle.fill"
                closeLauncher()
                HUDWindowController.shared.showAfterLauncherDismissal(
                    message: msg,
                    style: isEnabled ? .success : .failure,
                    messageCategory: .success,
                    systemImage: icon
                )
            } else {
                closeLauncher()
            }

        case .createSpace:
            beginSpaceCreation()

        default:
            break
        }
    }
}
