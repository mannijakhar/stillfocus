import Foundation

struct FocusStreak {
    let current: Int
    let longest: Int

    init(sessions: [FocusSession], now: Date, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        // Attribute an overnight session to its completion day. Paused and empty
        // sessions do not count; multiple completions on one day count once.
        let days = Set(sessions.compactMap { session -> Date? in
            guard let finished = session.finished, finished <= now, session.seconds > 0 else { return nil }
            return calendar.startOfDay(for: finished)
        })
        var best = 0
        var run = 0
        var previous: Date?
        for day in days.sorted() {
            if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == day { run += 1 }
            else { run = 1 }
            best = max(best, run)
            previous = day
        }
        var cursor = days.contains(today) ? today : calendar.date(byAdding: .day, value: -1, to: today)!
        var active = 0
        while days.contains(cursor) {
            active += 1
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor)!
        }
        current = active
        longest = best
    }
}
