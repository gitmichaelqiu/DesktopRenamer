import Cocoa
import Combine
import QuartzCore

extension SpaceLabelWindow {

    func updateVisibility(animated: Bool, visibleSpaceIDs: Set<String>? = nil) {
        pendingVisibilityTask?.cancel()
        pendingVisibilityTask = nil

        guard findTargetScreen() != nil else {
            self.alphaValue = 0.0
            self.orderOut(nil)
            return
        }

        guard !isActiveMode || isCurrentSpaceLabel else {
            self.alphaValue = 0.0
            self.contentView?.alphaValue = 0.0
            self.orderOut(nil)
            return
        }

        let labelsEnabled = isActiveMode
            ? (labelManager?.showActiveLabels ?? true)
            : (labelManager?.showPreviewLabels ?? true)
        guard labelsEnabled else {
            if !isActiveMode {
                previewAnchorRetry.reset()
            }
            if !isActiveMode,
               labelManager?.shouldPreservePreviewWindowOrderingForSettings == true {
                // Keep a preview's WindowServer ordering while Settings is
                // presented. Ordering it out here means turning previews back
                // on has to order it in again, which can select its Space.
                hideForSettingsActivation()
                return
            }

            pendingVisibilityTask?.cancel()
            pendingVisibilityTask = nil
            contentView?.layer?.removeAllAnimations()
            contentContainer.layer?.removeAllAnimations()
            alphaValue = 0.0
            contentView?.alphaValue = 0.0
            orderOut(nil)
            return
        }

        if !isActiveMode,
           !isVisible,
           labelManager?.arePreviewLabelsSuppressedForSettings == true {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceLabelWindow",
                level: "debug",
                "Deferred background preview ordering during Settings activation: space=\(spaceId), display=\(displayID)"
            )
            // Do not order a preview during the Settings activation handoff.
            hideForSettingsActivation()
            return
        }

        // Never repair a visible preview by moving it between Spaces. If
        // WindowServer lost its assignment, hide it until its Space is current.
        if !isActiveMode, isVisible,
           SpaceHelper.getWindowCurrentSpaces(windowID: windowNumber) != [spaceId] {
            hideImmediately()
        }

        // Keep this check in the window itself, not only in
        // SpaceLabelManager.applyVisibility. A delayed retry or an unrelated
        // appearance refresh can arrive after the manager hid the preview.
        // Preview labels must never be rendered on their current space.
        let knownVisibleSpaceIDs = visibleSpaceIDs
            ?? labelManager?.resolvedVisibleSpaceIDs()
            ?? SpaceHelper.getVisibleSystemSpaceIDs()
        let traceID = SpaceHelper.debugTraceID()
        SpaceHelper.debugTrace(
            traceID,
            "label visibility input label=\(spaceId), window=\(windowNumber), active=\(isActiveMode), isVisible=\(isVisible), knownVisible=\(knownVisibleSpaceIDs.sorted()), windowSpaces=\(SpaceHelper.getWindowCurrentSpaces(windowID: windowNumber).sorted()), live=\(SpaceHelper.debugFormatSpaceMap(SpaceHelper.getCurrentSpaceIDsByDisplay())), managerCurrent=\(spaceManager.currentSpaceUUID)"
        )
        if !isActiveMode && (knownVisibleSpaceIDs.contains(spaceId)
            || SpaceHelper.getCurrentSpaceID(for: displayID) == spaceId) {
            SpaceHelper.debugTrace(
                traceID,
                "label visibility decision=hide-current-space-preview label=\(spaceId)"
            )
            hidePreservingOrdering()
            return
        }

        if !isActiveMode, labelManager?.isPreviewTransitionSuppressed == true {
            SpaceHelper.debugTrace(
                traceID,
                "label visibility decision=hide-transition-suppressed label=\(spaceId)"
            )
            hidePreservingOrdering()
            return
        }

        var isVisuallyVisible = false
        if isActiveMode {
            isVisuallyVisible = labelManager?.showActiveLabels ?? true
        } else {
            isVisuallyVisible = labelManager?.showPreviewLabels ?? true
        }

