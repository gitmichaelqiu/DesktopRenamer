import AppKit
import ApplicationServices
import Darwin

/// Removes a regular desktop through Mission Control's Accessibility action.
@MainActor
final class SpaceRemovalService {
    static let shared = SpaceRemovalService()

    enum Failure: LocalizedError, Equatable {
        case operationInProgress
        case snapshotUnavailable
        case spaceNotFound
        case fullscreenSpace
        case activeSpace
        case lastDesktop
        case accessibilityRequired
        case controlsUnavailable
        case removalUnconfirmed

        var errorDescription: String? {
            switch self {
            case .operationInProgress:
                return String(localized: "CloseSpace.Reason.OperationInProgress")
            case .snapshotUnavailable:
                return String(localized: "CloseSpace.Reason.SnapshotUnavailable")
            case .spaceNotFound:
                return String(localized: "CloseSpace.Reason.SpaceNotFound")
            case .fullscreenSpace:
                return String(localized: "CloseSpace.Reason.Fullscreen")
            case .activeSpace:
                return String(localized: "CloseSpace.Reason.Active")
            case .lastDesktop:
                return String(localized: "CloseSpace.Reason.LastDesktop")
            case .accessibilityRequired:
                return String(localized: "CloseSpace.Reason.Accessibility")
            case .controlsUnavailable:
                return String(localized: "CloseSpace.Reason.ControlsUnavailable")
            case .removalUnconfirmed:
                return String(localized: "CloseSpace.Reason.RemovalUnconfirmed")
            }
        }
    }

    private typealias SendNotification = @convention(c) (CFString, Int32) -> Int32

    private struct Space {
        let id: UInt64
        let isDesktop: Bool
    }

    private struct Display {
        let id: String
        let currentSpaceID: UInt64
        let spaces: [Space]
    }

    private struct Snapshot {
        struct Target {
            let displayID: String
            let currentSpaceID: UInt64
            let spaceCount: Int
            let spaceIDs: [UInt64]
            let desktopCount: Int
            let isDesktop: Bool
        }

        let displays: [Display]

        func target(for spaceID: UInt64) -> Target? {
            for display in displays {
                guard let index = display.spaces.firstIndex(where: { $0.id == spaceID }) else { continue }
                return Target(
                    displayID: display.id,
                    currentSpaceID: display.currentSpaceID,
                    spaceCount: display.spaces.count,
                    spaceIDs: display.spaces.map(\.id),
                    desktopCount: display.spaces.filter(\.isDesktop).count,
                    isDesktop: display.spaces[index].isDesktop
                )
            }
            return nil
        }

        var allSpaceIDs: Set<UInt64> {
            Set(displays.flatMap { $0.spaces.map(\.id) })
        }
    }

    @MainActor
    private struct MissionControlSession {
        let root: AXUIElement
        let openedByUs: Bool

        func closeIfNeeded() {
            guard openedByUs,
                  let sendNotification = SpaceRemovalService.sendNotification(),
                  !SpaceRemovalService.displayGroups(in: root).isEmpty else { return }
            _ = sendNotification("com.apple.expose.awake" as CFString, 0)
        }
    }

    private var operationInFlight = false

    private init() {}

    /// Recheck the live layout before navigating back after a failed close.
    func canRestoreSpace(_ spaceID: UInt64, on displayID: String, whileCurrentIs currentID: UInt64) -> Bool {
        guard let target = snapshot()?.target(for: spaceID) else { return false }
        return target.isDesktop && target.displayID == displayID && target.currentSpaceID == currentID
    }

