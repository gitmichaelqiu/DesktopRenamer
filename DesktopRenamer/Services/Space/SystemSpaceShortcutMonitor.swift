import AppKit
import CoreGraphics

/// Remembers when the user last pressed one of macOS's own Space shortcuts
/// (Control-Left/Right Arrow, or Control-1 to Control-0), so Space Lock can
/// treat the resulting switch as deliberate.
/// WindowServer consumes these shortcuts before NSEvent monitors see them, so a
/// listen-only session event tap is required. Only the time of a matching press
/// is kept.
final class SystemSpaceShortcutMonitor {
    static let shared = SystemSpaceShortcutMonitor()

    private(set) var lastShortcutTime: TimeInterval = 0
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
              event.flags.isDisjoint(with: [.maskCommand, .maskAlternate]) else {
            return
        }

        lastShortcutTime = Date().timeIntervalSince1970
    }

    /// Left and Right Arrow, then the number row 1-9 and 0 (Desktop 1-10).
    private static let spaceKeyCodes: Set<Int64> = [
        123, 124,
        18, 19, 20, 21, 23, 22, 26, 28, 25, 29,
    ]
}
