import Foundation

@main
struct SpaceShortcutIntentTests {
    static func main() {
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else { fatalError(message) }
            print("PASS: \(message)")
        }

        let layout = SpaceShortcutIntent.Layout(
            displayID: "A", currentID: "2", spaceIDs: ["1", "2", "full", "3"], desktopIDs: ["1", "2", "3"]
        )
        var intent = SpaceShortcutIntent()
        intent.record(keyCode: 124, layouts: [layout], at: 10)
        check(intent.consume(displayID: "A", from: "2", to: "full", at: 10.5), "recognize adjacent Space")
        check(!intent.consume(displayID: "A", from: "2", to: "full", at: 10.6), "consume only once")
        intent.record(keyCode: 20, layouts: [layout], at: 20)
        check(intent.consume(displayID: "A", from: "2", to: "3", at: 20.2), "number keys skip fullscreen Spaces")
        intent.record(keyCode: 123, layouts: [layout], at: 30)
        check(!intent.consume(displayID: "A", from: "2", to: "3", at: 30.2), "reject unrelated destination")
        intent.record(keyCode: 123, layouts: [layout], at: 40)
        check(!intent.consume(displayID: "B", from: "2", to: "1", at: 40.2), "reject another display")
        intent.record(keyCode: 123, layouts: [layout], at: 50)
        check(!intent.consume(displayID: "A", from: "2", to: "1", at: 52), "expire old shortcuts")
        intent.record(keyCode: 999, layouts: [layout], at: 60)
        check(!intent.consume(displayID: "A", from: "2", to: "1", at: 60.1), "reject unknown keys")
    }
}
