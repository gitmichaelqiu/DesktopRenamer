/// Orders a preview only while its own Space is current. An ordered window
/// must never be moved to a background Space during preview initialization.
enum PreviewAnchorOrdering {
    static func seed(
        targetSpaceID: String,
        currentSpaceID: () -> String?,
        bindToSpace: (String) -> Bool,
        orderOnCurrentSpace: () -> Bool,
        orderOut: () -> Void
    ) -> Bool {
        guard !targetSpaceID.isEmpty,
              currentSpaceID() == targetSpaceID,
              bindToSpace(targetSpaceID),
              currentSpaceID() == targetSpaceID else { return false }

        // A Space change can occur between the live read and the order call.
        // Leave the anchor hidden and remove it if the handoff is no longer safe.
        guard orderOnCurrentSpace(),
              currentSpaceID() == targetSpaceID else {
            orderOut()
            return false
        }
        return true
    }
}
