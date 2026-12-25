import Foundation
import CoreGraphics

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

        let firstButton = SpaceRemovalLayout.Button(frame: CGRect(x: 10, y: 0, width: 100, height: 80), title: "Desktop 1")
        let secondButton = SpaceRemovalLayout.Button(frame: CGRect(x: 70, y: 0, width: 100, height: 80), title: "Desktop 2")
        let thirdButton = SpaceRemovalLayout.Button(frame: CGRect(x: 130, y: 0, width: 100, height: 80), title: "Desktop 3")
        check(SpaceRemovalLayout.visualOrder(of: [thirdButton, firstButton, secondButton]) == [1, 2, 0],
              "order AX controls by their visible positions")
        check(SpaceRemovalLayout.visualOrder(of: [firstButton, firstButton]) == nil, "reject overlapping origins")
        check(SpaceRemovalLayout.visualOrder(of: [.init(frame: .zero, title: "Desktop")]) == nil, "reject missing frames")
        let layout = SpaceRemovalLayout(displayID: "A", currentSpaceID: 10, spaceIDs: [10, 20, 30],
                                        buttons: [firstButton, secondButton, thirdButton])
        check(layout.index(of: 20) == 1, "resolve the target by managed ID")
        check(layout.index(of: 40) == nil, "reject missing managed IDs")
        check(layout.matches(layout), "accept an unchanged layout")
        let shifted = SpaceRemovalLayout.Button(frame: CGRect(x: 11, y: 0, width: 100, height: 80), title: "Desktop 1")
        check(layout.matches(SpaceRemovalLayout(displayID: "A", currentSpaceID: 10, spaceIDs: [10, 20, 30],
                                                 buttons: [shifted, secondButton, thirdButton])),
              "allow small frame changes")
        check(!layout.matches(SpaceRemovalLayout(displayID: "A", currentSpaceID: 10, spaceIDs: [10, 20, 30],
                                                  buttons: [secondButton, firstButton, thirdButton])),
              "reject changed AX button ordering")
        check(layout != SpaceRemovalLayout(displayID: "A", currentSpaceID: 10, spaceIDs: [10, 30, 20],
                                           buttons: [firstButton, secondButton, thirdButton]),
              "detect a same-count WindowServer reorder")
        check(layout != SpaceRemovalLayout(displayID: "A", currentSpaceID: 30, spaceIDs: [10, 20, 30],
                                           buttons: [firstButton, secondButton, thirdButton]),
              "detect an active Space change")
        check(SpaceRemovalLayout(displayID: "A", currentSpaceID: 10, spaceIDs: [10, 10],
                                 buttons: [firstButton, secondButton]).index(of: 10) == nil,
              "reject duplicate managed IDs")
    }
}
