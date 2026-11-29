import Foundation
import Security

struct NotionFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum NotionKeychain {
    static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "local.stillfocus.notion", kSecAttrAccount as String: "connection"]
    static func read() throws -> String {
        var q = query
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else {
            throw NotionFailure(message: "Could not read the Notion connection from Keychain (\(status)).")
        }
        return value
    }
    static func save(_ token: String) throws {
        let value = [kSecValueData as String: Data(token.utf8)]
        var status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            var item = query.merging(value) { _, new in new }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw NotionFailure(message: "Could not save the connection in Keychain (\(status)).") }
    }
    static func remove() { SecItemDelete(query as CFDictionary) }
}

struct NotionClient {
    let token: String
    var transport: (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }
    static let schema = ["Name": "title", "Session ID": "rich_text", "Label": "rich_text",
        "Notes": "rich_text", "Started": "date", "Finished": "date", "Minutes": "number", "Device": "rich_text"]

    static func identifier(_ input: String) throws -> String {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = URL(string: raw).flatMap { $0.scheme == "https" ? $0.lastPathComponent : nil } ?? raw
        let pattern = "[0-9a-fA-F]{8}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{12}$"
        guard let range = candidate.range(of: pattern, options: .regularExpression) else {
            throw NotionFailure(message: "Paste the original Notion database link or data source ID, not a dashboard page link.")
        }
        return String(candidate[range]).replacingOccurrences(of: "-", with: "")
    }

    func request(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://api.notion.com/v1/" + path)!)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("2025-09-03", forHTTPHeaderField: "Notion-Version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await transport(request)
        guard let http = response as? HTTPURLResponse else { throw NotionFailure(message: "No response from Notion.") }
        guard (200..<300).contains(http.statusCode) else {
            let hints = [401: "The connection token is invalid.", 403: "Allow read, insert and update content for this connection.",
                404: "Share the original database with your Notion connection and check its link.",
                429: "Notion is busy. Wait a minute before trying again."]
            throw NotionFailure(message: hints[http.statusCode] ?? "Notion returned error \(http.statusCode). Check the database properties and try again.")
        }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NotionFailure(message: "Notion returned an unreadable response.")
        }
        return object
    }

    func resolve(_ input: String) async throws -> String {
        let id = try Self.identifier(input)
        // A copied database URL identifies the container; uploads target its data source.
        let source: [String: Any]
        if input.contains("https://") {
            let db = try await request("GET", "databases/\(id)")
            let sources = db["data_sources"] as? [[String: Any]] ?? []
            guard sources.count == 1, let sourceID = sources.first?["id"] as? String else {
                throw NotionFailure(message: "This database has multiple data sources. Paste the desired data source ID instead.")
            }
            source = try await request("GET", "data_sources/\(sourceID)")
        } else {
            source = try await request("GET", "data_sources/\(id)")
        }
        let properties = source["properties"] as? [String: [String: Any]] ?? [:]
        let missing = Self.schema.filter { properties[$0.key]?["type"] as? String != $0.value }.keys.sorted()
        guard missing.isEmpty else {
            throw NotionFailure(message: "Check these database columns and types: " + missing.joined(separator: ", ") + ". See the setup guide.")
        }
        guard let sourceID = source["id"] as? String else { throw NotionFailure(message: "Missing data source ID.") }
        return sourceID
    }

    static func rich(_ text: String) throws -> [[String: Any]] {
        // Split by UTF-16 units conservatively to respect Notion's text limits.
        guard text.utf16.count <= 90000 else { throw NotionFailure(message: "This session's text is too long for Notion. Shorten it before sending.") }
        var chunks: [String] = []; var part = ""
        for character in text {
            guard String(character).utf16.count <= 1800 else { throw NotionFailure(message: "A character in this session is too long for Notion.") }
            if part.utf16.count + String(character).utf16.count > 1800 { chunks.append(part); part = "" }
            part.append(character)
        }
        if !part.isEmpty { chunks.append(part) }
        return chunks.map { ["type": "text", "text": ["content": $0]] }
    }
    static func properties(_ session: FocusSession) throws -> [String: Any] {
        guard let finished = session.finished, session.seconds.isFinite else { throw NotionFailure(message: "Finish the session before sending it.") }
        let date = ISO8601DateFormatter()
        return ["Name": ["title": try rich(session.activity)],
            "Session ID": ["rich_text": try rich(session.id.uuidString)],
            "Label": ["rich_text": try rich(session.category ?? "")],
            "Notes": ["rich_text": try rich(session.notes ?? "")],
            "Started": ["date": ["start": date.string(from: session.started)]],
            "Finished": ["date": ["start": date.string(from: finished)]],
            "Minutes": ["number": session.seconds / 60],
            "Device": ["rich_text": try rich("Mac")]]
    }

    func send(_ session: FocusSession, source: String, defaults: UserDefaults = .standard) async throws {
        let properties = try Self.properties(session)
        let result = try await request("POST", "data_sources/\(source)/query", [
            "filter": ["property": "Session ID", "rich_text": ["equals": session.id.uuidString]], "page_size": 2])
        guard let rows = result["results"] as? [[String: Any]] else { throw NotionFailure(message: "Could not check for an existing session.") }
        guard rows.count <= 1 else { throw NotionFailure(message: "Multiple rows have this Session ID. Remove the duplicate in Notion before retrying.") }
        if !rows.isEmpty && rows.first?["id"] as? String == nil {
            throw NotionFailure(message: "Notion returned a session without a page ID. Nothing was uploaded.")
        }
        let pendingKey = "notion.pending.\(source).\(session.id)"
        if let id = rows.first?["id"] as? String {
            _ = try await request("PATCH", "pages/\(id)", ["properties": properties])
        } else {
            guard !defaults.bool(forKey: pendingKey) else {
                throw NotionFailure(message: "An earlier upload had an uncertain result. Wait and retry. If it still cannot be found, check Notion before clearing uncertain uploads in setup.")
            }
            defaults.set(true, forKey: pendingKey)
            // Do not automatically repeat creates: a timeout can happen after Notion saved the row.
            _ = try await request("POST", "pages", ["parent": ["type": "data_source_id", "data_source_id": source], "properties": properties])
        }
        defaults.removeObject(forKey: pendingKey)
    }
}
