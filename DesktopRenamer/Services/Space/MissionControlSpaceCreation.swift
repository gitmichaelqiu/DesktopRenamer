import AppKit
import ApplicationServices
import Darwin

/// Uses the Dock's Mission Control controls when the native bridge cannot create a desktop.
@MainActor
enum MissionControlSpaceCreation {
    enum Failure: Error {
        case accessibilityRequired
        case controlsUnavailable
    }

    private typealias SendNotification = @convention(c) (CFString, Int32) -> Int32

    /// Once the add button is pressed, the caller must verify the result before allowing a retry.
    static func submit() async throws {
        guard AXIsProcessTrusted() else {
            log("Mission Control creation requires Accessibility permission")
            throw Failure.accessibilityRequired
        }
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first,
              let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") else {
            log("Dock or CoreDockSendNotification is unavailable")
            throw Failure.controlsUnavailable
        }

        let root = AXUIElementCreateApplication(dock.processIdentifier)
        let send = unsafeBitCast(symbol, to: SendNotification.self)
        let wasOpen = missionControl(in: root) != nil
        if !wasOpen {
            let result = send("com.apple.expose.awake" as CFString, 0)
            guard result == 0 else {
                log("Opening Mission Control returned error \(result)")
                throw Failure.controlsUnavailable
            }
        }
        defer {
            // Only close Mission Control when this operation opened it.
            if !wasOpen, missionControl(in: root) != nil {
                _ = send("com.apple.expose.awake" as CFString, 0)
            }
        }

        for _ in 0..<40 {
            try Task.checkCancellation()
            if let group = missionControl(in: root),
               let button = addButton(in: group, displayID: CGMainDisplayID()) {
                let result = AXUIElementPerformAction(button, kAXPressAction as CFString)
                DiagnosticEventLog.shared.record(
                    subsystem: "SpaceCreation",
                    level: "info",
                    "Mission Control add button press returned AX error code \(result.rawValue)"
                )
                // Allow the Dock to process the press before closing Mission Control.
                // AX can time out after the Dock has received the press. Verify even on error.
                await withCheckedContinuation { continuation in
                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300)) {
                        continuation.resume()
                    }
                }
                return
            }
            await withCheckedContinuation { continuation in
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) {
                    continuation.resume()
                }
            }
        }
        log("Timed out locating the primary display's Mission Control add button")
        throw Failure.controlsUnavailable
    }

    private static func log(_ message: String) {
        DiagnosticEventLog.shared.record(subsystem: "SpaceCreation", level: "info", message)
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

    private static func missionControl(in root: AXUIElement) -> AXUIElement? {
        children(root).first { identifier($0) == "mc" }
    }

    private static func addButton(in group: AXUIElement, displayID: CGDirectDisplayID) -> AXUIElement? {
        let displays = children(group).filter { identifier($0) == "mc.display" }
        let display = displays.first {
            (attribute($0, "AXDisplayID") as? NSNumber)?.uint32Value == displayID
        } ?? (displays.count == 1 ? displays.first : nil)
        guard let display,
              let spaces = children(display).first(where: { identifier($0) == "mc.spaces" }) else { return nil }
        return children(spaces).first { identifier($0) == "mc.spaces.add" }
    }
}
