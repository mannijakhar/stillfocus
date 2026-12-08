import Foundation
import CryptoKit

struct AgentRequest: Decodable {
    var id: UUID
    var expires: Double
    var operation: String
    var arguments: [String: AgentValue]
}
// Decode only supported scalar/array/object types; no executable payloads.
indirect enum AgentValue: Decodable {
    case string(String), int(Int), bool(Bool), array([AgentValue]), object([String: AgentValue]), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([AgentValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: AgentValue].self)) }
    }
    var string: String? { if case .string(let s) = self { return s }; return nil }
    var int: Int? { if case .int(let n) = self { return n }; return nil }
}
struct AgentBridgeError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

@MainActor final class TaskAgentBridge {
    private let store: FocusStore
    let directory: URL
    var enabled = true
    private var timer: Timer?
    init(store: FocusStore, directory: URL? = nil, poll: Bool = true) {
        self.store = store
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("StillFocus/AgentBridge")
        do {
            try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: self.directory.path)
        } catch { store.errorMessage = "Task connection could not start: \(error.localizedDescription)"; return }
        if poll {
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.processPending() }
            }
        }
    }
    deinit { timer?.invalidate() }
    static func date(_ text: String) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"; f.isLenient = false
        guard let d = f.date(from: text), f.string(from: d) == text else { return nil }; return d
    }
    static func day(_ date: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"; return f.string(from: date)
    }
    static func revision(_ task: RoadmapTask) -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        return SHA256.hash(data: (try? encoder.encode(task)) ?? Data()).map { String(format: "%02x", $0) }.joined()
    }
    private func exported(_ task: RoadmapTask) -> [String: Any] {
        ["id": task.id.uuidString, "title": task.title, "date": Self.day(task.day), "minutes": task.minutes, "label": task.label, "notes": task.notes, "completed": task.completedAt != nil, "revision": Self.revision(task), "links": task.resources.filter { $0.bookmark == nil }.map { ["name": $0.name, "url": $0.address] }]
    }
    func handle(_ request: AgentRequest, now: Date = Date()) throws -> [String: Any] {
        func fail(_ message: String) throws -> Never { throw AgentBridgeError(message: message) }
        guard enabled else { try fail("Task connection is disabled. Enable it in Still Focus’s Window menu.") }
        guard request.expires >= now.timeIntervalSince1970, request.expires <= now.timeIntervalSince1970 + 120 else { try fail("Request expired; nothing was changed.") }
        let a = request.arguments
        if request.operation == "status" { return ["connected": true, "today": Self.day(now), "timezone": TimeZone.current.identifier] }
        if request.operation == "list_tasks" {
            var tasks = store.roadmapTasks
            if let value = a["date"] {
                guard let text = value.string, let day = Self.date(text) else { try fail("date must be YYYY-MM-DD") }
                tasks = tasks.filter { Calendar.current.isDate($0.day, inSameDayAs: day) }
            }
            let offset = a["offset"]?.int ?? 0
            guard offset >= 0 else { try fail("offset must be non-negative") }
            tasks.sort { $0.day == $1.day ? $0.id.uuidString < $1.id.uuidString : $0.day < $1.day }
            return ["tasks": tasks.dropFirst(offset).prefix(100).map(exported), "total": tasks.count, "next_offset": offset + 100 < tasks.count ? offset + 100 : NSNull(), "today": Self.day(now), "timezone": TimeZone.current.identifier]
        }
        guard ["create_task", "update_task"].contains(request.operation) else { try fail("Unsupported task operation") }
        guard store.canEditRoadmap else { try fail("Still Focus cannot save its history. Resolve the app’s error first.") }
        let creating = request.operation == "create_task"
        let idKey = creating ? "task_id" : "id"
        guard let idText = a[idKey]?.string, let id = UUID(uuidString: idText) else { try fail("A UUID \(idKey) is required") }
        let existing = store.roadmapTasks.first { $0.id == id }
        if creating, let existing { return ["task": exported(existing), "already_exists": true] }
        if !creating && existing == nil { try fail("Task not found; list tasks again.") }
        if !creating && store.activeSession?.roadmapTaskID == id { try fail("This task has an active focus session. Finish it before updating the task.") }
        let allowed: Set<String> = creating ? ["task_id", "title", "date", "minutes", "label", "notes", "links"] : ["id", "revision", "title", "date", "minutes", "label", "notes"]
        guard Set(a.keys).isSubset(of: allowed) else { try fail("Unknown or unsupported fields") }
        var task = existing ?? RoadmapTask(id: id)
        for key in ["title", "label", "notes"] {
            if let value = a[key] {
                guard let text = value.string, text.count <= (key == "notes" ? 10000 : 500) else { try fail("Invalid or too long \(key)") }
                switch key { case "title": task.title = text.trimmingCharacters(in: .whitespacesAndNewlines); case "label": task.label = text; default: task.notes = text }
            }
        }
        if let value = a["date"] {
            guard let text = value.string, let day = Self.date(text) else { try fail("date must be a valid YYYY-MM-DD") }; task.day = day
        } else if creating { try fail("date is required") }
        if let value = a["minutes"] { guard let n = value.int, (1...240).contains(n) else { try fail("minutes must be an integer from 1 to 240") }; task.minutes = n }
        if creating && a["minutes"] == nil { try fail("minutes is required") }
        if let value = a["links"] {
            guard case .array(let links) = value, links.count <= 20 else { try fail("links must contain at most 20 items") }
            for link in links {
                guard case .object(let fields) = link, Set(fields.keys).isSubset(of: ["name", "url"]), let name = fields["name"]?.string, !name.isEmpty, name.count <= 200, let text = fields["url"]?.string, text.count <= 4000, let url = TaskResource.webURL(text) else { try fail("Each link needs a name and http(s) URL") }
                task.resources.append(TaskResource(name: name, address: url.absoluteString))
            }
        }
        guard task.valid else { try fail("A non-empty title and valid duration are required") }
        if let existing {
            if Self.revision(task) == Self.revision(existing) { return ["task": exported(existing), "unchanged": true] }
            guard a["revision"]?.string == Self.revision(existing) else { try fail("Task changed since it was read. List tasks again before updating.") }
        }
        let previous = store.archive
        var tasks = store.roadmapTasks
        if let index = tasks.firstIndex(where: { $0.id == id }) { tasks[index] = task } else { tasks.append(task) }
        store.archive.roadmapTasks = tasks
        guard store.save() else { store.archive = previous; try fail("Task was not saved. Check Still Focus for the storage error.") }
        return ["task": exported(task), "saved": true]
    }
    func processPending() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]) else { return }
        for file in files where file.pathExtension == "request" {
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else { continue }
            let response = directory.appendingPathComponent(id.uuidString.lowercased() + ".response")
            do {
                let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true, (values.fileSize ?? Int.max) < 100_000 else { continue }
                let request = try JSONDecoder().decode(AgentRequest.self, from: Data(contentsOf: file))
                guard request.id == id else { continue }
                let result: [String: Any]
                do { result = ["ok": true, "result": try handle(request)] }
                catch { result = ["ok": false, "error": error.localizedDescription] }
                try JSONSerialization.data(withJSONObject: result).write(to: response, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: response.path)
                try FileManager.default.removeItem(at: file)
            } catch { /* A partial or unreadable request never mutates the archive. */ }
        }
        // Transport files are disposable receipts, not task history.
        for file in files where ["response", "request"].contains(file.pathExtension) {
            if let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, date < Date().addingTimeInterval(-3600) { try? FileManager.default.removeItem(at: file) }
        }
    }
}
