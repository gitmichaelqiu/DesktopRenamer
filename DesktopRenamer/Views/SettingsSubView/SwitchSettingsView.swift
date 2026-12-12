import SwiftUI

struct SwitchSettingsView: View {
    @EnvironmentObject var gestureManager: GestureManager
    @EnvironmentObject var spaceManager: SpaceManager
    @EnvironmentObject var navigationState: SettingsNavigationState
    @Environment(\.isSettingsPreRendering) private var isPreRendering
    @StateObject private var permissionManager = PermissionManager.shared
    
    @State private var showingAddExceptionSheet = false
    @State private var editingException: AppGrabException? = nil
    
    
    var body: some View {
        SettingsContainer(.sswitch) {
            VStack(alignment: .leading, spacing: 20) {
                // Gesture-based switching configuration.
                SettingsSection("Trackpad Switch Gesture Override") {
                    SettingsRow(
                        "Enable switch gesture override",
                        helperText:
                            "Use instant space switching for trackpad gestures. Disable ‘Swipe between full-screen apps’ in System Settings → Trackpad → More Gestures to avoid conflicts.",
                        requirements: [
                            .accessibility(isGranted: permissionManager.hasEventInjectionPermission)
                        ],
                        demoVideoName: "SwitchOverride"
                    ) {
                        Toggle("", isOn: $gestureManager.isEnabled)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                    
                    if gestureManager.isEnabled {
                        SettingsVisibilityGroup {
                            Divider()

                            SettingsRow("Gesture type", helperText: "With 3 fingers selected, 4 fingers can still trigger the native swipe.") {
                                SettingsTabPicker(
                                    selection: $gestureManager.fingerCount,
                                    options: [3, 4],
                                    title: { count in
                                        count == 3 ? String(localized: "3 Fingers") : String(localized: "4 Fingers")
                                    },
                                    accessibilityLabel: "Gesture type"
                                )
                            }

                            Divider()

                            SettingsRow("Switch display with") {
                                SettingsTabPicker(
                                    selection: $gestureManager.switchOverride,
                                    options: GestureManager.SwitchOverrideMode.allCases,
                                    title: { mode in
                                        switch mode {
                                        case .cursor: String(localized: "Cursor")
                                        case .activeWindow: String(localized: "Active Window")
                                        }
                                    },
                                    accessibilityLabel: "Switch display with"
                                )
                            }

                            Divider()

                            SliderSettingsRow(
                                "Switch override threshold",
                                helperText: "Sets how far you need to move your fingers before switching.",
                                value: $gestureManager.swipeThreshold,
                                range: 0.05...0.50,
                                defaultValue: 0.10,
                                step: 0.05,
                                valueString: { String(format: "%.0f%%", $0 * 100) }
                            )
                        }
                    }
                }

                if gestureManager.isEnabled {
                    SettingsSection(nil) {
                        SliderSettingsRow(
                            "Switch duration",
                            helperText: "Set to 0 to switch instantly without the macOS animation.",
                            value: $gestureManager.switchDuration,
                            range: 0...1.0,
                            defaultValue: 0.30,
                            step: 0.05,
                            valueString: { String(format: "%.2fs", $0) }
                        )

                        Divider()

                        SettingsRow(
                            "Use linear animation",
                            helperText:
                                "Use evenly paced progress updates instead of the default macOS animation curve."
                        ) {
                            Toggle("", isOn: $gestureManager.linearSwitchAnimationEnabled)
                                .toggleStyle(.switch)
                                .labelsHidden()
                        }
                    }
                    .settingsVisibilityTransition()
                }

                SettingsSection("Window Movement") {
                    if gestureManager.isEnabled {
                        SettingsVisibilityGroup {
                            SettingsRow(
                                "Move window when holding Option",
                                requirements: [
                                    .accessibility(isGranted: permissionManager.hasEventInjectionPermission),
                                    .screenRecording(isGranted: permissionManager.isScreenCaptureGranted)
                                ]
                            ) {
                                Toggle("", isOn: $gestureManager.moveWindowOnOption)
                                    .toggleStyle(.switch)
                                    .labelsHidden()
                            }

                            Divider()
                        }
                    }

                    SliderSettingsRow(
                        "Grab offset X",
                        helperText: "Adjust where the pointer grabs a window when moving it between spaces.",
                        value: $spaceManager.grabOffsetX,
                        range: 0...100,
                        defaultValue: 6.0,
                        step: 1.0,
                        valueString: { String(format: "%.0f px", $0) }
                    )

                    Divider()

                    SliderSettingsRow(
                        "Grab offset Y",
                        value: $spaceManager.grabOffsetY,
                        range: 0...100,
                        defaultValue: 27.0,
                        step: 1.0,
                        valueString: { String(format: "%.0f px", $0) }
                    )

                    Divider()

                    SettingsRow("Automatically return to original space") {
                        Toggle("", isOn: $spaceManager.returnToOriginalAfterBatchMove)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                }

                SettingsSection(nil) {
                    SettingsRow("Exceptions") {
                        Button("Add app exception...") {
                            showingAddExceptionSheet = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                    }

                    if spaceManager.appGrabExceptions.isEmpty {
                        Divider()
                            .settingsVisibilityTransition()

                        HStack {
                            Spacer()
                            Text("No per-app exceptions defined. Standard grab offsets will be used for all apps.")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                            Spacer()
                        }
                        .padding(.vertical, 16)
                        .padding(.horizontal, 12)
                        .settingsVisibilityTransition()
                    } else {
                        Divider()
                            .settingsVisibilityTransition()

                        VStack(spacing: 0) {
                            ForEach(spaceManager.appGrabExceptions) { exception in
                                AppExceptionRow(
                                    exception: exception,
                                    onEdit: { editingException = exception },
                                    onDelete: {
                                        withAnimation(SettingsVisibilityMotion.animation) {
                                            if let idx = spaceManager.appGrabExceptions.firstIndex(where: { $0.bundleIdentifier == exception.bundleIdentifier }) {
                                                spaceManager.appGrabExceptions.remove(at: idx)
                                            }
                                        }
                                    }
                                )
                                .settingsVisibilityTransition()

                                if exception.bundleIdentifier != spaceManager.appGrabExceptions.last?.bundleIdentifier {
                                    Divider().padding(.horizontal, 12)
                                }
                            }
                        }
                        .settingsVisibilityTransition()
                    }
                }

                SettingsSection("Space Lock") {
                    SettingsRow("Automatically restore windows when unlocking") {
                        Toggle("", isOn: $spaceManager.autoRestoreWindowsOnUnlock)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .settingsVisibilityAnimation(for: gestureManager.isEnabled)
            .settingsVisibilityAnimation(for: spaceManager.appGrabExceptions)
            .environment(\.settingsTab, .sswitch)
            .onAppear {
                guard !isPreRendering else { return }
                presentRequestedException()
            }
            .onChange(of: spaceManager.autoEditBundleID) { _ in
                guard !isPreRendering else { return }
                presentRequestedException()
            }
            .sheet(isPresented: $showingAddExceptionSheet) {
                AddAppExceptionView(spaceManager: spaceManager) { newException in
                    withAnimation(SettingsVisibilityMotion.animation) {
                        spaceManager.appGrabExceptions.append(newException)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        editingException = newException
                    }
                }
            }
            .sheet(item: $editingException) { exception in
                if let idx = spaceManager.appGrabExceptions.firstIndex(where: { $0.bundleIdentifier == exception.bundleIdentifier }) {
                    EditAppExceptionView(
                        spaceManager: spaceManager,
                        exception: Binding(
                            get: { spaceManager.appGrabExceptions[idx] },
                            set: { spaceManager.appGrabExceptions[idx] = $0 }
                        )
                    )
                    .environmentObject(navigationState)
                } else {
                    Text("Error locating exception").padding()
                }
            }
        }
    }

    private func presentRequestedException() {
        guard let bundleID = spaceManager.autoEditBundleID else { return }
        if let exception = spaceManager.appGrabExceptions.first(where: { $0.bundleIdentifier == bundleID }) {
            editingException = exception
        }
        spaceManager.autoEditBundleID = nil
    }
}
