import AppKit
import Foundation

extension SpaceManager {
    private static let displayDisconnectOrderStabilityDelay: TimeInterval = 0.35
    private static let displayDisconnectOrderStablePasses = 2
    private static let displayDisconnectOrderMaximumAttempts = 24

    /// Captures the last complete topology before a display is added. This is
    /// called before connectedDisplayUUIDs is refreshed so the original order
    /// remains available even if the first CGS update arrives before the screen
    /// notification.
    @discardableResult
    func prepareDisplayDisconnectSnapshotForTopologyChange() -> Set<String>? {
        let currentDisplayIDs = Set(SpaceHelper.getAllDisplayUUIDs().map { $0.uppercased() })
        let previousDisplayIDs = Set(connectedDisplayUUIDs.map { $0.uppercased() })
        guard !previousDisplayIDs.isEmpty,
              currentDisplayIDs != previousDisplayIDs else {
            return nil
        }

        DiagnosticEventLog.shared.record(
            subsystem: "SpaceManager",
            level: "info",
            "Display topology changed before refresh: previous=\(previousDisplayIDs.sorted()), current=\(currentDisplayIDs.sorted())"
        )

        cancelDisplayDisconnectOrderWork()
        guard restoreSpaceOrderAfterDisplayDisconnect else {
            if displayDisconnectSpaceOrderSnapshot != nil {
                clearDisplayDisconnectSpaceOrderSnapshot(reason: "automatic recovery is disabled")
            }
            return currentDisplayIDs
        }
        guard currentDisplayIDs.count > previousDisplayIDs.count,
              currentDisplayIDs.isSuperset(of: previousDisplayIDs) else {
            if currentDisplayIDs.isSubset(of: previousDisplayIDs) {
                recordLastPublishedOrderBeforeDisplayRemoval(
                    previousDisplayIDs: previousDisplayIDs
                )
            }
            return currentDisplayIDs
        }
        guard displayDisconnectSpaceOrderSnapshot == nil,
              let stableDisplaySpaceOrder,
              stableDisplaySpaceOrder.version == StableDisplaySpaceOrder.currentVersion,
              Set(stableDisplaySpaceOrder.displayIDs.map { $0.uppercased() }) == previousDisplayIDs,
              isCompleteDisplaySpaceOrder(stableDisplaySpaceOrder.spaces, displayIDs: previousDisplayIDs),
              hasSafeBootIdentity(for: stableDisplaySpaceOrder.spaces, bootSessionID: stableDisplaySpaceOrder.bootSessionID) else {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceManager",
                level: "warning",
                "Could not save pre-connect desktop order: stable order unavailable or does not match the previous display topology"
            )
            return currentDisplayIDs
        }

