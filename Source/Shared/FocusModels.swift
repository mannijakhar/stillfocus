import Foundation

struct FocusSpan: Codable {
    var start: Date
    var end: Date

    var seconds: Double {
        max(0, end.timeIntervalSince(start))
    }
}

struct FocusSession: Codable, Identifiable {
    var id = UUID()
    var title: String
    var started: Date
    var spans: [FocusSpan] = []
    var finished: Date?

    // Optional fields preserve compatibility with the first version.
    var category: String?
    var notes: String?
    var targetSeconds: Double?
    var modifiedAt: Date?
    var roadmapTaskID: UUID?
    var browserActivity: [BrowserActivitySpan]?
    var appActivity: [AppActivitySpan]?

    var seconds: Double {
        spans.reduce(0) { $0 + $1.seconds }
    }

    var activity: String {
        let value = (category ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return value.isEmpty ? "Unlabelled" : value
    }
}

struct FocusArchive: Codable {
    var roadmapTasks: [RoadmapTask]?
    var plan: FocusPlan?
    var planDraft: [PlanStep]?
    var sessions: [FocusSession] = []
    var minutes = 25
    var label = ""
    var active: UUID?

    var category: String?
    var notes: String?
}

