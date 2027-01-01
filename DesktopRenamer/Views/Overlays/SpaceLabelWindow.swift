import Cocoa
import Combine
import QuartzCore

// The floating label window used to display space names.
class SpaceLabelWindow: NSPanel {
    let label: NSTextField
    let handleView: CollapsibleHandleView
    let contentContainer: NSView

    public let spaceId: String
    public let displayID: String
    public let isFullscreenSpace: Bool

    var cancellables = Set<AnyCancellable>()
    let spaceManager: SpaceManager
    weak var labelManager: SpaceLabelManager?
    var isUsingGlassEffect: Bool?
    var contentContainerConstraints: [NSLayoutConstraint] = []

    // State
    var isActiveMode: Bool = true
    var isCurrentSpaceLabel = false
    var isDragging = false
    var lastDragPoint: NSPoint = .zero
    var pendingVisibilityTask: DispatchWorkItem?
    var previewAnchorRetry = PreviewAnchorRetry()
    var isDocked: Bool = true
    var dockEdge: NSRectEdge = .maxX
    var previewSize: NSSize = NSSize(width: 800, height: 500)

    var isInvisibleAnchorMode: Bool = false

    // Constants
    static let baseActiveFontSize: CGFloat = 45
    static let basePreviewFontSize: CGFloat = 180
    static let handleSize = NSSize(width: 32, height: 60)
    static let previewOrderingCoolingPeriod: TimeInterval = 0.3

    var isHiddenCornerMode: Bool {
        return isActiveMode && !(labelManager?.showOnDesktop == true)
    }

    init(
        spaceId: String, name: String, displayID: String, isFullscreen: Bool,
        spaceManager: SpaceManager, labelManager: SpaceLabelManager,
        isActiveLabel: Bool
    ) {
        self.spaceId = spaceId
        self.displayID = displayID
        self.isFullscreenSpace = isFullscreen
        self.spaceManager = spaceManager
        self.labelManager = labelManager
        self.isActiveMode = isActiveLabel

        // Text Label
        self.label = NSTextField(labelWithString: name)
        self.label.alignment = .center
        self.label.textColor = .labelColor

        // Handle View
        self.handleView = CollapsibleHandleView()
        self.handleView.isHidden = true
        self.handleView.translatesAutoresizingMaskIntoConstraints = false

        // Container View
        self.contentContainer = NSView(frame: .zero)
        self.contentContainer.wantsLayer = true

        self.contentContainer.addSubview(self.label)
        self.contentContainer.addSubview(self.handleView)

        // Pin HandleView to container edges.
        NSLayoutConstraint.activate([
            self.handleView.leadingAnchor.constraint(equalTo: self.contentContainer.leadingAnchor),
            self.handleView.trailingAnchor.constraint(
                equalTo: self.contentContainer.trailingAnchor),
            self.handleView.topAnchor.constraint(equalTo: self.contentContainer.topAnchor),
            self.handleView.bottomAnchor.constraint(equalTo: self.contentContainer.bottomAnchor),
        ])

        // Screen identification logic.
        let foundScreen = NSScreen.screens.first(where: { screen in
            let screenID =
                screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber ?? 0
            let idString = "\(screen.localizedName) (\(screenID))"
            if idString == displayID || "\(screenID)" == displayID { return true }
            let cleanName = displayID.components(separatedBy: " (").first ?? displayID
            if screen.localizedName == cleanName { return true }

            guard let uuidRef = CGDisplayCreateUUIDFromDisplayID(screenID.uint32Value) else {
                return false
            }
            let uuid = uuidRef.takeRetainedValue()
            return (CFUUIDCreateString(nil, uuid) as String)
                .caseInsensitiveCompare(displayID) == .orderedSame
        })

        let normalizedDisplayID = displayID.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let isMainDisplay = normalizedDisplayID.isEmpty
            || normalizedDisplayID == "MAIN"
            || normalizedDisplayID == "UNKNOWN"
        let targetScreen = foundScreen ?? (isMainDisplay ? NSScreen.main ?? NSScreen.screens.first : nil)

        let startRect: NSRect
        if let targetScreen = targetScreen {
            let screenFrame = targetScreen.frame
            startRect = NSRect(
                x: screenFrame.midX - 100, y: screenFrame.midY - 50, width: 200, height: 100)
        } else {
            startRect = NSRect(x: 0, y: 0, width: 200, height: 100)
        }

        // Labels are interactive, but clicking or dragging one must not make
        // DesktopRenamer the active application. Activating a panel that is
        // assigned to a managed Space can make WindowServer select that Space.
        // Intentional programmatic switches temporarily opt out of this mode
        // through activateForSpaceSwitch().
        let styleMask: NSWindow.StyleMask = [
            .borderless, .fullSizeContentView, .nonactivatingPanel,
        ]
        super.init(contentRect: startRect, styleMask: styleMask, backing: .buffered, defer: false)

        self.isReleasedWhenClosed = false

        if targetScreen == nil {
            self.close()
            return
        }

        configureEffectView(force: true)

        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = false
        self.level = .floating
        self.becomesKeyOnlyIfNeeded = false
        self.hidesOnDeactivate = false

        // Collection Behavior
        // Both label roles remain managed so they participate in Mission
        // Control. Only active labels may accompany a fullscreen app; a
        // preview label belongs exclusively to its own background Space.
        // Giving previews .fullScreenAuxiliary lets WindowServer replicate
        // them over fullscreen Spaces during the enter/exit animation.
        // .ignoresCycle prevents label windows from appearing in Alt+Tab.
        self.collectionBehavior = isActiveLabel
            ? [.managed, .fullScreenAuxiliary, .ignoresCycle]
            : [.managed, .ignoresCycle]

        // Observers
        self.spaceManager.$spaceNameDict
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.updateName(self.spaceManager.getSpaceName(self.spaceId))
            }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            self, selector: #selector(repositionWindow),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        syncFromGlobalState()
        setupLiveBackgroundUpdate()

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            self.updateLayout(isCurrentSpace: self.isActiveMode)
            // Preview windows must be bound by SpaceLabelManager before they
            // are ordered. Ordering an unbound preview during launch can put
            // it on the launcher's current Space and make macOS switch Spaces.
            if self.isActiveMode {
                self.updateVisibility(animated: false)
            }
            self.updateInteractivity()
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    var canBecomeKeyOverride: Bool = false

    // Standard OS window behavior overrides.
    override var canBecomeKey: Bool { return canBecomeKeyOverride }
    override var canBecomeMain: Bool { return canBecomeKeyOverride }

}
