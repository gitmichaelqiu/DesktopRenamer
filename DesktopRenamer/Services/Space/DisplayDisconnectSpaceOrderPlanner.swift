import Foundation

struct DisplayDisconnectSpaceOrderSnapshot: Codable {
    static let currentVersion = 1

    let version: Int
    let baselineDisplayIDs: [String]
    let baselineSpaces: [DesktopSpace]
    let bootSessionID: String?
    var lastObservedSpaces: [DesktopSpace]
    var movedSpaceAPIIDs: Set<String>

    init(displayIDs: Set<String>, spaces: [DesktopSpace], bootSessionID: String? = nil) {
        version = Self.currentVersion
        baselineDisplayIDs = displayIDs.map { $0.uppercased() }.sorted()
        baselineSpaces = spaces
        self.bootSessionID = bootSessionID?.uppercased()
        lastObservedSpaces = spaces
        movedSpaceAPIIDs = []
    }
}

struct StableDisplaySpaceOrder: Codable {
    static let currentVersion = 1

    let version: Int
    let displayIDs: [String]
    let spaces: [DesktopSpace]
    let bootSessionID: String?

    init(displayIDs: Set<String>, spaces: [DesktopSpace], bootSessionID: String?) {
        version = Self.currentVersion
        self.displayIDs = displayIDs.map { $0.uppercased() }.sorted()
        self.spaces = spaces
        self.bootSessionID = bootSessionID?.uppercased()
    }
}

enum DisplayDisconnectSpaceOrderPlan {
    case complete
    case skip(String)
    case move(
        displayID: String,
        sourceID: String,
        targetID: String?,
        orderedSpaceIDs: [String]
    )
}

enum DisplayDisconnectSpaceOrderPlanner {
    /// The system can create a desktop for a newly connected display. Treat
    /// those desktops as topology additions while checking that every desktop
    /// from the saved baseline still has one unambiguous identity.
    static func containsBaselineSpaces(
        snapshot: DisplayDisconnectSpaceOrderSnapshot,
        currentSpaces: [DesktopSpace]
    ) -> Bool {
        let baselineDisplayIDs = Set(snapshot.baselineDisplayIDs.map { $0.uppercased() })
        let currentDisplayIDs = Set(currentSpaces.map { $0.displayID.uppercased() })
        guard !baselineDisplayIDs.isEmpty,
              currentDisplayIDs.isSuperset(of: baselineDisplayIDs) else {
            return false
        }

        let baselineIDs = snapshot.baselineSpaces
            .filter { !$0.isFullscreen }
            .map(\.spaceAPIID)
        let baselineIDSet = Set(baselineIDs)
        let currentRegularSpaces = currentSpaces.filter { !$0.isFullscreen }
        let currentIDs = currentRegularSpaces.map(\.spaceAPIID)
        guard !baselineIDSet.isEmpty,
              baselineIDSet.count == baselineIDs.count,
              Set(currentIDs).count == currentIDs.count,
              baselineIDSet.isSubset(of: Set(currentIDs)) else {
            return false
        }

        let addedDisplayIDs = currentDisplayIDs.subtracting(baselineDisplayIDs)
        return currentRegularSpaces
            .filter { !baselineIDSet.contains($0.spaceAPIID) }
            .allSatisfy { addedDisplayIDs.contains($0.displayID.uppercased()) }
    }

