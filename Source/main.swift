import AppKit
import SwiftUI
import Charts
typealias FocusState<Value> = SwiftUI.State<Value>
// MARK: - Saved data

enum ReportPeriod: String, CaseIterable {
    case day = "Day"
    case week = "Week"
}

struct ActivityTotal: Identifiable {
    var name: String
    var seconds: Double

    var id: String { name }
}

struct DayTotal: Identifiable {
    var date: Date
    var seconds: Double

    var id: Date { date }
}

// MARK: - Formatting

func durationText(_ seconds: Double) -> String {
    let total = max(0, Int(seconds))

    if total >= 3600 {
        return "\(total / 3600)h \((total % 3600) / 60)m"
    }

    if total >= 60 {
        return "\(total / 60)m \(total % 60)s"
    }

    return "\(total)s"
}

func countdownText(_ seconds: Double) -> String {
    let total = max(0, Int(ceil(seconds)))

    return String(
        format: "%02d:%02d",
        total / 60,
        total % 60
    )
}

let focusAccent = adaptiveColor(
    light: NSColor(red: 0.40, green: 0.27, blue: 0.70, alpha: 1),
    dark: NSColor(red: 0.765, green: 0.722, blue: 1, alpha: 1))
let focusBackground = adaptiveColor(
    light: NSColor(red: 0.975, green: 0.97, blue: 0.985, alpha: 1),
    dark: NSColor(red: 0.075, green: 0.085, blue: 0.12, alpha: 1))

enum TimerAppearance: String, CaseIterable {
    case circle = "Floating circle"
    case strip = "Top progress strip"
}

// MARK: - Application logic

@MainActor
final class FocusStore: ObservableObject {
    @Published var archive = FocusArchive()

    @Published var chromeTrackingStatus = "Connect Chrome once; no extension required."
    var onConnectChrome: (() -> Void)?
    @Published var appTrackingEnabled = UserDefaults.standard.bool(forKey: "appTrackingEnabled") {
        didSet { UserDefaults.standard.set(appTrackingEnabled, forKey: "appTrackingEnabled") }
    }
    @Published var browserTrackingEnabled = UserDefaults.standard.bool(forKey: "browserTrackingEnabled") {
        didSet { UserDefaults.standard.set(browserTrackingEnabled, forKey: "browserTrackingEnabled") }
    }
    @Published var running = false
    @Published var timerAppearance = TimerAppearance(rawValue: UserDefaults.standard.string(forKey: "timerAppearance") ?? "") ?? .circle {
        didSet {
            UserDefaults.standard.set(timerAppearance.rawValue, forKey: "timerAppearance")
            onDisplayChange?()
        }
    }
    @Published var compactMode = false
    @Published var windowHidden = false
    @Published var showingRoadmap = false
    @Published var showingReports = false { didSet { showingRoadmap = false } }
    @Published var reportPeriod: ReportPeriod = .day
    @Published var reportOffset = 0

    @Published var editingSession: FocusSession?
    @Published var errorMessage: String?

    @Published var statusMessage =
        "Make a little room for focused work."

    var onDisplayChange: (() -> Void)?
    var onHideWindow: (() -> Void)?
    var onShowFloatingWindow: (() -> Void)?
    var onSummaryReady: (() -> Void)?
    var onShowRoadmap: (() -> Void)?
    var canEditRoadmap: Bool { maySave }

    private let clock: () -> Date
    private let historyURL: URL
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    private var lastTick: Date?
    private var lastSave = Date.distantPast
    private var observedDay =
        Calendar.current.startOfDay(for: Date())

    private var maySave = true

    init(storageDirectory: URL? = nil, clock: @escaping () -> Date = Date.init, schedulesTimers: Bool = true) {
        self.clock = clock
        let directory = storageDirectory ?? FileManager.default
            .urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            )[0]
            .appendingPathComponent("StillFocus")

