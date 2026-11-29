import Foundation

enum PlanColor: String, Codable, CaseIterable {
    case lavender, blue, mint, peach, pink, grey
}
struct PlanStep: Codable, Identifiable {
    var id = UUID()
    var title: String
    var minutes: Int = 20
    var isBreak = false
    var color: PlanColor = .lavender
    var label = ""
    var notes = ""
    var seconds: Double { Double(minutes * 60) }
}
struct FocusPlan: Codable {
    var steps: [PlanStep]
    var index = 0
    var waiting = false
    var breakElapsed: Double = 0
    var sessionIDs: [UUID] = []
    var current: PlanStep { steps[index] }
    var totalSeconds: Double { steps.reduce(0) { $0 + $1.seconds } }
    static func valid(_ steps: [PlanStep]) -> Bool {
        !steps.isEmpty && steps.count <= 24 && steps.contains { !$0.isBreak }
        && steps.allSatisfy { (1...240).contains($0.minutes) && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    // Tasks always wait for explicit confirmation; breaks begin automatically.
    mutating func advance() -> Bool {
        guard index + 1 < steps.count else { return false }
        index += 1
        breakElapsed = 0
        waiting = !current.isBreak
        return true
    }
}

struct RemainingPlanSegment {
    var step: PlanStep
    var seconds: Double
    var isCurrent: Bool
}
extension FocusPlan {
    func remainingSegments(progress: Double) -> [RemainingPlanSegment] {
        steps.indices.reversed().compactMap { position in
            guard position >= index else { return nil }
            let fraction = position == index && !waiting ? 1 - min(1, max(0, progress)) : 1
            let remaining = steps[position].seconds * fraction
            guard remaining > 0 else { return nil }
            return RemainingPlanSegment(step: steps[position], seconds: remaining, isCurrent: position == index)
        }
    }
}
