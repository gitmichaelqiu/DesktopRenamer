import AppKit
import ApplicationServices

@MainActor
final class SpaceCloseCoordinator {
    static let shared = SpaceCloseCoordinator()
    private var operationInFlight = false

    private init() {}

    func close(_ space: DesktopSpace, manager: SpaceManager) async throws {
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

        if currentID == space.id {
            guard let destination = SpaceCloseNavigationPlan.adjacentSpace(to: space, in: manager.spaceNameDict) else {
                throw SpaceRemovalService.Failure.lastDesktop
            }
            let disposition = manager.switchToSpace(destination, forceInstant: true)
            guard disposition != .unavailable else {
                throw SpaceAPIError.operationFailed("Could not switch to an adjacent Space.")
            }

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
                throw SpaceAPIError.operationFailed("The adjacent Space switch did not finish.")
            }
        }

        try validate(space, manager: manager)
        try await SpaceRemovalService.shared.closeSpace(managedSpaceID: managedSpaceID)
    }

    private func validate(_ space: DesktopSpace, manager: SpaceManager) throws {
        guard !space.isFullscreen else { throw SpaceRemovalService.Failure.fullscreenSpace }
        guard !manager.pendingProgrammaticSpaceSwitches.values.contains(where: { $0.spaceID == space.id }) else {
            throw SpaceAPIError.operationFailed("Wait for the Space switch to finish before closing this Space.")
        }
        guard !manager.movedWindowsOriginalSpaces.values.contains(where: {
            $0.originalSpaceUUID == space.id || $0.currentSpaceUUID == space.id
        }) else {
            throw SpaceAPIError.operationFailed("Restore moved windows before closing this Space.")
        }
    }
}
