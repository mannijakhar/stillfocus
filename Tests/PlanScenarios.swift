// Compiled with the application definitions, excluding the app launch block.
MainActor.assumeIsolated {
    assert(ChromeSnapshot.domain(from: "https://docs.python.org/3/?secret=abc#part") == "docs.python.org")
    assert(ChromeSnapshot.domain(from: "file:///private.txt") == nil)
    assert(ChromeSnapshot.domain(from: "chrome://settings") == nil)
    var chromeSampler = ChromeActivitySampler()
    let chromeSession = UUID(), chromeStart = Date(timeIntervalSince1970: 1000)
    let chromeFocus = [FocusSpan(start: chromeStart.addingTimeInterval(0.5), end: chromeStart.addingTimeInterval(20))]
    let chromeSnapshot = ChromeSnapshot(window: "1", tab: "2", domain: "example.com")
    assert(chromeSampler.sample(chromeSnapshot, session: chromeSession, at: chromeStart, focus: chromeFocus).isEmpty)
    let chromeSpan = chromeSampler.sample(chromeSnapshot, session: chromeSession, at: chromeStart.addingTimeInterval(1), focus: chromeFocus)
    assert(chromeSpan.count == 1 && chromeSpan[0].end.timeIntervalSince(chromeSpan[0].start) == 0.5)
    assert(chromeSampler.sample(nil, session: chromeSession, at: chromeStart.addingTimeInterval(2), focus: chromeFocus).isEmpty)
    assert(chromeSampler.sample(chromeSnapshot, session: chromeSession, at: chromeStart.addingTimeInterval(3), focus: chromeFocus).isEmpty)
    assert(chromeSampler.sample(ChromeSnapshot(window: "1", tab: "3", domain: "example.com"), session: chromeSession, at: chromeStart.addingTimeInterval(4), focus: chromeFocus).isEmpty)
    assert(chromeSampler.sample(chromeSnapshot, session: chromeSession, at: chromeStart.addingTimeInterval(10), focus: chromeFocus).isEmpty)
    assert(chromeSampler.sample(chromeSnapshot, session: UUID(), at: chromeStart.addingTimeInterval(11), focus: chromeFocus).isEmpty)
    print("Direct Chrome sampling passed: domain sanitization, focus clipping, unavailable/private resets, tab changes, stale samples and session changes.")

    let root = FileManager.default.temporaryDirectory.appendingPathComponent("StillFocus-plan-test-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let previousStyle = UserDefaults.standard.object(forKey: "timerAppearance")
    defer {
        if let previousStyle { UserDefaults.standard.set(previousStyle, forKey: "timerAppearance") }
        else { UserDefaults.standard.removeObject(forKey: "timerAppearance") }
    }
    // Streaks ignore unfinished/empty sessions and survive until today's end.
    var streakCalendar = Calendar(identifier: .gregorian)
    streakCalendar.timeZone = TimeZone(identifier: "America/New_York")!
    let streakToday = streakCalendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 12))!
    func streakSession(_ daysAgo: Int) -> FocusSession {
        let end = streakCalendar.date(byAdding: .day, value: -daysAgo, to: streakToday)!
        return FocusSession(title: "Test", started: end.addingTimeInterval(-60), spans: [FocusSpan(start: end.addingTimeInterval(-60), end: end)], finished: end)
    }
    let streakHistory = [streakSession(1), streakSession(2), streakSession(2), streakSession(4)]
    let streak = FocusStreak(sessions: streakHistory, now: streakToday, calendar: streakCalendar)
    assert(streak.current == 2 && streak.longest == 2)
    assert(FocusStreak(sessions: streakHistory + [streakSession(0)], now: streakToday, calendar: streakCalendar).current == 3)
    assert(FocusStreak(sessions: [streakSession(2)], now: streakToday, calendar: streakCalendar).current == 0)
    var unfinished = streakSession(0); unfinished.finished = nil
    var empty = streakSession(0); empty.spans = []
    assert(FocusStreak(sessions: [unfinished, empty], now: streakToday, calendar: streakCalendar).current == 0)
    // App activity must stay inside real focus spans and reject transitions/gaps.
    var appSampler = AppActivitySampler()
    let appSessionID = UUID()
    let appStart = Date(timeIntervalSince1970: 1000)
    let appFocus = [FocusSpan(start: appStart.addingTimeInterval(0.5), end: appStart.addingTimeInterval(1.5))]
    func appSample(_ seconds: Double, _ id: String = "test.editor", session: UUID? = nil) -> AppActivitySample {
        AppActivitySample(session: session ?? appSessionID, bundleID: id, name: "Editor", date: appStart.addingTimeInterval(seconds))
    }
    assert(appSampler.sample(appSample(0), spans: appFocus).isEmpty)
    let clipped = appSampler.sample(appSample(1), spans: appFocus)
    assert(clipped.count == 1 && clipped[0].end.timeIntervalSince(clipped[0].start) == 0.5)
    assert(appSampler.sample(appSample(2, "test.notes"), spans: appFocus).isEmpty)
    assert(appSampler.sample(nil, spans: appFocus).isEmpty)
    assert(appSampler.sample(appSample(2), spans: appFocus).isEmpty)
    assert(appSampler.sample(appSample(8), spans: appFocus).isEmpty)
    assert(appSampler.sample(appSample(9, session: UUID()), spans: appFocus).isEmpty)
    var recorded = FocusSession(title: "Activity compatibility", started: appStart)
    recorded.appActivity = clipped
    let recordedData = try! JSONEncoder().encode(recorded)
    assert(try! JSONDecoder().decode(FocusSession.self, from: recordedData).appActivity?.count == 1)
    print("App activity scenarios passed: clipping, transitions, disabled/idle gaps, stale samples, session boundaries and persistence.")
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
    // Streaks ignore unfinished/empty sessions and survive until today's end.
    var streakCalendar = Calendar(identifier: .gregorian)
    streakCalendar.timeZone = TimeZone(identifier: "America/New_York")!
    let streakToday = streakCalendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 12))!
    func streakSession(_ daysAgo: Int) -> FocusSession {
        let end = streakCalendar.date(byAdding: .day, value: -daysAgo, to: streakToday)!
        return FocusSession(title: "Test", started: end.addingTimeInterval(-60), spans: [FocusSpan(start: end.addingTimeInterval(-60), end: end)], finished: end)
    }
    let streakHistory = [streakSession(1), streakSession(2), streakSession(2), streakSession(4)]
    let streak = FocusStreak(sessions: streakHistory, now: streakToday, calendar: streakCalendar)
    assert(streak.current == 2 && streak.longest == 2)
    assert(FocusStreak(sessions: streakHistory + [streakSession(0)], now: streakToday, calendar: streakCalendar).current == 3)
    assert(FocusStreak(sessions: [streakSession(2)], now: streakToday, calendar: streakCalendar).current == 0)
    var unfinished = streakSession(0); unfinished.finished = nil
    var empty = streakSession(0); empty.spans = []
    assert(FocusStreak(sessions: [unfinished, empty], now: streakToday, calendar: streakCalendar).current == 0)
    // App activity must stay inside real focus spans and reject transitions/gaps.
    var appSampler = AppActivitySampler()
    let appSessionID = UUID()
    let appStart = Date(timeIntervalSince1970: 1000)
    let appFocus = [FocusSpan(start: appStart.addingTimeInterval(0.5), end: appStart.addingTimeInterval(1.5))]
    func appSample(_ seconds: Double, _ id: String = "test.editor", session: UUID? = nil) -> AppActivitySample {
        AppActivitySample(session: session ?? appSessionID, bundleID: id, name: "Editor", date: appStart.addingTimeInterval(seconds))
    }
    assert(appSampler.sample(appSample(0), spans: appFocus).isEmpty)
    let clipped = appSampler.sample(appSample(1), spans: appFocus)
    assert(clipped.count == 1 && clipped[0].end.timeIntervalSince(clipped[0].start) == 0.5)
    assert(appSampler.sample(appSample(2, "test.notes"), spans: appFocus).isEmpty)
    assert(appSampler.sample(nil, spans: appFocus).isEmpty)
    assert(appSampler.sample(appSample(2), spans: appFocus).isEmpty)
    assert(appSampler.sample(appSample(8), spans: appFocus).isEmpty)
    assert(appSampler.sample(appSample(9, session: UUID()), spans: appFocus).isEmpty)
    var recorded = FocusSession(title: "Activity compatibility", started: appStart)
    recorded.appActivity = clipped
    let recordedData = try! JSONEncoder().encode(recorded)
    assert(try! JSONDecoder().decode(FocusSession.self, from: recordedData).appActivity?.count == 1)
    print("App activity scenarios passed: clipping, transitions, disabled/idle gaps, stale samples, session boundaries and persistence.")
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