    /// Closes a non-active regular desktop and waits until WindowServer no longer reports it.
    func closeSpace(managedSpaceID: UInt64) async throws {
        try Task.checkCancellation()
        guard !operationInFlight else { throw Failure.operationInProgress }
        guard let initialSnapshot = snapshot() else { throw Failure.snapshotUnavailable }
        guard let initialTarget = initialSnapshot.target(for: managedSpaceID) else {
            throw Failure.spaceNotFound
        }
        try validate(initialTarget, managedSpaceID: managedSpaceID)
        guard let displayID = cgDisplayID(for: initialTarget.displayID) else {
            throw Failure.controlsUnavailable
        }

        operationInFlight = true
        defer { operationInFlight = false }

        let session = try openMissionControl()
        defer { session.closeIfNeeded() }

        var selectedSpaceButton: AXUIElement?
        var selectedLayout: SpaceRemovalLayout?
        var previousLayout: SpaceRemovalLayout?
        var previousButtons: [AXUIElement] = []
        for _ in 0..<50 {
            try Task.checkCancellation()

            guard let currentSnapshot = snapshot() else {
                previousLayout = nil
                previousButtons = []
                await waitForLayout(milliseconds: 100)
                continue
            }
            guard let currentTarget = currentSnapshot.target(for: managedSpaceID) else {
                throw Failure.spaceNotFound
            }
            try validate(currentTarget, managedSpaceID: managedSpaceID)
            guard currentTarget.displayID == initialTarget.displayID,
                  let display = displayGroup(in: Self.displayGroups(in: session.root), displayID: displayID),
                  let spaces = Self.childGroup(in: display, identifier: "mc.spaces"),
                  let spacesList = Self.childGroup(in: spaces, identifier: "mc.spaces.list") else {
                previousLayout = nil
                previousButtons = []
                await waitForLayout(milliseconds: 100)
                continue
            }

            let buttons = Self.children(spacesList)
            let descriptions = buttons.compactMap { Self.buttonLayout($0) }
            guard buttons.count == currentTarget.spaceCount,
                  descriptions.count == buttons.count,
                  let order = SpaceRemovalLayout.visualOrder(of: descriptions) else {
                previousLayout = nil
                previousButtons = []
                await waitForLayout(milliseconds: 100)
                continue
            }
            let orderedButtons = order.map { buttons[$0] }
            let layout = SpaceRemovalLayout(
                displayID: currentTarget.displayID,
                currentSpaceID: currentTarget.currentSpaceID,
                spaceIDs: currentTarget.spaceIDs,
                buttons: order.map { descriptions[$0] }
            )

            // Mission Control and WindowServer update independently. Require
            // stable ordering across observations and across the AX read.
            guard let after = snapshot()?.target(for: managedSpaceID),
                  after.displayID == layout.displayID,
                  after.currentSpaceID == layout.currentSpaceID,
                  after.spaceIDs == layout.spaceIDs,
                  let index = layout.index(of: managedSpaceID) else {
                previousLayout = nil
                previousButtons = []
                await waitForLayout(milliseconds: 100)
                continue
            }
            let sameElements = previousButtons.count == orderedButtons.count
                && zip(previousButtons, orderedButtons).allSatisfy { CFEqual($0.0, $0.1) }
            if previousLayout?.matches(layout) == true, sameElements {
                try validate(after, managedSpaceID: managedSpaceID)
                selectedSpaceButton = orderedButtons[index]
                selectedLayout = layout
                break
            }
            previousLayout = layout
            previousButtons = orderedButtons
            await waitForLayout(milliseconds: 100)
        }

        guard let selectedSpaceButton, let selectedLayout,
              let display = displayGroup(in: Self.displayGroups(in: session.root), displayID: displayID),
              let spaces = Self.childGroup(in: display, identifier: "mc.spaces"),
              let list = Self.childGroup(in: spaces, identifier: "mc.spaces.list") else {
            throw Failure.controlsUnavailable
        }
        let finalButtons = Self.children(list)
        let finalDescriptions = finalButtons.compactMap { Self.buttonLayout($0) }
        guard finalDescriptions.count == finalButtons.count,
              let order = SpaceRemovalLayout.visualOrder(of: finalDescriptions),
              let finalTarget = snapshot()?.target(for: managedSpaceID),
              finalTarget.displayID == selectedLayout.displayID,
              finalTarget.currentSpaceID == selectedLayout.currentSpaceID,
              finalTarget.spaceIDs == selectedLayout.spaceIDs,
              let index = selectedLayout.index(of: managedSpaceID) else {
            throw Failure.controlsUnavailable
        }
        let finalLayout = SpaceRemovalLayout(
            displayID: finalTarget.displayID,
            currentSpaceID: finalTarget.currentSpaceID,
            spaceIDs: finalTarget.spaceIDs,
            buttons: order.map { finalDescriptions[$0] }
        )
        guard selectedLayout.matches(finalLayout),
              CFEqual(selectedSpaceButton, finalButtons[order[index]]) else { throw Failure.controlsUnavailable }
        try validate(finalTarget, managedSpaceID: managedSpaceID)

        let actionResult = AXUIElementPerformAction(selectedSpaceButton, "AXRemoveDesktop" as CFString)
        DiagnosticEventLog.shared.record(
            subsystem: "SpaceRemoval",
            level: actionResult == .success ? "info" : "warning",
            "Mission Control AXRemoveDesktop returned AX error code \(actionResult.rawValue) for Space \(managedSpaceID)"
        )
        if actionResult == .actionUnsupported {
            throw Failure.controlsUnavailable
        }

        // Do not honor cancellation after submission: the action may already have
        // reached Mission Control, so verify its outcome before returning.
        for attempt in 0..<50 {
            if let currentSnapshot = snapshot(),
               let display = currentSnapshot.displays.first(where: { $0.id == initialTarget.displayID }),
               display.spaces.contains(where: { $0.id == display.currentSpaceID }),
               !currentSnapshot.allSpaceIDs.contains(managedSpaceID) {
                DiagnosticEventLog.shared.record(
                    subsystem: "SpaceRemoval",
                    level: "info",
                    "Confirmed removal of Space \(managedSpaceID)"
                )
                return
            }
            if attempt < 49 { await waitForLayout(milliseconds: 100) }
        }

        throw Failure.removalUnconfirmed
    }