        let snapshot = DisplayDisconnectSpaceOrderSnapshot(
            displayIDs: previousDisplayIDs,
            spaces: stableDisplaySpaceOrder.spaces,
            bootSessionID: stableDisplaySpaceOrder.bootSessionID
        )
        displayDisconnectSpaceOrderSnapshot = snapshot
        persistDisplayDisconnectSpaceOrderSnapshot()
        DiagnosticEventLog.shared.record(
            subsystem: "SpaceManager",
            level: "info",
            "Saved the per-display desktop order before a display was added"
        )
        return currentDisplayIDs
    }

    private func recordLastPublishedOrderBeforeDisplayRemoval(previousDisplayIDs: Set<String>) {
        guard var snapshot = displayDisconnectSpaceOrderSnapshot,
              Set(snapshot.baselineDisplayIDs.map { $0.uppercased() }).isStrictSubset(of: previousDisplayIDs) else {
            return
        }
        let spaces = spaceNameDict
        guard Set(spaces.map { $0.displayID.uppercased() }) == previousDisplayIDs else { return }
        guard DisplayDisconnectSpaceOrderPlanner.containsBaselineSpaces(
            snapshot: snapshot,
            currentSpaces: spaces
        ) else {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceManager",
                level: "warning",
                "Could not record moved desktops before display removal: baseline identities were missing, ambiguous, or additional desktops were on an existing display"
            )
            return
        }

        let regularSpaces = spaces.filter { !$0.isFullscreen }
        let originalDisplayByAPIID = Dictionary(uniqueKeysWithValues: snapshot.baselineSpaces
            .filter { !$0.isFullscreen }
            .map { ($0.spaceAPIID, $0.displayID.uppercased()) })
        snapshot.movedSpaceAPIIDs.formUnion(regularSpaces.compactMap { space in
            guard let originalDisplayID = originalDisplayByAPIID[space.spaceAPIID],
                  originalDisplayID != space.displayID.uppercased() else {
                return nil
            }
            return space.spaceAPIID
        })
        snapshot.lastObservedSpaces = spaces
        displayDisconnectSpaceOrderSnapshot = snapshot
        persistDisplayDisconnectSpaceOrderSnapshot()
        DiagnosticEventLog.shared.record(
            subsystem: "SpaceManager",
            level: "info",
            "Recorded desktops moved across displays before removal: moved=\(snapshot.movedSpaceAPIIDs.sorted())"
        )
    }

    func cancelDisplayDisconnectOrderWork() {
        displayDisconnectOrderGeneration += 1
        displayDisconnectOrderWorkItem?.cancel()
        displayDisconnectOrderWorkItem = nil
    }

    func persistDisplayDisconnectSpaceOrderSnapshot() {
        guard let displayDisconnectSpaceOrderSnapshot,
              let data = try? JSONEncoder().encode(displayDisconnectSpaceOrderSnapshot) else {
            UserDefaults.standard.removeObject(forKey: Self.displayDisconnectSpaceOrderSnapshotKey)
            return
        }
        UserDefaults.standard.set(data, forKey: Self.displayDisconnectSpaceOrderSnapshotKey)
    }

    private func persistStableDisplaySpaceOrder() {
        guard let stableDisplaySpaceOrder,
              let data = try? JSONEncoder().encode(stableDisplaySpaceOrder) else {
            UserDefaults.standard.removeObject(forKey: Self.stableDisplaySpaceOrderKey)
            return
        }
        UserDefaults.standard.set(data, forKey: Self.stableDisplaySpaceOrderKey)
    }

    /// Called after a complete CGS reconciliation. A short repeated read
    /// confirms that the topology and ordering are stable before either
    /// recording a moved desktop or invoking macOS's rearrangement operation.
    func observeDisplayDisconnectOrder(_ spaces: [DesktopSpace]) {
        guard !isRestoringDisplaySpaceOrder else { return }
        let currentDisplayIDs = Set(SpaceHelper.getAllDisplayUUIDs().map { $0.uppercased() })
        guard !currentDisplayIDs.isEmpty,
              currentDisplayIDs == Set(connectedDisplayUUIDs.map { $0.uppercased() }),
              currentDisplayIDs == Set(spaces.map { $0.displayID.uppercased() }) else {
            return
        }

        guard let snapshot = displayDisconnectSpaceOrderSnapshot else {
            rememberStableDisplaySpaceOrder(spaces, displayIDs: currentDisplayIDs)
            return
        }

        let baselineDisplayIDs = Set(snapshot.baselineDisplayIDs.map { $0.uppercased() })
        guard currentDisplayIDs.isSuperset(of: baselineDisplayIDs) else {
            clearDisplayDisconnectSpaceOrderSnapshot(reason: "the display topology changed in an unsupported way")
            return
        }
        scheduleDisplayDisconnectOrderStabilization()
    }

    private func rememberStableDisplaySpaceOrder(_ spaces: [DesktopSpace], displayIDs: Set<String>) {
        guard isCompleteDisplaySpaceOrder(spaces, displayIDs: displayIDs) else { return }

        let snapshot = StableDisplaySpaceOrder(
            displayIDs: displayIDs,
            spaces: spaces,
            bootSessionID: currentBootSessionID
        )
        guard stableDisplaySpaceOrder?.displayIDs != snapshot.displayIDs
                || stableDisplaySpaceOrder?.spaces != snapshot.spaces
                || stableDisplaySpaceOrder?.bootSessionID != snapshot.bootSessionID else {
            return
        }
        stableDisplaySpaceOrder = snapshot
        persistStableDisplaySpaceOrder()
    }

    private func isCompleteDisplaySpaceOrder(_ spaces: [DesktopSpace], displayIDs: Set<String>) -> Bool {
        guard !displayIDs.isEmpty,
              Set(spaces.map { $0.displayID.uppercased() }) == displayIDs else {
            return false
        }
        let regularSpaces = spaces.filter { !$0.isFullscreen }
        let regularAPIIDs = regularSpaces.map(\.spaceAPIID)
        return !regularSpaces.isEmpty
            && regularAPIIDs.allSatisfy { !$0.isEmpty }
            && Set(regularAPIIDs).count == regularAPIIDs.count
    }

    private func hasSafeBootIdentity(for spaces: [DesktopSpace], bootSessionID: String?) -> Bool {
        if let bootSessionID,
           let currentBootSessionID,
           bootSessionID.uppercased() == currentBootSessionID.uppercased() {
            return true
        }
        return spaces.filter { !$0.isFullscreen }.allSatisfy { $0.persistentID != nil }
    }

    private func scheduleDisplayDisconnectOrderStabilization() {
        guard displayDisconnectOrderWorkItem == nil else { return }
        displayDisconnectOrderGeneration += 1
        runDisplayDisconnectOrderStabilization(
            generation: displayDisconnectOrderGeneration,
            attempt: 0,
            previousFingerprint: nil,
            stablePasses: 0
        )
    }

    private func runDisplayDisconnectOrderStabilization(
        generation: Int,
        attempt: Int,
        previousFingerprint: String?,
        stablePasses: Int
    ) {
        guard generation == displayDisconnectOrderGeneration,
              displayDisconnectSpaceOrderSnapshot != nil else {
            return
        }
        guard attempt < Self.displayDisconnectOrderMaximumAttempts else {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceManager",
                level: "warning",
                "Display-space order recovery stopped waiting for a stable WindowServer snapshot"
            )
            displayDisconnectOrderWorkItem = nil
            return
        }

        let workItem = DispatchWorkItem { [weak self] in
            guard let self,
                  generation == self.displayDisconnectOrderGeneration,
                  let snapshot = self.displayDisconnectSpaceOrderSnapshot else {
                return
            }
            self.displayDisconnectOrderWorkItem = nil

            guard !self.isSystemSleeping else { return }
            guard !self.isInWakeCoolingPeriod else {
                self.runDisplayDisconnectOrderStabilization(
                    generation: generation,
                    attempt: attempt,
                    previousFingerprint: nil,
                    stablePasses: 0
                )
                return
            }
            guard !SpaceHelper.isSwitching,
                  !SpaceHelper.isDragging,
                  let state = SpaceHelper.getSystemState() else {
                self.runDisplayDisconnectOrderStabilization(
                    generation: generation,
                    attempt: attempt + 1,
                    previousFingerprint: nil,
                    stablePasses: 0
                )
                return
            }

            let screenDisplayIDs = Set(SpaceHelper.getAllDisplayUUIDs().map { $0.uppercased() })
            let connectedDisplayIDs = Set(self.connectedDisplayUUIDs.map { $0.uppercased() })
            let stateDisplayIDs = Set(state.spaces.map { $0.displayID.uppercased() })
            guard screenDisplayIDs == connectedDisplayIDs,
                  stateDisplayIDs == connectedDisplayIDs,
                  let identifiedSpaces = self.identifyDisplayDisconnectSpaces(
                    state.spaces,
                    previousSpaces: self.spaceNameDict,
                    snapshotBootSessionID: snapshot.bootSessionID
                  ) else {
                self.runDisplayDisconnectOrderStabilization(
                    generation: generation,
                    attempt: attempt + 1,
                    previousFingerprint: nil,
                    stablePasses: 0
                )
                return
            }

            let fingerprint = identifiedSpaces.map {
                "\($0.displayID.uppercased())|\($0.id)|\($0.isFullscreen)|\($0.spaceAPIID)"
            }.joined(separator: ";")
            let nextStablePasses = fingerprint == previousFingerprint ? stablePasses + 1 : 1
            guard nextStablePasses >= Self.displayDisconnectOrderStablePasses else {
                self.runDisplayDisconnectOrderStabilization(
                    generation: generation,
                    attempt: attempt + 1,
                    previousFingerprint: fingerprint,
                    stablePasses: nextStablePasses
                )
                return
            }

            self.finishStableDisplayDisconnectObservation(
                identifiedSpaces,
                displayIDs: connectedDisplayIDs,
                snapshot: snapshot
            )
        }

        displayDisconnectOrderWorkItem = workItem
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.displayDisconnectOrderStabilityDelay,
            execute: workItem
        )
    }

    private func identifyDisplayDisconnectSpaces(
        _ observedSpaces: [DesktopSpace],
        previousSpaces: [DesktopSpace],
        snapshotBootSessionID: String?
    ) -> [DesktopSpace]? {
        let priorByPersistentID = Dictionary(grouping: previousSpaces.compactMap { space -> (String, DesktopSpace)? in
            guard !space.isFullscreen, let persistentID = space.persistentID else { return nil }
            return (persistentID.uppercased(), space)
        }, by: { $0.0 })
        let priorByManagedID = Dictionary(grouping: previousSpaces.filter { !$0.isFullscreen }, by: \.id)
        let sameBootAsSnapshot = snapshotBootSessionID != nil
            && currentBootSessionID != nil
            && snapshotBootSessionID?.uppercased() == currentBootSessionID?.uppercased()

        return observedSpaces.map { observed in
            var identified = observed
            if observed.isFullscreen {
                identified.spaceAPIID = "FULLSCREEN|\(observed.displayID.uppercased())|\(observed.id)"
                return identified
            }

            if let persistentID = observed.persistentID?.uppercased(),
               let matches = priorByPersistentID[persistentID],
               matches.count == 1 {
                identified.spaceAPIID = matches[0].1.spaceAPIID
                return identified
            }

            guard sameBootAsSnapshot,
                  let matches = priorByManagedID[observed.id],
                  matches.count == 1,
                  matches[0].persistentID == nil || observed.persistentID == nil else {
                identified.spaceAPIID = "UNMATCHED|\(observed.displayID.uppercased())|\(observed.id)"
                return identified
            }
            identified.spaceAPIID = matches[0].spaceAPIID
            return identified
        }
    }

    private func finishStableDisplayDisconnectObservation(
        _ spaces: [DesktopSpace],
        displayIDs: Set<String>,
        snapshot originalSnapshot: DisplayDisconnectSpaceOrderSnapshot
    ) {
        guard var snapshot = displayDisconnectSpaceOrderSnapshot,
              snapshot.baselineSpaces == originalSnapshot.baselineSpaces else {
            return
        }
        let baselineDisplayIDs = Set(snapshot.baselineDisplayIDs.map { $0.uppercased() })

        if displayIDs == baselineDisplayIDs {
            restoreDisplayDisconnectSpaceOrder(snapshot: snapshot, currentSpaces: spaces)
            return
        }
        guard displayIDs.isSuperset(of: baselineDisplayIDs) else {
            clearDisplayDisconnectSpaceOrderSnapshot(reason: "the connected displays no longer match the saved topology")
            return
        }

        guard DisplayDisconnectSpaceOrderPlanner.containsBaselineSpaces(
            snapshot: snapshot,
            currentSpaces: spaces
        ) else {
            clearDisplayDisconnectSpaceOrderSnapshot(reason: "a baseline desktop was missing or ambiguous, or a new desktop appeared on an existing display")
            return
        }

        if DisplayDisconnectSpaceOrderPlanner.hasSameDisplayReorder(
            from: snapshot.lastObservedSpaces,
            to: spaces
        ) {
            clearDisplayDisconnectSpaceOrderSnapshot(reason: "a same-display desktop reorder was detected")
            return
        }

        let baselineSpaces = snapshot.baselineSpaces.filter { !$0.isFullscreen }
        let currentSpaces = spaces.filter { !$0.isFullscreen }
        let originalDisplayByAPIID = Dictionary(uniqueKeysWithValues: baselineSpaces.map {
            ($0.spaceAPIID, $0.displayID.uppercased())
        })
        snapshot.movedSpaceAPIIDs.formUnion(currentSpaces.compactMap { space in
            guard let originalDisplayID = originalDisplayByAPIID[space.spaceAPIID],
                  originalDisplayID != space.displayID.uppercased() else {
                return nil
            }
            return space.spaceAPIID
        })
        snapshot.lastObservedSpaces = spaces
        displayDisconnectSpaceOrderSnapshot = snapshot
        persistDisplayDisconnectSpaceOrderSnapshot()
    }

    private func restoreDisplayDisconnectSpaceOrder(
        snapshot: DisplayDisconnectSpaceOrderSnapshot,
        currentSpaces: [DesktopSpace]
    ) {
        guard hasSafeBootIdentity(for: snapshot.baselineSpaces, bootSessionID: snapshot.bootSessionID) else {
            clearDisplayDisconnectSpaceOrderSnapshot(reason: "desktop identities cannot be verified after restart")
            return
        }

        switch DisplayDisconnectSpaceOrderPlanner.nextMove(
            snapshot: snapshot,
            currentSpaces: currentSpaces,
            currentDisplayIDs: Set(SpaceHelper.getAllDisplayUUIDs().map { $0.uppercased() })
        ) {
        case .complete:
            finishDisplayDisconnectSpaceOrderRecovery(reason: "the original desktop order is already present")
        case .skip(let reason):
            clearDisplayDisconnectSpaceOrderSnapshot(reason: reason)
        case .move(let displayID, let sourceID, let targetID, let orderedSpaceIDs):
            isRestoringDisplaySpaceOrder = true
            let completion: (SpaceRearrangementService.Result) -> Void = { [weak self] result in
                guard let self else { return }
                self.isRestoringDisplaySpaceOrder = false
                switch result {
                case .success:
                    self.scheduleDisplayDisconnectOrderStabilization()
                case .failure(let message):
                    self.clearDisplayDisconnectSpaceOrderSnapshot(reason: message)
                }
            }

            if let targetID {
                SpaceRearrangementService.shared.rearrange(
                    sourceID: sourceID,
                    before: targetID,
                    orderedSpaceIDs: orderedSpaceIDs,
                    displayID: displayID,
                    completion: completion
                )
            } else {
                SpaceRearrangementService.shared.rearrangeToEnd(
                    sourceID: sourceID,
                    orderedSpaceIDs: orderedSpaceIDs,
                    displayID: displayID,
                    completion: completion
                )
            }
        }
    }

    private func finishDisplayDisconnectSpaceOrderRecovery(reason: String) {
        clearDisplayDisconnectSpaceOrderSnapshot(reason: reason)
        refreshSpaceState()
    }

    func clearDisplayDisconnectSpaceOrderSnapshot(reason: String) {
        cancelDisplayDisconnectOrderWork()
        displayDisconnectSpaceOrderSnapshot = nil
        isRestoringDisplaySpaceOrder = false
        persistDisplayDisconnectSpaceOrderSnapshot()
        DiagnosticEventLog.shared.record(
            subsystem: "SpaceManager",
            level: "info",
            "Display-space order recovery ended: \(reason)"
        )
    }
}