    static func nextMove(
        snapshot: DisplayDisconnectSpaceOrderSnapshot,
        currentSpaces: [DesktopSpace],
        currentDisplayIDs: Set<String>
    ) -> DisplayDisconnectSpaceOrderPlan {
        guard snapshot.version == DisplayDisconnectSpaceOrderSnapshot.currentVersion else {
            return .skip("unsupported snapshot version")
        }

        let baselineDisplayIDs = Set(snapshot.baselineDisplayIDs.map { $0.uppercased() })
        let normalizedCurrentDisplayIDs = Set(currentDisplayIDs.map { $0.uppercased() })
        guard !baselineDisplayIDs.isEmpty,
              baselineDisplayIDs == normalizedCurrentDisplayIDs else {
            return .skip("display topology does not match the saved baseline")
        }

        let stateDisplayIDs = Set(currentSpaces.map { $0.displayID.uppercased() })
        guard stateDisplayIDs == normalizedCurrentDisplayIDs else {
            return .skip("space state does not cover the connected displays")
        }

        let baselineSpaces = snapshot.baselineSpaces.filter { !$0.isFullscreen }
        let currentRegularSpaces = currentSpaces.filter { !$0.isFullscreen }
        let baselineIDs = baselineSpaces.map(\.spaceAPIID)
        let currentIDs = currentRegularSpaces.map(\.spaceAPIID)
        guard Set(baselineIDs).count == baselineIDs.count,
              Set(currentIDs).count == currentIDs.count else {
            return .skip("space identities are not unique")
        }
        guard Set(baselineIDs) == Set(currentIDs) else {
            return .skip("desktop identities changed since the baseline")
        }

        let currentByAPIID = Dictionary(uniqueKeysWithValues: currentRegularSpaces.map {
            ($0.spaceAPIID, $0)
        })
        guard baselineSpaces.allSatisfy({ baseline in
            currentByAPIID[baseline.spaceAPIID]?.displayID.uppercased() == baseline.displayID.uppercased()
        }) else {
            return .skip("desktops did not return to their original displays")
        }

        let movedIDs = snapshot.movedSpaceAPIIDs.intersection(Set(baselineIDs))

        for displayID in snapshot.baselineDisplayIDs {
            let normalizedDisplayID = displayID.uppercased()
            let expectedOrder = baselineSpaces
                .filter { $0.displayID.uppercased() == normalizedDisplayID }
                .map(\.spaceAPIID)
            let currentOrder = currentRegularSpaces
                .filter { $0.displayID.uppercased() == normalizedDisplayID }
                .map(\.spaceAPIID)
            let returnedIDs = Set(expectedOrder).intersection(movedIDs)
            // This display may have no recorded moved Spaces if it disconnects
            // before a stable attached-state sample, even if another display
            // has recorded moves. Compare it against the saved order instead
            // of treating no recorded moves here as proof that it is correct.
            // When moved Spaces are known here, keep the stationary-space safeguard.
            let repairableIDs = returnedIDs.isEmpty ? Set(expectedOrder) : returnedIDs

            // macOS can return multiple desktops from an external display in
            // a different relative order. Only stationary desktops are a
            // reliable guard against an unrelated reorder while connected;
            // moved desktops are placed back into their baseline order below.
            guard currentOrder.filter({ !repairableIDs.contains($0) })
                == expectedOrder.filter({ !repairableIDs.contains($0) }) else {
                return .skip("the relative order changed while the display was connected")
            }

            guard currentOrder != expectedOrder else { continue }
            guard let mismatchIndex = expectedOrder.indices.reversed().first(where: {
                currentOrder[$0] != expectedOrder[$0]
            }) else {
                return .skip("the ordering mismatch is not a repairable desktop")
            }

            let expectedAPIID = expectedOrder[mismatchIndex]
            let observedAPIID = currentOrder[mismatchIndex]
            let sourceAPIID: String
            if repairableIDs.contains(expectedAPIID) {
                sourceAPIID = expectedAPIID
            } else if repairableIDs.contains(observedAPIID) {
                sourceAPIID = observedAPIID
            } else {
                return .skip("the ordering mismatch is not a repairable desktop")
            }
            guard let sourceSpace = currentByAPIID[sourceAPIID] else {
                return .skip("the repairable desktop is no longer available")
            }

            guard let sourceOrderIndex = expectedOrder.firstIndex(of: sourceAPIID) else {
                return .skip("the repairable desktop is missing from the original order")
            }
            let nextExpectedAPIID = expectedOrder.dropFirst(sourceOrderIndex + 1).first
            let displaySpaces = currentSpaces
                .filter { $0.displayID.uppercased() == normalizedDisplayID }
            let orderedSpaceIDs = displaySpaces.map(\.id)
            let targetID: String?
            if let nextExpectedAPIID {
                targetID = currentByAPIID[nextExpectedAPIID]?.id
            } else {
                // Keep fullscreen Spaces in the native order while placing a
                // desktop at the end of the regular-desktop sequence.
                let remainingIDs = orderedSpaceIDs.filter { $0 != sourceSpace.id }
                let remainingRegularIDs = Set(displaySpaces
                    .filter { !$0.isFullscreen && $0.id != sourceSpace.id }
                    .map(\.id))
                if let lastRegularIndex = remainingIDs.lastIndex(where: remainingRegularIDs.contains),
                   lastRegularIndex + 1 < remainingIDs.count {
                    targetID = remainingIDs[lastRegularIndex + 1]
                } else {
                    targetID = nil
                }
            }
            guard orderedSpaceIDs.contains(sourceSpace.id),
                  targetID.map(orderedSpaceIDs.contains) ?? true else {
                return .skip("the move target is no longer available")
            }

            return .move(
                displayID: normalizedDisplayID,
                sourceID: sourceSpace.id,
                targetID: targetID,
                orderedSpaceIDs: orderedSpaceIDs
            )
        }

        return .complete
    }

    static func hasSameDisplayReorder(
        from previousSpaces: [DesktopSpace],
        to currentSpaces: [DesktopSpace]
    ) -> Bool {
        let previousByDisplay = Dictionary(
            grouping: previousSpaces.filter { !$0.isFullscreen },
            by: { $0.displayID.uppercased() }
        )
        let currentByDisplay = Dictionary(
            grouping: currentSpaces.filter { !$0.isFullscreen },
            by: { $0.displayID.uppercased() }
        )

        for displayID in Set(previousByDisplay.keys).intersection(currentByDisplay.keys) {
            let previousIDs = previousByDisplay[displayID, default: []].map(\.spaceAPIID)
            let currentIDs = currentByDisplay[displayID, default: []].map(\.spaceAPIID)
            let commonIDs = Set(previousIDs).intersection(currentIDs)
            guard commonIDs.count > 1 else { continue }
            if previousIDs.filter(commonIDs.contains) != currentIDs.filter(commonIDs.contains) {
                return true
            }
        }

        return false
    }
}
