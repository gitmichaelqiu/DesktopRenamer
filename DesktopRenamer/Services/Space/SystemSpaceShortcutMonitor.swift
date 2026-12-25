import AppKit
import CoreGraphics

/// Remembers when the user last pressed one of macOS's own Space shortcuts
/// (Control-Left/Right Arrow, or Control-1 to Control-0), so Space Lock can
/// treat the resulting switch as deliberate.
/// WindowServer consumes these shortcuts before NSEvent monitors see them, so a
/// listen-only session event tap is required. Only the time of a matching press
/// and the expected transition are kept.
final class SystemSpaceShortcutMonitor {
    static let shared = SystemSpaceShortcutMonitor()

    private var intent = SpaceShortcutIntent()
    private var eventTap: CFMachPort?
    private var eventTapSource: CFRunLoopSource?

    private init() {}

    /// Safe to call repeatedly; retries if Accessibility was not available yet.
    func startIfNeeded() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.startIfNeeded()
            }
            return
        }

        guard eventTap == nil, AXIsProcessTrusted() else { return }

        let callback: CGEventTapCallBack = { _, type, event, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let eventTap = SystemSpaceShortcutMonitor.shared.eventTap {
                    CGEvent.tapEnable(tap: eventTap, enable: true)
                }
                return nil
            }

            SystemSpaceShortcutMonitor.shared.handle(type: type, event: event)
            return Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            callback: callback,
            userInfo: nil
        ), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            return
        }

        eventTap = tap
        eventTapSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func handle(type: CGEventType, event: CGEvent) {
        guard type == .keyDown else { return }

        // Ignore the desktop shortcuts this app posts itself while moving a window.
        guard event.getIntegerValueField(.eventSourceUnixProcessID) != Int64(getpid()) else {
            return
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        guard Self.spaceKeyCodes.contains(keyCode),
              event.flags.contains(.maskControl),
              event.flags.isDisjoint(with: [.maskCommand, .maskAlternate, .maskShift]) else {
            return
        }

        guard let displays = CGSCopyManagedDisplaySpaces(_CGSDefaultConnection()) as? [NSDictionary] else {
            intent = SpaceShortcutIntent()
            return
        }
        let mainID = SpaceHelper.getMainDisplayUUID()
        let layouts = displays.compactMap { display -> SpaceShortcutIntent.Layout? in
            guard let displayID = display["Display Identifier"] as? String,
                  let current = display["Current Space"] as? [String: Any],
                  let currentID = SpaceHelper.managedIntegerValue(current["ManagedSpaceID"]),
                  let spaces = display["Spaces"] as? [[String: Any]] else { return nil }
            let ids = spaces.compactMap { SpaceHelper.managedIntegerValue($0["ManagedSpaceID"]).map(String.init) }
            guard ids.count == spaces.count else { return nil }
            let desktops = spaces.filter { $0["TileLayoutManager"] == nil }
                .compactMap { SpaceHelper.managedIntegerValue($0["ManagedSpaceID"]).map(String.init) }
            return SpaceShortcutIntent.Layout(
                displayID: SpaceHelper.normalizeDisplayID(displayID, mainUUID: mainID),
                currentID: String(currentID), spaceIDs: ids, desktopIDs: desktops
            )
        }
        intent.record(keyCode: keyCode, layouts: layouts, at: ProcessInfo.processInfo.systemUptime)
    }

    func consumeTransition(displayID: String, from: String, to: String) -> Bool {
        intent.consume(displayID: displayID, from: from, to: to, at: ProcessInfo.processInfo.systemUptime)
    }

    /// Left and Right Arrow, then the number row 1-9 and 0 (Desktop 1-10).
    private static let spaceKeyCodes: Set<Int64> = [
        123, 124,
        18, 19, 20, 21, 23, 22, 26, 28, 25, 29,
    ]
}
