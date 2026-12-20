import SwiftUI
import ServiceManagement
import Combine
import Cocoa

class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate!
    var spaceManager: SpaceManager!
    var statusBarController: StatusBarController?
    var hotkeyManager: HotkeyManager!
    var gestureManager: GestureManager!

    private var cancellables = Set<AnyCancellable>()
    private var normalApplicationStartupAllowed = false
    private var normalApplicationStartupScheduled = false
    private var coreServicesStarted = false
    private var coreServicesStartupWorkItem: DispatchWorkItem?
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: startupWorkItem)

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            _ = UpdateManager.shared
        }
    }

    private func startCoreServices() {
        guard normalApplicationStartupAllowed, !coreServicesStarted else { return }
        coreServicesStarted = true
        coreServicesStartupWorkItem?.cancel()
        coreServicesStartupWorkItem = nil

        #if DEBUG
        // Temporary experiment: remove main-menu Command-N conflicts.
        if let mainMenu = NSApp.mainMenu {
            var removedCount = 0
            func removeCommandN(from menu: NSMenu) {
                for item in menu.items {
                    if let submenu = item.submenu {
                        removeCommandN(from: submenu)
                    }
                    if item.keyEquivalent.lowercased() == "n",
                       item.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask) == .command {
                        print("Shortcut experiment: removing main-menu item \(item.title)")
                        menu.removeItem(item)
                        removedCount += 1
                    }
                }
            }
            removeCommandN(from: mainMenu)
            print("Shortcut experiment: removed \(removedCount) main-menu Command-N items")
        } else {
            print("Shortcut experiment: no main menu found")
        }
        #endif

        spaceManager = SpaceManager()
        gestureManager = GestureManager(spaceManager: spaceManager)

        statusBarController = StatusBarController(
            spaceManager: spaceManager,
            hotkeyManager: hotkeyManager,
            gestureManager: gestureManager
        )

        setupHotkeyBindings()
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

        guard components.host == "settings" else { return }
        DispatchQueue.main.async {
            self.statusBarController?.openSettingsWindow()
        }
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
