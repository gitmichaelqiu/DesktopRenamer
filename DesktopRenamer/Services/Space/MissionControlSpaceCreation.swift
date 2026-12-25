import AppKit
import ApplicationServices
import Darwin

/// Uses Mission Control's accessible desktop controls to create a desktop.
@MainActor
enum MissionControlSpaceCreation {
    enum Failure: Error {
        case accessibilityRequired
        case controlsUnavailable
        case submissionUnconfirmed
    }

    private typealias SendNotification = @convention(c) (CFString, Int32) -> Int32

    struct Session {
        fileprivate let root: AXUIElement
        fileprivate let openedByUs: Bool

        @MainActor func closeIfNeeded() {
            guard openedByUs,
                  let sendNotification = MissionControlSpaceCreation.sendNotification(),
                  !MissionControlSpaceCreation.displayGroups(in: root).isEmpty else { return }
            _ = sendNotification("com.apple.expose.awake" as CFString, 0)
        }
    }

    /// Opens Mission Control when needed and presses the add button for the target display.
    /// Keep the returned session open until the caller verifies the new desktop.
    static func submit(for displayID: CGDirectDisplayID) async throws -> Session {
        guard AXIsProcessTrusted() else {
            log("Mission Control creation requires Accessibility permission")
            throw Failure.accessibilityRequired
        }

        let ownerBundleID = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
            ? "com.apple.WindowManager"
            : "com.apple.dock"
        guard let owner = NSRunningApplication.runningApplications(withBundleIdentifier: ownerBundleID).first,
              let sendNotification = sendNotification() else {
            log("Mission Control accessibility owner or CoreDockSendNotification is unavailable")
            throw Failure.controlsUnavailable
        }

        let root = AXUIElementCreateApplication(owner.processIdentifier)
        let wasOpen = !displayGroups(in: root).isEmpty
        if !wasOpen {
            let result = sendNotification("com.apple.expose.awake" as CFString, 0)
            guard result == 0 else {
                log("Opening Mission Control returned error \(result)")
                throw Failure.controlsUnavailable
            }
        }

        let session = Session(root: root, openedByUs: !wasOpen)
        do {
            for _ in 0..<50 {
                try Task.checkCancellation()
                if let button = addButton(in: displayGroups(in: root), displayID: displayID) {
                    let result = AXUIElementPerformAction(button, kAXPressAction as CFString)
                    DiagnosticEventLog.shared.record(
                        subsystem: "SpaceCreation",
                        level: "info",
                        "Mission Control add button press returned AX error code \(result.rawValue)"
                    )
                    guard result == .success else {
                        // A timeout can occur after submission. Without a returned
                        // ID, a newly observed desktop cannot be attributed safely.
                        if result == .cannotComplete || result == .failure {
                            throw Failure.submissionUnconfirmed
                        }
                        throw Failure.controlsUnavailable
                    }
                    await waitForLayout(milliseconds: 250)
                    return session
                }
                await waitForLayout(milliseconds: 100)
            }
            log("Timed out locating the Mission Control add button for display \(displayID)")
            throw Failure.controlsUnavailable
        } catch {
            session.closeIfNeeded()
            throw error
        }
    }

    private static func sendNotification() -> SendNotification? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") else {
            return nil
        }
        return unsafeBitCast(symbol, to: SendNotification.self)
    }

    private static func log(_ message: String) {
        DiagnosticEventLog.shared.record(subsystem: "SpaceCreation", level: "info", message)
    }

    private static func waitForLayout(milliseconds: Int) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(milliseconds)) {
                continuation.resume()
            }
        }
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(element, 0.5)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static func identifier(_ element: AXUIElement) -> String? {
        attribute(element, kAXIdentifierAttribute) as? String
    }

    /// On macOS 27 the `mc.display` groups moved from Dock to WindowManager.
    private static func displayGroups(in root: AXUIElement) -> [AXUIElement] {
        let rootChildren = children(root)
        let directGroups = rootChildren.filter { identifier($0) == "mc.display" }
        if !directGroups.isEmpty { return directGroups }

        guard let missionControl = rootChildren.first(where: { identifier($0) == "mc" }) else {
            return []
        }
        return children(missionControl).filter { identifier($0) == "mc.display" }
    }

    private static func addButton(in displays: [AXUIElement], displayID: CGDirectDisplayID) -> AXUIElement? {
        let display = displays.first(where: { screenDisplayID(for: $0) == displayID })
            ?? (displays.count == 1 ? displays.first : nil)
        guard let display,
              let spaces = children(display).first(where: { identifier($0) == "mc.spaces" }) else { return nil }
        return children(spaces).first { identifier($0) == "mc.spaces.add" }
    }

    private static func screenDisplayID(for group: AXUIElement) -> CGDirectDisplayID? {
        if let identifier = attribute(group, "AXDisplayID") as? NSNumber {
            return identifier.uint32Value
        }
        guard let frame = accessibilityFrame(of: group) else { return nil }

        let mainScreenFrame = NSScreen.screens.first(where: { screenDisplayID($0) == CGMainDisplayID() })?.frame
        let matchingScreens = NSScreen.screens.filter { screen in
            let screenFrame = screen.frame
            let directMatch = framesMatch(frame, screenFrame)
            let flippedYFrame = CGRect(
                x: screenFrame.minX,
                y: (mainScreenFrame?.maxY ?? screenFrame.maxY) - screenFrame.maxY,
                width: screenFrame.width,
                height: screenFrame.height
            )
            return directMatch || framesMatch(frame, flippedYFrame)
        }
        guard matchingScreens.count == 1 else { return nil }
        return screenDisplayID(matchingScreens[0])
    }

    private static func accessibilityFrame(of element: AXUIElement) -> CGRect? {
        guard let value = attribute(element, "AXFrame") else { return nil }
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = value as! AXValue
        var frame = CGRect.zero
        return AXValueGetValue(axValue, .cgRect, &frame) ? frame : nil
    }

    private static func screenDisplayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static func framesMatch(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        let tolerance: CGFloat = 2
        return abs(lhs.minX - rhs.minX) <= tolerance
            && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance
            && abs(lhs.height - rhs.height) <= tolerance
    }
}