        historyURL = directory
            .appendingPathComponent("history.json")

        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )

            if FileManager.default.fileExists(
                atPath: historyURL.path
            ) {
                let data = try Data(contentsOf: historyURL)

                archive = try JSONDecoder().decode(
                    FocusArchive.self,
                    from: data
                )
            }

            if let plan = archive.plan {
                guard FocusPlan.valid(plan.steps), plan.steps.indices.contains(plan.index), plan.breakElapsed.isFinite, plan.breakElapsed >= 0 else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                if !plan.current.isBreak && !plan.waiting && archive.active == nil {
                    archive.plan?.waiting = true
                }
            }
            archive.minutes = min(
                240,
                max(1, archive.minutes)
            )

            if let activeID = archive.active,
               !archive.sessions.contains(
                    where: { $0.id == activeID }
               ) {
                archive.active = nil
            }

            if archive.active != nil {
                statusMessage =
                    "Your previous session is paused."
            }
        } catch {
            // Never overwrite a history file we could not read.
            maySave = false

            errorMessage = """
            Your saved history could not be opened.

            The existing file has not been changed:
            \(historyURL.path)

            Resolve the file problem before starting a session.
            """
        }

        guard schedulesTimers else { return }
        timer = Timer(
            timeInterval: 1,
            repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }

        RunLoop.main.add(timer!, forMode: .common)

        let sleepObserver = NSWorkspace.shared
            .notificationCenter
            .addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.pause()
                }
            }

        let wakeObserver = NSWorkspace.shared
            .notificationCenter
            .addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.checkDayChange()
                }
            }

        observers = [sleepObserver, wakeObserver]
    }

    // MARK: Current session

    var activeIndex: Int? {
        archive.sessions.firstIndex {
            $0.id == archive.active
        }
    }

    var activeSession: FocusSession? {
        guard let index = activeIndex else {
            return nil
        }

        return archive.sessions[index]
    }

    var hasActiveSession: Bool {
        activeSession != nil || archive.plan != nil
    }

    var canStart: Bool {
        maySave
    }

    var elapsed: Double {
        isPlanBreak ? (archive.plan?.breakElapsed ?? 0) : (activeSession?.seconds ?? 0)
    }

    var target: Double {
        archive.plan?.current.seconds ?? activeSession?.targetSeconds
            ?? Double(archive.minutes * 60)
    }

    var remaining: Double {
        max(0, target - elapsed)
    }

    var progress: Double {
        min(1, max(0, elapsed / max(1, target)))
    }

    var menuTitle: String {
        guard hasActiveSession else {
            return ""
        }

        return running
            ? countdownText(remaining)
            : "\(countdownText(remaining)) Ⅱ"
    }

    func toggleTimer() {
        if planWaiting { compactMode = false; windowHidden = false; onDisplayChange?(); onSummaryReady?(); return }
        if running {
            pause()
        } else {
            startOrResume()
        }
    }

    func startOrResume() {
        guard maySave else { return }

        guard !planWaiting else { return }
        if activeSession == nil && !isPlanBreak {
            let title = archive.label
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let session = FocusSession(
                title: title.isEmpty ? "Focus session" : title,
                started: clock(),
                category: archive.category,
                notes: archive.notes,
                targetSeconds: Double(archive.minutes * 60)
            )

            archive.sessions.append(session)
            archive.active = session.id
            if archive.plan != nil { archive.plan?.sessionIDs.append(session.id) }
        }

        // A recovered session may already be complete.
        if remaining <= 0 {
            if isPlanBreak { advancePlan(); return }
            finish(completed: true)
            return
        }

        running = true
        lastTick = clock()
        compactMode = true

        statusMessage = "One thing at a time."
        save()
        onDisplayChange?()
        // Restore the bubble after resuming a session hidden by Pause.
        if running { onShowFloatingWindow?() }
    }

    func pause() {
        guard running else { return }

        recordTime()

        // recordTime may finish a completed session.
        guard hasActiveSession else { return }

        running = false
        lastTick = nil

        statusMessage = "Paused. Take a breath."
        save()
        onDisplayChange?()
        onHideWindow?()
    }

    func endSession() {
        if archive.plan != nil {
            if running { recordTime() }
            if activeSession != nil {
                archive.plan = nil
                finish(completed: false)
            } else {
                archive.plan = nil; running = false; lastTick = nil; compactMode = false
                statusMessage = "Plan ended. Completed focus time is saved."
                save(); onDisplayChange?()
            }
            return
        }
        if running {
            recordTime()
        }

        guard hasActiveSession else { return }
        finish(completed: false)
    }

    private func tick() {
        if running {
            recordTime()
        }

        checkDayChange()
    }

    func recordTime() {
        if isPlanBreak {
            guard running, let previous = lastTick else { return }
            let now = clock()
            archive.plan?.breakElapsed += min(remaining, max(0, now.timeIntervalSince(previous)))
            lastTick = now
            if remaining <= 0.01 { advancePlan() }
            else if now.timeIntervalSince(lastSave) >= 5 { save() }
            onDisplayChange?()
            return
        }
        guard running,
              let index = activeIndex,
              let previous = lastTick
        else {
            return
        }

        let now = clock()
        let available = remaining

        // Cap the recorded interval at the timer's target.
        let end = min(
            now,
            previous.addingTimeInterval(available)
        )

        if end > previous {
            let count = archive.sessions[index].spans.count

            if count > 0,
               abs(
                    archive.sessions[index]
                        .spans[count - 1]
                        .end
                        .timeIntervalSince(previous)
               ) < 0.001 {

                archive.sessions[index]
                    .spans[count - 1]
                    .end = end
            } else {
                archive.sessions[index].spans.append(
                    FocusSpan(
                        start: previous,
                        end: end
                    )
                )
            }
        }

        lastTick = now

        if remaining <= 0.01 {
            finish(completed: true)
        } else if now.timeIntervalSince(lastSave) >= 5 {
            save()
        }

        onDisplayChange?()
    }

    private func finish(completed: Bool) {
        guard let index = activeIndex else { return }

        archive.sessions[index].finished =
            archive.sessions[index].spans.last?.end
            ?? clock()

        archive.sessions[index].modifiedAt = clock()
        let session = archive.sessions[index]
        let belongsToPlan = archive.plan != nil

        running = false
        lastTick = nil
        archive.active = nil
        compactMode = false

        if session.seconds < 1 {
            archive.sessions.remove(at: index)
        } else if !belongsToPlan && session.roadmapTaskID == nil {
            editingSession = session
        }

        if belongsToPlan && completed {
            advancePlan()
            return
        }

        // Keep the category for the next session,
        // but do not copy completed notes forward.
        archive.notes = ""

        statusMessage = completed
            ? "Session complete. Time for a small break."
            : "Session saved. Every focused minute counts."

        save()
        onDisplayChange?()
        if session.roadmapTaskID != nil { onShowRoadmap?() }

        if completed {
            NSSound(named: "Glass")?.play()
            NSApp?.requestUserAttention(.informationalRequest)
        }
    }

    var isPlanBreak: Bool { archive.plan?.current.isBreak == true }
    var planWaiting: Bool { archive.plan?.waiting == true }
    var displayColor: Color { archive.plan?.current.color.display ?? focusAccent }
    var planTooltip: String {
        guard let plan = archive.plan else { return "\(countdownText(remaining)) remaining" }
        let next = plan.index + 1 < plan.steps.count ? " · Next: \(plan.steps[plan.index + 1].title)" : " · Final step"
        return "\(plan.current.title) · \(plan.waiting ? "Ready — click to start" : countdownText(remaining) + " remaining")" + next
    }

    func beginPlan(_ steps: [PlanStep]) {
        guard maySave, !hasActiveSession, FocusPlan.valid(steps) else { return }
        archive.planDraft = steps
        archive.plan = FocusPlan(steps: steps)
        timerAppearance = .strip
        editingSession = nil
        startPlanStep()
    }

    func confirmNextTask() {
        guard maySave, planWaiting else { return }
        archive.plan?.waiting = false
        startPlanStep()
    }

    private func startPlanStep() {
        guard let step = archive.plan?.current else { return }
        if step.isBreak {
            running = true; lastTick = clock(); compactMode = true
            statusMessage = "Break time. Your next task will wait for you."
            save(); onDisplayChange?()
            if running { onShowFloatingWindow?() }
        } else {
            archive.label = step.title; archive.category = step.label; archive.notes = step.notes
            archive.minutes = step.minutes
            startOrResume()
        }
    }

    private func advancePlan() {
        guard var plan = archive.plan else { return }
        running = false; lastTick = nil
        NSSound(named: "Glass")?.play()
        if plan.advance() {
            archive.plan = plan
            if plan.waiting {
                statusMessage = "Ready for \(plan.current.title)? Start when you’re ready."
                compactMode = false; windowHidden = false; showingReports = false
                save(); onDisplayChange?(); onSummaryReady?()
                NSApp?.requestUserAttention(.informationalRequest)
            } else { startPlanStep() }
        } else {
            let focused = archive.sessions.filter { plan.sessionIDs.contains($0.id) }.reduce(0) { $0 + $1.seconds }
            archive.plan = nil; compactMode = false; windowHidden = false
            statusMessage = "Plan complete · \(durationText(focused)) focused. Breaks and waiting excluded."
            showingReports = true; reportOffset = 0
            save(); onDisplayChange?(); onSummaryReady?()
        }
    }

    // MARK: Saving and editing

    @discardableResult func save() -> Bool {
        guard maySave else { return false }

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]

            let data = try encoder.encode(archive)

            try data.write(
                to: historyURL,
                options: .atomic
            )

            lastSave = clock()
            return true
        } catch {
            // Keep the in-memory session intact.
            running = false
            lastTick = nil

            statusMessage =
                "Saving failed. Your timer has been paused."

            if errorMessage == nil {
                errorMessage = """
                History could not be saved.

                Check available disk space and folder access.
                Your current data remains in memory.

                \(error.localizedDescription)
                """
            }

            onDisplayChange?()
            return false
        }
    }

    func updateSession(
        id: UUID,
        title: String,
        category: String,
        notes: String
    ) {
        guard let index = archive.sessions.firstIndex(
            where: { $0.id == id }
        ) else {
            return
        }

        let cleanTitle = title.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        archive.sessions[index].title =
            cleanTitle.isEmpty ? "Focus session" : cleanTitle

        archive.sessions[index].category =
            category.trimmingCharacters(
                in: .whitespacesAndNewlines
            )

        archive.sessions[index].notes =
            notes.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        archive.sessions[index].modifiedAt = clock()
        save()
    }

    func shutdown() {
        pause()
        save()
    }

    // MARK: Reports

    var selectedInterval: DateInterval {
        let calendar = Calendar.current

        let component: Calendar.Component =
            reportPeriod == .day ? .day : .weekOfYear

        let date = calendar.date(
            byAdding: component,
            value: reportOffset,
            to: clock()
        )!

        return calendar.dateInterval(
            of: component,
            for: date
        )!
    }

    var appTotals: [AppActivityTotal] {
        var totals: [String: AppActivityTotal] = [:]
        let interval = selectedInterval
        for session in archive.sessions {
            for span in session.appActivity ?? [] {
                let seconds = min(span.end, interval.end).timeIntervalSince(max(span.start, interval.start))
                guard seconds > 0 else { continue }
                var total = totals[span.bundleID] ?? AppActivityTotal(id: span.bundleID, name: span.name, seconds: 0)
                total.seconds += seconds
                totals[span.bundleID] = total
            }
        }
        let chrome = browserTotals.reduce(0) { $0 + $1.seconds }
        if chrome > 0 { totals["com.google.Chrome"] = AppActivityTotal(id: "com.google.Chrome", name: "Google Chrome", seconds: chrome) }
        return totals.values.sorted { $0.seconds == $1.seconds ? $0.name < $1.name : $0.seconds > $1.seconds }
    }

    var browserTotals: [ActivityTotal] {
        var totals: [String: Double] = [:]
        let interval = selectedInterval
        for session in archive.sessions {
            for span in session.browserActivity ?? [] {
                let seconds = min(span.end, interval.end).timeIntervalSince(max(span.start, interval.start))
                if seconds > 0 { totals[span.domain, default: 0] += seconds }
            }
        }
        return totals.map { ActivityTotal(name: $0.key, seconds: $0.value) }.sorted { $0.seconds > $1.seconds }
    }

    var focusStreak: FocusStreak {
        FocusStreak(sessions: archive.sessions, now: clock())
    }

    var todayInterval: DateInterval {
        Calendar.current.dateInterval(
            of: .day,
            for: clock()
        )!
    }

    var periodTitle: String {
        let interval = selectedInterval

        if reportPeriod == .day {
            return interval.start.formatted(
                .dateTime
                    .weekday(.abbreviated)
                    .month(.abbreviated)
                    .day()
                    .year()
            )
        }

        let lastDay = Calendar.current.date(
            byAdding: .day,
            value: -1,
            to: interval.end
        )!

        return """
        \(interval.start.formatted(.dateTime.month(.abbreviated).day())) – \
        \(lastDay.formatted(.dateTime.month(.abbreviated).day().year()))
        """
    }

    func focusedSeconds(
        _ session: FocusSession,
        within interval: DateInterval
    ) -> Double {
        session.spans.reduce(0) { result, span in
            let start = max(span.start, interval.start)
            let end = min(span.end, interval.end)

            return result + max(
                0,
                end.timeIntervalSince(start)
            )
        }
    }

    func total(within interval: DateInterval) -> Double {
        archive.sessions.reduce(0) {
            $0 + focusedSeconds($1, within: interval)
        }
    }

    var reportSessions: [FocusSession] {
        archive.sessions
            .filter {
                focusedSeconds(
                    $0,
                    within: selectedInterval
                ) > 0
            }
            .sorted { $0.started > $1.started }
    }

    var activityTotals: [ActivityTotal] {
        var groups: [String: ActivityTotal] = [:]

        for session in reportSessions {
            let key = session.activity.lowercased()

            let seconds = focusedSeconds(
                session,
                within: selectedInterval
            )

            if var existing = groups[key] {
                existing.seconds += seconds
                groups[key] = existing
            } else {
                groups[key] = ActivityTotal(
                    name: session.activity,
                    seconds: seconds
                )
            }
        }

        return groups.values.sorted {
            if $0.seconds == $1.seconds {
                return $0.name < $1.name
            }

            return $0.seconds > $1.seconds
        }
    }

    var dailyTotals: [DayTotal] {
        let calendar = Calendar.current
        let interval = calendar.dateInterval(of: .weekOfYear, for: selectedInterval.start) ?? selectedInterval

        return (0..<7).compactMap { offset in
            guard let date = calendar.date(
                byAdding: .day,
                value: offset,
                to: interval.start
            ),
            let day = calendar.dateInterval(
                of: .day,
                for: date
            ) else {
                return nil
            }

            return DayTotal(
                date: date,
                seconds: total(within: day)
            )
        }
    }

    func showCurrentReport() {
        reportOffset = 0
        showingReports = true
    }

    private func checkDayChange() {
        let calendar = Calendar.current
        let currentDay = calendar.startOfDay(for: clock())

        guard currentDay != observedDay else {
            return
        }

        let weekChanged =
            calendar.dateInterval(
                of: .weekOfYear,
                for: observedDay
            )?.start
            != calendar.dateInterval(
                of: .weekOfYear,
                for: currentDay
            )?.start

        observedDay = currentDay
        reportPeriod = weekChanged ? .week : .day
        reportOffset = -1
        showingReports = true

        statusMessage = weekChanged
            ? "Your previous week's focus summary is ready."
            : "Your previous day's focus summary is ready."

        onSummaryReady?()
    }

    // MARK: CSV export

    private func csvCell(_ value: String) -> String {
        var safe = value

        // Prevent descriptions being treated as spreadsheet formulas.
        if let first = safe.first,
           ["=", "+", "-", "@", "\t", "\r"].contains(String(first)) {
            safe = "'" + safe
        }

        return "\"" +
            safe.replacingOccurrences(of: "\"", with: "\"\"") +
            "\""
    }

    func exportHistory() {
        if running {
            recordTime()
        }

        let panel = NSSavePanel()
        panel.title = "Export focus history"
        panel.nameFieldStringValue = "Still-Focus-History.csv"

        guard panel.runModal() == .OK,
              let destination = panel.url
        else {
            return
        }

        let formatter = ISO8601DateFormatter()

        var lines = [
            "Session,Activity,Notes,Start,End,Focused seconds"
        ]

        for session in archive.sessions {
            for span in session.spans {
                lines.append([
                    csvCell(session.title),
                    csvCell(session.activity),
                    csvCell(session.notes ?? ""),
                    csvCell(formatter.string(from: span.start)),
                    csvCell(formatter.string(from: span.end)),
                    String(Int(span.seconds))
                ].joined(separator: ","))
            }
        }

        do {
            try lines.joined(separator: "\n").write(
                to: destination,
                atomically: true,
                encoding: .utf8
            )

            statusMessage = "History exported."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension PlanColor {
    var display: Color {
        switch self {
        case .lavender: return focusAccent
        case .blue: return Color(red: 0.43, green: 0.67, blue: 1)
        case .mint: return Color(red: 0.40, green: 0.82, blue: 0.67)
        case .peach: return Color(red: 1, green: 0.69, blue: 0.43)
        case .pink: return Color(red: 0.92, green: 0.53, blue: 0.74)
        case .grey: return Color(red: 0.65, green: 0.67, blue: 0.73)
        }
    }
}

struct PlanChainView: View {
    var plan: FocusPlan
    var progress: Double
    var body: some View {
        GeometryReader { geometry in
            // Keep the original scale: finishing a step must not stretch the rest.
            let available = max(0, geometry.size.width - CGFloat(plan.steps.count - 1) * 3)
            HStack(spacing: 3) {
                // The current step is rightmost and drains from its right edge.
                ForEach(plan.remainingSegments(progress: progress), id: \.step.id) { segment in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(segment.step.color.display)
                        .frame(width: available * segment.seconds / max(1, plan.totalSeconds))
                        .help("\(segment.step.title) · \(segment.step.minutes) min\(segment.step.isBreak ? " break" : " focus")")
                        .accessibilityLabel("\(segment.step.title), \(segment.isCurrent ? "current" : "upcoming"), \(Int(ceil(segment.seconds / 60))) minutes remaining")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

struct PlanEditorView: View {
    @ObservedObject var store: FocusStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var steps: [PlanStep] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Plan your focus").font(.custom("Georgia", size: 28))
                Spacer()
                Button("Cancel") { dismiss() }
            }
            Text("Breaks start automatically. Each next task waits for your confirmation.")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 12) {
                    ForEach($steps) { $step in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Circle().fill(step.color.display).frame(width: 10, height: 10)
                                Text(step.isBreak ? "BREAK" : "TASK").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Button { move(step.id, by: -1) } label: { Image(systemName: "arrow.up") }.help("Move earlier")
                                    .disabled(steps.first?.id == step.id)
                                Button { move(step.id, by: 1) } label: { Image(systemName: "arrow.down") }.help("Move later")
                                    .disabled(steps.last?.id == step.id)
                                Button { steps.removeAll { $0.id == step.id } } label: { Image(systemName: "trash") }.help("Remove step")
                            }
                            HStack {
                                TextField("Activity", text: $step.title).textFieldStyle(.roundedBorder)
                                TextField("Minutes", value: $step.minutes, format: .number).frame(width: 50).textFieldStyle(.roundedBorder)
                                Text("min").foregroundStyle(.secondary)
                                Picker("Colour", selection: $step.color) {
                                    ForEach(PlanColor.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                                }.labelsHidden().frame(width: 105)
                            }
                            if !step.isBreak {
                                HStack {
                                    TextField("Label (Study, Work…)", text: $step.label)
                                    TextField("Optional note", text: $step.notes)
                                }.textFieldStyle(.roundedBorder)
                            }
                        }.padding(14).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            HStack {
                Button("＋ Add task") {
                    let colors: [PlanColor] = [.lavender, .blue, .mint, .peach, .pink]
                    steps.append(PlanStep(title: "Task \(steps.filter { !$0.isBreak }.count + 1)", color: colors[steps.filter { !$0.isBreak }.count % colors.count]))
                }
                Button("＋ Add break") { steps.append(PlanStep(title: "Break", minutes: 5, isBreak: true, color: .grey)) }
            }.disabled(steps.count >= 24)
            if FocusPlan.valid(steps) {
                PlanChainView(plan: FocusPlan(steps: steps), progress: 0).frame(height: 8)
            }
            Text("\(steps.filter { !$0.isBreak }.reduce(0) { $0 + $1.minutes }) min focus · \(steps.filter { $0.isBreak }.reduce(0) { $0 + $1.minutes }) min breaks")
                .foregroundStyle(.secondary)
            Text("1–240 minutes per step · up to 24 steps").font(.caption).foregroundStyle(.secondary)
            Button("Begin plan") { store.beginPlan(steps); dismiss() }
                .buttonStyle(.borderedProminent).tint(focusAccent)
                .disabled(!FocusPlan.valid(steps) || store.hasActiveSession)
        }
        .padding(24).frame(width: 590, height: 620).background(focusBackground)
        .modifier(FocusThemeModifier())
        .onAppear {
            steps = store.archive.planDraft ?? [PlanStep(title: "Reading", label: "Study"), PlanStep(title: "Break", minutes: 5, isBreak: true, color: .grey), PlanStep(title: "Coding", color: .blue, label: "Work")]
        }
    }
    private func move(_ id: UUID, by offset: Int) {
        guard let index = steps.firstIndex(where: { $0.id == id }), steps.indices.contains(index + offset) else { return }
        steps.swapAt(index, index + offset)
    }
}

// MARK: - Main interface

struct FocusView: View {
    @FocusState private var showingNotion = false
    @FocusState private var showingPlan = false
    @FocusState private var endingPlan = false
    @ObservedObject var store: FocusStore

    private var categoryBinding: Binding<String> {
        Binding(
            get: { store.archive.category ?? "" },
            set: { store.archive.category = $0 }
        )
    }

    private var notesBinding: Binding<String> {
        Binding(
            get: { store.archive.notes ?? "" },
            set: { store.archive.notes = $0 }
        )
    }

    @FocusState private var showNote = false
    @FocusState private var showCustom = false

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 30).padding(.vertical, 22)
            if store.showingRoadmap {
                RoadmapDashboard(store: store, start: { task in
                    if store.startTask(task) { store.showingRoadmap = false }
                })
            } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !store.showingReports {
                        ViewThatFits(in: .horizontal) {
                            HStack { planButton; Spacer(minLength: 24); displayPicker }
                            VStack(alignment: .leading, spacing: 12) { planButton; displayPicker }
                        }
                    }
                    if store.showingReports {
                        reportView
                    } else {
                        timerView
                    }
                    Text(store.statusMessage == "Make a little room for focused work." ? "Small moments. Meaningful progress." : store.statusMessage)
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 30).padding(.bottom, 22)
                .frame(maxWidth: store.showingReports ? 1100 : 1000)
                .frame(maxWidth: .infinity)
            }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)

        .background(LinearGradient(colors: [focusTopBackground, focusBackground, focusBackground], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(Color.primary)
        .tint(focusAccent).modifier(FocusThemeModifier())
        .sheet(isPresented: $showingNotion) { NotionExportView(store: store) }
        .sheet(isPresented: $showingPlan) { PlanEditorView(store: store) }
        .confirmationDialog("End this plan? Completed focus time will be saved; remaining steps will be cancelled.", isPresented: $endingPlan) {
            Button("End plan", role: .destructive) { store.endSession() }
            Button("Keep going", role: .cancel) {}
        }
    }

    private var planButton: some View {
        Button("Plan tasks & breaks") { showingPlan = true }
            .buttonStyle(.plain).foregroundStyle(focusAccent)
            .disabled(store.hasActiveSession)
            .help(store.hasActiveSession ? "Finish the current session before planning another." : "Arrange tasks and automatic breaks")
    }

    private var displayPicker: some View {
        Picker("Timer display", selection: $store.timerAppearance) {
            ForEach(TimerAppearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.menu).fixedSize()
    }

    private func navigationButton(_ title: String, icon: String, reports: Bool) -> some View {
        Button { store.showingReports = reports } label: {
            Label(title, systemImage: icon).font(.system(size: 14))
                .padding(.horizontal, 10).padding(.vertical, 12)
                .foregroundStyle(!store.showingRoadmap && store.showingReports == reports ? focusAccent : Color.secondary)
                .background(!store.showingRoadmap && store.showingReports == reports ? focusAccent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
        .accessibilityAddTraits(!store.showingRoadmap && store.showingReports == reports ? .isSelected : [])
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack { brand; Spacer(); navigation }
            VStack(alignment: .leading, spacing: 12) { brand; navigation }
        }
    }

    private var navigation: some View {
        HStack(spacing: 8) {
            navigationButton("Focus", icon: "clock", reports: false)
            Button { store.onShowRoadmap?() } label: {
                Label("Roadmap", systemImage: "map").padding(.horizontal, 10).padding(.vertical, 12)
                    .foregroundStyle(store.showingRoadmap ? focusAccent : Color.secondary)
                    .background(store.showingRoadmap ? focusAccent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain).accessibilityAddTraits(store.showingRoadmap ? .isSelected : [])
            navigationButton("Your rhythm", icon: "chart.bar", reports: true)
            FocusThemePicker()
        }.fixedSize(horizontal: true, vertical: false)
    }

    private var brand: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: "sparkle").font(.system(size: 26)).foregroundStyle(focusAccent)
            Text("A little room for focused work")
                .font(.custom("Georgia", size: 25))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if store.hasActiveSession {
                Button { store.compactMode = true; store.onDisplayChange?() } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .frame(width: 36, height: 36)
                }.buttonStyle(.plain).foregroundStyle(focusAccent).help("Show selected timer display")
            }
        }
    }

    private func inputField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text).textFieldStyle(.plain).font(.system(size: 14))
            .padding(13)
            .background(focusInputBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.12), lineWidth: 1))
            .accessibilityLabel(placeholder)
    }

    private var timerView: some View {
        VStack(spacing: 18) {
            if let taskID = store.activeSession?.roadmapTaskID, let task = store.roadmapTasks.first(where: { $0.id == taskID }), !task.resources.isEmpty {
                Menu("Task resources") { ForEach(task.resources) { resource in Button(resource.name) { store.openResource(resource) } } }
            }
            if let plan = store.archive.plan {
                VStack(alignment: .leading, spacing: 10) {
                    Text(plan.waiting ? "Ready for \(plan.current.title)?" : plan.current.title)
                        .font(.headline).foregroundStyle(store.displayColor)
                    Text("Step \(plan.index + 1) of \(plan.steps.count) · \(plan.current.isBreak ? "Break — not counted as focus" : "Focus task")")
                        .font(.caption).foregroundStyle(.secondary)
                    PlanChainView(plan: plan, progress: store.progress).frame(height: 10)
                    if plan.waiting { Text("Your next task starts only when you confirm. Waiting time is not counted.").font(.caption).foregroundStyle(.secondary) }
                    if plan.index + 1 < plan.steps.count {
                        Text("Next: \(plan.steps[plan.index + 1].title) · \(plan.steps[plan.index + 1].minutes) min").font(.caption).foregroundStyle(.secondary)
                    }
                    if let session = store.activeSession {
                        Button("Edit task details") { store.editingSession = session }.buttonStyle(.plain).foregroundStyle(focusAccent)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else if let session = store.activeSession {
                VStack(spacing: 8) {
                    Text(session.activity.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(1.5).foregroundStyle(focusAccent)
                    Text(session.title).font(.headline).lineLimit(2)
                    Button("Edit session details") { store.editingSession = session }
                        .buttonStyle(.plain).foregroundStyle(focusAccent)
                }.frame(maxWidth: .infinity).padding(.vertical, 16)
            } else {
                inputField("What are you working on?", text: $store.archive.label)
            }
            timerHero
            if !store.hasActiveSession { durationControls }
            Button { if store.planWaiting { store.confirmNextTask() } else { store.toggleTimer() } } label: {
                Label(store.planWaiting ? "Start next task" : store.running ? "Pause focus" : store.hasActiveSession ? "Resume focus" : "Begin focus", systemImage: store.running ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity)
                    .padding(.vertical, 16).foregroundStyle(focusButtonText)
                    .background(store.displayColor, in: RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.plain).disabled(!store.canStart)
            if store.hasActiveSession {
                Button(store.archive.plan == nil ? "Finish & save session" : "End plan") { if store.archive.plan != nil { endingPlan = true } else { store.endSession() } }
                    .buttonStyle(.plain).foregroundStyle(focusAccent)
            }
            if !store.hasActiveSession {
                DisclosureGroup("Session details", isExpanded: $showNote) {
                    VStack(spacing: 10) {
                        inputField("Label — Study, work, create…", text: categoryBinding)
                        inputField("Notes — something to remember…", text: notesBinding)
                    }.padding(.top, 12)
                }.font(.system(size: 13)).tint(focusAccent)
            }
            HStack(spacing: 14) {
                summaryCard("Focused today", value: durationText(store.total(within: store.todayInterval)), icon: "sun.max")
                summaryCard("Current streak", value: "\(store.focusStreak.current) days", icon: "flame")
            }
            Text("Longest streak: \(store.focusStreak.longest) days · Complete a focus session to count a day")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(24)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.primary.opacity(0.09)))
    }

    private func summaryCard(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.system(size: 12)).foregroundStyle(.secondary)
            Text(value).font(.custom("Georgia", size: 25)).foregroundStyle(focusAccent)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
    }

    private var timerHero: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 40) {
                timerDigits.frame(minWidth: 270, maxWidth: .infinity)
                FocusWindowIllustration().frame(width: 180, height: 216).accessibilityHidden(true)
            }
            timerDigits
        }.padding(.vertical, 14)
    }

    private var timerDigits: some View {
        VStack(spacing: 16) {
            Text(countdownText(store.remaining))
                .font(.system(size: 88, weight: .light, design: .rounded))
                .monospacedDigit().contentTransition(.numericText())
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(store.planWaiting ? "READY FOR YOUR NEXT TASK" : store.isPlanBreak ? "BREAK TIME" : store.running ? "IN YOUR FOCUS" : store.hasActiveSession ? "HOLDING YOUR PLACE" : "READY WHEN YOU ARE")
                .font(.system(size: 10, weight: .semibold)).tracking(1.6).foregroundStyle(.secondary)
            GeometryReader { geometry in
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(store.displayColor)
                    .frame(width: geometry.size.width * max(0, 1 - store.progress))
            }.frame(height: 4).accessibilityLabel("Time remaining")
        }
    }

    private var durationControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach([15, 25, 50], id: \.self) { minutes in
                    Button("\(minutes) min") { store.archive.minutes = minutes; showCustom = false }
                        .buttonStyle(.plain).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(store.archive.minutes == minutes ? focusAccent.opacity(0.22) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                }
                Button("Custom") { showCustom.toggle() }.buttonStyle(.plain)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            }.font(.system(size: 13))
            if showCustom || ![15, 25, 50].contains(store.archive.minutes) {
                HStack {
                    Text("Minutes (1–240)")
                    TextField("Minutes", value: $store.archive.minutes, format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 70)
                }.font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }.onChange(of: store.archive.minutes) { store.archive.minutes = min(240, max(1, store.archive.minutes)) }
    }

    // MARK: Report interface

    private var reportView: some View {
        RhythmDashboard(store: store, onNotion: { showingNotion = true })
    }

    private var weeklyChart: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your week")
                .font(.headline)

            Chart(store.dailyTotals) { day in
                BarMark(
                    x: .value(
                        "Day",
                        day.date,
                        unit: .day
                    ),
                    y: .value(
                        "Minutes",
                        day.seconds / 60
                    )
                )
                .foregroundStyle(focusAccent)
                .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) {
                    AxisValueLabel(
                        format: .dateTime.weekday(.abbreviated)
                    )
                }
            }
            .chartYAxisLabel("Minutes")
            .frame(height: 130)
        }
        .padding(14)
        .background(
            Color.primary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 14)
        )
    }

    private var activityChart: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Where your time went")
                .font(.headline)

            Chart(store.activityTotals) { activity in
                BarMark(
                    x: .value(
                        "Minutes",
                        activity.seconds / 60
                    ),
                    y: .value(
                        "Activity",
                        activity.name
                    )
                )
                .foregroundStyle(focusAccent)
                .cornerRadius(4)
            }
            .chartYScale(
                domain: store.activityTotals.map(\.name)
            )
            .chartXAxisLabel("Focused minutes")
            .frame(
                height: CGFloat(
                    max(95, store.activityTotals.count * 34)
                )
            )

            let total = store.total(
                within: store.selectedInterval
            )

            ForEach(store.activityTotals) { activity in
                HStack {
                    Text(activity.name)

                    Spacer()

                    Text(
                        "\(durationText(activity.seconds)) · " +
                        "\(Int((activity.seconds / max(1, total)) * 100))%"
                    )
                    .foregroundStyle(focusAccent)
                }
                .font(.caption)
            }
        }
        .padding(14)
        .background(
            Color.primary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 14)
        )
    }

    private func sessionCard(
        _ session: FocusSession
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top) {
                Text(session.title)
                    .font(.callout.weight(.medium))

                Spacer()

                Text(
                    durationText(
                        store.focusedSeconds(
                            session,
                            within: store.selectedInterval
                        )
                    )
                )
                .font(.caption)
                .foregroundStyle(focusAccent)
            }

            Text(session.activity)
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    focusAccent.opacity(0.14),
                    in: Capsule()
                )

            ForEach(
                Array(session.spans.enumerated()),
                id: \.offset
            ) { item in
                let span = item.element
                let interval = store.selectedInterval

                if span.end > interval.start &&
                    span.start < interval.end {

                    let start = max(span.start, interval.start)
                    let end = min(span.end, interval.end)

                    Text(
                        "\(start.formatted(.dateTime.month(.abbreviated).day().hour().minute()))" +
                        " – " +
                        "\(end.formatted(.dateTime.hour().minute()))"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }

            if let notes = session.notes,
               !notes.isEmpty {
                Text(notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            HStack {
                if session.id == store.archive.active {
                    Text(
                        store.running
                            ? "In progress"
                            : "Paused"
                    )
                    .font(.caption2)
                    .foregroundStyle(focusAccent)
                }

                Spacer()

                Button("Edit details") {
                    store.editingSession = session
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(focusAccent)
            }
        }
        .padding(14)
        .background(
            Color.primary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 14)
        )
    }
}

// MARK: - Session detail editor

struct SessionEditor: View {
    @ObservedObject var store: FocusStore
    let session: FocusSession

    @Environment(\.dismiss) private var dismiss

    @FocusState private var title: String
    @FocusState private var category: String
    @FocusState private var notes: String

    init(
        store: FocusStore,
        session: FocusSession
    ) {
        self.store = store
        self.session = session

    _title = FocusState(initialValue: session.title)
    _category = FocusState(initialValue: session.category ?? "")
    _notes = FocusState(initialValue: session.notes ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("What did you work on?")
                .font(.title2.weight(.semibold))

            Text(
                "Give this session a label and capture what you accomplished."
            )
            .font(.callout)
            .foregroundStyle(.secondary)

            TextField("Session title", text: $title)
                .textFieldStyle(.roundedBorder)

            TextField(
                "Activity label, e.g. Study",
                text: $category
            )
            .textFieldStyle(.roundedBorder)

            HStack(spacing: 8) {
                ForEach(
                    ["Work", "Study", "Reading", "Personal"],
                    id: \.self
                ) { suggestion in
                    Button(suggestion) {
                        category = suggestion
                    }
                    .buttonStyle(.bordered)
                }
            }

            Text("What I did")
                .font(.headline)

            TextEditor(text: $notes)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(height: 145)
                .background(
                    Color.primary.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 10)
                )

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Save details") {
                    store.updateSession(
                        id: session.id,
                        title: title,
                        category: category,
                        notes: notes
                    )

                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 450)
        .tint(focusAccent)
        .modifier(FocusThemeModifier())
    }
}

