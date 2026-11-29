import SwiftUI

struct CommandBottomBar: View {
    @ObservedObject var viewModel: LauncherViewModel
    @Environment(\.colorScheme) var colorScheme
    
    var colors: ThemeColors {
        ThemeColors(isDark: colorScheme == .dark)
    }

    private var showsActionCapsule: Bool {
        guard !viewModel.isLoadingData,
              let type = viewModel.activeCommand?.type else {
            return false
        }

        switch type {
        case .switchToDesktop, .moveWindow, .listWindows, .renameCurrentSpace:
            return true
        default:
            return false
        }
    }
    
    var body: some View {
        HStack(spacing: 8) {
            // The window-first launcher uses Raycast's compact options button
            // in place of the active-command pill.
            if viewModel.showWindowsWhenLauncherOpens,
               viewModel.activeCommand?.type == .listWindows,
               let labelManager = AppDelegate.shared.statusBarController?.labelManager {
                WindowManagementOptionsMenu(viewModel: viewModel, labelManager: labelManager)
            } else if let active = viewModel.activeCommand {
                // Left side: Active command pill matching Raycast look
                HStack(spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: active.iconName)
                            .font(.callout.weight(.medium))
                            .foregroundColor(colors.textPrimary)
                        Text(active.title)
                            .font(.callout.weight(.medium))
                            .foregroundColor(colors.textSecondary)
                    }
                    .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme))

                    if let staging = viewModel.stagingWindow, !viewModel.isSpaceMenuOpen {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(colors.textQuaternary)
                        
                        HStack(spacing: 4) {
                            Image(systemName: "square.and.arrow.down")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(colors.greenText)
                            Text(String(format: NSLocalizedString("Move: %@", comment: ""), staging.ownerName))
                                .font(.subheadline)
                                .foregroundColor(colors.textPrimary)
                        }
                        .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme))
                    }
                }
                .padding(LauncherLayout.bottomBarCapsulePadding)
                .launcherFrosted(in: Capsule())
            }
            
            Spacer()
            
            // Right side: Context-sensitive actions
            if showsActionCapsule, let type = viewModel.activeCommand?.type {
                HStack(spacing: 2) {
                    switch type {
                case .switchToDesktop:
                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            Text(verbatim: String(localized: "Switch Space"))
                            KeycapView(text: "↵", isSelected: false)
                        }
                        .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            viewModel.executeRowAction()
                        }

                        if let selectedSpace = viewModel.selectedSwitchDesktopSpace,
                           !selectedSpace.isFullscreen {
                            HStack(spacing: 4) {
                                Text(verbatim: String(localized: "Actions"))
                                KeycapView(text: "⌘K", isSelected: false)
                            }
                            .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.showCommandKPanel(isKeyboardInitiated: false)
                            }
                        }
                    }

                case .moveWindow:
                    HStack(spacing: 4) {
                        Text(verbatim: String(localized: "Move Window"))
                        KeycapView(text: "↵", isSelected: false)
                    }
                    .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.executeRowAction()
                    }

                case .listWindows:
                    if viewModel.stagingWindow != nil && !viewModel.isSpaceMenuOpen {
                        HStack(spacing: 4) {
                            Text(verbatim: String(localized: "Move"))
                            KeycapView(text: "↵", isSelected: false)
                        }
                        .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            viewModel.executeRowAction()
                        }
                    } else {
                        HStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Text(verbatim: String(localized: "Focus"))
                                KeycapView(text: "↵", isSelected: false)
                            }
                            .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.executeRowAction()
                            }
                            
                            HStack(spacing: 4) {
                                Text(verbatim: String(localized: "Actions"))
                                KeycapView(text: "⌘K", isSelected: false)
                            }
                            .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.showCommandKPanel(isKeyboardInitiated: false)
                            }
                        }
                    }

                case .renameCurrentSpace:
                    HStack(spacing: 4) {
                        Text(verbatim: String(localized: "Rename Space"))
                        KeycapView(text: "↵", isSelected: false)
                    }
                    .modifier(BottomBarCapsule(isSelected: false, isActive: false, colorScheme: colorScheme, isPrimaryAction: true))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.executeRowAction()
                    }
                    
                default:
                    EmptyView()
                    }
                }
                .padding(LauncherLayout.bottomBarCapsulePadding)
                .launcherFrosted(in: Capsule())
                .clipShape(Capsule())
            }
        }
        .padding(.horizontal, LauncherLayout.bottomBarHorizontalPadding)
        .padding(.vertical, LauncherLayout.bottomBarVerticalPadding)
        .frame(height: LauncherLayout.bottomBarHeight)
        .animation(LauncherAnimation.capsule, value: viewModel.stagingWindow?.id ?? 0)
    }
}

@MainActor
private struct WindowManagementOptionsMenu: View {
    @ObservedObject var viewModel: LauncherViewModel
    @ObservedObject var labelManager: SpaceLabelManager
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Menu {
            Button {
                viewModel.showAllCommands()
            } label: {
                Label("All commands", systemImage: "list.bullet")
            }

            Divider()

            Toggle("Show active space labels", isOn: $labelManager.showActiveLabels)
            Toggle("Show preview labels", isOn: $labelManager.showPreviewLabels)

            if labelManager.showActiveLabels {
                Toggle("Keep visible on desktop", isOn: $labelManager.showOnDesktop)
            }
        } label: {
            Image(systemName: "equal")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(ThemeColors(isDark: colorScheme == .dark).textPrimary)
                .frame(
                    width: LauncherLayout.bottomBarControlHeight,
                    height: LauncherLayout.bottomBarControlHeight
                )
                .contentShape(Circle())
                .launcherFrosted(in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Launcher options"))
    }
}
