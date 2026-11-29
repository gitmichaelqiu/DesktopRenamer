import AppKit
import SwiftUI

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .withinWindow
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        update(nsView)
    }

    private func update(_ view: NSVisualEffectView) {
        // Let the panel's effective appearance drive the native material, as it does in Tinycast.
        view.appearance = nil
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
    }
}

extension View {
    func launcherBackground(cornerRadius: CGFloat) -> some View {
        modifier(LauncherSurface(cornerRadius: cornerRadius))
    }

    func launcherFrosted<ShapeType: Shape>(in shape: ShapeType) -> some View {
        modifier(LauncherFrostedSurface(shape: shape))
    }

    func launcherEdgeFade(top: CGFloat, topExtension: CGFloat, bottom: CGFloat) -> some View {
        modifier(LauncherEdgeFade(top: top, topExtension: topExtension, bottom: bottom))
    }

    func launcherScrollContentPosition() -> some View {
        background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: LauncherScrollOffsetPreferenceKey.self,
                    value: geometry.frame(in: .named(LauncherLayout.listScrollCoordinateSpace)).minY
                )
            }
        }
    }

    func launcherScrollOffset(_ onChange: @escaping (CGFloat) -> Void) -> some View {
        coordinateSpace(name: LauncherLayout.listScrollCoordinateSpace)
            .onPreferenceChange(LauncherScrollOffsetPreferenceKey.self) { contentMinY in
                onChange(max(-contentMinY, 0))
            }
    }
}

struct LauncherScrollOffsetPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Fades list rows beneath the floating search bar and footer.
private struct LauncherEdgeFade: ViewModifier {
    let top: CGFloat
    let topExtension: CGFloat
    let bottom: CGFloat

    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { geometry in
                let height = max(geometry.size.height, 1)
                let searchFadeStart = min(LauncherLayout.searchBarTopPadding / height, 1)
                let searchFadeEnd = min(top / height, 1)
                let topFadeEnd = min((top + topExtension) / height, 1)
                let bottomFadeStart = max(topFadeEnd, 1 - bottom / height)
                let searchBarOpacity = LauncherLayout.searchBarContentOpacity
                let searchFadeInStops: [Gradient.Stop] = (0...4).map { index in
                    let progress = CGFloat(index) / 4
                    let easedProgress = progress * progress * (3 - 2 * progress)
                    return .init(
                        color: .black.opacity(searchBarOpacity * easedProgress),
                        location: searchFadeStart * progress
                    )
                }
                let searchFadeOutStops: [Gradient.Stop] = (0...8).map { index in
                    let progress = CGFloat(index) / 8
                    let easedProgress = progress * progress * (3 - 2 * progress)
                    let opacity = searchBarOpacity + (1 - searchBarOpacity) * easedProgress
                    let location = searchFadeEnd + (topFadeEnd - searchFadeEnd) * progress
                    return .init(color: .black.opacity(opacity), location: location)
                }

                LinearGradient(
                    stops: searchFadeInStops + searchFadeOutStops + [
                        .init(color: .black, location: topFadeEnd),
                        .init(color: .black, location: bottomFadeStart),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }
}

private struct LauncherSurface: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let colors = ThemeColors(isDark: colorScheme == .dark)
        content
            .background(colors.backgroundOverlay)
            .background {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

private struct LauncherFrostedSurface<ShapeType: Shape>: ViewModifier {
    let shape: ShapeType
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let tint = colorScheme == .dark
            ? Color.white.opacity(0.05)
            : Color.white.opacity(0.25)

        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.interactive().tint(tint), in: shape)
                .tint(.clear)
        } else {
            content
                .background {
                    VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)
                        .clipShape(shape)
                }
                .background(shape.fill(tint))
                .clipShape(shape)
        }
    }
}
