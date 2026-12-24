import Foundation
import AppKit
import SwiftUI

class SpaceManager: ObservableObject {
    static let spacesKey = "com.michaelqiu.desktoprenamer.spaces"
    static let nameCacheKey = "com.michaelqiu.desktoprenamer.namecache"
    static let indexCacheKey = "com.michaelqiu.desktoprenamer.indexcache"
    static let bootSessionKey = "com.michaelqiu.desktoprenamer.namecache.bootsession"
    static let isAPIEnabledKey = "com.michaelqiu.desktoprenamer.isapienabled"
    static let grabOffsetXKey = "com.michaelqiu.desktoprenamer.grabOffsetX"
    static let grabOffsetYKey = "com.michaelqiu.desktoprenamer.grabOffsetY"
    static let lockedSpaceIDsKey = "com.michaelqiu.desktoprenamer.lockedSpaceIDs"
    static let movedWindowsOriginalSpacesKey = "com.michaelqiu.desktoprenamer.movedWindowsOriginalSpaces"
    static let autoRestoreWindowsOnUnlockKey = "com.michaelqiu.desktoprenamer.autoRestoreWindowsOnUnlock"
    static let returnToOriginalAfterBatchMoveKey = "com.michaelqiu.desktoprenamer.returnToOriginalAfterBatchMove"
    static let appGrabExceptionsKey = "com.michaelqiu.desktoprenamer.appGrabExceptions"
    static let autoRearrangeFullscreenSpacesKey = "com.michaelqiu.desktoprenamer.autoRearrangeFullscreenSpaces"
    static let displayOrderModeKey = "com.michaelqiu.desktoprenamer.displayOrderMode"
    static let customDisplayOrderKey = "com.michaelqiu.desktoprenamer.customDisplayOrder"
    static let restoreSpaceOrderAfterDisplayDisconnectKey = "com.michaelqiu.desktoprenamer.restoreSpaceOrderAfterDisplayDisconnect"
    static let displayDisconnectSpaceOrderSnapshotKey = "com.michaelqiu.desktoprenamer.displayDisconnectSpaceOrderSnapshot"
    static let stableDisplaySpaceOrderKey = "com.michaelqiu.desktoprenamer.stableDisplaySpaceOrder"
    
    @Published var currentSpaceUUID: String = ""
    @Published var currentRawSpaceUUID: String = ""
    @Published var currentDisplayID: String = "Main"
    @Published var autoEditBundleID: String? = nil
    
    // Tracks active space per display to ensure local switching context
    @Published var currentSpaceByDisplay: [String: String] = [:]
    
    @Published var spaceNameDict: [DesktopSpace] = []
    var confirmedRemovedSpaceIDs = Set<String>()
    
    // Convenience views for the current display
    var currentDisplaySpaces: [DesktopSpace] {
        spaceNameDict
            .filter { $0.displayID == currentDisplayID }
            .sorted { $0.num < $1.num }
    }
    
    var nameCache: [String: String] = [:]
    var indexCache: [String: String] = [:]
    var currentBootSessionID: String?
    var shouldRestoreNamesByPositionAfterBoot = false
    
    @Published var currentNcCount: Int = 0
    @Published var currentIsDesktop: Bool = false
    
    // Stabilization state for system wake events
    var lastWakeTime: Date = .distantPast
    let wakeCoolingDuration: TimeInterval = 15.0
    let wakeRecoveryDelay: TimeInterval = 3.0
    var isSystemSleeping = false
    var wakeRecoveryWorkItem: DispatchWorkItem?
    var isInWakeCoolingPeriod: Bool {
        Date().timeIntervalSince(lastWakeTime) < wakeCoolingDuration
    }

