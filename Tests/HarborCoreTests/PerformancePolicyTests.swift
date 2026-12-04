import XCTest
@testable import HarborCore

final class PerformancePolicyTests: XCTestCase {
    // MARK: Broadcaster.publishIfChanged

    func testPublishIfChangedDropsIdenticalValues() {
        let b = Broadcaster<[Int]>(initial: [1])
        var received: [[Int]] = []
        let sub = b.subscribe { received.append($0) }
        XCTAssertFalse(b.publishIfChanged([1]))
        XCTAssertTrue(b.publishIfChanged([1, 2]))
        XCTAssertFalse(b.publishIfChanged([1, 2]))
        XCTAssertTrue(b.publishIfChanged([]))
        XCTAssertEqual(received, [[1], [1, 2], []])   // replay + two changes
        sub.cancel()
    }

    func testPublishIfChangedPublishesFirstValueWithoutInitial() {
        let b = Broadcaster<Bool>()
        var count = 0
        let sub = b.subscribe { _ in count += 1 }
        XCTAssertTrue(b.publishIfChanged(false))
        XCTAssertFalse(b.publishIfChanged(false))
        XCTAssertEqual(count, 1)
        sub.cancel()
    }

    // MARK: ActivityState / ActivityMonitor

    func testActivityPresenceAndDockVisibility() {
        var s = ActivityState()
        XCTAssertTrue(s.isUserPresent)
        XCTAssertTrue(s.isAnyDockRevealed, "no dock reported yet counts as visible")
        s.dockRevealed = ["a": false, "b": false]
        XCTAssertFalse(s.isAnyDockRevealed)
        XCTAssertFalse(s.isDockOnScreen)
        s.dockRevealed["b"] = true
        XCTAssertTrue(s.isDockOnScreen)
        for mutate in [{ (x: inout ActivityState) in x.isScreenLocked = true },
                       { (x: inout ActivityState) in x.isDisplayAsleep = true },
                       { (x: inout ActivityState) in x.isSystemAsleep = true },
                       { (x: inout ActivityState) in x.isSessionActive = false }] {
            var t = s
            mutate(&t)
            XCTAssertFalse(t.isUserPresent)
            XCTAssertFalse(t.isDockOnScreen)
        }
    }

    func testActivityMonitorPublishesOnlyChanges() {
        let m = ActivityMonitor()
        var states: [ActivityState] = []
        let sub = m.subscribe { states.append($0) }
        XCTAssertFalse(m.update { $0.isScreenLocked = false })
        XCTAssertTrue(m.update { $0.isScreenLocked = true })
        XCTAssertFalse(m.update { $0.isScreenLocked = true })
        m.setDock("d1", revealed: true)
        m.setDock("d1", revealed: true)
        m.setDock("d1", revealed: nil)
        XCTAssertEqual(states.count, 4)   // replay, lock, dock added, dock removed
        XCTAssertTrue(m.state.dockRevealed.isEmpty)
        sub.cancel()
    }

    func testActivityMonitorAllowsReentrantUpdates() {
        let m = ActivityMonitor()
        var sub: HarborSubscription?
        sub = m.subscribe { s in
            if s.isScreenLocked && !s.isDisplayAsleep { m.update { $0.isDisplayAsleep = true } }
        }
        m.update { $0.isScreenLocked = true }
        XCTAssertTrue(m.state.isDisplayAsleep)
        sub?.cancel()
    }

    // MARK: PollPolicy

    func testPollPolicyIntervals() {
        let visible = ActivityState(dockRevealed: ["a": true])
        let hidden = ActivityState(dockRevealed: ["a": false])
        let locked = ActivityState(isScreenLocked: true)
        XCTAssertEqual(PollPolicy.interval(base: 2, activity: visible, whenHidden: .pause), 2)
        XCTAssertNil(PollPolicy.interval(base: 2, subscribers: 0, activity: visible, whenHidden: .keep))
        XCTAssertNil(PollPolicy.interval(base: 2, activity: hidden, whenHidden: .pause))
        XCTAssertEqual(PollPolicy.interval(base: 2, activity: hidden, whenHidden: .slowDown(factor: 5)), 10)
        XCTAssertEqual(PollPolicy.interval(base: 2, activity: hidden, whenHidden: .slowDown(factor: 0.5)), 2)
        XCTAssertEqual(PollPolicy.interval(base: 2, activity: hidden, whenHidden: .keep), 2)
        XCTAssertNil(PollPolicy.interval(base: 2, activity: locked, whenHidden: .keep))
        XCTAssertNil(PollPolicy.interval(base: 0, activity: visible, whenHidden: .keep))
    }

    func testToleranceAndWakeUpEstimate() {
        XCTAssertEqual(PollPolicy.tolerance(for: 0.1), 0.05, accuracy: 1e-9)
        XCTAssertEqual(PollPolicy.tolerance(for: 3), 0.3, accuracy: 1e-9)
        XCTAssertEqual(PollPolicy.tolerance(for: 900), 5, accuracy: 1e-9)
        XCTAssertEqual(PollPolicy.wakeUpsPerMinute([3, 60, nil, 0]), 21, accuracy: 1e-9)
    }

