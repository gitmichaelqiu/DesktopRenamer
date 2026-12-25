#if DEBUG
import AppKit
import ApplicationServices
import Darwin

enum MissionControlAccessibilityReport {
    enum Failure: LocalizedError {
        case accessibilityRequired
        case unavailable

        var errorDescription: String? {
            switch self {
            case .accessibilityRequired:
                return "DesktopRenamer needs Accessibility permission to inspect Mission Control."
            case .unavailable:
                return "Mission Control could not be opened for inspection."
            }
        }
    }

    private typealias SendNotification = @convention(c) (CFString, Int32) -> Int32

    @MainActor
    static func generate() async throws -> String {
        guard AXIsProcessTrusted() else { throw Failure.accessibilityRequired }
        let ownerID = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
            ? "com.apple.WindowManager" : "com.apple.dock"
        guard let owner = NSRunningApplication.runningApplications(withBundleIdentifier: ownerID).first,
              let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") else {
            throw Failure.unavailable
        }
        let notify = unsafeBitCast(symbol, to: SendNotification.self)
        let pid = owner.processIdentifier
        let root = AXUIElementCreateApplication(pid)
        let wasOpen = !spaceLists(in: root).isEmpty
        if !wasOpen {
            guard notify("com.apple.expose.awake" as CFString, 0) == 0 else { throw Failure.unavailable }
        }
        defer {
            if !wasOpen, !spaceLists(in: root).isEmpty {
                _ = notify("com.apple.expose.awake" as CFString, 0)
            }
        }

        let report = await Task.detached {
            await collect(pid: pid, ownerID: ownerID)
        }.value
        return report
    }

    private static func collect(pid: pid_t, ownerID: String) async -> String {
        let root = AXUIElementCreateApplication(pid)
        var lists: [(display: AXUIElement, list: AXUIElement)] = []
        for _ in 0..<50 {
            lists = spaceLists(in: root)
            if !lists.isEmpty { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        var lines = [
            "DesktopRenamer Mission Control accessibility report",
            "macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Owner: \(ownerID)",
            "Separate Spaces: \(await MainActor.run { NSScreen.screensHaveSeparateSpaces })",
            "",
            "WindowServer displays:"
        ]
        if let displays = CGSCopyManagedDisplaySpaces(_CGSDefaultConnection()) as? [NSDictionary] {
            for display in displays {
                let id = display["Display Identifier"] as? String ?? "unknown"
                let current = display["Current Space"] as? [String: Any]
                lines.append("  Display \(id), current=\(String(describing: current?["ManagedSpaceID"]))")
                for space in display["Spaces"] as? [[String: Any]] ?? [] {
                    lines.append("    ID=\(String(describing: space["ManagedSpaceID"])), fullscreen=\(space["TileLayoutManager"] != nil)")
                }
            }
        } else {
            lines.append("  WindowServer snapshot unavailable")
        }

        lines.append("")
        lines.append("Mission Control desktop controls:")
        if lists.isEmpty { lines.append("  No desktop lists appeared within 5 seconds") }
        for (displayIndex, entry) in lists.enumerated() {
            lines.append("  Display list \(displayIndex): \(describe(entry.display, names: ["AXDisplayID", "AXFrame", "AXIdentifier"]))")
            for (index, button) in children(entry.list).enumerated() {
                var names: CFArray?
                let result = AXUIElementCopyAttributeNames(button, &names)
                let attributes = (names as? [String] ?? []).sorted()
                var actions: CFArray?
                AXUIElementCopyActionNames(button, &actions)
                var parameters: CFArray?
                AXUIElementCopyParameterizedAttributeNames(button, &parameters)
                lines.append("    Button \(index), attribute query=\(result.rawValue)")
                lines.append("      Attributes: \(attributes.joined(separator: ", "))")
                lines.append("      Actions: \((actions as? [String] ?? []).joined(separator: ", "))")
                lines.append("      Parameterized attributes: \((parameters as? [String] ?? []).joined(separator: ", "))")
                lines.append("      Values: \(describe(button, names: attributes))")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func spaceLists(in root: AXUIElement) -> [(display: AXUIElement, list: AXUIElement)] {
        let rootChildren = children(root)
        var displays = rootChildren.filter { string($0, kAXIdentifierAttribute) == "mc.display" }
        if displays.isEmpty, let mission = rootChildren.first(where: { string($0, kAXIdentifierAttribute) == "mc" }) {
            displays = children(mission).filter { string($0, kAXIdentifierAttribute) == "mc.display" }
        }
        return displays.compactMap { display in
            guard let spaces = children(display).first(where: { string($0, kAXIdentifierAttribute) == "mc.spaces" }),
                  let list = children(spaces).first(where: { string($0, kAXIdentifierAttribute) == "mc.spaces.list" }),
                  !children(list).isEmpty else { return nil }
            return (display, list)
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

    private static func string(_ element: AXUIElement, _ name: String) -> String? {
        attribute(element, name) as? String
    }

    private static func describe(_ element: AXUIElement, names: [String]) -> String {
        names.compactMap { name -> String? in
            guard let value = attribute(element, name) else { return nil }
            if let string = value as? String {
                let key = name.lowercased()
                let relevant = ["space", "identifier", "title", "description", "role", "value", "frame"]
                    .contains { key.contains($0) }
                guard relevant || UUID(uuidString: string) != nil else { return nil }
                return "\(name)=\(String(reflecting: String(string.prefix(300))))"
            }
            if let number = value as? NSNumber { return "\(name)=\(number)" }
            if CFGetTypeID(value) == AXValueGetTypeID() {
                let axValue = value as! AXValue
                var frame = CGRect.zero
                if AXValueGetType(axValue) == .cgRect, AXValueGetValue(axValue, .cgRect, &frame) {
                    return "\(name)=\(frame)"
                }
            }
            return nil
        }.joined(separator: ", ")
    }
}
#endif
