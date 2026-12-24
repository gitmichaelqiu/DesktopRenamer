import Foundation

@main
struct SpaceCloseNavigationTests {
    static func main() {
        func space(_ id: String, _ number: Int, display: String = "A", fullscreen: Bool = false) -> DesktopSpace {
            DesktopSpace(id: id, customName: id, num: number, displayID: display, isFullscreen: fullscreen)
        }

        let first = space("1", 1)
        let middle = space("2", 2)
        let last = space("3", 3)
        let otherDisplay = space("4", 1, display: "B")
        let fullscreen = space("5", 4, fullscreen: true)
        let spaces = [last, otherDisplay, first, middle, fullscreen]

        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else {
                fatalError(message)
            }
            print("PASS: \(message)")
        }

        check(SpaceCloseNavigationPlan.adjacentSpace(to: first, in: spaces)?.id == "2", "choose right neighbor")
        check(SpaceCloseNavigationPlan.adjacentSpace(to: middle, in: spaces)?.id == "3", "sort by display position")
        check(SpaceCloseNavigationPlan.adjacentSpace(to: last, in: [first, middle, last, otherDisplay])?.id == "2", "fall back to left neighbor")
        check(SpaceCloseNavigationPlan.adjacentSpace(to: last, in: spaces)?.id == "5", "use the adjacent fullscreen Space when present")
        check(SpaceCloseNavigationPlan.adjacentSpace(to: first, in: [first, otherDisplay, fullscreen]) == nil, "keep the last desktop on its display")
        check(SpaceCloseNavigationPlan.adjacentSpace(to: fullscreen, in: spaces) == nil, "reject fullscreen targets")
        check(SpaceCloseNavigationPlan.adjacentSpace(to: space("missing", 6), in: spaces) == nil, "reject missing targets")
    }
}
