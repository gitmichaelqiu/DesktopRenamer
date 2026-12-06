import SwiftUI
import ServiceManagement
import Combine
import Cocoa

class AppDelegate: NSObject, NSApplicationDelegate {
    private struct WidgetSpaceSwitchTarget {
        let persistentID: String?
        let uuid: String?
        let number: Int?
        let displayID: String?
    }

    static var shared: AppDelegate!
    var spaceManager: SpaceManager!
    var statusBarController: StatusBarController?
    var hotkeyManager: HotkeyManager!
    var gestureManager: GestureManager!

    private var cancellables = Set<AnyCancellable>()
    private var pendingWidgetSpaceSwitch: WidgetSpaceSwitchTarget?
    private var normalApplicationStartupAllowed = false
    private var normalApplicationStartupScheduled = false
    private var coreServicesStarted = false
    private var coreServicesStartupWorkItem: DispatchWorkItem?
    private var widgetSwitchRetryWorkItem: DispatchWorkItem?
    private var widgetSwitchRetryCount = 0
    var onboardingWindowController: NSWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self

        if DesktopRenamerMigrationFinalizer.shared.startIfRequested() {
            return
        }

        if DesktopRenamerBridgeMigrationManager.shared.beginIfNeeded(completion: { [weak self] in
            self?.startNormalApplication()
        }) {
            return
        }

