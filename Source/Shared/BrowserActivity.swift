import AppKit
import Combine

struct BrowserActivitySpan: Codable {
    var domain: String
    var start: Date
    var end: Date
}

struct ChromeSnapshot {
    var window: String
    var tab: String
    var domain: String
    static func domain(from value: String) -> String? {
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = url.host?.lowercased(),
              !host.isEmpty else { return nil }
        return host
    }
}

struct ChromeActivitySampler {
    var previous: (snapshot: ChromeSnapshot, session: UUID, date: Date)?
    mutating func sample(_ snapshot: ChromeSnapshot?, session: UUID, at now: Date, focus: [FocusSpan]) -> [BrowserActivitySpan] {
        let old = previous
        previous = snapshot.map { ($0, session, now) }
        guard let snapshot, let old, old.session == session,
              snapshot.window == old.snapshot.window, snapshot.tab == old.snapshot.tab,
              snapshot.domain == old.snapshot.domain,
              now > old.date, now.timeIntervalSince(old.date) <= 2.5 else { return [] }
        return focus.compactMap { span in
            let start = max(old.date, span.start), end = min(now, span.end)
            return end > start ? BrowserActivitySpan(domain: snapshot.domain, start: start, end: end) : nil
        }
    }
}

private struct ChromeReadResult {
    var snapshot: ChromeSnapshot?
    var status: String
}

@MainActor
final class BrowserActivityBridge {
    private weak var store: FocusStore?
    private var timer: Timer?
    private var sampler = ChromeActivitySampler()
    private var busy = false
    private var generation = 0
    private var observers: [NSObjectProtocol] = []
    private var subscriptions = Set<AnyCancellable>()
    private let queue = DispatchQueue(label: "local.stillfocus.chrome", qos: .utility)

    init(store: FocusStore) {
        self.store = store
        // Stop any previously installed extension host from collecting. The new
        // app never consumes its queue, so there is only one recording source.
        let gate = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StillFocus/BrowserActivity/gate.json")
        try? Data("{\"enabled\":false,\"time\":0}".utf8).write(to: gate, options: .atomic)
        store.onConnectChrome = { [weak self] in self?.connect() }
        store.$browserTrackingEnabled.dropFirst().sink { [weak self] _ in self?.reset() }.store(in: &subscriptions)
        store.$running.dropFirst().sink { [weak self] _ in self?.reset() }.store(in: &subscriptions)
        for name in [NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reset() }
            })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func reset() { generation += 1; sampler.previous = nil }

    private var eligible: Bool {
        guard let store else { return false }
        return store.browserTrackingEnabled && store.running && !store.isPlanBreak && !store.planWaiting
            && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.google.Chrome"
            && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!) < 60
    }

    private func connect() {
        guard !busy, NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").first != nil else {
            store?.chromeTrackingStatus = "Open Chrome, then click Connect Chrome."
            return
        }
        busy = true
        reset()
        queue.async { [weak self] in
            var error: NSDictionary?
            let result = NSAppleScript(source: "with timeout of 3 seconds\ntell application id \"com.google.Chrome\" to get version\nend timeout")?.executeAndReturnError(&error)
            let allowed = error == nil && result?.stringValue != nil
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                self.store?.chromeTrackingStatus = allowed ? "Chrome connected. Enable tracking and run a focus session." : "Chrome permission unavailable. Allow Still Focus in System Settings → Privacy & Security → Automation."
            }
        }
    }

    private func poll() {
        guard let store else { return }
        guard eligible, let session = store.archive.active else {
            reset()
            if !store.browserTrackingEnabled { store.chromeTrackingStatus = "Chrome tracking is off." }
            return
        }
        guard !busy else { return }
        busy = true
        let requestGeneration = generation
        let requestedAt = Date()
        queue.async { [weak self] in
            let result = Self.readChrome()
            DispatchQueue.main.async {
                guard let self, let store = self.store else { return }
                self.busy = false
                guard self.generation == requestGeneration, self.eligible,
                      store.archive.active == session, let index = store.activeIndex,
                      Date().timeIntervalSince(requestedAt) < 2 else { self.reset(); return }
                store.chromeTrackingStatus = result.status
                let spans = self.sampler.sample(result.snapshot, session: session, at: requestedAt, focus: store.archive.sessions[index].spans)
                var activity = store.archive.sessions[index].browserActivity ?? []
                for span in spans {
                    if let last = activity.last, last.domain == span.domain, abs(last.end.timeIntervalSince(span.start)) < 0.01 {
                        activity[activity.count - 1].end = span.end
                    } else { activity.append(span) }
                }
                if !spans.isEmpty { store.archive.sessions[index].browserActivity = activity }
            }
        }
    }

    nonisolated private static func readChrome() -> ChromeReadResult {
        // Resolve a specific normal-window/tab object before asking for its URL.
        // Skip ALL Chrome tracking while any Incognito window is open. This is
        // deliberately stricter than merely checking the foreground window.
        let source = """
        with timeout of 2 seconds
            tell application id "com.google.Chrome"
                if not frontmost then return {"inactive"}
                if (count of windows) is 0 then return {"inactive"}
                repeat with candidate in windows
                    if mode of candidate is not "normal" then return {"private"}
                end repeat
                set w to front window
                if mode of w is not "normal" then return {"private"}
                set wid to id of w
                set t to active tab of w
                set tid to id of t
                set address to URL of t
                if not frontmost then return {"inactive"}
                repeat with candidate in windows
                    if mode of candidate is not "normal" then return {"private"}
                end repeat
                if id of front window is not wid then return {"changed"}
                if id of active tab of w is not tid then return {"changed"}
                if URL of t is not address then return {"changed"}
                return {"ok", wid as text, tid as text, address}
            end tell
        end timeout
        """
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return ChromeReadResult(status: "Chrome connection unavailable.") }
        let result = script.executeAndReturnError(&error)
        guard error == nil else {
            return ChromeReadResult(status: "Chrome access unavailable. Use Connect Chrome or check Automation permission.")
        }
        let kind = result.atIndex(1)?.stringValue
        guard kind == "ok", result.numberOfItems == 4,
              let window = result.atIndex(2)?.stringValue,
              let tab = result.atIndex(3)?.stringValue,
              let url = result.atIndex(4)?.stringValue,
              let domain = ChromeSnapshot.domain(from: url) else {
            return ChromeReadResult(status: kind == "private" ? "Tracking paused while an Incognito window is open." : "Waiting for a normal Chrome website.")
        }
        return ChromeReadResult(snapshot: ChromeSnapshot(window: window, tab: tab, domain: domain), status: "Tracking Chrome domains during this focus session.")
    }
}
