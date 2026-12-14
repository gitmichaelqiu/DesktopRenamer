import Foundation

extension SpaceManager {
    func displayIDsInPreferredOrder(_ displayIDs: [String]) -> [String] {
        let mainDisplayID = SpaceHelper.getMainDisplayUUID()
        switch displayOrderMode {
        case .automatic:
            return DisplayOrderResolver.automaticOrder(
                for: displayIDs,
                mainDisplayID: mainDisplayID
            )
        case .custom:
            return DisplayOrderResolver.customOrder(
                for: displayIDs,
                using: customDisplayOrder,
                mainDisplayID: mainDisplayID
            )
        }
    }

    func setDisplayOrderMode(_ mode: DisplayOrderMode) {
        guard displayOrderMode != mode else { return }
        if mode == .custom {
            reconcileCustomDisplayOrder(with: SpaceHelper.getAllDisplayUUIDs())
        }
        displayOrderMode = mode
    }

    func reconcileCustomDisplayOrder(with connectedDisplayIDs: [String]) {
        let mainDisplayID = SpaceHelper.getMainDisplayUUID()
        var seen = Set<String>()
        var order = customDisplayOrder.compactMap { displayID -> String? in
            let canonicalID = DisplayOrderResolver.canonicalDisplayID(
                displayID,
                mainDisplayID: mainDisplayID
            )
            guard seen.insert(canonicalID).inserted else { return nil }
            return canonicalID
        }

        let connectedIDs = DisplayOrderResolver.automaticOrder(
            for: connectedDisplayIDs,
            mainDisplayID: mainDisplayID
        )
        let newDisplayIDs = connectedIDs.filter { seen.insert($0).inserted }
        if order.isEmpty {
            order = connectedIDs
        } else {
            order.append(contentsOf: newDisplayIDs)
        }

        if order != customDisplayOrder {
            customDisplayOrder = order
        }
    }

    @discardableResult
    func moveCustomDisplay(_ sourceID: String, before targetID: String) -> Bool {
        moveCustomDisplay(sourceID, toEnd: false, before: targetID)
    }

    func moveCustomDisplayToEnd(_ sourceID: String) {
        _ = moveCustomDisplay(sourceID, toEnd: true, before: nil)
    }

    @discardableResult
    func moveCustomDisplay(_ sourceID: String, by offset: Int) -> Bool {
        guard displayOrderMode == .custom, offset != 0 else { return false }

        let mainDisplayID = SpaceHelper.getMainDisplayUUID()
        let connectedDisplayIDs = SpaceHelper.getAllDisplayUUIDs().map {
            DisplayOrderResolver.canonicalDisplayID($0, mainDisplayID: mainDisplayID)
        }
        let connectedIDs = Set(connectedDisplayIDs)
        reconcileCustomDisplayOrder(with: connectedDisplayIDs)

        let canonicalSourceID = DisplayOrderResolver.canonicalDisplayID(
            sourceID,
            mainDisplayID: mainDisplayID
        )
        guard let reorderedIDs = CustomDisplayOrderSequence.moving(
            canonicalSourceID,
            by: offset,
            in: customDisplayOrder,
            connectedIDs: connectedIDs
        ), reorderedIDs != customDisplayOrder else {
            return false
        }

        customDisplayOrder = reorderedIDs
        return true
    }

    @discardableResult
    private func moveCustomDisplay(_ sourceID: String, toEnd: Bool, before targetID: String?) -> Bool {
        let mainDisplayID = SpaceHelper.getMainDisplayUUID()
        let connectedIDs = SpaceHelper.getAllDisplayUUIDs().map {
            DisplayOrderResolver.canonicalDisplayID($0, mainDisplayID: mainDisplayID)
        }
        reconcileCustomDisplayOrder(with: connectedIDs)

        let connectedIDSet = Set(connectedIDs)
        let connectedOrder = customDisplayOrder.filter {
            connectedIDSet.contains(DisplayOrderResolver.canonicalDisplayID($0, mainDisplayID: mainDisplayID))
        }
        let canonicalSourceID = DisplayOrderResolver.canonicalDisplayID(sourceID, mainDisplayID: mainDisplayID)
        guard let sourceIndex = connectedOrder.firstIndex(where: {
            DisplayOrderResolver.canonicalDisplayID($0, mainDisplayID: mainDisplayID) == canonicalSourceID
        }) else {
            return false
        }

        var reorderedConnectedIDs = connectedOrder
        let source = reorderedConnectedIDs.remove(at: sourceIndex)
        if toEnd {
            reorderedConnectedIDs.append(source)
        } else {
            guard let targetID,
                  let targetIndex = reorderedConnectedIDs.firstIndex(where: {
                      DisplayOrderResolver.canonicalDisplayID($0, mainDisplayID: mainDisplayID)
                          == DisplayOrderResolver.canonicalDisplayID(targetID, mainDisplayID: mainDisplayID)
                  }) else {
                return false
            }
            reorderedConnectedIDs.insert(source, at: targetIndex)
        }

        var orderedIDs = customDisplayOrder
        var reorderedIterator = reorderedConnectedIDs.makeIterator()
        for index in orderedIDs.indices where connectedIDSet.contains(
            DisplayOrderResolver.canonicalDisplayID(orderedIDs[index], mainDisplayID: mainDisplayID)
        ) {
            guard let nextID = reorderedIterator.next() else { break }
            orderedIDs[index] = nextID
        }
        while let nextID = reorderedIterator.next() {
            orderedIDs.append(nextID)
        }

        if orderedIDs != customDisplayOrder {
            customDisplayOrder = orderedIDs
        }
        return true
    }
}
