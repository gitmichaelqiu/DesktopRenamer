import SwiftUI

struct AboutView: View {
    var appName: String {
        Bundle.main.infoDictionary?["CFBundleName"] as? String ?? "DesktopRenamer"
    }

    var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    var currentYear: String {
        let year = Calendar.current.component(.year, from: Date())
        return String(year)
    }

    @Environment(\.colorScheme) var colorScheme
    @EnvironmentObject var navigationState: SettingsNavigationState
    @Environment(\.isSettingsPreRendering) private var isPreRendering

    var iconSuffix: String {
        colorScheme == .dark ? "_Dark" : "_Default"
    }

    var body: some View {
        SettingsContainer(.about) {
            VStack(alignment: .leading, spacing: 32) {
                // Header Section
                HStack(spacing: 20) {
                    if let nsImage = NSImage(named: "DesktopRenamerIcon\(iconSuffix)")
                        ?? NSApplication.shared.applicationIconImage {
                        ZStack {
                            Image(nsImage: nsImage)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 88, height: 88)
                        }
                        .frame(width: 100, height: 100)
                            .shadow(color: .black.opacity(0.1), radius: 4, x: 0, y: 2)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(appName)
                            .font(.custom("Syncopate-Bold", size: 24))
                        
                        Text("v\(appVersion)")
                            .font(.title3)
                            .foregroundColor(.secondary)

                        Text(String(format: NSLocalizedString("SpaceAPI v%@", comment: ""), DesktopRenamerAPIVersion.current))
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        
                        Text("© \(currentYear) Michael Yicheng Qiu")
                            .font(.footnote)
                            .foregroundColor(.secondary.opacity(0.8))
                    }
                }


                VStack(alignment: .leading, spacing: 12) {
                    Text("Links")
                        .font(.headline)
                        .foregroundColor(.primary)
                    
                    VStack(alignment: .leading, spacing: 8) {
                        AboutLinkRow(title: NSLocalizedString("Report an issue", comment: ""), url: "https://github.com/gitmichaelqiu/DesktopRenamer/issues")
                        AboutLinkRow(title: NSLocalizedString("Manual", comment: ""), url: "https://manual.desktoprenamer.mqiu.dev/")
                        AboutLinkRow(title: NSLocalizedString("DesktopRenamer's website", comment: ""), url: "https://desktoprenamer.mqiu.dev")
                        AboutLinkRow(title: NSLocalizedString("DesktopRenamer's GitHub", comment: ""), url: "https://github.com/gitmichaelqiu/DesktopRenamer")
                        AboutLinkRow(title: NSLocalizedString("My website", comment: ""), url: "https://mqiu.dev")
                        AboutLinkRow(title: NSLocalizedString("My GitHub", comment: ""), url: "https://github.com/gitmichaelqiu")
                    }
                }
                .id("GitHub / Support")

                // More Apps Section
                VStack(alignment: .leading, spacing: 16) {
                    Text("More Apps")
                        .font(.headline)
                        .foregroundColor(.primary)
                    
                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Workflow Suite")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.secondary)

                            VStack(spacing: 12) {
                                OtherAppRow(
                                    imageName: "OptClickerIcon\(iconSuffix)",
                                    appName: "OptClicker",
                                    description: NSLocalizedString("Let you right-click with the Option key.", comment: ""),
                                    url: "https://optclicker.mqiu.dev"
                                )

                                OtherAppRow(
                                    imageName: "SpaceSwitcherIcon\(iconSuffix)",
                                    appName: "SpaceSwitcher",
                                    description: NSLocalizedString("Control which app and dock to show in each space.", comment: ""),
                                    url: "https://spaceswitcher.mqiu.dev"
                                )
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Media Suite")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.secondary)

                            VStack(spacing: 12) {
                                OtherAppRow(
                                    imageName: "VTPlayerIcon\(iconSuffix)",
                                    appName: "VTPlayer",
                                    description: NSLocalizedString("Real-time video enhancing player.", comment: ""),
                                    url: "https://vtplayer.mqiu.dev"
                                )

                                OtherAppRow(
                                    imageName: "WallPainterIcon\(iconSuffix)",
                                    appName: "WallPainter",
                                    description: NSLocalizedString("Set Aerial wallpapers in each space and in each theme.", comment: ""),
                                    url: "https://wallpainter.mqiu.dev"
                                )
                            }
                        }
                    }
                }

                // Acknowledgements Section
                VStack(alignment: .leading, spacing: 12) {
                    Text("Acknowledgements")
                        .font(.headline)
                        .foregroundColor(.primary)
                    
                    AboutButtonRow(title: "Acknowledgements.pdf", action: openAcknowledgements)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            navigationState.register(title: "GitHub / Support", tab: .about, keywords: ["github", "website", "developer", "contact", "support"])
        }
        .onDisappear {
            if !isPreRendering {
                navigationState.unregister(title: "GitHub / Support", tab: .about)
            }
        }
    }

    private func openAcknowledgements() {
        if let path = Bundle.main.path(forResource: "Acknowledgements", ofType: "pdf") {
            let url = URL(fileURLWithPath: path)
            NSWorkspace.shared.open(url)
        }
    }
}

struct AboutLinkRow: View {
    let title: String
    let url: String
    
    @State private var isHovering = false
    
    var body: some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 4) {
                Text(title)
                    .foregroundColor(isHovering ? .accentColor : .secondary)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption2)
                    .foregroundColor(.secondary.opacity(0.5))
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isHovering = hovering
            }
            if hovering {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
    }
}

struct AboutButtonRow: View {
    let title: String
    let action: () -> Void
    
    @State private var isHovering = false
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                    .foregroundColor(isHovering ? .accentColor : .secondary)
                Spacer()
                Image(systemName: "doc.fill")
                    .font(.caption2)
                    .foregroundColor(.secondary.opacity(0.5))
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isHovering = hovering
            }
            if hovering {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
    }
}

struct OtherAppRow: View {
    let imageName: String
    let appName: String
    let description: String
    let url: String
    
    @State private var isHovering = false
    
    var body: some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 16) {
                // Icon
                ZStack {
                    Image(imageName)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 44, height: 44)
                }
                .shadow(color: .black.opacity(isHovering ? 0.2 : 0.1), radius: isHovering ? 6 : 2, x: 0, y: 2)
                .scaleEffect(isHovering ? 1.05 : 1.0)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(appName)
                        .font(.custom("Syncopate-Bold", size: 17))
                        .foregroundColor(.primary)
                    
                    Text(description)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
                
                Spacer()
                
                if isHovering {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(.accentColor)
                        .settingsVisibilityTransition(from: .leading)
                }
            }
            .padding(12)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isHovering ? Color.accentColor.opacity(0.05) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isHovering ? Color.accentColor.opacity(0.2) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(SettingsVisibilityMotion.animation) {
                isHovering = hovering
            }
            if hovering {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
    }
}
