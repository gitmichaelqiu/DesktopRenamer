import Foundation

/// Retry indefinitely while limiting the frequency of WindowServer queries.
struct PreviewAnchorRetry {
    private var delay: TimeInterval = 0.4

    mutating func nextDelay() -> TimeInterval {
        let next = delay
        delay = min(delay * 2, 5)
        return next
    }

    mutating func reset() {
        delay = 0.4
    }
}

/// Assigns an unordered preview to its destination before ordering it.
/// An ordered window must never be moved to a background Space during initialization.
enum PreviewAnchorOrdering {
    static func seed(
        targetSpaceID: String,
        currentSpaceID: () -> String?,
        bindToSpace: (String) -> Bool,
        orderOnTargetSpace: () -> Bool,
        orderOut: () -> Void
    ) -> Bool {
        guard !targetSpaceID.isEmpty,
              let liveSpaceID = currentSpaceID(), !liveSpaceID.isEmpty,
              bindToSpace(targetSpaceID),
              currentSpaceID() == liveSpaceID else { return false }

        // A Space change can occur between the live read and the order call.
        guard orderOnTargetSpace(),
              currentSpaceID() == liveSpaceID else {
            orderOut()
            return false
        }
        return true
    }
}
