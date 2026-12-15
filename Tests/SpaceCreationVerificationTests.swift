import Foundation

@main
struct SpaceCreationVerificationTests {
    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else {
            print("FAIL: \(message)")
            exit(1)
        }
        print("PASS: \(message)")
    }

    private static func snapshot(_ displays: [[[String: Any]]]) -> SpaceCreationSnapshot? {
        SpaceCreationSnapshot(displays: displays.map { ["Spaces": $0] as NSDictionary })
    }

    static func main() {
        let baseline = snapshot([
            [["ManagedSpaceID": 1], ["ManagedSpaceID": 2, "TileLayoutManager": "fullscreen"]],
            [["ManagedSpaceID": 3]]
        ])!
        check(baseline.allIDs == [1, 2, 3], "baseline includes every display and fullscreen Space")
        check(baseline.desktopIDs == [1, 3], "fullscreen Spaces are excluded from desktop IDs")
        check(snapshot([]) == nil, "missing displays are rejected")
        check(snapshot([[["ManagedSpaceID": -1]]]) == nil, "invalid IDs invalidate the snapshot")
        check(snapshot([[[:]]]) == nil, "missing IDs invalidate the snapshot")
        check(
            SpaceCreationSnapshot(displays: [["Spaces": "invalid"] as NSDictionary]) == nil,
            "malformed display data is rejected"
        )

        var verification = SpaceCreationVerification(spaceID: 4, baseline: baseline.allIDs)
        let fullscreen = snapshot([[["ManagedSpaceID": 4, "TileLayoutManager": "fullscreen"]]])
        let created = snapshot([[["ManagedSpaceID": 1]], [["ManagedSpaceID": "4"]]])
        check(verification.observe(snapshot: nil) == .pending, "unavailable snapshots remain pending")
        check(verification.observe(snapshot: fullscreen) == .pending, "a fullscreen Space cannot confirm creation")
        check(verification.observe(snapshot: created) == .pending, "one observation is insufficient")
        check(verification.observe(snapshot: baseline) == .pending, "a missing Space resets confirmation")
        check(verification.observe(snapshot: created) == .pending, "confirmation restarts after a missing Space")
        check(verification.observe(snapshot: created) == .confirmed, "two consecutive desktop observations confirm creation")

        var existing = SpaceCreationVerification(spaceID: 2, baseline: baseline.allIDs)
        check(existing.observe(snapshot: created) == .existingSpace, "an existing ID cannot confirm creation")
        var invalid = SpaceCreationVerification(spaceID: 0, baseline: baseline.allIDs)
        check(invalid.observe(snapshot: created) == .invalidSpaceID, "zero is not a valid created ID")
        var discovery = SpaceCreationDiscovery(baseline: baseline.allIDs)
        check(discovery.observe(snapshot: baseline) == .pending, "unchanged layout remains pending")
        check(discovery.observe(snapshot: fullscreen) == .ambiguous, "missing baseline IDs make attribution ambiguous")
        discovery = SpaceCreationDiscovery(baseline: baseline.allIDs)
        let newLayout = snapshot([[
            ["ManagedSpaceID": 1], ["ManagedSpaceID": 2, "TileLayoutManager": "fullscreen"],
            ["ManagedSpaceID": 3], ["ManagedSpaceID": 4]
        ]])
        check(discovery.observe(snapshot: newLayout) == .pending, "discovery requires repeated observations")
        check(discovery.observe(snapshot: nil) == .pending, "missing snapshot resets discovery")
        check(discovery.observe(snapshot: newLayout) == .pending, "discovery restarts after missing snapshot")
        check(discovery.observe(snapshot: newLayout) == .confirmed(4), "unique desktop is discovered")
        let multiple = snapshot([[
            ["ManagedSpaceID": 1], ["ManagedSpaceID": 2], ["ManagedSpaceID": 3],
            ["ManagedSpaceID": 4], ["ManagedSpaceID": 5]
        ]])
        check(discovery.observe(snapshot: multiple) == .ambiguous, "multiple additions cannot be attributed")
        print("Space creation verification tests passed")
    }
}