        startNormalApplication()
    }

    private func startNormalApplication() {
        guard !normalApplicationStartupScheduled else { return }
        normalApplicationStartupScheduled = true
        normalApplicationStartupAllowed = true
        NSApp.setActivationPolicy(.accessory)

        DesktopRenamerIdentityMigration.prepareLegacyBridgeLaunch()
        DesktopRenamerIdentityMigration.prepareNormalLaunch()

        let hasInitialized = UserDefaults.standard.bool(forKey: "HasInitializedDefaults")
        if !hasInitialized {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: "HasInitializedDefaults")
        }

        self.hotkeyManager = HotkeyManager()

        // Check for first launch to present the onboarding screen.
        let hasSeenOnboarding = UserDefaults.standard.bool(forKey: "hasSeenSplashScreen")
        if !hasSeenOnboarding {
            showOnboarding()
        }

        let startupWorkItem = DispatchWorkItem { [weak self] in
            self?.startCoreServices()
        }
        coreServicesStartupWorkItem = startupWorkItem
        if pendingWidgetSpaceSwitch != nil {
            startCoreServices()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: startupWorkItem)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            _ = UpdateManager.shared
        }
    }

    private func startCoreServices() {
        guard normalApplicationStartupAllowed, !coreServicesStarted else { return }
        coreServicesStarted = true
        coreServicesStartupWorkItem?.cancel()
        coreServicesStartupWorkItem = nil

        spaceManager = SpaceManager()
        gestureManager = GestureManager(spaceManager: spaceManager)

        statusBarController = StatusBarController(
            spaceManager: spaceManager,
            hotkeyManager: hotkeyManager,
            gestureManager: gestureManager
        )

        setupHotkeyBindings()
        performPendingWidgetSpaceSwitch()
    }

    private func setupHotkeyBindings() {
        hotkeyManager.switchLeftTriggered
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.spaceManager.switchToPreviousSpace() }
            .store(in: &cancellables)

        hotkeyManager.switchRightTriggered
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.spaceManager.switchToNextSpace() }
            .store(in: &cancellables)

        hotkeyManager.moveWindowNextTriggered
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.spaceManager.moveActiveWindowToNextSpace() }
            .store(in: &cancellables)

        hotkeyManager.moveWindowPreviousTriggered
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.spaceManager.moveActiveWindowToPreviousSpace() }
            .store(in: &cancellables)

        hotkeyManager.moveWindowNumberTriggered
            .receive(on: DispatchQueue.main)
            .sink { [weak self] number in self?.spaceManager.moveActiveWindowToSpace(number: number) }
            .store(in: &cancellables)

        hotkeyManager.switchSpaceNumberTriggered
            .receive(on: DispatchQueue.main)
            .sink { [weak self] number in self?.spaceManager.switchToSpace(number: number) }
            .store(in: &cancellables)

        hotkeyManager.reloadLabelsTriggered
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                Task { @MainActor in
                    self?.statusBarController?.labelManager.reloadAllWindows()
                }
            }
            .store(in: &cancellables)

        hotkeyManager.moveWindowNextDisplayTriggered
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.spaceManager.moveActiveWindowToNextDisplay() }
            .store(in: &cancellables)

        hotkeyManager.moveWindowPreviousDisplayTriggered
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.spaceManager.moveActiveWindowToPreviousDisplay() }
            .store(in: &cancellables)

        hotkeyManager.toggleLockTriggered
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self = self else { return }
                self.spaceManager.toggleLockSpace(self.spaceManager.currentSpaceUUID)
            }
            .store(in: &cancellables)

        hotkeyManager.restoreWindowsTriggered
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.spaceManager.restoreAllMovedWindows()
            }
            .store(in: &cancellables)

        hotkeyManager.launcherTriggered
            .receive(on: DispatchQueue.main)
            .sink {
                LauncherWindowController.shared.toggle()
            }
            .store(in: &cancellables)
    }

    func showOnboarding(on parentWindow: NSWindow? = nil) {
        if let existing = onboardingWindowController {
            if let window = existing.window, window.isVisible {
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
                return
            }
        }

        let onboardingView = OnboardingView(hotkeyManager: hotkeyManager) { [weak self] in
            Task { @MainActor in
                UserDefaults.standard.set(true, forKey: "hasSeenSplashScreen")

                if let gestureManager = self?.gestureManager {
                    gestureManager.isEnabled = UserDefaults.standard.bool(forKey: "GestureManager.Enabled")
                    if let moveWindowOnOption = UserDefaults.standard.object(forKey: "GestureManager.MoveWindowOnOption") as? Bool {
                        gestureManager.moveWindowOnOption = moveWindowOnOption
                    }
                }
                if let labelManager = self?.statusBarController?.labelManager {
                    labelManager.showPreviewLabels = UserDefaults.standard.object(forKey: "kShowPreviewLabels") == nil ? true : UserDefaults.standard.bool(forKey: "kShowPreviewLabels")
                    labelManager.showActiveLabels = UserDefaults.standard.object(forKey: "kShowActiveLabels") == nil ? true : UserDefaults.standard.bool(forKey: "kShowActiveLabels")
                }

                if let parent = parentWindow, let sheet = self?.onboardingWindowController?.window {
                    parent.endSheet(sheet)
                } else {
                    self?.onboardingWindowController?.close()
                    self?.onboardingWindowController = nil
                }

                // Automatically switch to About page of settings.
                self?.statusBarController?.openSettingsWindow(tab: .about)
            }
        }

        let hostingController = NSHostingController(rootView: onboardingView)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 550, height: 450),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.contentViewController = hostingController

        let windowController = NSWindowController(window: window)
        self.onboardingWindowController = windowController

        if let parent = parentWindow {
            parent.beginSheet(window) { _ in
                self.onboardingWindowController = nil
            }
        } else {
            window.center()
            windowController.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        spaceManager?.prepareForTermination()
    }

    func showDiagnosticReportWindow() {
        // Ensure the settings window is open so we can present the sheet on it.
        statusBarController?.openSettingsWindow(tab: .general)

        // Find the settings window by its identifier.
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "SettingsWindow" }) else {
            return
        }

        // Don't stack another sheet if one is already presented.
        guard window.attachedSheet == nil else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        guard let spaceManager else { return }
        let hostingController = NSHostingController(
            rootView: GeneralSettingsView.DiagnosticSheetView(spaceManager: spaceManager)
        )
        let sheetWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 400),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        sheetWindow.title = "Diagnostic Report"
        sheetWindow.titlebarAppearsTransparent = true
        sheetWindow.isMovableByWindowBackground = true
        sheetWindow.contentViewController = hostingController
        sheetWindow.isReleasedWhenClosed = false

        window.beginSheet(sheetWindow) { _ in
            sheetWindow.orderOut(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusBarController?.openSettingsWindow()
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { handleURL(url) }
    }

    private func handleURL(_ url: URL) {
        guard url.scheme == "desktoprenamer",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        else { return }

        if components.host == "settings" {
            DispatchQueue.main.async {
                self.statusBarController?.openSettingsWindow()
            }
            return
        }

        guard components.host == "switch",
              let queryItems = components.queryItems
        else { return }

        let target = WidgetSpaceSwitchTarget(
            persistentID: queryItems.first(where: { $0.name == "persistentID" })?.value,
            uuid: queryItems.first(where: { $0.name == "uuid" })?.value,
            number: queryItems.first(where: { $0.name == "num" })?.value.flatMap(Int.init),
            displayID: queryItems.first(where: { $0.name == "displayID" })?.value
        )
        guard target.persistentID != nil || target.uuid != nil || target.number != nil else {
            return
        }

        DiagnosticEventLog.shared.record(
            subsystem: "Widget",
            level: "info",
            "received switch request persistentID=\(target.persistentID ?? "nil"), uuid=\(target.uuid ?? "nil"), number=\(target.number.map(String.init) ?? "nil"), display=\(target.displayID ?? "nil")"
        )
        DispatchQueue.main.async { [weak self] in
            self?.switchToWidgetSpace(target)
        }
    }

    private func switchToWidgetSpace(_ target: WidgetSpaceSwitchTarget) {
        guard let manager = spaceManager else {
            pendingWidgetSpaceSwitch = target
            if normalApplicationStartupAllowed {
                startCoreServices()
            }
            return
        }

        guard let liveState = SpaceHelper.getSystemState() else {
            pendingWidgetSpaceSwitch = target
            scheduleWidgetSpaceSwitchRetry()
            return
        }

        guard let resolution = resolveWidgetSpace(
            target,
            in: liveState,
            cachedSpaces: manager.spaceNameDict
        ) else {
            pendingWidgetSpaceSwitch = nil
            widgetSwitchRetryCount = 0
            DiagnosticEventLog.shared.record(
                subsystem: "Widget",
                level: "warning",
                "could not resolve live switch target persistentID=\(target.persistentID ?? "nil"), uuid=\(target.uuid ?? "nil"), number=\(target.number.map(String.init) ?? "nil"), display=\(target.displayID ?? "nil")"
            )
            return
        }

        pendingWidgetSpaceSwitch = nil
        widgetSwitchRetryCount = 0
        widgetSwitchRetryWorkItem?.cancel()
        widgetSwitchRetryWorkItem = nil
        DiagnosticEventLog.shared.record(
            subsystem: "Widget",
            level: "info",
            "resolved switch target via \(resolution.method): space=\(resolution.space.id), display=\(resolution.space.displayID), number=\(resolution.space.num)"
        )
        // Widget links are direct navigation, so don't inherit the configured
        // gesture duration that can delay or misdirect a Space switch.
        manager.switchToSpace(resolution.space, forceInstant: true)
    }

    private func resolveWidgetSpace(
        _ target: WidgetSpaceSwitchTarget,
        in liveState: (spaces: [DesktopSpace], currentUUID: String, displayID: String),
        cachedSpaces: [DesktopSpace]
    ) -> (space: DesktopSpace, method: String)? {
        let cachedSpace = target.uuid.flatMap { uuid in
            cachedSpaces.first(where: { $0.id == uuid })
        }

        if let persistentID = target.persistentID,
           let space = liveState.spaces.first(where: {
               $0.persistentID?.caseInsensitiveCompare(persistentID) == .orderedSame
           }) {
            return (space, "persistent ID")
        }

        let cachedPersistentID = target.persistentID ?? cachedSpace?.persistentID
        if let persistentID = cachedPersistentID,
           let space = liveState.spaces.first(where: {
               $0.persistentID?.caseInsensitiveCompare(persistentID) == .orderedSame
           }) {
            return (space, "cached persistent ID")
        }

        if cachedPersistentID == nil,
           let uuid = target.uuid,
           let space = liveState.spaces.first(where: { $0.id == uuid }) {
            return (space, "managed-space ID")
        }

        guard let number = target.number ?? cachedSpace?.num else { return nil }
        let requestedDisplayID = (target.displayID ?? cachedSpace?.displayID).flatMap { displayID in
            displayID.isEmpty || displayID.caseInsensitiveCompare("Main") == .orderedSame
                ? nil
                : displayID
        } ?? liveState.displayID
        guard let space = liveState.spaces.first(where: {
            $0.num == number
                && $0.displayID.caseInsensitiveCompare(requestedDisplayID) == .orderedSame
        }) else {
            return nil
        }
        return (space, cachedPersistentID == nil ? "display and number" : "position fallback")
    }

    private func scheduleWidgetSpaceSwitchRetry() {
        guard widgetSwitchRetryWorkItem == nil else { return }
        guard widgetSwitchRetryCount < 10 else {
            pendingWidgetSpaceSwitch = nil
            widgetSwitchRetryCount = 0
            DiagnosticEventLog.shared.record(
                subsystem: "Widget",
                level: "error",
                "discarded switch request because WindowServer space state stayed unavailable"
            )
            return
        }

        widgetSwitchRetryCount += 1
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.widgetSwitchRetryWorkItem = nil
            self.performPendingWidgetSpaceSwitch()
        }
        widgetSwitchRetryWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: workItem)
    }

    private func performPendingWidgetSpaceSwitch() {
        guard let target = pendingWidgetSpaceSwitch else { return }
        switchToWidgetSpace(target)
    }
}

@main
struct DesktopRenamerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage("ShowDemoVideos") private var showDemoVideos = true

    init() {
        NSSplitViewItem.swizzle()
    }

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appInfo) { }
            CommandGroup(replacing: .appSettings) { }

            CommandGroup(after: .sidebar) {
                Divider()
                Toggle(isOn: $showDemoVideos) {
                    Text("Show Demo Videos")
                }
            }

            CommandGroup(after: .help) {
                Divider()
                Button("Diagnostic Report") {
                    AppDelegate.shared.showDiagnosticReportWindow()
                }
                Button("GitHub Issues") {
                    if let url = URL(string: "https://github.com/gitmichaelqiu/DesktopRenamer/issues") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
    }
}
