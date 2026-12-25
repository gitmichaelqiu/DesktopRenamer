import Foundation
import CoreGraphics

struct SpaceRemovalLayout: Equatable {
    struct Button: Equatable {
        let frame: CGRect
        let title: String
    }

    let displayID: String
    let currentSpaceID: UInt64
    let spaceIDs: [UInt64]
    let buttons: [Button]

    static func visualOrder(of buttons: [Button]) -> [Int]? {
        guard buttons.allSatisfy({
            !$0.title.isEmpty && !$0.frame.isEmpty && !$0.frame.isNull && !$0.frame.isInfinite
                && $0.frame.minX.isFinite && $0.frame.midY.isFinite
        }) else { return nil }
        let indices = buttons.indices.sorted { buttons[$0].frame.minX < buttons[$1].frame.minX }
        for (left, right) in zip(indices, indices.dropFirst()) {
            guard buttons[right].frame.minX - buttons[left].frame.minX > 2 else { return nil }
        }
        return indices
    }

    func matches(_ other: Self) -> Bool {
        guard displayID == other.displayID, currentSpaceID == other.currentSpaceID,
              spaceIDs == other.spaceIDs, buttons.count == other.buttons.count else { return false }
        return zip(buttons, other.buttons).allSatisfy { left, right in
            left.title == right.title && abs(left.frame.minX - right.frame.minX) <= 2
                && abs(left.frame.minY - right.frame.minY) <= 2
                && abs(left.frame.width - right.frame.width) <= 2
                && abs(left.frame.height - right.frame.height) <= 2
        }
    }

    func index(of spaceID: UInt64) -> Int? {
        guard spaceIDs.count == buttons.count, Set(spaceIDs).count == spaceIDs.count else { return nil }
        return spaceIDs.firstIndex(of: spaceID)
    }
}

enum SpaceCloseNavigationPlan {
    static func adjacentSpace(to target: DesktopSpace, in spaces: [DesktopSpace]) -> DesktopSpace? {
        let displaySpaces = spaces
            .filter { $0.displayID == target.displayID }
            .sorted { $0.num < $1.num }
        guard !target.isFullscreen,
              displaySpaces.filter({ !$0.isFullscreen }).count > 1,
              let index = displaySpaces.firstIndex(where: { $0.id == target.id }) else {
            return nil
        }
        if index + 1 < displaySpaces.count {
            return displaySpaces[index + 1]
        }
        return index > 0 ? displaySpaces[index - 1] : nil
    }
}