// MARK: - Compact floating timer

struct FocusWindowView: View {
    @ObservedObject var store: FocusStore

    var body: some View {
        FocusView(store: store)
        .sheet(item: Binding(
            get: { store.windowHidden ? nil : store.editingSession },
            set: { store.editingSession = $0 }
        )) { session in
            SessionEditor(
                store: store,
                session: session
            )
        }
        .alert(
            "Still Focus",
            isPresented: Binding(
                get: { store.errorMessage != nil },
                set: {
                    if !$0 {
                        store.errorMessage = nil
                    }
                }
            )
        ) {
            Button("OK") {
                store.errorMessage = nil
            }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }
}

struct CompactFocusView: View {
    @ObservedObject var store: FocusStore
    @FocusState private var hovering = false

    private func expand() {
        store.compactMode = false
        store.onDisplayChange?()
    }

    private func control(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(focusAccent)
                .frame(width: 26, height: 26)
                .background(focusBackground, in: Circle())
                .overlay(Circle().stroke(Color.primary.opacity(0.18), lineWidth: 1))
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [Color(red: 0.14, green: 0.15, blue: 0.20), focusBackground], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().stroke(Color.primary.opacity(0.12), lineWidth: 1))
                .frame(width: 116, height: 116)
            Circle().stroke(Color.primary.opacity(0.15), lineWidth: 3)
                .frame(width: 101, height: 101)
            Circle().trim(from: 0, to: max(0.003, 1 - store.progress))
                .stroke(store.displayColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 101, height: 101)
            VStack(spacing: 7) {
                Text(countdownText(store.remaining))
                    .font(.system(size: 25, weight: .light))
                    .monospacedDigit().foregroundStyle(Color.primary)
                Text(store.planWaiting ? "READY" : store.isPlanBreak ? "BREAK" : store.running ? "FOCUS" : "PAUSED")
                    .font(.system(size: 8, weight: .medium)).tracking(2)
                    .foregroundStyle(Color.primary.opacity(0.55))
            }
        }
        .frame(width: 128, height: 128)
        .modifier(FocusThemeModifier())
        .overlay {
            TimerMouseSurface(
                running: store.running,
                open: expand,
                toggle: { store.toggleTimer() },
                hide: { hovering = false; store.onHideWindow?() },
                finish: { store.endSession() },
                hover: { hovering = $0 }
            )
        }
        .overlay(alignment: .top) {
            HStack {
                control(store.running ? "pause.fill" : "play.fill", label: store.running ? "Pause focus" : "Resume focus") { store.toggleTimer() }
                Spacer()
                control("minus", label: "Minimise timer — focus continues in the menu bar") {
                    hovering = false
                    store.onHideWindow?()
                }
            }
            .opacity(hovering ? 1 : 0)
            .allowsHitTesting(hovering)
            .accessibilityHidden(!hovering)
        }
        .onDisappear { hovering = false }
        .accessibilityLabel("Focus timer")
        .accessibilityValue("\(countdownText(store.remaining)) remaining")
        .accessibilityAction(named: Text("Minimise timer")) { store.onHideWindow?() }
        .accessibilityAction(named: Text("Open details")) { expand() }
    }
}