    private func validate(_ target: Snapshot.Target, managedSpaceID: UInt64) throws {
        guard target.isDesktop else { throw Failure.fullscreenSpace }
        guard target.currentSpaceID != managedSpaceID else { throw Failure.activeSpace }
        guard target.desktopCount > 1 else { throw Failure.lastDesktop }
    }

    private func snapshot() -> Snapshot? {
        guard let rawDisplays = CGSCopyManagedDisplaySpaces(_CGSDefaultConnection()) as? [NSDictionary],
              !rawDisplays.isEmpty else { return nil }

        let mainUUID = SpaceHelper.getMainDisplayUUID()
        var displays: [Display] = []

        for rawDisplay in rawDisplays {
            guard let rawDisplayID = rawDisplay["Display Identifier"] as? String,
                  let rawSpaces = rawDisplay["Spaces"] as? [[String: Any]],
                  let currentSpace = rawDisplay["Current Space"] as? [String: Any],
                  let currentSpaceID = Self.managedSpaceID(currentSpace["ManagedSpaceID"]) else {
                return nil
            }

            var spaces: [Space] = []
            for rawSpace in rawSpaces {
                guard let id = Self.managedSpaceID(rawSpace["ManagedSpaceID"]) else { return nil }
                spaces.append(Space(id: id, isDesktop: rawSpace["TileLayoutManager"] == nil))
            }
            displays.append(
                Display(
                    id: SpaceHelper.normalizeDisplayID(rawDisplayID, mainUUID: mainUUID),
                    currentSpaceID: currentSpaceID,
                    spaces: spaces
                )
            )
        }

        return Snapshot(displays: displays)
    }

    private func openMissionControl() throws -> MissionControlSession {
        guard AXIsProcessTrusted() else { throw Failure.accessibilityRequired }

        let ownerBundleID = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
            ? "com.apple.WindowManager"
            : "com.apple.dock"
        guard let owner = NSRunningApplication.runningApplications(withBundleIdentifier: ownerBundleID).first,
              let sendNotification = Self.sendNotification() else {
            throw Failure.controlsUnavailable
        }

        let root = AXUIElementCreateApplication(owner.processIdentifier)
        let wasOpen = !Self.displayGroups(in: root).isEmpty
        if !wasOpen {
            let result = sendNotification("com.apple.expose.awake" as CFString, 0)
            guard result == 0 else {
                DiagnosticEventLog.shared.record(
                    subsystem: "SpaceRemoval",
                    level: "error",
                    "Opening Mission Control returned error \(result)"
                )
                throw Failure.controlsUnavailable
            }
        }
        return MissionControlSession(root: root, openedByUs: !wasOpen)
    }

