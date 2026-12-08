import AppKit

struct AppActivitySpan: Codable {
    var bundleID: String
    var name: String
    var start: Date
    var end: Date
}

struct AppActivityTotal: Identifiable {
    var id: String
    var name: String
    var seconds: Double
}

struct AppActivitySample {
    var session: UUID
    var bundleID: String
    var name: String
    var date: Date
}

/// Requires consecutive eligible samples; transitions, idle gaps and session changes
/// are deliberately not interpolated. Never samples browser activity generically.
struct AppActivitySampler {
    var previous: AppActivitySample?
    mutating func sample(_ next: AppActivitySample?, spans: [FocusSpan]) -> [AppActivitySpan] {
        defer { previous = next }
        guard let next, let previous, next.session == previous.session,
              next.bundleID == previous.bundleID,
              next.date > previous.date, next.date.timeIntervalSince(previous.date) <= 2.5 else { return [] }
        return spans.compactMap { focus in
            let start = max(previous.date, focus.start), end = min(next.date, focus.end)
            guard end > start else { return nil }
            return AppActivitySpan(bundleID: next.bundleID, name: next.name, start: start, end: end)
        }
    }
}

@MainActor
final class AppActivityBridge {
    private weak var store: FocusStore?
    private var sampler = AppActivitySampler()
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var browserCache: [String: Bool] = [:]

    init(store: FocusStore) {
        self.store = store
        let center = NSWorkspace.shared.notificationCenter
        for notification in [NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.willSleepNotification] {
            observers.append(center.addObserver(forName: notification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.sampler.previous = nil }
            })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func isBrowser(_ app: NSRunningApplication, id: String) -> Bool {
        if let cached = browserCache[id] { return cached }
        // Any app declaring HTTP(S) handling is excluded, including third-party
        // browsers. Chrome contributes only through verified direct Chrome intervals.
        guard let url = app.bundleURL, let bundle = Bundle(url: url) else { return true }
        let types = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }.map { $0.lowercased() }
        let result = schemes.contains("http") || schemes.contains("https") || id == "com.google.Chrome" || id.hasPrefix("com.apple.Safari")
        browserCache[id] = result
        return result
    }

    func poll() {
        guard let store else { return }
        guard store.appTrackingEnabled, store.running, !store.isPlanBreak, !store.planWaiting,
              let index = store.activeIndex, let session = store.archive.active,
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!) < 60,
              let app = NSWorkspace.shared.frontmostApplication, app.activationPolicy == .regular,
              let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier,
              !isBrowser(app, id: id) else { sampler.previous = nil; return }
        let next = AppActivitySample(session: session, bundleID: id, name: app.localizedName ?? id, date: Date())
        let additions = sampler.sample(next, spans: store.archive.sessions[index].spans)
        guard !additions.isEmpty else { return }
        var activity = store.archive.sessions[index].appActivity ?? []
        for span in additions {
            if let last = activity.last, last.bundleID == span.bundleID, abs(last.end.timeIntervalSince(span.start)) < 0.01 {
                activity[activity.count - 1].end = span.end
            } else { activity.append(span) }
        }
        store.archive.sessions[index].appActivity = activity
    }
}