MainActor.assumeIsolated {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("StillFocus-agent-test-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = FocusStore(storageDirectory: root, schedulesTimers: false)
    let bridge = TaskAgentBridge(store: store, directory: root.appendingPathComponent("bridge"), poll: false)
    func request(_ op: String, _ args: [String: Any], expired: Bool = false) -> AgentRequest {
        let object: [String: Any] = ["id": UUID().uuidString, "expires": Date().timeIntervalSince1970 + (expired ? -1 : 20), "operation": op, "arguments": args]
        return try! JSONDecoder().decode(AgentRequest.self, from: JSONSerialization.data(withJSONObject: object))
    }
    let id = UUID().uuidString
    let create: [String: Any] = ["task_id": id, "title": "Agent test", "date": "2026-12-08", "minutes": 25, "links": [["name": "Lesson", "url": "https://example.com"]]]
    let saved = try! bridge.handle(request("create_task", create))
    assert(saved["saved"] as? Bool == true && store.roadmapTasks.count == 1)
    _ = try! bridge.handle(request("create_task", create))
    assert(store.roadmapTasks.count == 1)
    let task = store.roadmapTasks[0]
    let rev = TaskAgentBridge.revision(task)
    let patch: [String: Any] = ["id": id, "revision": rev, "minutes": 40]
    _ = try! bridge.handle(request("update_task", patch))
    assert(store.roadmapTasks[0].minutes == 40)
    _ = try! bridge.handle(request("update_task", patch)) // unchanged retry
    assert((try? bridge.handle(request("update_task", ["id": id, "revision": rev, "title": "Stale"]))) == nil)
    assert((try? bridge.handle(request("create_task", create, expired: true))) == nil)
    assert((try? bridge.handle(request("delete_task", ["id": id]))) == nil)
    let badID = UUID().uuidString
    assert((try? bridge.handle(request("create_task", ["task_id": badID, "title": "Invalid", "date": "2026-02-30", "minutes": 25]))) == nil)
    assert((try? bridge.handle(request("create_task", ["task_id": badID, "title": "Invalid", "date": "2026-12-08", "minutes": 0]))) == nil)
    let read = try! bridge.handle(request("list_tasks", ["date": "2026-12-08"]))
    assert((read["tasks"] as! [[String: Any]]).count == 1)
    let restored = FocusStore(storageDirectory: root, schedulesTimers: false)
    assert(restored.roadmapTasks[0].minutes == 40)
    bridge.enabled = false
    assert((try? bridge.handle(request("list_tasks", [:]))) == nil)
    bridge.enabled = true
    assert(store.startTask(store.roadmapTasks[0]))
    assert((try? bridge.handle(request("update_task", ["id": id, "revision": TaskAgentBridge.revision(store.roadmapTasks[0]), "minutes": 30]))) == nil)
    store.shutdown()
    // Exercise request/response transport without personal data.
    let transportID = UUID()
    let wire: [String: Any] = ["id": transportID.uuidString, "expires": Date().timeIntervalSince1970 + 20, "operation": "status", "arguments": [:]]
    let file = bridge.directory.appendingPathComponent(transportID.uuidString.lowercased() + ".request")
    try! JSONSerialization.data(withJSONObject: wire).write(to: file)
    bridge.processPending()
    let reply = bridge.directory.appendingPathComponent(transportID.uuidString.lowercased() + ".response")
    let object = try! JSONSerialization.jsonObject(with: Data(contentsOf: reply)) as! [String: Any]
    assert(object["ok"] as? Bool == true && !FileManager.default.fileExists(atPath: file.path))
    print("Agent bridge scenarios passed: save, retry deduplication, updates, stale revisions, expiry, invalid dates/durations, disabled access, active task protection, persistence, transport.")
}
