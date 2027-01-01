import Foundation

@main
struct PreviewAnchorOrderingTests {
    private final class Probe {
        var liveReads: [String?]
        var bindingSucceeds = true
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
                    return self.bindingSucceeds
                },
                orderOnTargetSpace: {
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
        var retry = PreviewAnchorRetry()
        check((0..<5).map { _ in retry.nextDelay() } == [0.4, 0.8, 1.6, 3.2, 5],
              "preview retries back off to the maximum delay")
        check((0..<100).allSatisfy { _ in retry.nextDelay() == 5 },
              "prolonged WindowServer failures continue retrying")
        retry.reset()
        check(retry.nextDelay() == 0.4, "successful recovery resets the retry delay")

        let current = Probe(["2", "2", "2"])
        check(current.seed(), "seed succeeds on the current Space")
        check(current.calls == ["live", "bind:2", "live", "order", "live"],
              "bind and order without a later move")

        let background = Probe(["1", "1", "1"])
        check(background.seed(), "seed succeeds on a background Space")
        check(background.calls == ["live", "bind:2", "live", "order", "live"],
              "bind the destination before ordering without moving an ordered panel")
        let noLive = Probe([nil])
        check(!noLive.seed() && noLive.calls == ["live"], "missing live Space prevents ordering")
        let noTarget = Probe(["2"])
        check(!noTarget.seed(target: "") && noTarget.calls.isEmpty, "empty target prevents ordering")

        let bindingFailed = Probe(["2"])
        bindingFailed.bindingSucceeds = false
        check(!bindingFailed.seed() && bindingFailed.calls == ["live", "bind:2"],
              "unconfirmed binding prevents ordering")
        let changedBeforeOrder = Probe(["2", "1"])
        check(!changedBeforeOrder.seed() && changedBeforeOrder.calls == ["live", "bind:2", "live"],
              "a Space change during binding prevents ordering")

        let orderFailed = Probe(["2", "2"])
        orderFailed.orderSucceeds = false
        check(!orderFailed.seed() && orderFailed.calls == ["live", "bind:2", "live", "order", "out"],
              "an unsuccessful order is cleaned up")
        let changedAfterOrder = Probe(["2", "2", "1"])
        check(!changedAfterOrder.seed()
              && changedAfterOrder.calls == ["live", "bind:2", "live", "order", "live", "out"],
              "a Space change during ordering removes the anchor")
    }
}
