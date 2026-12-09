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

    func launcherEdgeFade(
        topFadeEnd: CGFloat,
        bottom: CGFloat,
        occlusionHeight: CGFloat = 0
    ) -> some View {
        modifier(
            LauncherEdgeFade(
                topFadeEnd: topFadeEnd,
                bottom: bottom,
                occlusionHeight: occlusionHeight
            )
        )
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

struct LauncherSpaceListScrollWheelHandler: NSViewRepresentable {
    let onVerticalScroll: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onVerticalScroll: onVerticalScroll)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onVerticalScroll = onVerticalScroll
        context.coordinator.attach(to: nsView)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator {
        private static let preciseScrollThreshold: CGFloat = 4
        private static let minimumPreciseScroll: CGFloat = 1
        private static let phaseLessGestureTimeout: TimeInterval = 0.18

        var onVerticalScroll: (Int) -> Void
        private weak var view: NSView?
        private var monitor: Any?
        private var preciseScrollTotal: CGFloat = 0
        private var handledPreciseGesture = false
        private var resetGestureWorkItem: DispatchWorkItem?

        init(onVerticalScroll: @escaping (Int) -> Void) {
            self.onVerticalScroll = onVerticalScroll
        }

        func attach(to view: NSView) {
            self.view = view
            guard monitor == nil else { return }

            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self,
                      self.isInsideScrollRegion(event),
                      self.isVerticalScroll(event) else {
                    return event
                }

                return self.handleVerticalScroll(event)
            }
        }

        func stop() {
            resetGestureWorkItem?.cancel()
            resetGestureWorkItem = nil
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            view = nil
        }

        private func isInsideScrollRegion(_ event: NSEvent) -> Bool {
            guard let view,
                  let window = view.window,
                  event.window === window else {
                return false
            }

            return view.bounds.contains(view.convert(event.locationInWindow, from: nil))
        }

        private func isVerticalScroll(_ event: NSEvent) -> Bool {
            let deltaX = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.deltaX
            let deltaY = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.deltaY
            if abs(deltaY) > 0 {
                return abs(deltaY) >= abs(deltaX)
            }

            return event.hasPreciseScrollingDeltas && preciseScrollTotal != 0 &&
                (event.phase.contains(.ended) || event.phase.contains(.cancelled))
        }

        private func handleVerticalScroll(_ event: NSEvent) -> NSEvent? {
            let deltaY = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.deltaY

            guard event.hasPreciseScrollingDeltas else {
                onVerticalScroll(deltaY > 0 ? -1 : 1)
                return nil
            }

            if event.phase.contains(.began) {
                preciseScrollTotal = 0
                handledPreciseGesture = false
                resetGestureWorkItem?.cancel()
                resetGestureWorkItem = nil
            }

            guard event.momentumPhase.isEmpty else {
                return nil
            }

            if event.phase.contains(.cancelled) {
                resetPreciseGesture()
                return nil
            }

            preciseScrollTotal += deltaY
            if !handledPreciseGesture,
               abs(preciseScrollTotal) >= Self.preciseScrollThreshold {
                emitPreciseScrollStep()
            }

            if event.phase.contains(.ended) {
                if !handledPreciseGesture,
                   abs(preciseScrollTotal) >= Self.minimumPreciseScroll {
                    emitPreciseScrollStep()
                }
                resetPreciseGesture()
            } else if event.phase.isEmpty {
                schedulePhaseLessGestureReset()
            }

            return nil
        }

        private func emitPreciseScrollStep() {
            guard !handledPreciseGesture, preciseScrollTotal != 0 else { return }
            handledPreciseGesture = true
            onVerticalScroll(preciseScrollTotal > 0 ? -1 : 1)
        }

        private func schedulePhaseLessGestureReset() {
            resetGestureWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if !self.handledPreciseGesture,
                   abs(self.preciseScrollTotal) >= Self.minimumPreciseScroll {
                    self.emitPreciseScrollStep()
                }
                self.resetPreciseGesture()
            }
            resetGestureWorkItem = workItem
            DispatchQueue.main.asyncAfter(
                deadline: .now() + Self.phaseLessGestureTimeout,
                execute: workItem
            )
        }

        private func resetPreciseGesture() {
            resetGestureWorkItem?.cancel()
            resetGestureWorkItem = nil
            preciseScrollTotal = 0
            handledPreciseGesture = false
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
    let occlusionHeight: CGFloat
    private let edgeFadeOpacityExponent = 2.8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { geometry in
                LauncherEdgeFadeMask(
                    height: geometry.size.height,
                    topFadeEnd: topFadeEnd,
                    bottom: bottom,
                    occlusionHeight: occlusionHeight,
                    opacityExponent: edgeFadeOpacityExponent
                )
                .animation(
                    reduceMotion ? nil : LauncherAnimation.displayReorder,
                    value: occlusionHeight
                )
            }
        }
    }
}

private struct LauncherEdgeFadeMask: View, Animatable {
    let height: CGFloat
    let topFadeEnd: CGFloat
    let bottom: CGFloat
    var occlusionHeight: CGFloat
    let opacityExponent: Double

    var animatableData: CGFloat {
        get { occlusionHeight }
        set { occlusionHeight = newValue }
    }

    var body: some View {
        let resolvedHeight = max(height, 1)
        let topFadeEndLocation = min(topFadeEnd / resolvedHeight, 1)
        let bottomFadeEndLocation = max(
            topFadeEndLocation,
            min(1 - max(occlusionHeight, 0) / resolvedHeight, 1)
        )
        let bottomFadeStart = max(
            topFadeEndLocation,
            bottomFadeEndLocation - bottom / resolvedHeight
        )
        let topFadeStops: [Gradient.Stop] = (0...16).map { index in
            let progress = CGFloat(index) / 16
            let easedProgress = smoothstep(progress)
            return .init(
                color: .black.opacity(strengthenedOpacity(easedProgress, exponent: opacityExponent)),
                location: topFadeEndLocation * progress
            )
        }
        let bottomFadeStops: [Gradient.Stop] = (0...16).map { index in
            let progress = CGFloat(index) / 16
            let easedProgress = smoothstep(progress)
            let opacity = strengthenedOpacity(1 - easedProgress, exponent: opacityExponent)
            return .init(
                color: .black.opacity(opacity),
                location: bottomFadeStart + (bottomFadeEndLocation - bottomFadeStart) * progress
            )
        }

        LinearGradient(
            stops: topFadeStops + bottomFadeStops,
            startPoint: .top,
            endPoint: .bottom
        )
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
