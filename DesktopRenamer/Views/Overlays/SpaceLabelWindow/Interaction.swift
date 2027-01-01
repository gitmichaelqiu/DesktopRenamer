import Cocoa
import Combine
import QuartzCore

extension SpaceLabelWindow {

    func updateName(_ name: String) {
        self.label.stringValue = name
        self.updateLayout(isCurrentSpace: self.isActiveMode)
    }

    func hideImmediately() {
        let wasVisible = isVisible

        // A preview may have a delayed retry queued from the switch cooldown.
        // Cancel it before hiding so the retry cannot reveal the preview again
        // after the manager has determined that this is the current space.
        pendingVisibilityTask?.cancel()
        pendingVisibilityTask = nil

        // updateVisibility(animated:) uses the content view's animator. A
        // pending fade-to-visible animation can otherwise complete after this
        // call and paint the preview back in during a space transition.
        contentView?.layer?.removeAllAnimations()
        contentContainer.layer?.removeAllAnimations()
        self.alphaValue = 0.0
        self.contentView?.alphaValue = 0.0

        // A transparent managed window is still represented by Mission
        // Control, which leaves a large empty frame for the hidden preview.
        // Ordering it out removes that frame without changing its assigned
        // Space; updateVisibility() orders it back in when the preview is
        // allowed to show again.
        if wasVisible {
            self.orderOut(nil)
        }
    }

    /// Hides a preview without removing it from its assigned Space. Keeping an
    /// ordered 1x1 anchor lets the label expand when its Space becomes a
    /// background Space, without ordering that Space in after the transition.
    func hidePreservingOrdering(seedCurrentAnchor: Bool = true) {
        pendingVisibilityTask?.cancel()
        pendingVisibilityTask = nil
        contentView?.layer?.removeAllAnimations()
        contentContainer.layer?.removeAllAnimations()

        guard findTargetScreen() != nil else {
            hideImmediately()
            return
        }

        alphaValue = 0.0
        contentView?.alphaValue = 0.0
        ignoresMouseEvents = true
        isInvisibleAnchorMode = true
        updateLayout(isCurrentSpace: false, updateFrame: false)

        // Seed the current preview while hidden so later switches can reveal
        // it without ordering a background Space.
        // Preview panels do not join fullscreen Spaces. Ordering one there
        // could make WindowServer select a different desktop.
        guard seedCurrentAnchor, !isVisible, !isFullscreenSpace else { return }
        guard SpaceHelper.getCurrentSpaceID(for: displayID) == spaceId else {
            previewAnchorRetryCount = 0
            return
        }
        guard let manager = labelManager, manager.showPreviewLabels,
              !manager.shouldPreservePreviewWindowOrderingForSettings,
              !manager.isPreviewTransitionSuppressed else { return }

        if orderCurrentPreviewAnchor() {
            previewAnchorRetryCount = 0
        } else if SpaceHelper.getCurrentSpaceID(for: displayID) == spaceId,
                  previewAnchorRetryCount < 3 {
            previewAnchorRetryCount += 1
            scheduleVisibilityRetry(delay: Self.previewOrderingCoolingPeriod + 0.1)
        }
    }

    /// Order a transparent anchor only on its own live Space. Moving an ordered
    /// panel to a background Space can also trigger a delayed Space switch.
    func orderCurrentPreviewAnchor() -> Bool {
        guard !isActiveMode, !isVisible, !isFullscreenSpace, findTargetScreen() != nil,
              let manager = labelManager, manager.showPreviewLabels,
              !manager.arePreviewLabelsSuppressedForSettings,
              !manager.isPreviewTransitionSuppressed,
              SpaceHelper.getCurrentSpaceID(for: displayID) == spaceId,
              Date().timeIntervalSince1970 - SpaceHelper.lastProgrammaticSwitchTime
                >= Self.previewOrderingCoolingPeriod else { return false }

        alphaValue = 0
        contentView?.alphaValue = 0
        ignoresMouseEvents = true
        isInvisibleAnchorMode = true
        updateLayout(isCurrentSpace: false, updateFrame: false)

        let seeded = PreviewAnchorOrdering.seed(
            targetSpaceID: spaceId,
            currentSpaceID: { SpaceHelper.getCurrentSpaceID(for: self.displayID) },
            bindToSpace: { self.bindToSpace($0) },
            orderOnCurrentSpace: {
                self.order(.above, relativeTo: 0)
                return self.isVisible
            },
            orderOut: { self.orderOut(nil) }
        )
        let ordered = seeded && isVisible
        if seeded && !ordered { orderOut(nil) }
        SpaceHelper.debugTrace(
            SpaceHelper.debugTraceID(),
            "label preview-anchor seed label=\(spaceId), window=\(windowNumber), ordered=\(ordered), live=\(SpaceHelper.debugFormatSpaceMap(SpaceHelper.getCurrentSpaceIDsByDisplay()))"
        )
        return ordered
    }

    /// Temporarily hides a preview while Settings is becoming active without
    /// ordering the managed window out of its Space. Re-ordering a preview
    /// during AppKit activation can make WindowServer select that preview's
    /// Space, so the existing window must keep its current assignment and
    /// ordering until activation has settled.
    func hideForSettingsActivation() {
        hidePreservingOrdering(seedCurrentAnchor: false)
    }

