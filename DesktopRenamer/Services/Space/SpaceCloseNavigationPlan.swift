import Foundation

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
