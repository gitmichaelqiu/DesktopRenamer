import Foundation

struct SpaceShortcutIntent {
    struct Layout {
        let displayID: String
        let currentID: String
        let spaceIDs: [String]
        let desktopIDs: [String]
    }

    private struct Transition {
        let source: String
        let destination: String
    }

    private var transitions: [String: Transition] = [:]
    private var time: TimeInterval = 0

    mutating func record(keyCode: Int64, layouts: [Layout], at time: TimeInterval) {
        transitions = [:]
        self.time = time
        for layout in layouts {
            guard let index = layout.spaceIDs.firstIndex(of: layout.currentID) else { continue }
            let destination: String?
            switch keyCode {
            case 123:
                destination = index > 0 ? layout.spaceIDs[index - 1] : nil
            case 124:
                destination = index + 1 < layout.spaceIDs.count ? layout.spaceIDs[index + 1] : nil
            default:
                let numberKeys: [Int64] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]
                if let number = numberKeys.firstIndex(of: keyCode), layout.desktopIDs.indices.contains(number) {
                    destination = layout.desktopIDs[number]
                } else {
                    destination = nil
                }
            }
            if let destination, destination != layout.currentID {
                transitions[layout.displayID] = Transition(source: layout.currentID, destination: destination)
            }
        }
    }

    mutating func consume(displayID: String, from source: String, to destination: String, at now: TimeInterval) -> Bool {
        defer { transitions.removeAll() }
        guard now >= time, now - time < 1.5, let transition = transitions[displayID] else { return false }
        return transition.source == source && transition.destination == destination
    }
}