// A narrow native window below the menu bar leaves the workspace unobstructed.
struct ProgressStripView: View {
    @ObservedObject var store: FocusStore
    var body: some View {
        GeometryReader { geometry in
            if let plan = store.archive.plan {
                PlanChainView(plan: plan, progress: store.progress)
            } else {
            ZStack(alignment: .leading) {
                Rectangle().fill(focusBackground.opacity(0.85))
                Rectangle().fill(focusAccent.opacity(store.running ? 1 : 0.5))
                    .frame(width: geometry.size.width * max(0, 1 - store.progress))
            }
            }
        }
        .overlay {
            TimerMouseSurface(
                running: store.running,
                open: { store.compactMode = false; store.onDisplayChange?() },
                toggle: { store.toggleTimer() },
                hide: { store.onHideWindow?() },
                finish: { store.endSession() },
                hover: { _ in },
                draggable: false,
                tooltip: store.planTooltip + " · Click for details · Right-click for controls"
            )
        }
        .accessibilityLabel("Top progress strip")
        .accessibilityValue("\(countdownText(store.remaining)) remaining")
        .accessibilityAction(named: Text("Hide timer")) { store.onHideWindow?() }
    }
}

// Native mouse handling makes the entire bubble draggable rather than
// relying on SwiftUI's background hit testing. A click still opens details.
struct TimerMouseSurface: NSViewRepresentable {
    var running: Bool
    var open: () -> Void
    var toggle: () -> Void
    var hide: () -> Void
    var finish: () -> Void
    var hover: (Bool) -> Void
    var draggable = true
    var tooltip: String? = nil

