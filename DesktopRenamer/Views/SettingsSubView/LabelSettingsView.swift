import SwiftUI

struct LabelSettingsView: View {
    @ObservedObject var labelManager: SpaceLabelManager

    private var isLiquidGlassAvailable: Bool {
        if #available(macOS 26.0, *) {
            return true
        }
        return false
    }

    var body: some View {
        SettingsContainer(.labels) {
            VStack(alignment: .leading, spacing: 20) {
                SettingsSection("Preview Labels") {
                    SettingsRow(
                        "Show preview labels",
                        demoVideoName: "MissionControl"
                    ) {
                        Toggle("", isOn: $labelManager.showPreviewLabels)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }

                    if labelManager.showPreviewLabels {
                        SettingsVisibilityGroup {
                            Divider()

                            SettingsRow(
                                "Hide when switching spaces",
                            ) {
                                Toggle("", isOn: $labelManager.hideWhenSwitching)
                                    .toggleStyle(.switch)
                                    .labelsHidden()
                            }

                            Divider()

                            if isLiquidGlassAvailable {
                                SettingsRow(
                                    "Disable Liquid Glass effects",
                                ) {
                                    Toggle("", isOn: $labelManager.disablePreviewLiquidGlass)
                                        .toggleStyle(.switch)
                                        .labelsHidden()
                                }

                                Divider()
                            }

                            SliderSettingsRow(
                                "Font size",
                                value: $labelManager.previewFontScale,
                                range: 0.5...2.0,
                                defaultValue: 1.0,
                                step: 0.10,
                                valueString: { String(format: "%.2fx", $0) }
                            )

                            Divider()

                            SliderSettingsRow(
                                "Window size",
                                value: $labelManager.previewPaddingScale,
                                range: 0.5...3.0,
                                defaultValue: 1.0,
                                step: 0.10,
                                valueString: { String(format: "%.2fx", $0) }
                            )
                        }
                    }
                }

                SettingsSection("Active Space Labels") {
                    // Visibility toggle for active space labels.
                    SettingsRow(
                        "Show active space labels",
                        demoVideoName: "ActiveLabel"
                    ) {
                        Toggle("", isOn: $labelManager.showActiveLabels)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }

                    if labelManager.showActiveLabels {
                        SettingsVisibilityGroup {
                            Divider()

                            SettingsRow(
                                "Keep visible on space",
                            ) {
                                Toggle("", isOn: $labelManager.showOnDesktop)
                                    .toggleStyle(.switch)
                                    .labelsHidden()
                            }

                            Divider();

                            if isLiquidGlassAvailable {
                                SettingsRow(
                                    "Disable Liquid Glass effects",
                                ) {
                                    Toggle("", isOn: $labelManager.disableActiveLiquidGlass)
                                        .toggleStyle(.switch)
                                        .labelsHidden()
                                }

                                Divider()
                            }

                            SliderSettingsRow(
                                "Font size",
                                value: $labelManager.activeFontScale,
                                range: 0.5...2.0,
                                defaultValue: 1.0,
                                step: 0.10,
                                valueString: { String(format: "%.2fx", $0) }
                            )

                            Divider()

                            SliderSettingsRow(
                                "Window size",
                                value: $labelManager.activePaddingScale,
                                range: 0.5...3.0,
                                defaultValue: 1.0,
                                step: 0.10,
                                valueString: { String(format: "%.2fx", $0) }
                            )
                        }
                    }
                }

            }
            .settingsVisibilityAnimation(for: labelManager.showActiveLabels)
            .settingsVisibilityAnimation(for: labelManager.showPreviewLabels)
            .settingsVisibilityAnimation(for: labelManager.disableActiveLiquidGlass)
            .settingsVisibilityAnimation(for: labelManager.disablePreviewLiquidGlass)
            .environment(\.settingsTab, .labels)
        }
    }
}
