import Foundation
import AppKit

struct SpaceGroup: Identifiable, Equatable {
    let id: String
    let name: String
    let displayID: String
    let displayName: String
    let num: Int
    let isFullscreen: Bool
    let appPath: String?

    // Caching transformed string for performance
    let pinyinName: String
    let pinyinDisplayName: String

    init(
        id: String,
        name: String,
        displayName: String,
        num: Int,
        isFullscreen: Bool,
        appPath: String? = nil,
        displayID: String = ""
    ) {
        self.id = id
        self.name = name
        self.displayID = displayID
        self.displayName = displayName
        self.num = num
        self.isFullscreen = isFullscreen
        self.appPath = appPath

        let mutableName = NSMutableString(string: name)
        CFStringTransform(mutableName, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutableName, nil, kCFStringTransformStripDiacritics, false)
        self.pinyinName = (mutableName as String).lowercased().replacingOccurrences(of: " ", with: "")

        let mutableDisplayName = NSMutableString(string: displayName)
        CFStringTransform(mutableDisplayName, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutableDisplayName, nil, kCFStringTransformStripDiacritics, false)
        self.pinyinDisplayName = (mutableDisplayName as String).lowercased().replacingOccurrences(of: " ", with: "")
    }
}

struct LauncherSpaceDisplayRow: Identifiable {
    let space: SpaceGroup
    let index: Int

    var id: String { space.id }
}

struct LauncherSpaceDisplaySection: Identifiable {
    let displayID: String
    let displayName: String
    let rows: [LauncherSpaceDisplayRow]

    var id: String { displayID }
}

struct LauncherDisplaySpaceGroup: Identifiable {
    let displayID: String
    let spaces: [DesktopSpace]

    var id: String { displayID }
}

struct WindowEntry: Identifiable, Equatable {
    let id: Int // WindowID
    let pid: Int32
    let ownerName: String
    let appPath: String
    let title: String
    let space: SpaceGroup
    let spaceIDs: [String]
    let isMinimized: Bool
    let isHidden: Bool

    // Caching transformed string for performance
    let pinyinTitle: String
    let pinyinOwnerName: String

    init(
        id: Int,
        pid: Int32,
        ownerName: String,
        appPath: String,
        title: String,
        space: SpaceGroup,
        spaceIDs: [String] = [],
        isMinimized: Bool = false,
        isHidden: Bool = false
    ) {
        self.id = id
        self.pid = pid
        self.ownerName = ownerName
        self.appPath = appPath
        self.title = title
        self.space = space
        self.spaceIDs = spaceIDs.isEmpty ? [space.id] : spaceIDs
        self.isMinimized = isMinimized
        self.isHidden = isHidden

        let mutableTitle = NSMutableString(string: title)
        CFStringTransform(mutableTitle, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutableTitle, nil, kCFStringTransformStripDiacritics, false)
        self.pinyinTitle = (mutableTitle as String).lowercased().replacingOccurrences(of: " ", with: "")

        let mutableOwnerName = NSMutableString(string: ownerName)
        CFStringTransform(mutableOwnerName, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutableOwnerName, nil, kCFStringTransformStripDiacritics, false)
        self.pinyinOwnerName = (mutableOwnerName as String).lowercased().replacingOccurrences(of: " ", with: "")
    }
}

enum BatchStagedActionType: Equatable {
    case move(targetSpace: SpaceGroup)
    case close
    case minimize
    case hide
    case enterFullScreen
    case exitFullScreen
    case quit
    case unminimize
    case unhide
    case restoreTo(targetSpace: SpaceGroup)

    var description: String {
        switch self {
        case .move(let space): return "→ \(space.name)"
        case .close: return "→ Close"
        case .minimize: return "→ Minimize"
        case .hide: return "→ Hide"
        case .enterFullScreen: return "→ Enter Full Screen"
        case .exitFullScreen: return "→ Exit Full Screen"
        case .quit: return "→ Quit"
        case .unminimize: return "→ Unminimize"
        case .unhide: return "→ Unhide"
        case .restoreTo(let space): return "→ Restore to \(space.name)"
        }
    }
}

