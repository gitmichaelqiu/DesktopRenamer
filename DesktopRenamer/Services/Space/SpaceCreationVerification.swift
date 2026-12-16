import Foundation

/// Selects the creation route that is supported by the current macOS release.
enum SpaceCreationAvailability {
    static func usesMissionControlAutomation(on version: OperatingSystemVersion) -> Bool {
        if version.majorVersion != 27 { return version.majorVersion > 27 }
        return version.minorVersion >= 3
    }
}

/// Discovers a desktop when Mission Control does not return its ID.
struct SpaceCreationDiscovery {
    enum State: Equatable {
        case pending
        case confirmed(UInt64)
        case ambiguous
    }

    private let baseline: Set<UInt64>
    private let targetDisplayID: String?
    private var candidate: UInt64?
    private var consecutiveObservations = 0

    init(baseline: Set<UInt64>, targetDisplayID: String? = nil) {
        self.baseline = baseline
        self.targetDisplayID = targetDisplayID?.uppercased()
    }

    mutating func observe(snapshot: SpaceCreationSnapshot?) -> State {
        guard let snapshot else {
            candidate = nil
            consecutiveObservations = 0
            return .pending
        }
        guard baseline.isSubset(of: snapshot.allIDs) else { return .ambiguous }
        let newIDs = snapshot.allIDs.subtracting(baseline)
        guard newIDs.count <= 1 else { return .ambiguous }
        guard let id = newIDs.first, snapshot.desktopIDs.contains(id) else {
            candidate = nil
            consecutiveObservations = 0
            return .pending
        }
        if let targetDisplayID,
           snapshot.displayIDsBySpaceID[id] != targetDisplayID {
            return .ambiguous
        }
        if candidate == id {
            consecutiveObservations += 1
        } else {
            candidate = id
            consecutiveObservations = 1
        }
        return consecutiveObservations >= 2 ? .confirmed(id) : .pending
    }
}

/// A single WindowServer observation, including fullscreen Spaces in the baseline.
struct SpaceCreationSnapshot {
    let allIDs: Set<UInt64>
    let desktopIDs: Set<UInt64>
    let displayIDsBySpaceID: [UInt64: String]

    init?(displays: [NSDictionary], normalizeDisplayID: (String) -> String = { $0.uppercased() }) {
        guard !displays.isEmpty else { return nil }
        var allIDs = Set<UInt64>()
        var desktopIDs = Set<UInt64>()
        var displayIDsBySpaceID: [UInt64: String] = [:]

        for display in displays {
            guard let spaces = display["Spaces"] as? [[String: Any]] else { return nil }
            let displayID = (display["Display Identifier"] as? String).map(normalizeDisplayID)
            for space in spaces {
                let rawID = space["ManagedSpaceID"]
                let id = (rawID as? NSNumber).flatMap { UInt64($0.stringValue) }
                    ?? (rawID as? String).flatMap(UInt64.init)
                guard let id, id > 0 else { return nil }
                allIDs.insert(id)
                if let displayID {
                    displayIDsBySpaceID[id] = displayID
                }
                if space["TileLayoutManager"] == nil {
                    desktopIDs.insert(id)
                }
            }
        }

        self.allIDs = allIDs
        self.desktopIDs = desktopIDs
        self.displayIDsBySpaceID = displayIDsBySpaceID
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
