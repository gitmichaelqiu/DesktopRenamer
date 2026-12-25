import AppKit

struct SpaceCreationDisplay: Identifiable, Hashable {
    let id: String
    let cgDisplayID: CGDirectDisplayID
    let name: String
}

/// Creates a desktop on the display chosen by macOS and verifies its presence.
@MainActor
final class SpaceCreationService {
    static let shared = SpaceCreationService()

    enum Failure: Error {
        case operationInProgress
        case snapshotUnavailable
        case accessibilityRequired
        case controlsUnavailable
        case creationFailed
        // The native operation may have created a desktop even without a
        // usable result. Callers should refresh before offering another attempt.
        case creationUnconfirmed(spaceID: UInt64?)
    }

    private var operationInFlight = false

    private init() {}

    static func connectedDisplays() -> [SpaceCreationDisplay] {
        NSScreen.screens.compactMap { screen in
            guard let displayID = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? CGDirectDisplayID,
            let uuid = SpaceHelper.displayUUID(for: displayID) else {
                return nil
            }
            return SpaceCreationDisplay(
                id: uuid,
                cgDisplayID: displayID,
                name: screen.localizedName
            )
        }
    }

    /// Returns the managed Space ID. Callers should refresh their model before
    /// resolving the app-owned SpaceAPI identity for the new desktop.
    func createSpace() async throws -> UInt64 {
        try await createSpace(on: nil)
    }

    /// Creates a desktop on the chosen display. Explicit targeting uses
    /// Mission Control when multiple displays are connected because the
    /// native bridge does not accept a display identifier.
    func createSpace(on targetDisplay: SpaceCreationDisplay?) async throws -> UInt64 {
        try Task.checkCancellation()
        guard !operationInFlight else { throw Failure.operationInProgress }
        guard let baseline = snapshot(), !baseline.allIDs.isEmpty else {
            throw Failure.snapshotUnavailable
        }

        operationInFlight = true
        defer { operationInFlight = false }

        let displayID = NSScreen.screensHaveSeparateSpaces
            ? (targetDisplay?.cgDisplayID ?? CGMainDisplayID()) : CGMainDisplayID()
        guard let targetDisplayUUID = SpaceHelper.displayUUID(for: displayID).map({
            SpaceHelper.normalizeDisplayID($0, mainUUID: SpaceHelper.getMainDisplayUUID())
        }) else { throw Failure.snapshotUnavailable }
        let requiresMissionControl = SpaceCreationAvailability.usesMissionControlAutomation(
            on: ProcessInfo.processInfo.operatingSystemVersion
        ) || (targetDisplay != nil && NSScreen.screens.count > 1)

        if requiresMissionControl {
            return try await createWithMissionControl(
                baseline: baseline,
                displayID: displayID,
                displayUUID: targetDisplayUUID
            )
        }

        let spaceID: UInt64
        do {
            spaceID = try NativeSpaceCreation.create()
        } catch NativeSpaceCreation.Failure.unavailable {
            return try await createWithMissionControl(
                baseline: baseline,
                displayID: displayID,
                displayUUID: targetDisplayUUID
            )
        } catch NativeSpaceCreation.Failure.creationUnconfirmed {
            throw Failure.creationUnconfirmed(spaceID: nil)
        } catch {
            throw Failure.creationFailed
        }

        // Once submitted, keep verifying even if the caller is cancelled.
        // Retrying creation could otherwise produce duplicate desktops.
        var verification = SpaceCreationVerification(spaceID: spaceID, baseline: baseline.allIDs)
        for attempt in 0..<20 {
            switch verification.observe(snapshot: snapshot()) {
            case .confirmed:
                return spaceID
            case .existingSpace, .invalidSpaceID:
                throw Failure.creationUnconfirmed(spaceID: spaceID)
            case .pending:
                if attempt < 19 {
                    await withCheckedContinuation { continuation in
                        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) {
                            continuation.resume()
                        }
                    }
                }
            }
        }
        throw Failure.creationUnconfirmed(spaceID: spaceID)
    }

    private func createWithMissionControl(
        baseline: SpaceCreationSnapshot,
        displayID: CGDirectDisplayID,
        displayUUID: String?
    ) async throws -> UInt64 {
        let session: MissionControlSpaceCreation.Session
        do {
            session = try await MissionControlSpaceCreation.submit(for: displayID)
        } catch MissionControlSpaceCreation.Failure.accessibilityRequired {
            throw Failure.accessibilityRequired
        } catch MissionControlSpaceCreation.Failure.submissionUnconfirmed {
            throw Failure.creationUnconfirmed(spaceID: nil)
        } catch {
            throw Failure.controlsUnavailable
        }
        defer { session.closeIfNeeded() }

        var discovery = SpaceCreationDiscovery(
            baseline: baseline.allIDs,
            targetDisplayID: displayUUID
        )
        for attempt in 0..<50 {
            switch discovery.observe(snapshot: snapshot()) {
            case .confirmed(let spaceID):
                return spaceID
            case .ambiguous:
                throw Failure.creationUnconfirmed(spaceID: nil)
            case .pending:
                if attempt < 49 { await waitForLayout() }
            }
        }
        throw Failure.creationUnconfirmed(spaceID: nil)
    }

    private func waitForLayout() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) {
                continuation.resume()
            }
        }
    }

    private func snapshot() -> SpaceCreationSnapshot? {
        guard let displays = CGSCopyManagedDisplaySpaces(_CGSDefaultConnection()) as? [NSDictionary] else {
            return nil
        }
        let mainDisplayUUID = SpaceHelper.getMainDisplayUUID()
        return SpaceCreationSnapshot(displays: displays) { displayID in
            SpaceHelper.normalizeDisplayID(displayID, mainUUID: mainDisplayUUID)
        }
    }
}
