/// Orders a preview while it belongs to the current Space, then moves it to
/// its destination without ordering it again on the background Space.
enum PreviewAnchorOrdering {
    static func seed(
        targetSpaceID: String,
        currentSpaceID: () -> String?,
        bindToSpace: (String) -> Bool,
        orderOnCurrentSpace: () -> Bool,
        orderOut: () -> Void
    ) -> Bool {
        guard !targetSpaceID.isEmpty,
              let sourceSpaceID = currentSpaceID(),
              !sourceSpaceID.isEmpty,
              bindToSpace(sourceSpaceID),
              currentSpaceID() == sourceSpaceID else { return false }

        // A Space change can occur between the live read and the order call.
        // Leave the anchor hidden and remove it if the handoff is no longer safe.
        guard orderOnCurrentSpace(),
              currentSpaceID() == sourceSpaceID,
              bindToSpace(targetSpaceID),
              currentSpaceID() == sourceSpaceID else {
            orderOut()
            return false
        }
        return true
    }
}