struct PendingSpaceCreation: Equatable, Identifiable {
    let id: UUID
    let name: String
    let display: SpaceCreationDisplay
    let createdAt: Date

    init(name: String, display: SpaceCreationDisplay) {
        self.id = UUID()
        self.name = name
        self.display = display
        self.createdAt = Date()
    }

    var placeholderSpaceID: String {
        "pending-space-\(id.uuidString)"
    }

    func placeholderSpace(number: Int) -> SpaceGroup {
        SpaceGroup(
            id: placeholderSpaceID,
            name: name,
            displayName: display.name,
            num: number,
            isFullscreen: false,
            displayID: display.id
        )
    }
}

enum LauncherSpaceAction: Equatable {
    case movePreviouslyActiveWindow
    case toggleLock(isLocked: Bool)
    case restoreMovedWindows(count: Int)
    case rename
    case close
    case createSpace
    case moveLeft
    case moveRight
    case moveUp
    case moveDown

    var description: String {
        switch self {
        case .movePreviouslyActiveWindow:
            return "Move Window"
        case .toggleLock(let isLocked):
            return isLocked ? "Unlock Space" : "Lock Space"
        case .restoreMovedWindows(let count):
            return "Restore Moved Windows (\(count))"
        case .rename:
            return "Rename Space"
        case .close:
            return "Close Space"
        case .createSpace:
            return "Create Space"
        case .moveLeft:
            return "Move Space Left"
        case .moveRight:
            return "Move Space Right"
        case .moveUp:
            return "Move Space Up"
        case .moveDown:
            return "Move Space Down"
        }
    }
}

struct BatchStagedAction: Equatable {
    let window: WindowEntry
    let actionType: BatchStagedActionType
    let pendingSpaceCreation: PendingSpaceCreation?

    init(
        window: WindowEntry,
        actionType: BatchStagedActionType,
        pendingSpaceCreation: PendingSpaceCreation? = nil
    ) {
        self.window = window
        self.actionType = actionType
        self.pendingSpaceCreation = pendingSpaceCreation
    }

    var description: String {
        guard let pendingSpaceCreation else { return actionType.description }
        switch actionType {
        case .move:
            return String(
                format: String(localized: "→ Move to new Space: %@"),
                pendingSpaceCreation.name
            )
        case .restoreTo:
            return String(
                format: String(localized: "→ Restore to new Space: %@"),
                pendingSpaceCreation.name
            )
        default:
            return actionType.description
        }
    }
}

enum BatchMoveItem: Identifiable, Equatable {
    case staged(action: BatchStagedAction, index: Int)
    case unstaged(window: WindowEntry, index: Int)

    var id: String {
        switch self {
        case .staged(let action, _): return "staged_\(action.window.id)"
        case .unstaged(let window, _): return "unstaged_\(window.id)"
        }
    }

    var index: Int {
        switch self {
        case .staged(_, let index): return index
        case .unstaged(_, let index): return index
        }
    }

    var windowID: Int {
        switch self {
        case .staged(let action, _): return action.window.id
        case .unstaged(let window, _): return window.id
        }
    }

    var isStaged: Bool {
        switch self {
        case .staged: return true
        case .unstaged: return false
        }
    }

    static func == (lhs: BatchMoveItem, rhs: BatchMoveItem) -> Bool {
        lhs.id == rhs.id
    }
}

struct BatchMoveSection: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let items: [BatchMoveItem]
}

struct ListWindowsItem: Identifiable, Equatable {
    let window: WindowEntry
    let index: Int
    let sectionID: String

    var id: String { "\(sectionID)-list_window_\(window.id)" }

    static func == (lhs: ListWindowsItem, rhs: ListWindowsItem) -> Bool {
        lhs.id == rhs.id && lhs.index == rhs.index
    }
}

struct ListWindowsSection: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let items: [ListWindowsItem]
}