    private static func sendNotification() -> SendNotification? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") else {
            return nil
        }
        return unsafeBitCast(symbol, to: SendNotification.self)
    }

    private func cgDisplayID(for displayID: String) -> CGDirectDisplayID? {
        if !NSScreen.screensHaveSeparateSpaces { return CGMainDisplayID() }
        for screen in NSScreen.screens {
            guard let screenID = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? NSNumber else { continue }
            let candidate = screenID.uint32Value
            if SpaceHelper.displayUUID(for: candidate)?.caseInsensitiveCompare(displayID) == .orderedSame {
                return candidate
            }
        }
        return nil
    }

    private static func managedSpaceID(_ value: Any?) -> UInt64? {
        if let number = value as? NSNumber { return UInt64(number.stringValue) }
        if let string = value as? String { return UInt64(string) }
        return nil
    }

    private static func displayGroups(in root: AXUIElement) -> [AXUIElement] {
        let rootChildren = children(root)
        let directGroups = rootChildren.filter { identifier($0) == "mc.display" }
        if !directGroups.isEmpty { return directGroups }

        guard let missionControl = rootChildren.first(where: { identifier($0) == "mc" }) else { return [] }
        return children(missionControl).filter { identifier($0) == "mc.display" }
    }

    private func displayGroup(in displays: [AXUIElement], displayID: CGDirectDisplayID) -> AXUIElement? {
        displays.first { Self.screenDisplayID(for: $0) == displayID }
    }

    private static func childGroup(in parent: AXUIElement, identifier targetIdentifier: String) -> AXUIElement? {
        children(parent).first { identifier($0) == targetIdentifier }
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static func buttonLayout(_ element: AXUIElement) -> SpaceRemovalLayout.Button? {
        guard attribute(element, kAXRoleAttribute) as? String == kAXButtonRole,
              let frame = accessibilityFrame(of: element),
              let title = (attribute(element, kAXTitleAttribute) as? String)
                ?? (attribute(element, kAXDescriptionAttribute) as? String) else { return nil }
        return SpaceRemovalLayout.Button(frame: frame, title: title)
    }

    private static func identifier(_ element: AXUIElement) -> String? {
        attribute(element, kAXIdentifierAttribute) as? String
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(element, 0.5)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func screenDisplayID(for group: AXUIElement) -> CGDirectDisplayID? {
        if let identifier = attribute(group, "AXDisplayID") as? NSNumber {
            return identifier.uint32Value
        }
        guard let frame = accessibilityFrame(of: group) else { return nil }

        let mainScreenFrame = NSScreen.screens.first(where: { screen in
            guard let screenID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return false
            }
            return screenID.uint32Value == CGMainDisplayID()
        })?.frame
        let matchingScreen = NSScreen.screens.first { screen in
            guard screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? NSNumber != nil else { return false }
            let screenFrame = screen.frame
            let flippedYFrame = CGRect(
                x: screenFrame.minX,
                y: (mainScreenFrame?.maxY ?? screenFrame.maxY) - screenFrame.maxY,
                width: screenFrame.width,
                height: screenFrame.height
            )
            return framesMatch(frame, screenFrame) || framesMatch(frame, flippedYFrame)
        }
        guard let matchingScreen,
              let screenID = matchingScreen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
              ] as? NSNumber else { return nil }
        return screenID.uint32Value
    }

    private static func accessibilityFrame(of element: AXUIElement) -> CGRect? {
        guard let value = attribute(element, "AXFrame"),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = value as! AXValue
        var frame = CGRect.zero
        return AXValueGetValue(axValue, .cgRect, &frame) ? frame : nil
    }

    private static func framesMatch(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        let tolerance: CGFloat = 2
        return abs(lhs.minX - rhs.minX) <= tolerance
            && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance
            && abs(lhs.height - rhs.height) <= tolerance
    }

    private func waitForLayout(milliseconds: Int) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(milliseconds)) {
                continuation.resume()
            }
        }
    }
}
