import AppKit
import ApplicationServices

@MainActor
final class SpaceCloseCoordinator {
    static let shared = SpaceCloseCoordinator()
    private var operationInFlight = false

    private init() {}

    func close(_ space: DesktopSpace, manager: SpaceManager) async throws {
        DiagnosticEventLog.shared.record(subsystem: "SpaceClose", "Started close for Space \(space.id), display=\(space.displayID)")
        do {
            try await performClose(space, manager: manager)
            DiagnosticEventLog.shared.record(subsystem: "SpaceClose", "Completed close for Space \(space.id)")
        } catch {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceClose", level: "warning",
                "Close failed for Space \(space.id), display=\(space.displayID), error=\(String(reflecting: error)), reason=\(error.localizedDescription), liveCurrent=\(SpaceHelper.getCurrentSpaceID(for: space.displayID) ?? "nil")"
            )
            throw error
        }
    }

    private func performClose(_ space: DesktopSpace, manager: SpaceManager) async throws {
        guard !operationInFlight else { throw SpaceRemovalService.Failure.operationInProgress }
        operationInFlight = true
        defer { operationInFlight = false }

        guard let managedSpaceID = UInt64(space.id) else {
            throw SpaceAPIError.invalidArgument("Invalid space ID.")
        }
        try validate(space, manager: manager)
        guard AXIsProcessTrusted() else { throw SpaceRemovalService.Failure.accessibilityRequired }
        guard let currentID = SpaceHelper.getCurrentSpaceID(for: space.displayID) else {
            throw SpaceRemovalService.Failure.snapshotUnavailable
        }

        var switchedTo: DesktopSpace?
        do {
            if currentID == space.id {
                guard let destination = SpaceCloseNavigationPlan.adjacentSpace(to: space, in: manager.spaceNameDict) else {
                    throw SpaceRemovalService.Failure.lastDesktop
                }
                let disposition = manager.switchToSpace(destination, forceInstant: true)
                DiagnosticEventLog.shared.record(subsystem: "SpaceClose", "Switch from \(space.id) to \(destination.id), disposition=\(disposition)")
                guard disposition != .unavailable else {
                    throw SpaceAPIError.operationFailed(String(localized: "CloseSpace.Reason.SwitchUnavailable"))
                }
                switchedTo = destination

                var arrived = false
                for _ in 0..<60 {
                    try Task.checkCancellation()
                    if SpaceHelper.getCurrentSpaceID(for: space.displayID) == destination.id {
                        arrived = true
                        break
                    }
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
                guard arrived else {
                    throw SpaceAPIError.operationFailed(String(localized: "CloseSpace.Reason.SwitchTimeout"))
                }
            }

            try validate(space, manager: manager)
            try await SpaceRemovalService.shared.closeSpace(managedSpaceID: managedSpaceID)
        } catch {
            if let switchedTo {
                restore(space, managedSpaceID: managedSpaceID, from: switchedTo, manager: manager, after: error)
            }
            throw error
        }
    }

    private func restore(_ space: DesktopSpace, managedSpaceID: UInt64, from destination: DesktopSpace, manager: SpaceManager, after error: Error) {
        // An unconfirmed removal may still complete. Never navigate to that Space.
        if let failure = error as? SpaceRemovalService.Failure, failure == .removalUnconfirmed {
            DiagnosticEventLog.shared.record(subsystem: "SpaceClose", level: "warning", "Skipped restoration for \(space.id): removal outcome is unconfirmed")
            return
        }
        guard let destinationID = UInt64(destination.id),
              SpaceRemovalService.shared.canRestoreSpace(managedSpaceID, on: space.displayID, whileCurrentIs: destinationID),
              manager.pendingProgrammaticSpaceSwitches[space.displayID].map({ $0.spaceID == destination.id }) ?? true else {
            DiagnosticEventLog.shared.record(subsystem: "SpaceClose", "Skipped restoration for \(space.id): live layout or pending switch changed")
            return
        }
        let disposition = manager.switchToSpace(space, forceInstant: true)
        DiagnosticEventLog.shared.record(subsystem: "SpaceClose", "Restore \(space.id) from \(destination.id), disposition=\(disposition)")
    }

    static func failureMessage(for error: Error) -> String {
        if let apiError = error as? SpaceAPIError {
            switch apiError {
            case .operationFailed(let reason): return reason
            case .invalidArgument: return String(localized: "CloseSpace.Reason.SpaceNotFound")
            default: break
            }
        }
        return String(localized: "Menu.CloseSpaceFailed")
    }

    private func validate(_ space: DesktopSpace, manager: SpaceManager) throws {
        guard !space.isFullscreen else { throw SpaceRemovalService.Failure.fullscreenSpace }
        guard !manager.pendingProgrammaticSpaceSwitches.values.contains(where: { $0.spaceID == space.id }) else {
            throw SpaceAPIError.operationFailed(String(localized: "CloseSpace.Reason.SwitchInProgress"))
        }
        guard !manager.movedWindowsOriginalSpaces.values.contains(where: {
            $0.originalSpaceUUID == space.id || $0.currentSpaceUUID == space.id
        }) else {
            throw SpaceAPIError.operationFailed(String(localized: "CloseSpace.Reason.MovedWindows"))
        }
    }
}