    // Retry state for space change detection (Cmd+Tab switches can fire notifications
    // before CGS state stabilizes, causing stale labels)
    var spaceChangeRetryCount: Int = 0
    let maxSpaceChangeRetries: Int = 5
    var spaceChangeRetryWorkItem: DispatchWorkItem?
    var spaceChangeRetryGeneration = 0
    var spaceChangeRetryObservedSpaceID: String?
    var spaceChangeRetryObservedPasses = 0
    var spaceChangeRetryDisplayID: String?
    // Monitor notifications can arrive in bursts while WindowServer is
    // settling a gesture. Keep only the newest observation and give the
    // gesture transaction a chance to emit before reconciling the model.
    var pendingMonitorSpaceChange: (rawUUID: String, isDesktop: Bool, ncCount: Int, displayID: String)?
    var monitorSpaceChangeWorkItem: DispatchWorkItem?
    var monitorSpaceChangeGeneration = 0
    var screenParametersWorkItem: DispatchWorkItem?
    var screenParameterRefreshPendingAfterSettings = false
    var displayDisconnectOrderWorkItem: DispatchWorkItem?
    var displayDisconnectOrderGeneration = 0
    var isRestoringDisplaySpaceOrder = false
    var displayDisconnectSpaceOrderSnapshot: DisplayDisconnectSpaceOrderSnapshot?
    var stableDisplaySpaceOrder: StableDisplaySpaceOrder?
    
    // Display Cache
    @Published var connectedDisplayUUIDs: Set<String> = []

    // Periodic space layout check to detect new spaces created in Mission Control
    // without an explicit space switch event.
    var spaceLayoutCheckTimer: Timer?
    let spaceLayoutCheckInterval: TimeInterval = 5.0
    
    // Space locking state and configurations

    // Prevents unbounded recursive retry in moveActiveWindowToSpace when
    // AXFullScreen=false is silently ignored by the target app.
    var fullscreenExitRetrying: Set<String> = []

    @Published var lockedSpaceIDs: Set<String> = []
    @Published var movedWindowsOriginalSpaces: [Int: (originalSpaceUUID: String, currentSpaceUUID: String, pid: Int32)] = [:]
    @Published var displayOrderMode: DisplayOrderMode {
        didSet {
            UserDefaults.standard.set(displayOrderMode.rawValue, forKey: SpaceManager.displayOrderModeKey)
        }
    }
    @Published var customDisplayOrder: [String] {
        didSet {
            UserDefaults.standard.set(customDisplayOrder, forKey: SpaceManager.customDisplayOrderKey)
        }
    }
    var movedWindowRestoreQueue = MovedWindowRestoreQueueCoordinator()
    var movedWindowRestoreInitialSpaceUUID: String?
    var lastManualSwitchTime: TimeInterval = 0
    var lastManualSwitchTargetUUID: String? = nil
    var activeProgrammaticSwitchGeneration: UInt64?
    // A confirmed destination is protected from older monitor/retry reads on
    // the same display. The pending request is separate while a transaction
    // is settling; non-gesture instant primitives still confirm at the
    // request boundary because they do not emit a completion notification.
    var confirmedSpaceObservationFence = SpaceObservationFence()
    var nextSpaceObservationGeneration: UInt64 = 0
    var pendingProgrammaticSpaceSwitches: [String: (spaceID: String, generation: UInt64)] = [:]
    var latestProgrammaticSwitchRequestIDs: [String: UInt64] = [:]
    
    @Published var returnToOriginalAfterBatchMove: Bool {
        didSet {
            UserDefaults.standard.set(returnToOriginalAfterBatchMove, forKey: SpaceManager.returnToOriginalAfterBatchMoveKey)
        }
    }

    @Published var autoRearrangeFullscreenSpaces: Bool {
        didSet {
            UserDefaults.standard.set(autoRearrangeFullscreenSpaces, forKey: SpaceManager.autoRearrangeFullscreenSpacesKey)
        }
    }

    @Published var restoreSpaceOrderAfterDisplayDisconnect: Bool {
        didSet {
            UserDefaults.standard.set(
                restoreSpaceOrderAfterDisplayDisconnect,
                forKey: SpaceManager.restoreSpaceOrderAfterDisplayDisconnectKey
            )
            if !restoreSpaceOrderAfterDisplayDisconnect {
                clearDisplayDisconnectSpaceOrderSnapshot(reason: "automatic recovery was disabled")
            }
        }
    }

    @Published var autoRestoreWindowsOnUnlock: Bool {
        didSet {
            UserDefaults.standard.set(autoRestoreWindowsOnUnlock, forKey: SpaceManager.autoRestoreWindowsOnUnlockKey)
        }
    }
    
    @Published var grabOffsetX: Double {
        didSet {
            UserDefaults.standard.set(grabOffsetX, forKey: SpaceManager.grabOffsetXKey)
        }
    }
    
    @Published var grabOffsetY: Double {
        didSet {
            UserDefaults.standard.set(grabOffsetY, forKey: SpaceManager.grabOffsetYKey)
        }
    }
    