        // hideWhenSwitching applies only to preview windows. Active labels have
        // dedicated windows and must remain synchronized with the active space.
        let coolingPeriod = Self.previewOrderingCoolingPeriod
        if !isActiveMode && labelManager?.hideWhenSwitching == true {
            let now = Date().timeIntervalSince1970
            let timeSinceSwitch = now - SpaceHelper.lastProgrammaticSwitchTime
            if timeSinceSwitch < coolingPeriod {
                print("SpaceLabelWindow[\(self.spaceId)]: Suppressing label visibility during switch transition (\(String(format: "%.2f", timeSinceSwitch))s).")
                isVisuallyVisible = false
                scheduleVisibilityRetry(delay: coolingPeriod - timeSinceSwitch + 0.1)
            }
        }

        print("SpaceLabelWindow[\(self.spaceId)]: updateVisibility. isVisible: \(self.isVisible), isVisuallyVisible: \(isVisuallyVisible), level: \(self.level.rawValue), isActiveMode: \(self.isActiveMode)")
        DiagnosticEventLog.shared.record(subsystem: "SpaceLabelWindow", "updateVisibility[\(self.spaceId)]: isVisible=\(self.isVisible), visually=\(isVisuallyVisible), level=\(self.level.rawValue), active=\(self.isActiveMode)")

        // Assign each preview to its own Space before ordering it behind
        // other panels at the same level.
        if !isActiveMode && isVisuallyVisible && !isVisible {
            guard orderPreviewAnchor() else {
                alphaValue = 0
                contentView?.alphaValue = 0
                ignoresMouseEvents = true
                schedulePreviewAnchorRetry()
                return
            }
            previewAnchorRetry.reset()
        }

        let shouldBeAnchor = !isVisuallyVisible
        if self.isInvisibleAnchorMode != shouldBeAnchor {
            self.isInvisibleAnchorMode = shouldBeAnchor
            updateLayout(isCurrentSpace: self.isActiveMode, updateFrame: animated)
        }

        if isVisuallyVisible && isActiveMode && !isVisible {
            // A cached current-space flag can lag the live display state.
            // Never order an active label into a background Space.
            guard SpaceHelper.getCurrentSpaceID(for: displayID) == spaceId else {
                alphaValue = 0
                contentView?.alphaValue = 0
                orderOut(nil)
                return
            }
            guard bindToSpace(spaceId),
                  SpaceHelper.getCurrentSpaceID(for: displayID) == spaceId else {
                alphaValue = 0
                contentView?.alphaValue = 0
                scheduleVisibilityRetry(delay: 0.1)
                return
            }
            SpaceHelper.debugTrace(
                traceID,
                "label visibility decision=order-active label=\(spaceId), liveBefore=\(SpaceHelper.debugFormatSpaceMap(SpaceHelper.getCurrentSpaceIDsByDisplay()))"
            )
            order(.above, relativeTo: 0)
        }

        if isVisuallyVisible {
            self.alphaValue = 1.0
        }
        let targetContentAlpha: CGFloat = isVisuallyVisible ? 1.0 : 0.0

        if animated {
            self.contentView?.animator().alphaValue = targetContentAlpha
        } else {
            self.contentView?.alphaValue = targetContentAlpha
        }

        if isVisuallyVisible {
            updateInteractivity()
        } else {
            self.ignoresMouseEvents = true
        }
        SpaceHelper.debugTrace(
            traceID,
            "label visibility end label=\(spaceId), active=\(isActiveMode), isVisible=\(isVisible), visuallyVisible=\(isVisuallyVisible), windowSpaces=\(SpaceHelper.getWindowCurrentSpaces(windowID: windowNumber).sorted()), live=\(SpaceHelper.debugFormatSpaceMap(SpaceHelper.getCurrentSpaceIDsByDisplay()))"
        )
    }

    @objc func repositionWindow() {
        updateLayout(isCurrentSpace: isActiveMode)
        updateVisibility(animated: false)
    }

    func schedulePreviewAnchorRetry() {
        guard labelManager?.showPreviewLabels == true,
              labelManager?.arePreviewLabelsSuppressedForSettings != true,
              labelManager?.isPreviewTransitionSuppressed != true else { return }
        scheduleVisibilityRetry(delay: previewAnchorRetry.nextDelay())
    }

    func scheduleVisibilityRetry(delay: TimeInterval) {
        pendingVisibilityTask?.cancel()
        let task = DispatchWorkItem { [weak self] in
            self?.updateVisibility(animated: false)
        }
        self.pendingVisibilityTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, delay), execute: task)
    }
}
