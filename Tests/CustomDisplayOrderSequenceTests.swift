import Foundation

private var failures = 0

private func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if condition() {
        print("PASS: \(message)")
    } else {
        failures += 1
        print("FAIL: \(message)")
    }
}

private func testConnectedDisplaysMoveOnePlace() {
    let order = ["DISPLAY-A", "DISCONNECTED", "DISPLAY-B", "DISPLAY-C"]
    let connectedIDs: Set<String> = ["DISPLAY-A", "DISPLAY-B", "DISPLAY-C"]

    check(
        CustomDisplayOrderSequence.moving(
            "DISPLAY-A",
            by: 1,
            in: order,
            connectedIDs: connectedIDs
        ) == ["DISPLAY-B", "DISCONNECTED", "DISPLAY-A", "DISPLAY-C"],
        "moving a connected display down swaps it with the next connected display"
    )
    check(
        CustomDisplayOrderSequence.moving(
            "DISPLAY-C",
            by: -1,
            in: order,
            connectedIDs: connectedIDs
        ) == ["DISPLAY-A", "DISCONNECTED", "DISPLAY-C", "DISPLAY-B"],
        "moving a connected display up swaps it with the previous connected display"
    )
    check(
        CustomDisplayOrderSequence.moving(
            "DISPLAY-A",
            by: -1,
            in: order,
            connectedIDs: connectedIDs
        ) == nil && CustomDisplayOrderSequence.moving(
            "DISPLAY-C",
            by: 1,
            in: order,
            connectedIDs: connectedIDs
        ) == nil,
        "moves beyond the connected display boundaries are rejected"
    )
}

@main
struct CustomDisplayOrderSequenceTestRunner {
    static func main() {
        testConnectedDisplaysMoveOnePlace()
        if failures > 0 {
            print("Custom display-order sequence tests failed: \(failures)")
            exit(1)
        }
        print("Custom display-order sequence tests passed")
    }
}
