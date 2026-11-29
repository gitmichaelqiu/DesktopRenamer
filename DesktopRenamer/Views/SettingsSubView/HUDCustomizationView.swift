import SwiftUI

struct HUDCustomizationView: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage(HUDMessageCategory.progress.preferenceKey) private var isProgressEnabled = true
    @AppStorage(HUDMessageCategory.information.preferenceKey) private var isInformationEnabled = true
    @AppStorage(HUDMessageCategory.success.preferenceKey) private var isSuccessEnabled = true
    @AppStorage(HUDMessageCategory.warning.preferenceKey) private var isWarningEnabled = true
    @AppStorage(HUDMessageCategory.failure.preferenceKey) private var isFailureEnabled = true

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("HUD Customization")
                    .font(.title2.weight(.semibold))

                Spacer()

                Button("Reset to Defaults", action: resetToDefaults)
                    .buttonStyle(.bordered)
            }
            .padding(.horizontal, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SettingsSection("Message Types") {
                        HUDMessageToggleRow(
                            "Progress",
                            description: "Batch action updates such as “Moving Mail to Desktop 2” and “Closing Mail.”",
                            isEnabled: $isProgressEnabled
                        )

                        Divider()

                        HUDMessageToggleRow(
                            "Information",
                            description: "Notices such as “Space Labels Reloaded” after reloading labels.",
                            isEnabled: $isInformationEnabled
                        )

                        Divider()

                        HUDMessageToggleRow(
                            "Success",
                            description: "Confirmations such as “Switched to Desktop 2,” “Completed 3 operations,” or “Active Space Label: Disabled.”",
                            isEnabled: $isSuccessEnabled
                        )

                        Divider()

                        HUDMessageToggleRow(
                            "Warnings",
                            description: "Partial results such as “Completed 2 operations, skipped 1,” and window move warnings with Add Exception or Edit Exception buttons.",
                            isEnabled: $isWarningEnabled
                        )

                        Divider()

                        HUDMessageToggleRow(
                            "Errors",
                            description: "Failures such as “Could not move Mail to Desktop 2” or “Batch operations cancelled.”",
                            isEnabled: $isFailureEnabled
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 16)
        .frame(width: 560, height: 540)
        .onChange(of: isProgressEnabled) { isEnabled in
            handlePreferenceChange(for: .progress, isEnabled: isEnabled)
        }
        .onChange(of: isInformationEnabled) { isEnabled in
            handlePreferenceChange(for: .information, isEnabled: isEnabled)
        }
        .onChange(of: isSuccessEnabled) { isEnabled in
            handlePreferenceChange(for: .success, isEnabled: isEnabled)
        }
        .onChange(of: isWarningEnabled) { isEnabled in
            handlePreferenceChange(for: .warning, isEnabled: isEnabled)
        }
        .onChange(of: isFailureEnabled) { isEnabled in
            handlePreferenceChange(for: .failure, isEnabled: isEnabled)
        }
    }

    private func resetToDefaults() {
        HUDWindowController.resetMessagePreferences()
    }

    private func handlePreferenceChange(for category: HUDMessageCategory, isEnabled: Bool) {
        HUDWindowController.shared.handleMessagePreferenceChange(for: category, isEnabled: isEnabled)
    }
}

private struct HUDMessageToggleRow: View {
    let title: LocalizedStringKey
    let description: LocalizedStringKey
    @Binding var isEnabled: Bool

    init(
        _ title: LocalizedStringKey,
        description: LocalizedStringKey,
        isEnabled: Binding<Bool>
    ) {
        self.title = title
        self.description = description
        self._isEnabled = isEnabled
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)

                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            Toggle(title, isOn: $isEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
    }
}