    @Published var appGrabExceptions: [AppGrabException] = [] {
        didSet {
            if let data = try? JSONEncoder().encode(appGrabExceptions) {
                UserDefaults.standard.set(data, forKey: SpaceManager.appGrabExceptionsKey)
            }
        }
    }
    
    static var isAPIEnabled: Bool {
        get { UserDefaults.standard.object(forKey: isAPIEnabledKey) == nil ? true : UserDefaults.standard.bool(forKey: isAPIEnabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: isAPIEnabledKey) }
    }
    
    public var spaceAPI: SpaceAPI?
    
    init() {
        let savedDisplayOrderMode = UserDefaults.standard.string(forKey: SpaceManager.displayOrderModeKey)
            .flatMap(DisplayOrderMode.init(rawValue:))
        self.displayOrderMode = savedDisplayOrderMode ?? .automatic
        self.customDisplayOrder = UserDefaults.standard.stringArray(forKey: SpaceManager.customDisplayOrderKey) ?? []
        self.returnToOriginalAfterBatchMove = UserDefaults.standard.object(forKey: SpaceManager.returnToOriginalAfterBatchMoveKey) == nil ? true : UserDefaults.standard.bool(forKey: SpaceManager.returnToOriginalAfterBatchMoveKey)
        self.autoRearrangeFullscreenSpaces = UserDefaults.standard.bool(forKey: SpaceManager.autoRearrangeFullscreenSpacesKey)
        self.restoreSpaceOrderAfterDisplayDisconnect = UserDefaults.standard.object(forKey: SpaceManager.restoreSpaceOrderAfterDisplayDisconnectKey) == nil
            ? true
            : UserDefaults.standard.bool(forKey: SpaceManager.restoreSpaceOrderAfterDisplayDisconnectKey)
        self.autoRestoreWindowsOnUnlock = UserDefaults.standard.bool(forKey: SpaceManager.autoRestoreWindowsOnUnlockKey)

        if let savedLocked = UserDefaults.standard.stringArray(forKey: SpaceManager.lockedSpaceIDsKey) {
            self.lockedSpaceIDs = Set(savedLocked)
        }
        
        self.grabOffsetX = UserDefaults.standard.object(forKey: SpaceManager.grabOffsetXKey) == nil ? 13.0 : UserDefaults.standard.double(forKey: SpaceManager.grabOffsetXKey)
        self.grabOffsetY = UserDefaults.standard.object(forKey: SpaceManager.grabOffsetYKey) == nil ? 25.0 : UserDefaults.standard.double(forKey: SpaceManager.grabOffsetYKey)
        
        if let data = UserDefaults.standard.data(forKey: SpaceManager.appGrabExceptionsKey),
           let exceptions = try? JSONDecoder().decode([AppGrabException].self, from: data) {
            self.appGrabExceptions = exceptions
        } else {
            self.appGrabExceptions = []
        }
        
        loadSavedData()
        self.spaceAPI = MainActor.assumeIsolated {
            SpaceAPI(spaceManager: self)
        }
        

        MainActor.assumeIsolated {
            self.spaceAPI?.setupListener()
        }
        if SpaceManager.isAPIEnabled {
            MainActor.assumeIsolated {
                self.spaceAPI?.broadcastAPIState(isEnabled: true)
            }
        }
        
        SpaceHelper.startMonitoring { [weak self] rawUUID, isDesktop, ncCnt, displayID in
            self?.handleSpaceChange(rawUUID, isDesktop: isDesktop, ncCount: ncCnt, displayID: displayID, source: "Monitor")
        } onAuthoritativeChange: { [weak self] spacesByDisplay in
            self?.handleAuthoritativeSpaceChange(spacesByDisplay)
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleProgrammaticSwitchStarted(_:)),
            name: NSNotification.Name("SpaceProgrammaticSwitchStarted"),
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleProgrammaticSwitchFinished(_:)),
            name: NSNotification.Name("SpaceProgrammaticSwitchFinished"),
            object: nil
        )
        
        NotificationCenter.default.addObserver(self, selector: #selector(screenParametersDidChange), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(systemWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(systemDidWake), name: NSWorkspace.didWakeNotification, object: nil)
        
        prepareDisplayDisconnectSnapshotForTopologyChange()
        refreshConnectedDisplays()
        startPeriodicSpaceLayoutCheck()
        refreshSpaceState()
    }
    
    @discardableResult
    func toggleLockSpace(_ spaceID: String) -> Bool {
        guard let space = spaceNameDict.first(where: { $0.id == spaceID }), !space.isFullscreen else {
            return false
        }

        let wasLocked = lockedSpaceIDs.contains(spaceID)
        if wasLocked {
            lockedSpaceIDs.remove(spaceID)
        } else {
            lockedSpaceIDs.insert(spaceID)
        }
        UserDefaults.standard.set(Array(lockedSpaceIDs), forKey: SpaceManager.lockedSpaceIDsKey)
        objectWillChange.send()

        let isNowLocked = lockedSpaceIDs.contains(spaceID)
        if wasLocked && !isNowLocked && autoRestoreWindowsOnUnlock {
            restoreMovedWindows(fromOriginalSpaceUUID: spaceID)
        }
        return isNowLocked
    }

    func toggleLockAllSpaces() {
        let allNonFullscreen = spaceNameDict.filter { !$0.isFullscreen }.map { $0.id }
        let allLocked = !allNonFullscreen.isEmpty && allNonFullscreen.allSatisfy { lockedSpaceIDs.contains($0) }
        if allLocked {
            for id in allNonFullscreen { lockedSpaceIDs.remove(id) }
        } else {
            for id in allNonFullscreen { lockedSpaceIDs.insert(id) }
        }
        UserDefaults.standard.set(Array(lockedSpaceIDs), forKey: SpaceManager.lockedSpaceIDsKey)
        objectWillChange.send()

        if allLocked && autoRestoreWindowsOnUnlock {
            restoreAllMovedWindows()
        }
    }

    func cleanMovedWindows() {
        movedWindowsOriginalSpaces.removeAll()
        movedWindowRestoreQueue.clearPending()
    }
    
    deinit {
        wakeRecoveryWorkItem?.cancel()
        spaceChangeRetryWorkItem?.cancel()
        monitorSpaceChangeWorkItem?.cancel()
        screenParametersWorkItem?.cancel()
        displayDisconnectOrderWorkItem?.cancel()
        if Thread.isMainThread {
            SpaceHelper.stopMonitoring()
        } else {
            DispatchQueue.main.async {
                SpaceHelper.stopMonitoring()
            }
        }
        // Timer invalidation is not thread-safe; deinit can run on any thread.
        if let timer = spaceLayoutCheckTimer {
            DispatchQueue.main.async {
                timer.invalidate()
            }
        }
        NotificationCenter.default.removeObserver(self)
    }
    
    @objc private func systemDidWake() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            // A wake notification can arrive even when the sleep notification
            // was delivered while the main queue was busy. Ensure monitoring is
            // suspended before scheduling any post-wake CGS work.
            if !self.isSystemSleeping {
                self.prepareForSystemSleep()
            }
            self.recoverFromSystemWake()
        }
    }

    @objc private func systemWillSleep() {
        DispatchQueue.main.async { [weak self] in
            self?.prepareForSystemSleep()
        }
    }

    private func prepareForSystemSleep() {
        guard !isSystemSleeping else { return }

        isSystemSleeping = true
        wakeRecoveryWorkItem?.cancel()
        wakeRecoveryWorkItem = nil
        cancelDisplayDisconnectOrderWork()
        cancelPendingMonitorSpaceChange()
        cancelSpaceChangeRetry()
        stopPeriodicSpaceLayoutCheck()
        SpaceHelper.stopMonitoring()
        DiagnosticEventLog.shared.record(subsystem: "SpaceManager", level: "info", "System sleep detected; suspended space monitoring")
    }

    private func recoverFromSystemWake() {
        lastWakeTime = Date()
        isSystemSleeping = true
        wakeRecoveryWorkItem?.cancel()

        // WindowServer can preserve stale label-window assignments while it
        // rebuilds Mission Control after wake. Recreate labels after recovery.
        DispatchQueue.main.async {
            AppDelegate.shared.statusBarController?.labelManager.resetForSystemTransition()
        }

        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self, self.isSystemSleeping else { return }

            self.isSystemSleeping = false
            print("SpaceManager: Wake stabilization complete. Restarting space monitoring.")
            SpaceHelper.startMonitoring { [weak self] rawUUID, isDesktop, ncCnt, displayID in
                self?.handleSpaceChange(rawUUID, isDesktop: isDesktop, ncCount: ncCnt, displayID: displayID, source: "Monitor")
            } onAuthoritativeChange: { [weak self] spacesByDisplay in
                self?.handleAuthoritativeSpaceChange(spacesByDisplay)
            }
            self.prepareDisplayDisconnectSnapshotForTopologyChange()
            self.refreshConnectedDisplays()
            self.startPeriodicSpaceLayoutCheck()
            self.refreshSpaceState()

            DiagnosticEventLog.shared.record(subsystem: "SpaceManager", level: "info", "Wake recovery completed; space monitoring resumed")

            // Allow the first reconciliation to complete before creating
            // windows. A second refresh handles displays that become available
            // slightly later than the wake event.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard let self = self, !self.isSystemSleeping else { return }
                self.refreshSpaceState()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                AppDelegate.shared.statusBarController?.labelManager.reloadAllWindows()
            }
        }

        wakeRecoveryWorkItem = workItem
        print("SpaceManager: System wake detected. Suspending CGS reads for \(wakeRecoveryDelay)s.")
        DiagnosticEventLog.shared.record(subsystem: "SpaceManager", level: "info", "System wake detected; delaying recovery")
        DispatchQueue.main.asyncAfter(deadline: .now() + wakeRecoveryDelay, execute: workItem)
    }
    
    @objc private func screenParametersDidChange() {
        guard !isSystemSleeping else { return }

        // Capture topology transitions before Settings can defer UI work. Keep
        // the model's display set current so a connect and disconnect that both
        // happen while Settings is open are still observed as separate events.
        let observedTopologyIDs = prepareDisplayDisconnectSnapshotForTopologyChange()
        if let observedTopologyIDs {
            refreshConnectedDisplays(using: observedTopologyIDs)
        }

        if isSettingsWindowPresentationActive {
            screenParameterRefreshPendingAfterSettings = true
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceManager",
                level: "info",
                "Deferring label-window refresh while Settings is activating; updating display topology"
            )
            screenParametersWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self] in
                guard let self, !self.isSystemSleeping else { return }
                let settledTopologyIDs = self.prepareDisplayDisconnectSnapshotForTopologyChange()
                if let settledTopologyIDs {
                    self.refreshConnectedDisplays(using: settledTopologyIDs)
                }
                self.refreshConnectedDisplays()
                self.refreshSpaceState()
            }
            screenParametersWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: workItem)
            return
        }

        print("SpaceManager: Screen parameters changed. Waiting for display topology to settle...")
        screenParametersWorkItem?.cancel()
        DispatchQueue.main.async {
            guard !self.isSystemSleeping else { return }
            if self.isSettingsWindowPresentationActive {
                self.screenParameterRefreshPendingAfterSettings = true
                return
            }
            AppDelegate.shared.statusBarController?.labelManager.resetForSystemTransition()
        }

        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isSystemSleeping else { return }
            guard !self.isSettingsWindowPresentationActive else {
                self.screenParameterRefreshPendingAfterSettings = true
                self.screenParametersWorkItem = nil
                return
            }
            let settledTopologyIDs = self.prepareDisplayDisconnectSnapshotForTopologyChange()
            if let settledTopologyIDs {
                self.refreshConnectedDisplays(using: settledTopologyIDs)
            }
            self.refreshConnectedDisplays()
            self.refreshSpaceState()

            // Recreate labels only after both NSScreen and Mission Control have
            // published the new display topology.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard !self.isSystemSleeping else { return }
                AppDelegate.shared.statusBarController?.labelManager.reloadAllWindows()
            }
        }
        screenParametersWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: workItem)
    }

    /// Applies a display refresh that arrived while Settings was being
    /// activated. The refresh is intentionally delayed until the Settings
    /// window has closed so label-window rebuilding cannot participate in the
    /// activation handoff.
    func resumeDeferredScreenParameterRefreshIfNeeded() {
        guard screenParameterRefreshPendingAfterSettings else { return }
        screenParameterRefreshPendingAfterSettings = false
        screenParametersDidChange()
    }

    private var isSettingsWindowPresentationActive: Bool {
        MainActor.assumeIsolated {
            AppDelegate.shared.statusBarController?.labelManager
                .shouldPreservePreviewWindowOrderingForSettings == true
        }
    }
}
