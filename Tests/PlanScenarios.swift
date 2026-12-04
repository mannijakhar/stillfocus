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

MainActor.assumeIsolated {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("StillFocus-roadmap-test-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    let store = FocusStore(storageDirectory: root, clock: { now }, schedulesTimers: false)
    let legacy = Data("{\"sessions\":[],\"minutes\":25,\"label\":\"\"}".utf8)
    let decoded = try! JSONDecoder().decode(FocusArchive.self, from: legacy)
    assert(decoded.roadmapTasks == nil)
    var task = RoadmapTask(title: "Study", day: now, minutes: 1, label: "Learning", notes: "Read chapter", resources: [TaskResource(name: "Lesson", address: "https://example.com/lesson")])
    store.putTask(task)
    assert(store.roadmapTasks.count == 1)
    task.notes = "Read and practise"; store.putTask(task)
    assert(store.roadmapTasks.count == 1 && store.roadmapTasks[0].notes == task.notes)
    assert(TaskResource.webURL("javascript:alert(1)") == nil)
    assert(TaskResource.webURL("file:///tmp/example") == nil)
    assert(TaskResource.webURL("https://example.com") != nil)
    let restored = FocusStore(storageDirectory: root, clock: { now }, schedulesTimers: false)
    assert(restored.roadmapTasks[0].resources[0].name == "Lesson")
    assert(restored.startTask(task))
    assert(restored.activeSession?.roadmapTaskID == task.id)
    assert(!restored.startTask(task))
    restored.deleteTask(task.id)
    assert(restored.roadmapTasks.count == 1)
    restored.setTaskDone(task)
    assert(restored.roadmapTasks[0].completedAt == nil)
    now += 20; restored.recordTime(); restored.pause()
    now += 90; restored.startOrResume(); now += 40; restored.recordTime()
    assert(restored.activeSession == nil && restored.archive.sessions.last?.seconds == 60)
    assert(restored.roadmapTasks[0].completedAt == nil)
    restored.setTaskDone(task)
    assert(restored.roadmapTasks[0].completedAt != nil)
    assert(!restored.startTask(restored.roadmapTasks[0]))
    restored.deleteTask(task.id)
    assert(restored.roadmapTasks.isEmpty && restored.archive.sessions.count == 1)
    print("Roadmap scenarios passed: legacy history, persistence, editing, safe links, session association, active-session guards, manual completion, deletion preserves history.")
}

// Water uses an independent file: timer archives and exports are untouched.
do {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("StillFocus-water-test-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let calendar = Calendar.current
    var now = calendar.startOfDay(for: Date()).addingTimeInterval(60)
    let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
    let water = WaterStore(directory: root, clock: { now })
    assert(water.total(on: now) == 0)
    water.log(); water.setServing(500); water.log()
    assert(water.total(on: now) == 750)
    assert(water.archive.entries.map(\.millilitres) == [250, 500])
    water.setServing(0); assert(water.archive.serving == 500)
    let reopened = WaterStore(directory: root, clock: { now })
    assert(reopened.total(on: now) == 750 && reopened.archive.serving == 500)
    reopened.undoToday(); assert(reopened.total(on: now) == 250)
    assert(reopened.total(on: yesterday) == 0)
    let previousDay = now
    now = calendar.date(byAdding: .day, value: 1, to: now)!
    assert(reopened.total(on: now) == 0 && reopened.total(on: previousDay) == 250)
    reopened.undoToday(); assert(reopened.total(on: previousDay) == 250)
    reopened.log(); assert(reopened.total(on: now) == 500)
    assert(waterQuantity(750) == "750 ml" && waterQuantity(1000) == "1 L" && waterQuantity(1250) == "1.25 L")
    let broken = root.appendingPathComponent("broken")
    try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
    let bad = Data("not an archive".utf8)
    try bad.write(to: broken.appendingPathComponent("water.json"))
    let protected = WaterStore(directory: broken)
    protected.log()
    assert(!protected.canSave && protected.error != nil)
    let preserved = try Data(contentsOf: broken.appendingPathComponent("water.json"))
    assert(preserved == bad)
    print("Water scenarios passed: amounts, persistence, undo, day rollover, historical totals, invalid quantities, formatting, corrupt-file protection.")
}
