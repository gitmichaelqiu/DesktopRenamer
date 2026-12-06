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

    func launcherEdgeFade(topFadeEnd: CGFloat, bottom: CGFloat) -> some View {
        modifier(LauncherEdgeFade(topFadeEnd: topFadeEnd, bottom: bottom))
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

struct LauncherListWindowFramesPreferenceKey: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]

    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

struct LauncherScrollViewAccessor: NSViewRepresentable {
    var onResolve: (NSScrollView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        resolveScrollView(from: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        resolveScrollView(from: nsView)
    }

    private func resolveScrollView(from view: NSView) {
        DispatchQueue.main.async {
            guard let scrollView = view.enclosingScrollView else { return }
            onResolve(scrollView)
        }
    }
}

@MainActor
final class LauncherListScrollState {
    private static let keyboardRepeatInterval: TimeInterval = 0.18

    weak var scrollView: NSScrollView?
    var rowFrames: [Int: CGRect] = [:]
    private var lastKeyboardScrollRequestTime: TimeInterval?

    func shouldAnimateKeyboardScroll(at time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        defer { lastKeyboardScrollRequestTime = time }
        guard let lastKeyboardScrollRequestTime else { return true }
        return time - lastKeyboardScrollRequestTime > Self.keyboardRepeatInterval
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
    let topFadeEnd: CGFloat
    let bottom: CGFloat
    private let edgeFadeOpacityExponent = 2.8

    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { geometry in
                let height = max(geometry.size.height, 1)
                let topFadeEndLocation = min(topFadeEnd / height, 1)
                let bottomFadeStart = max(topFadeEndLocation, 1 - bottom / height)
                let topFadeStops: [Gradient.Stop] = (0...16).map { index in
                    let progress = CGFloat(index) / 16
                    let easedProgress = smoothstep(progress)
                    return .init(
                        color: .black.opacity(strengthenedOpacity(easedProgress, exponent: edgeFadeOpacityExponent)),
                        location: topFadeEndLocation * progress
                    )
                }
                let bottomFadeStops: [Gradient.Stop] = (0...16).map { index in
                    let progress = CGFloat(index) / 16
                    let easedProgress = smoothstep(progress)
                    let opacity = strengthenedOpacity(1 - easedProgress, exponent: edgeFadeOpacityExponent)
                    return .init(
                        color: .black.opacity(opacity),
                        location: bottomFadeStart + (1 - bottomFadeStart) * progress
                    )
                }

                LinearGradient(
                    stops: topFadeStops + bottomFadeStops,
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }

    private func smoothstep(_ progress: CGFloat) -> CGFloat {
        progress * progress * (3 - 2 * progress)
    }

    private func strengthenedOpacity(_ opacity: CGFloat, exponent: Double) -> CGFloat {
        CGFloat(pow(Double(opacity), exponent))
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
