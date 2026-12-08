import AppKit

enum DisplayOrderMode: String, CaseIterable, Identifiable {
    case automatic
    case custom

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .automatic: String(localized: "Automatic")
        case .custom: String(localized: "Custom")
        }
    }
}

enum DisplayOrderResolver {
    private static let minimumRowOverlapRatio: CGFloat = 0.5

    static func currentScreenFramesByDisplayID() -> [String: CGRect] {
        var framesByDisplayID: [String: CGRect] = [:]
        for screen in NSScreen.screens {
            guard let screenNumber = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? NSNumber,
            let displayID = SpaceHelper.displayUUID(for: screenNumber.uint32Value) else {
                continue
            }
            framesByDisplayID[displayID.uppercased()] = screen.frame
        }
        return framesByDisplayID
    }

    static func automaticOrder(
        for displayIDs: [String],
        framesByDisplayID: [String: CGRect] = currentScreenFramesByDisplayID(),
        mainDisplayID: String? = SpaceHelper.getMainDisplayUUID()
    ) -> [String] {
        let uniqueDisplayIDs = unique(displayIDs, mainDisplayID: mainDisplayID)
        let candidates = uniqueDisplayIDs.enumerated().compactMap { index, displayID -> DisplayCandidate? in
            guard let frame = framesByDisplayID[canonicalDisplayID(displayID, mainDisplayID: mainDisplayID)] else {
                return nil
            }
            return DisplayCandidate(index: index, id: displayID, frame: frame)
        }
        let knownDisplayIDs = Set(candidates.map(\.id))
        let unknownDisplayIDs = uniqueDisplayIDs.filter { !knownDisplayIDs.contains($0) }

        guard !candidates.isEmpty else { return uniqueDisplayIDs }

        var rows: [DisplayRow] = []
        let topToBottomCandidates = candidates.sorted { lhs, rhs in
            if lhs.frame.maxY != rhs.frame.maxY {
                return lhs.frame.maxY > rhs.frame.maxY
            }
            if lhs.frame.minX != rhs.frame.minX {
                return lhs.frame.minX < rhs.frame.minX
            }
            return lhs.index < rhs.index
        }

        for candidate in topToBottomCandidates {
            let matchingRow = rows.indices.compactMap { rowIndex -> (index: Int, overlap: CGFloat)? in
                // Require alignment with every row member to avoid chaining
                // vertically staggered displays into a single row.
                let overlap = rows[rowIndex].candidates
                    .map { verticalOverlapRatio(candidate.frame, $0.frame) }
                    .min() ?? 0
                guard overlap >= minimumRowOverlapRatio else { return nil }
                return (rowIndex, overlap)
            }.max { lhs, rhs in
                lhs.overlap < rhs.overlap
            }?.index

            if let matchingRow {
                rows[matchingRow].candidates.append(candidate)
            } else {
                rows.append(DisplayRow(candidates: [candidate]))
            }
        }

        let orderedDisplayIDs = rows.sorted { lhs, rhs in
            if lhs.topY != rhs.topY {
                return lhs.topY > rhs.topY
            }
            return lhs.leftX < rhs.leftX
        }.flatMap { row in
            row.candidates.sorted { lhs, rhs in
                if lhs.frame.minX != rhs.frame.minX {
                    return lhs.frame.minX < rhs.frame.minX
                }
                return lhs.index < rhs.index
            }.map(\.id)
        }

        return orderedDisplayIDs + unknownDisplayIDs
    }

    static func customOrder(
        for displayIDs: [String],
        using customDisplayIDs: [String],
        mainDisplayID: String? = SpaceHelper.getMainDisplayUUID()
    ) -> [String] {
        let uniqueDisplayIDs = unique(displayIDs, mainDisplayID: mainDisplayID)
        var positionByID: [String: Int] = [:]
        for (index, displayID) in customDisplayIDs.enumerated() {
            let canonicalID = canonicalDisplayID(displayID, mainDisplayID: mainDisplayID)
            if positionByID[canonicalID] == nil {
                positionByID[canonicalID] = index
            }
        }

        return uniqueDisplayIDs.enumerated().sorted { lhs, rhs in
            let lhsPosition = positionByID[canonicalDisplayID(lhs.element, mainDisplayID: mainDisplayID)] ?? Int.max
            let rhsPosition = positionByID[canonicalDisplayID(rhs.element, mainDisplayID: mainDisplayID)] ?? Int.max
            if lhsPosition != rhsPosition {
                return lhsPosition < rhsPosition
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    static func canonicalDisplayID(_ displayID: String, mainDisplayID: String? = SpaceHelper.getMainDisplayUUID()) -> String {
        SpaceHelper.normalizeDisplayID(displayID, mainUUID: mainDisplayID).uppercased()
    }

    private static func unique(_ displayIDs: [String], mainDisplayID: String?) -> [String] {
        var seen = Set<String>()
        return displayIDs.filter {
            seen.insert(canonicalDisplayID($0, mainDisplayID: mainDisplayID)).inserted
        }
    }

    private static func verticalOverlapRatio(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let overlap = max(0, min(lhs.maxY, rhs.maxY) - max(lhs.minY, rhs.minY))
        let shorterHeight = min(lhs.height, rhs.height)
        guard shorterHeight > 0 else { return 0 }
        return overlap / shorterHeight
    }
}

private struct DisplayCandidate {
    let index: Int
    let id: String
    let frame: CGRect
}

private struct DisplayRow {
    var candidates: [DisplayCandidate]

    var topY: CGFloat { candidates.map(\.frame.maxY).max() ?? 0 }
    var leftX: CGFloat { candidates.map(\.frame.minX).min() ?? 0 }
}