    // Interaction handling for mouse events.
    override func mouseDown(with event: NSEvent) {
        guard let manager = labelManager, manager.showOnDesktop, isActiveMode else {
            super.mouseDown(with: event)
            return
        }

        var startMouseLocation = NSEvent.mouseLocation
        let startWindowOrigin = self.frame.origin
        var mouseOffset = NSPoint(
            x: startMouseLocation.x - startWindowOrigin.x,
            y: startMouseLocation.y - startWindowOrigin.y)
        var hasDragged = false

        while true {
            guard
                let nextEvent = self.nextEvent(
                    matching: [.leftMouseDragged, .leftMouseUp],
                    until: .distantFuture,
                    inMode: .eventTracking,
                    dequeue: true)
            else { break }

            if nextEvent.type == .leftMouseUp {
                if !hasDragged {
                    toggleDockState()
                } else {
                    pushToGlobalState()
                }
                break
            } else if nextEvent.type == .leftMouseDragged {
                let currentMouseLocation = NSEvent.mouseLocation

                if !hasDragged {
                    let dx = currentMouseLocation.x - startMouseLocation.x
                    let dy = currentMouseLocation.y - startMouseLocation.y
                    if hypot(dx, dy) > 5.0 { hasDragged = true }
                }

                if hasDragged {
                    var targetOrigin = NSPoint(
                        x: currentMouseLocation.x - mouseOffset.x,
                        y: currentMouseLocation.y - mouseOffset.y)

                    if let screen = self.screen {
                        let screenFrame = screen.visibleFrame
                        var didStateChange = false

                        let distLeft = abs(currentMouseLocation.x - screenFrame.minX)
                        let distRight = abs(currentMouseLocation.x - screenFrame.maxX)
                        let distTop = abs(currentMouseLocation.y - screenFrame.maxY)
                        let distBottom = abs(currentMouseLocation.y - screenFrame.minY)
                        let minMouseEdgeDist = min(distLeft, distRight, distTop, distBottom)

                        // Toggle Logic
                        if !isDocked {
                            if minMouseEdgeDist < 15.0 {
                                isDocked = true
                                didStateChange = true
                                if minMouseEdgeDist == distLeft {
                                    self.dockEdge = .minX
                                } else if minMouseEdgeDist == distRight {
                                    self.dockEdge = .maxX
                                } else if minMouseEdgeDist == distTop {
                                    self.dockEdge = .maxY
                                } else {
                                    self.dockEdge = .minY
                                }
                            }
                        } else {
                            if minMouseEdgeDist > 50.0 {
                                isDocked = false
                                didStateChange = true
                            }
                        }

                        if didStateChange {
                            updateLayout(isCurrentSpace: true, updateFrame: false)
                            let newSize = self.frame.size

                            let rootedOrigin = calculateCenteredOrigin(
                                forSize: newSize,
                                onEdge: self.dockEdge,
                                centerPoint: NSPoint(
                                    x: currentMouseLocation.x, y: currentMouseLocation.y),
                                screenFrame: screenFrame,
                                clampToScreen: isDocked,
                                isDocked: isDocked
                            )
                            targetOrigin = rootedOrigin

                            self.setFrameOrigin(targetOrigin)
                            mouseOffset = NSPoint(
                                x: currentMouseLocation.x - targetOrigin.x,
                                y: currentMouseLocation.y - targetOrigin.y)
                            startMouseLocation = currentMouseLocation

                            pushToGlobalState()
                            continue
                        }

                        if isDocked {
                            let rawRect = NSRect(origin: targetOrigin, size: self.frame.size)
                            let snappedOrigin = findNearestEdgePosition(
                                targetScreen: screen, forRect: rawRect)
                            self.setFrameOrigin(snappedOrigin)
                        } else {
                            self.setFrameOrigin(targetOrigin)
                        }
                    }
                }
            }
        }
    }

    private func toggleDockState() {
        if self.isDocked {
            self.isDocked = false

            if let screen = self.screen {
                let currentCenter = NSPoint(x: self.frame.midX, y: self.frame.midY)
                let newSize = calculateActiveSize()
                let rootedOrigin = calculateCenteredOrigin(
                    forSize: newSize,
                    onEdge: self.dockEdge,
                    centerPoint: currentCenter,
                    screenFrame: screen.visibleFrame,
                    clampToScreen: false,
                    isDocked: false
                )
                let newCenter = NSPoint(
                    x: rootedOrigin.x + newSize.width / 2, y: rootedOrigin.y + newSize.height / 2)

                let sFrame = screen.visibleFrame
                let relX = (newCenter.x - sFrame.minX) / sFrame.width
                let relY = (newCenter.y - sFrame.minY) / sFrame.height

                if let manager = labelManager {
                    manager.updateGlobalState(
                        isDocked: false,
                        edge: self.dockEdge,
                        center: NSPoint(x: relX, y: relY),
                        sourceWindow: self
                    )
                }
            }
            animateFrameChange()

        } else {
            if let screen = self.screen {
                _ = findNearestEdgePosition(targetScreen: screen, forRect: self.frame)
            }
            self.isDocked = true
            pushToGlobalState()
            animateFrameChange()
        }
    }

    private func animateFrameChange() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            updateLayout(isCurrentSpace: true)
        }
    }

    func updateInteractivity() {
        let isInteractive = (labelManager?.showOnDesktop == true) && isActiveMode
        self.ignoresMouseEvents = !isInteractive
        self.isMovableByWindowBackground = false
    }

}
