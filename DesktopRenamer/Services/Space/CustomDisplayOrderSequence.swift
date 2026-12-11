import Foundation

enum CustomDisplayOrderSequence {
    static func moving(
        _ sourceID: String,
        by offset: Int,
        in order: [String],
        connectedIDs: Set<String>
    ) -> [String]? {
        guard offset != 0 else { return nil }

        var connectedOrder = order.filter { connectedIDs.contains($0) }
        guard let sourceIndex = connectedOrder.firstIndex(of: sourceID) else { return nil }

        let destinationIndex = sourceIndex + offset
        guard connectedOrder.indices.contains(destinationIndex) else { return nil }

        let source = connectedOrder.remove(at: sourceIndex)
        connectedOrder.insert(source, at: destinationIndex)

        var updatedOrder = order
        var reorderedIDs = connectedOrder.makeIterator()
        for index in updatedOrder.indices where connectedIDs.contains(updatedOrder[index]) {
            guard let nextID = reorderedIDs.next() else { break }
            updatedOrder[index] = nextID
        }
        return updatedOrder
    }
}
