// Compiled with the application definitions, excluding the app launch block.
MainActor.assumeIsolated {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("StillFocus-plan-test-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let previousStyle = UserDefaults.standard.object(forKey: "timerAppearance")
    defer {
        if let previousStyle { UserDefaults.standard.set(previousStyle, forKey: "timerAppearance") }
        else { UserDefaults.standard.removeObject(forKey: "timerAppearance") }
    }
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    let store = FocusStore(storageDirectory: root, clock: { now }, schedulesTimers: false)
    let steps = [PlanStep(title: "Read", minutes: 1, label: "Study"), PlanStep(title: "Break", minutes: 1, isBreak: true, color: .grey), PlanStep(title: "Code", minutes: 1, color: .blue)]
    var chain = FocusPlan(steps: steps)
    assert(chain.remainingSegments(progress: 0).map { $0.step.title } == ["Code", "Break", "Read"])
    assert(chain.remainingSegments(progress: 0.5).map { $0.seconds } == [60, 60, 30])
    assert(chain.remainingSegments(progress: 1).map { $0.step.title } == ["Code", "Break"])
    assert(chain.advance())
    assert(chain.remainingSegments(progress: 0).map { $0.step.title } == ["Code", "Break"])
    assert(chain.advance())
    assert(chain.waiting && chain.remainingSegments(progress: 0.9).map { $0.seconds } == [60])
    assert(FocusPlan.valid(steps))
    assert(!FocusPlan.valid([PlanStep(title: "Break", isBreak: true)]))
    store.beginPlan(steps)
    assert(store.running && store.activeSession?.title == "Read")
    now += 20; store.recordTime(); store.pause()
    now += 300; store.startOrResume()
    now += 40; store.recordTime()
    assert(store.isPlanBreak && store.running)
    assert(store.archive.sessions.count == 1 && store.archive.sessions[0].seconds == 60)
    assert(store.editingSession == nil)
    store.showingReports = true
    now += 60; store.recordTime()
    assert(!store.showingReports)
    assert(store.planWaiting && !store.running && store.activeSession == nil)
    now += 600; store.recordTime(); store.toggleTimer()
    assert(store.planWaiting && store.archive.sessions.count == 1 && store.remaining == 60)
    store.confirmNextTask()
    assert(store.running && store.activeSession?.title == "Code")
    now += 60; store.recordTime()
    assert(store.archive.plan == nil && !store.running)
    assert(store.archive.sessions.count == 2)
    assert(store.archive.sessions.reduce(0) { $0 + $1.seconds } == 120)
    assert(store.archive.sessions.allSatisfy { $0.finished != nil })
    // Adjacent tasks also wait, and reopening preserves the waiting state.
    store.beginPlan([steps[0], steps[2]])
    now += 60; store.recordTime()
    assert(store.planWaiting)
    let reopened = FocusStore(storageDirectory: root, clock: { now }, schedulesTimers: false)
    assert(reopened.planWaiting && !reopened.running)
    reopened.confirmNextTask(); now += 10; reopened.recordTime(); reopened.endSession()
    assert(reopened.archive.plan == nil && reopened.activeSession == nil && !reopened.running)
    // Break restart remains paused and never creates a productivity record.
    reopened.beginPlan([steps[1], steps[0]])
    now += 15; reopened.recordTime(); reopened.shutdown()
    let breakRestore = FocusStore(storageDirectory: root, clock: { now }, schedulesTimers: false)
    assert(breakRestore.isPlanBreak && !breakRestore.running && breakRestore.elapsed == 15)
    let count = breakRestore.archive.sessions.count
    breakRestore.startOrResume(); now += 45; breakRestore.recordTime()
    assert(breakRestore.planWaiting && breakRestore.archive.sessions.count == count)
    print("Plan scenarios passed: task/break transitions, pause exclusion, confirmation, totals, recovery, ending, and adjacent tasks.")
}