    // MARK: DockPointerPolling

    func testDockPointerPolling() {
        XCTAssertNil(DockPointerPolling.interval(pointerInside: false, transitionPending: false, mode: .never, userPresent: true))
        XCTAssertNil(DockPointerPolling.interval(pointerInside: false, transitionPending: false, mode: .always, userPresent: true))
        XCTAssertNil(DockPointerPolling.interval(pointerInside: false, transitionPending: false, mode: .fullScreenOnly, userPresent: true))
        XCTAssertEqual(DockPointerPolling.interval(pointerInside: false, transitionPending: false, mode: .whenOverlapped, userPresent: true), 1)
        XCTAssertEqual(DockPointerPolling.interval(pointerInside: true, transitionPending: false, mode: .never, userPresent: true), 0.1)
        XCTAssertEqual(DockPointerPolling.interval(pointerInside: false, transitionPending: true, mode: .always, userPresent: true), 0.1)
        XCTAssertNil(DockPointerPolling.interval(pointerInside: true, transitionPending: true, mode: .whenOverlapped, userPresent: false))
        XCTAssertTrue(DockPointerPolling.needsWindowChecks(.fullScreenOnly))
        XCTAssertFalse(DockPointerPolling.needsWindowChecks(.never))
        XCTAssertFalse(DockPointerPolling.needsWindowChecks(.always))
    }

    // MARK: AnimationFramePlan

    func testAnimationPlanKeepsSmallAnimationsWhole() {
        let plan = AnimationFramePlan.make(delays: [0.1, 0.2, 0.1], frameBytes: 1000)
        XCTAssertEqual(plan.indices, [0, 1, 2])
        XCTAssertEqual(plan.delays, [0.1, 0.2, 0.1])
        XCTAssertEqual(plan.redrawInterval, 0.1, accuracy: 1e-9)
    }

    func testAnimationPlanDropsFramesToFitBudgetAndKeepsDuration() {
        let delays = Array(repeating: 0.05, count: 300)
        let frameBytes = AnimationFramePlan.bytesPerFrame(width: 512, height: 288)   // ~590 KB
        let plan = AnimationFramePlan.make(delays: delays, frameBytes: frameBytes)
        XCTAssertLessThanOrEqual(plan.indices.count * frameBytes, AnimationFramePlan.defaultMaxBytes)
        XCTAssertLessThanOrEqual(plan.indices.count, AnimationFramePlan.defaultMaxFrames)
        XCTAssertEqual(plan.indices.first, 0)
        XCTAssertEqual(plan.indices.count, plan.delays.count)
        XCTAssertEqual(plan.delays.reduce(0, +), 15, accuracy: 1e-6, "loop length is preserved")
        XCTAssertEqual(plan.indices, plan.indices.sorted())
    }

    func testAnimationPlanFrameCapAndEdgeCases() {
        let plan = AnimationFramePlan.make(delays: Array(repeating: 0.1, count: 1000), frameBytes: 4)
        XCTAssertLessThanOrEqual(plan.indices.count, AnimationFramePlan.defaultMaxFrames)
        XCTAssertEqual(AnimationFramePlan.make(delays: [], frameBytes: 4).indices, [])
        // One huge frame still decodes (never zero frames).
        XCTAssertEqual(AnimationFramePlan.make(delays: [0.1, 0.1], frameBytes: Int.max / 2).indices, [0])
        // Redraw interval clamps to [1/30, 1].
        XCTAssertEqual(AnimationFramePlan(indices: [0], delays: [0.001]).redrawInterval, 1.0 / 30, accuracy: 1e-9)
        XCTAssertEqual(AnimationFramePlan(indices: [0], delays: [5]).redrawInterval, 1, accuracy: 1e-9)
    }

    func testAnimationFittedSize() {
        XCTAssertTrue(AnimationFramePlan.fittedSize(width: 1024, height: 512, maxPixelSize: 512) == (512, 256))
        XCTAssertTrue(AnimationFramePlan.fittedSize(width: 300, height: 200, maxPixelSize: 512) == (300, 200))
        XCTAssertTrue(AnimationFramePlan.fittedSize(width: 0, height: 0, maxPixelSize: 512) == (1, 1))
    }

    // MARK: MinimizedWindowsMonitor gating

    func testMinimizedMonitorFollowsActivity() {
        let activity = ActivityMonitor()
        let monitor = MinimizedWindowsMonitor(provider: FakeWindowService(windows: [:]), interval: 3, activity: activity)
        XCTAssertNil(monitor.pollInterval)
        monitor.start()
        XCTAssertEqual(monitor.pollInterval, 3)
        activity.setDock("main", revealed: false)
        XCTAssertEqual(monitor.pollInterval, 15)
        activity.update { $0.isScreenLocked = true }
        XCTAssertNil(monitor.pollInterval)
        activity.update { $0.isScreenLocked = false }
        activity.setDock("main", revealed: true)
        XCTAssertEqual(monitor.pollInterval, 3)
        monitor.stop()
        XCTAssertNil(monitor.pollInterval)
        activity.setDock("main", revealed: false)
        XCTAssertNil(monitor.pollInterval, "stopped monitors ignore activity changes")
    }
}
