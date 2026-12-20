import SwiftUI

@MainActor
struct LauncherSettingsView: View {
    @EnvironmentObject var spaceManager: SpaceManager
    @ObservedObject var viewModel = LauncherWindowController.shared.viewModel
    @StateObject private var permissionManager = PermissionManager.shared
    @EnvironmentObject var navigationState: SettingsNavigationState
    @Environment(\.isSettingsPreRendering) private var isPreRendering
    
    var body: some View {
        SettingsContainer(.launcher) {
            VStack(alignment: .leading, spacing: 20) {
                SettingsSection("Launcher Settings") {
                    SettingsRow("Use a separate window management launcher") {
                        Toggle("", isOn: $viewModel.showWindowsWhenLauncherOpens)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }

                    Divider()

                    SettingsRow(
                        "Return to original spaces after window actions",
                        helperText: "When a DesktopRenamer window action temporarily switches spaces, restore each display to its previous space. This does not affect Option-drag movement or regular space switching."
                    ) {
                        Toggle("", isOn: $spaceManager.returnToOriginalAfterBatchMove)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }

                    Divider()

                    SettingsRow(
                        "Show source space in Move to menu",
                        helperText: "Show the current Space to keep destination numbers aligned. Selecting it does nothing."
                    ) {
                        Toggle("", isOn: $viewModel.showSourceSpaceInMoveWindowToSubmenu)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                }

                if viewModel.showWindowsWhenLauncherOpens {
                    SettingsSection("Launcher Commands Ranking") {
                        SettingsRow("Automatically rank commands") {
                            Toggle("", isOn: $viewModel.automaticallyRankCommands)
                                .toggleStyle(.switch)
                                .labelsHidden()
                        }
                    }
                    .settingsVisibilityTransition()
                }

                if viewModel.showWindowsWhenLauncherOpens && !viewModel.automaticallyRankCommands {
                    SettingsSection(nil) {
                        VStack(spacing: 0) {
                            HStack(spacing: 10) {
                                Color.clear.frame(width: 16)
                                Text("#").frame(width: 30, alignment: .leading)
                                Text(NSLocalizedString("Settings.Launcher.Command.Name", comment: ""))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id("Settings.Launcher.Command.Name")
                            }
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)

                            Divider()

                            if orderedCommands.isEmpty {
                                Text("No commands found")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(10)
                                    .settingsVisibilityTransition()
                            } else {
                                commandRows(orderedCommands)
                                    .settingsVisibilityTransition()
                            }
                        }
                    }
                    .settingsVisibilityTransition()
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .settingsVisibilityAnimation(for: viewModel.showWindowsWhenLauncherOpens)
            .settingsVisibilityAnimation(for: viewModel.automaticallyRankCommands)
            .settingsVisibilityAnimation(for: viewModel.launcherManualCommandOrder)
            .onAppear {
                navigationState.register(title: "Settings.Launcher.Command.Name", tab: .launcher, keywords: ["reorder", "arrange", "sequence", "position", "move", "rank"])
            }
            .onDisappear {
                if !isPreRendering {
                    navigationState.unregister(title: "Settings.Launcher.Command.Name", tab: .launcher)
                }
            }
            .environment(\.settingsTab, .launcher)
        }
    }

    private var orderedCommands: [LauncherCommand] {
        viewModel.manualCommandOrder.compactMap { id in
            viewModel.allCommands.first(where: { $0.id == id })
        }
    }

    @ViewBuilder
    private func commandRows(_ commands: [LauncherCommand]) -> some View {
        ReorderableSettingsList(
            items: commands,
            rowContent: { command, context in
                commandRow(for: command, index: context.index, isLast: context.isLast)
            },
            dragPreview: { command in
                dragPreview(for: command)
            },
            moveBefore: { sourceID, targetID in
                rearrange(sourceID, before: targetID)
            },
            moveToEnd: { sourceID in
                viewModel.moveCommandToEnd(id: sourceID)
            }
        )
    }

    private func commandRow(for command: LauncherCommand, index: Int, isLast: Bool) -> some View {
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "line.3.horizontal")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(width: 16)
                    .accessibilityLabel("Drag to rearrange")
                Text("\(index + 1)")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.primary)
                    .frame(width: 30, alignment: .leading)

                HStack(spacing: 8) {
                    Image(systemName: command.iconName)
                        .font(.system(size: 14))
                        .foregroundStyle(.primary)
                        .frame(width: 20)

                    Text(command.title)
                        .font(.body)
                        .fontWeight(.medium)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 36)

            if !isLast {
                Divider().padding(.leading, 12)
            }
        }
    }

    private func dragPreview(for command: LauncherCommand) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(width: 16)

            HStack(spacing: 8) {
                Image(systemName: command.iconName)
                    .font(.system(size: 14))
                    .foregroundStyle(.primary)
                    .frame(width: 20)

                Text(command.title)
                    .font(.body)
                    .fontWeight(.medium)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minWidth: 320, minHeight: 36, alignment: .leading)
        .contentShape(.dragPreview, Rectangle())
    }

    private func rearrange(_ sourceID: String, before targetID: String) -> Bool {
        guard sourceID != targetID else { return false }
        viewModel.moveCommand(id: sourceID, before: targetID)
        return true
    }
}