    func makeNSView(context: Context) -> TimerMouseView {
        TimerMouseView()
    }

    func updateNSView(_ view: TimerMouseView, context: Context) {
        view.openAction = open
        view.toggleAction = toggle
        view.hideAction = hide
        view.finishAction = finish
        view.running = running
        view.hoverAction = hover
        view.draggable = draggable
        view.toolTip = tooltip ?? "Drag to move · Click for details · Right-click for controls"
    }
}

final class TimerMouseView: NSView {
    var openAction: (() -> Void)?
    var toggleAction: (() -> Void)?
    var hideAction: (() -> Void)?
    var finishAction: (() -> Void)?
    var running = false
    var hoverAction: ((Bool) -> Void)?
    private var hoverTrackingArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = hoverTrackingArea { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
    }
    override func mouseEntered(with event: NSEvent) { hoverAction?(true) }
    override func mouseExited(with event: NSEvent) { hoverAction?(false) }
    var draggable = true
    private var dragged = false
    private var mouseDownPoint = NSPoint.zero

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        dragged = false
        mouseDownPoint = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        guard draggable else { dragged = true; return }
        let point = NSEvent.mouseLocation
        guard dragged || hypot(point.x - mouseDownPoint.x, point.y - mouseDownPoint.y) > 3 else { return }
        dragged = true
        window?.performDrag(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if !dragged { openAction?() }
        dragged = false
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        let actions: [(String, Selector)] = [
            (running ? "Pause focus" : "Resume focus", #selector(toggleFocus)),
            ("Open details", #selector(openDetails)),
            ("Hide timer (keep focusing)", #selector(hideTimer)),
            ("End and save session", #selector(finishSession))
        ]
        for (title, action) in actions {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func toggleFocus() { toggleAction?() }
    @objc private func openDetails() { openAction?() }
    @objc private func hideTimer() { hideAction?() }
    @objc private func finishSession() { finishAction?() }
}

final class FocusFloatingWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - Native Mac window and menu bar

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store = FocusStore()

    private var appActivityBridge: AppActivityBridge?
    private var browserBridge: BrowserActivityBridge?
    private var taskBridge: TaskAgentBridge?
    private var waterController: WaterController?
    private var window: NSWindow!
    private var bubbleWindow: NSWindow!
    private var stripWindow: NSWindow!
    private var appliedAppearance: TimerAppearance?
    private var appearanceItems: [NSMenuItem] = []
    private var timerScreen: NSScreen?
    private var statusItem: NSStatusItem!
    private var appliedCompactMode = false

    func applicationDidFinishLaunching(
        _ notification: Notification
    ) {
        installApplicationMenu()
        window = NSWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: 1000,
                height: 760
            ),
            styleMask: [
                .titled,
                .closable,
                .miniaturizable,
                .resizable
            ],
            backing: .buffered,
            defer: false
        )

        window.delegate = self
        window.title = "Still Focus"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true

        window.level = .normal
        // Remain on the assigned desktop and out of other apps' full-screen spaces.
        window.collectionBehavior = [.fullScreenPrimary]

        window.contentView = NSHostingView(
            rootView: FocusWindowView(store: store)
        )

        window.isOpaque = true
        window.backgroundColor = NSColor.windowBackgroundColor
        window.hasShadow = true
        updateMinimumWindowSize()
        window.center()
        window.setFrameAutosaveName("StillFocusMainWindow")

        // A separate borderless window owns the bubble. The main window's
        // title bar, standard buttons, style mask and geometry never change.
        bubbleWindow = FocusFloatingWindow(
            contentRect: NSRect(x: window.frame.minX, y: window.frame.maxY - 128, width: 128, height: 128),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        bubbleWindow.isReleasedWhenClosed = false
        bubbleWindow.level = .floating
        bubbleWindow.collectionBehavior = []
        bubbleWindow.isOpaque = false
        bubbleWindow.backgroundColor = .clear
        bubbleWindow.hasShadow = true
        bubbleWindow.contentView = NSHostingView(rootView: CompactFocusView(store: store))

        stripWindow = FocusFloatingWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        stripWindow.isReleasedWhenClosed = false
        stripWindow.level = .floating
        stripWindow.collectionBehavior = []
        stripWindow.isOpaque = false
        stripWindow.backgroundColor = .clear
        stripWindow.hasShadow = false
        stripWindow.contentView = NSHostingView(rootView: ProgressStripView(store: store))
        NotificationCenter.default.addObserver(self, selector: #selector(screenLayoutChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)

        statusItem = NSStatusBar.system.statusItem(
            withLength: NSStatusItem.variableLength
        )

        statusItem.button?.image = NSImage(
            systemSymbolName: "timer",
            accessibilityDescription: "Still Focus"
        )

        statusItem.button?.imagePosition = .imageLeading

        let menu = NSMenu()

        menu.addItem(
            withTitle: "Show Still Focus",
            action: #selector(showWindow),
            keyEquivalent: ""
        )

        menu.addItem(withTitle: "Open Roadmap", action: #selector(showRoadmap), keyEquivalent: "")

        menu.addItem(
            withTitle: "Show timer display",
            action: #selector(showFloatingTimer),
            keyEquivalent: ""
        )
        menu.addItem(
            withTitle: "Hide timer (keep focusing)",
            action: #selector(hideWindow),
            keyEquivalent: ""
        )

        menu.addItem(
            withTitle: "Start / Pause",
            action: #selector(toggleTimer),
            keyEquivalent: ""
        )

        menu.addItem(
            withTitle: "View summary",
            action: #selector(showSummary),
            keyEquivalent: ""
        )

        let appearanceMenu = NSMenu()
        for appearance in TimerAppearance.allCases {
            let item = NSMenuItem(title: appearance.rawValue, action: #selector(selectAppearance(_:)), keyEquivalent: "")
            item.representedObject = appearance.rawValue
            item.target = self
            appearanceMenu.addItem(item)
            appearanceItems.append(item)
        }
        let appearanceItem = NSMenuItem(title: "Timer display", action: nil, keyEquivalent: "")
        appearanceItem.submenu = appearanceMenu
        menu.addItem(appearanceItem)
        menu.addItem(.separator())

        menu.addItem(
            withTitle: "Quit Still Focus",
            action: #selector(quit),
            keyEquivalent: "q"
        )

        for item in menu.items {
            item.target = self
        }

        let showWater = NSMenuItem(title: "Show water counter", action: #selector(showWaterCounter), keyEquivalent: "")
        showWater.target = self
        menu.insertItem(showWater, at: 2)
        let hideWater = NSMenuItem(title: "Hide water counter", action: #selector(hideWaterCounter), keyEquivalent: "")
        hideWater.target = self
        menu.insertItem(hideWater, at: 3)
        statusItem.menu = menu
        waterController = WaterController()
        appActivityBridge = AppActivityBridge(store: store)
        browserBridge = BrowserActivityBridge(store: store)
        taskBridge = TaskAgentBridge(store: store)
        taskBridge?.enabled = !UserDefaults.standard.bool(forKey: "taskAgentDisabled")

        store.onShowRoadmap = { [weak self] in self?.showRoadmap() }

        store.onDisplayChange = { [weak self] in
            self?.refreshMenuTitle()
        }

        store.onHideWindow = { [weak self] in
            self?.hideWindow()
        }
        store.onShowFloatingWindow = { [weak self] in
            self?.showFloatingTimer()
        }
        store.onSummaryReady = { [weak self] in
            guard let self, !self.store.windowHidden else { return }
            self.showWindow()
        }

        refreshMenuTitle()
        showWindow()
    }

    @objc private func toggleTaskConnection(_ sender: NSMenuItem) {
        let enabled = !(taskBridge?.enabled ?? false)
        taskBridge?.enabled = enabled
        UserDefaults.standard.set(!enabled, forKey: "taskAgentDisabled")
        sender.state = enabled ? .on : .off
    }
    @objc private func showWaterJournal() { waterController?.show(); waterController?.openJournal() }
    @objc private func showWaterCounter() { waterController?.show() }
    @objc private func hideWaterCounter() { waterController?.hide() }

    @objc private func showRoadmap() {
        store.showingRoadmap = true
        showWindow()
    }

    private func installApplicationMenu() {
        let main = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu(title: "Still Focus")
        let quitItem = NSMenuItem(
            title: "Quit Still Focus", action: #selector(quit), keyEquivalent: "q"
        )
        quitItem.target = self
        applicationMenu.addItem(quitItem)
        applicationItem.submenu = applicationMenu
        main.addItem(applicationItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        for (title, action, key) in [
            ("Undo", "undo:", "z"),
            ("Cut", "cut:", "x"),
            ("Copy", "copy:", "c"),
            ("Paste", "paste:", "v"),
            ("Select All", "selectAll:", "a")
        ] {
            editMenu.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        let minimize = NSMenuItem(
            title: "Minimise", action: #selector(minimizeWindow), keyEquivalent: "m"
        )
        minimize.target = self
        windowMenu.addItem(minimize)
        let show = NSMenuItem(title: "Show Still Focus", action: #selector(showWindow), keyEquivalent: "")
        show.target = self
        windowMenu.addItem(show)
        let connection = NSMenuItem(title: "Allow assistant task access", action: #selector(toggleTaskConnection(_:)), keyEquivalent: "")
        connection.target = self; connection.state = UserDefaults.standard.bool(forKey: "taskAgentDisabled") ? .off : .on
        windowMenu.addItem(connection)
        for (title, action) in [("Water journal", #selector(showWaterJournal)), ("Show water counter", #selector(showWaterCounter)), ("Hide water counter", #selector(hideWaterCounter))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; windowMenu.addItem(item)
        }
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }

    private func refreshMenuTitle() {
        statusItem?.button?.title = store.menuTitle
        for item in appearanceItems { item.state = (item.representedObject as? String) == store.timerAppearance.rawValue ? .on : .off }
        updateWindowSize()
    }

    private func updateMinimumWindowSize() {
        guard let screen = window.screen ?? NSScreen.main else { return }
        // Half the usable screen width, recalculated when moving between displays.
        window.minSize = NSSize(width: screen.visibleFrame.width / 2,
                                height: min(620, screen.visibleFrame.height))
    }

    func windowDidChangeScreen(_ notification: Notification) {
        updateMinimumWindowSize()
    }

    private func updateWindowSize() {
        guard window != nil, bubbleWindow != nil else { return }
        let compact = store.compactMode
        guard compact != appliedCompactMode || appliedAppearance != store.timerAppearance else { return }
        appliedAppearance = store.timerAppearance
        appliedCompactMode = compact

        if compact {
            if window.isVisible { timerScreen = window.screen }
            window.orderOut(nil)
            if !store.windowHidden { presentTimerDisplay() }
        } else {
            bubbleWindow.orderOut(nil)
            stripWindow?.orderOut(nil)
            if !store.windowHidden {
                if window.isMiniaturized { window.deminiaturize(nil) }
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    @objc private func selectAppearance(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let appearance = TimerAppearance(rawValue: raw) else { return }
        store.timerAppearance = appearance
    }

    private func positionStrip() {
        let screen = timerScreen.flatMap { old in NSScreen.screens.first { $0 == old } } ?? window.screen ?? NSScreen.main
        guard let screen else { return }
        timerScreen = screen
        let frame = screen.visibleFrame
        stripWindow.setFrame(NSRect(x: frame.minX, y: frame.maxY - 5, width: frame.width, height: 5), display: true)
    }

    private func presentTimerDisplay() {
        if store.timerAppearance == .strip {
            if bubbleWindow.isVisible { timerScreen = bubbleWindow.screen }
            else if window.isVisible { timerScreen = window.screen }
            positionStrip()
            bubbleWindow.orderOut(nil)
            stripWindow.orderFrontRegardless()
        } else {
            stripWindow.orderOut(nil)
            bubbleWindow.orderFrontRegardless()
        }
    }

    @objc private func screenLayoutChanged() {
        if stripWindow != nil { positionStrip() }
    }

    @objc private func minimizeWindow() {
        store.windowHidden = true
        bubbleWindow.orderOut(nil)
        stripWindow?.orderOut(nil)
        store.compactMode = false
        appliedCompactMode = false
        window.miniaturize(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // This single-window focus app saves and quits when its red button
        // is clicked. Hiding without quitting is available from the menu bar.
        NSApp.terminate(nil)
        return false
    }

    func windowWillMiniaturize(_ notification: Notification) {
        store.windowHidden = true
        bubbleWindow.orderOut(nil)
        stripWindow?.orderOut(nil)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        store.windowHidden = false
    }

    @objc private func hideWindow() {
        store.windowHidden = true
        window.orderOut(nil)
        bubbleWindow.orderOut(nil)
        stripWindow?.orderOut(nil)
    }

    @objc private func showFloatingTimer() {
        guard store.hasActiveSession else { showWindow(); return }
        store.windowHidden = false
        store.compactMode = true
        updateWindowSize()
        window.orderOut(nil)
        presentTimerDisplay()
    }

    @objc private func showWindow() {
        store.windowHidden = false
        store.compactMode = false
        updateWindowSize()
        bubbleWindow.orderOut(nil)
        stripWindow?.orderOut(nil)
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }

        window.makeKeyAndOrderFront(nil)
        if store.planWaiting && store.timerAppearance == .strip { presentTimerDisplay() }
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func toggleTimer() {
        store.toggleTimer()
    }

    @objc private func showSummary() {
        store.showCurrentReport()
        showWindow()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        // Finder's Open must restore our window even when the menu bar app
        // is already running with its window closed.
        if window != nil {
            showWindow()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(
        _ sender: NSApplication
    ) -> Bool {
        // Closing the window leaves the menu bar timer running.
        false
    }

    func applicationWillTerminate(
        _ notification: Notification
    ) {
        store.shutdown()
    }
}

// MARK: - Start the app

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = AppDelegate()

    application.delegate = delegate
    application.setActivationPolicy(.regular)
    // NSApplication's delegate is weak; keep the controller and all its
    // button/menu/window delegate handlers alive for the entire event loop.
    withExtendedLifetime(delegate) {
        application.run()
    }
}