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
