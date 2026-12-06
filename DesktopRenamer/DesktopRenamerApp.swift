import SwiftUI
import ServiceManagement
import Combine
import Cocoa

class AppDelegate: NSObject, NSApplicationDelegate {
    private enum WidgetSpaceSwitchTarget {
        case uuid(String)
        case number(Int)
    }

    static var shared: AppDelegate!
    var spaceManager: SpaceManager!
    var statusBarController: StatusBarController?
    var hotkeyManager: HotkeyManager!
    var gestureManager: GestureManager!

    private var cancellables = Set<AnyCancellable>()
    private var pendingWidgetSpaceSwitch: WidgetSpaceSwitchTarget?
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

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            self.spaceManager = SpaceManager()
            self.gestureManager = GestureManager(spaceManager: self.spaceManager)

            self.statusBarController = StatusBarController(
                spaceManager: self.spaceManager,
                hotkeyManager: self.hotkeyManager,
                gestureManager: self.gestureManager
            )

            self.setupHotkeyBindings()
            self.performPendingWidgetSpaceSwitch()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            _ = UpdateManager.shared
        }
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

        let target: WidgetSpaceSwitchTarget
        // UUIDs are unique across displays, so prefer them to the legacy number parameter.
        if let uuid = queryItems.first(where: { $0.name == "uuid" })?.value {
            target = .uuid(uuid)
        } else if let numString = queryItems.first(where: { $0.name == "num" })?.value,
                  let spaceNum = Int(numString) {
            target = .number(spaceNum)
        } else {
            return
        }

        DispatchQueue.main.async { [weak self] in
            self?.switchToWidgetSpace(target)
        }
    }

    private func switchToWidgetSpace(_ target: WidgetSpaceSwitchTarget) {
        guard let manager = spaceManager else {
            // The deep link can arrive during the app's deferred startup. Keep
            // the latest target and dispatch it as soon as SpaceManager is ready.
            pendingWidgetSpaceSwitch = target
            return
        }

        switch target {
        case .uuid(let uuid):
            guard let space = manager.spaceNameDict.first(where: { $0.id == uuid }) else { return }
            manager.switchToSpace(space, forceInstant: true)
        case .number(let spaceNum):
            guard let space = manager.spaceNameDict.first(where: {
                $0.num == spaceNum && $0.displayID == manager.currentDisplayID
            }) else { return }
            manager.switchToSpace(space, forceInstant: true)
        }
    }

    private func performPendingWidgetSpaceSwitch() {
        guard let target = pendingWidgetSpaceSwitch else { return }
        pendingWidgetSpaceSwitch = nil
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
