import Foundation

@main
struct PreviewAnchorOrderingTests {
    private final class Probe {
        var liveReads: [String?]
        var failedBindings: Set<String> = []
        var orderSucceeds = true
        var calls: [String] = []

        init(_ liveReads: [String?]) {
            self.liveReads = liveReads
        }

        func seed(target: String = "2") -> Bool {
            PreviewAnchorOrdering.seed(
                targetSpaceID: target,
                currentSpaceID: {
                    self.calls.append("live")
                    return self.liveReads.isEmpty ? nil : self.liveReads.removeFirst()
                },
                bindToSpace: {
                    self.calls.append("bind:\($0)")
                    return !self.failedBindings.contains($0)
                },
                orderOnCurrentSpace: {
                    self.calls.append("order")
                    return self.orderSucceeds
                },
                orderOut: { self.calls.append("out") }
            )
        }
    }

    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else {
            print("FAIL: \(message)")
            exit(1)
        }
        print("PASS: \(message)")
    }

    static func main() {
        let success = Probe(["1", "1", "1", "1"])
        check(success.seed(), "seed succeeds without changing the live Space")
        check(success.calls == ["live", "bind:1", "live", "order", "live", "bind:2", "live"],
              "order on the source before binding the destination")

        let noLive = Probe([nil])
        check(!noLive.seed() && noLive.calls == ["live"], "missing live Space prevents ordering")
        let noTarget = Probe(["1"])
        check(!noTarget.seed(target: "") && noTarget.calls.isEmpty, "empty target prevents ordering")

        let sourceBindingFailed = Probe(["1"])
        sourceBindingFailed.failedBindings = ["1"]
        check(!sourceBindingFailed.seed() && sourceBindingFailed.calls == ["live", "bind:1"],
              "unconfirmed source binding prevents ordering")
        let changedBeforeOrder = Probe(["1", "3"])
        check(!changedBeforeOrder.seed() && changedBeforeOrder.calls == ["live", "bind:1", "live"],
              "a Space change during binding prevents ordering")

        let orderFailed = Probe(["1", "1"])
        orderFailed.orderSucceeds = false
        check(!orderFailed.seed() && orderFailed.calls == ["live", "bind:1", "live", "order", "out"],
              "an unsuccessful order is cleaned up")
        let changedAfterOrder = Probe(["1", "1", "3"])
        check(!changedAfterOrder.seed()
              && changedAfterOrder.calls == ["live", "bind:1", "live", "order", "live", "out"],
              "a Space change after ordering prevents the destination move")

        let targetBindingFailed = Probe(["1", "1", "1"])
        targetBindingFailed.failedBindings = ["2"]
        check(!targetBindingFailed.seed()
              && targetBindingFailed.calls == ["live", "bind:1", "live", "order", "live", "bind:2", "out"],
              "unconfirmed destination binding removes the anchor")
        let changedAfterMove = Probe(["1", "1", "1", "3"])
        check(!changedAfterMove.seed() && changedAfterMove.calls.last == "out",
              "a Space change during the move removes the anchor")
    }
}
