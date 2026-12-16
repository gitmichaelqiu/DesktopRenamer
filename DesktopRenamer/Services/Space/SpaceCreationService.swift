import AppKit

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

    /// Returns the managed Space ID. Callers should refresh their model before
    /// resolving the app-owned SpaceAPI identity for the new desktop.
    func createSpace() async throws -> UInt64 {
        try Task.checkCancellation()
        guard !operationInFlight else { throw Failure.operationInProgress }
        guard let baseline = snapshot(), !baseline.allIDs.isEmpty else {
            throw Failure.snapshotUnavailable
        }

        operationInFlight = true
        defer { operationInFlight = false }

        if SpaceCreationAvailability.usesMissionControlAutomation(
            on: ProcessInfo.processInfo.operatingSystemVersion
        ) {
            return try await createWithMissionControl(baseline: baseline)
        }

        let spaceID: UInt64
        do {
            spaceID = try NativeSpaceCreation.create()
        } catch NativeSpaceCreation.Failure.unavailable {
            return try await createWithMissionControl(baseline: baseline)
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

    private func createWithMissionControl(baseline: SpaceCreationSnapshot) async throws -> UInt64 {
        let session: MissionControlSpaceCreation.Session
        do {
            session = try await MissionControlSpaceCreation.submit(for: CGMainDisplayID())
        } catch MissionControlSpaceCreation.Failure.accessibilityRequired {
            throw Failure.accessibilityRequired
        } catch {
            throw Failure.controlsUnavailable
        }
        defer { session.closeIfNeeded() }

        var discovery = SpaceCreationDiscovery(baseline: baseline.allIDs)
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
        return SpaceCreationSnapshot(displays: displays)
    }
}
