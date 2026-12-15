import Foundation

/// The native creation bridge is rejected for third-party clients on macOS 27.3.
enum SpaceCreationAvailability {
    static func supportsProgrammaticCreation(on version: OperatingSystemVersion) -> Bool {
        if version.majorVersion != 27 { return version.majorVersion < 27 }
        return version.minorVersion < 3
    }
}

/// A single WindowServer observation, including fullscreen Spaces in the baseline.
struct SpaceCreationSnapshot {
    let allIDs: Set<UInt64>
    let desktopIDs: Set<UInt64>

    init?(displays: [NSDictionary]) {
        guard !displays.isEmpty else { return nil }
        var allIDs = Set<UInt64>()
        var desktopIDs = Set<UInt64>()

        for display in displays {
            guard let spaces = display["Spaces"] as? [[String: Any]] else { return nil }
            for space in spaces {
                let rawID = space["ManagedSpaceID"]
                let id = (rawID as? NSNumber).flatMap { UInt64($0.stringValue) }
                    ?? (rawID as? String).flatMap(UInt64.init)
                guard let id, id > 0 else { return nil }
                allIDs.insert(id)
                if space["TileLayoutManager"] == nil {
                    desktopIDs.insert(id)
                }
            }
        }

        self.allIDs = allIDs
        self.desktopIDs = desktopIDs
    }
}

/// Requires consecutive observations of the exact ID returned by the creation operation.
struct SpaceCreationVerification {
    enum State: Equatable {
        case pending
        case confirmed
        case existingSpace
        case invalidSpaceID
    }

    private let baseline: Set<UInt64>
    private let spaceID: UInt64
    private var consecutiveObservations = 0

    init(spaceID: UInt64, baseline: Set<UInt64>) {
        self.spaceID = spaceID
        self.baseline = baseline
    }

    mutating func observe(snapshot: SpaceCreationSnapshot?) -> State {
        guard spaceID > 0 else { return .invalidSpaceID }
        guard !baseline.contains(spaceID) else { return .existingSpace }
        guard snapshot?.desktopIDs.contains(spaceID) == true else {
            consecutiveObservations = 0
            return .pending
        }
        consecutiveObservations += 1
        return consecutiveObservations >= 2 ? .confirmed : .pending
    }
}
