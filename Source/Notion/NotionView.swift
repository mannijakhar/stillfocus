import SwiftUI
import CryptoKit

struct NotionExportView: View {
    @ObservedObject var store: FocusStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var token = ""
    @FocusState private var destination = UserDefaults.standard.string(forKey: "notion.destination") ?? ""
    @FocusState private var mode = 0
    @FocusState private var first = Date()
    @FocusState private var last = Date()
    @FocusState private var selected: UUID?
    @FocusState private var busy = false
    @FocusState private var message = "Connect a Notion database, then choose sessions to send."
    @FocusState private var results: [UUID: String] = [:]
    @FocusState private var showReset = false

    private var completed: [FocusSession] {
        store.archive.sessions.filter { $0.finished != nil && $0.id != store.archive.active }.sorted { $0.started > $1.started }
    }
    private var sessions: [FocusSession] {
        if mode == 2 { return completed.filter { $0.id == selected } }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: mode == 0 ? Date() : first)
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: mode == 0 ? Date() : last))!
        return completed.filter { $0.started >= start && $0.started < end }
    }
    private var valid: Bool { !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !destination.isEmpty }
    private func stamp(_ session: FocusSession) -> String {
        let data = (try? JSONEncoder().encode(session)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    private func receiptKey(_ session: FocusSession) -> String {
        let source = (try? NotionClient.identifier(destination)) ?? destination
        return "notion.sent.\(source).\(session.id)"
    }
    private func status(_ session: FocusSession) -> String {
        if let result = results[session.id] { return result }
        guard let saved = UserDefaults.standard.string(forKey: receiptKey(session)) else { return "Not sent from this Mac" }
        return saved == stamp(session) ? "Sent" : "Changed — send again to update"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Send to Notion").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.disabled(busy)
            }
            Text("Your history stays on this Mac. Sending again updates the matching Notion row, including its notes and label.")
                .font(.callout).foregroundStyle(.secondary)
            DisclosureGroup("Connection setup") {
                VStack(alignment: .leading, spacing: 10) {
                    SecureField("Notion connection token", text: $token)
                    TextField("Original database URL or data source ID", text: $destination)
                    Text("Token is stored in macOS Keychain. Database columns: Name (title); Session ID, Label, Notes, Device (text); Started, Finished (date); Minutes (number).")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Link("Create connection", destination: URL(string: "https://www.notion.so/profile/integrations")!)
                        Button("Save & test") { perform(send: false) }.disabled(!valid)
                        Button("Disconnect") {
                            NotionKeychain.remove(); token = ""; destination = ""
                            UserDefaults.standard.removeObject(forKey: "notion.destination")
                            message = "Disconnected. Your history and Notion rows are unchanged."
                        }
                    }
                    Button("Clear uncertain uploads…") { showReset = true }.font(.caption)
                }.padding(.top, 8)
            }.disabled(busy)
            Picker("Send", selection: $mode) {
                Text("Today").tag(0); Text("Date range").tag(1); Text("One session").tag(2)
            }.pickerStyle(.segmented).disabled(busy)
            if mode == 1 {
                HStack {
                    DatePicker("From", selection: $first, displayedComponents: .date)
                    DatePicker("To", selection: $last, in: first..., displayedComponents: .date)
                }.disabled(busy)
            }
            if mode == 2 {
                Picker("Session", selection: $selected) {
                    Text("Choose a session").tag(Optional<UUID>.none)
                    ForEach(completed) { session in
                        Text("\(session.started.formatted(date: .abbreviated, time: .shortened)) · \(session.activity)").tag(Optional(session.id))
                    }
                }.disabled(busy)
            }
            Text("Dates use the session's start day in your current time zone. Full session minutes are uploaded.")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(sessions) { session in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(session.activity).fontWeight(.medium)
                                Text(session.started.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                                Text(status(session)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(String(format: "%.1f min", session.seconds / 60))
                        }
                        Divider()
                    }
                    if sessions.isEmpty { Text("No completed sessions in this selection.").foregroundStyle(.secondary) }
                }
            }.frame(minHeight: 130)
            Text(message).font(.callout).textSelection(.enabled)
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Send \(sessions.count) session\(sessions.count == 1 ? "" : "s")") { perform(send: true) }
                    .buttonStyle(.borderedProminent).disabled(busy || !valid || sessions.isEmpty)
            }
        }.padding(24).frame(width: 560, height: 640)
        .onAppear {
            do { token = try NotionKeychain.read() }
            catch { message = error.localizedDescription }
        }
        .interactiveDismissDisabled(busy)
        .confirmationDialog("Have you checked Notion for missing or duplicate sessions?", isPresented: $showReset) {
            Button("Clear uncertain uploads", role: .destructive) {
                for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("notion.pending.") {
                    UserDefaults.standard.removeObject(forKey: key)
                }
                message = "Uncertain uploads cleared. Check Notion before sending those sessions again."
            }
        } message: {
            Text("Clearing allows a new row to be created when Notion cannot find a matching Session ID. This can create duplicates if an earlier request is still processing.")
        }
    }

    private func perform(send: Bool) {
        guard !busy else { return }
        let batch = sessions
        let credential = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        busy = true
        message = "Checking your connection…"
        Task { @MainActor in
            defer { busy = false }
            do {
                let client = NotionClient(token: credential)
                let source = try await client.resolve(target)
                try NotionKeychain.save(credential)
                UserDefaults.standard.set(target, forKey: "notion.destination")
                guard send else { message = "Connected. Your database is ready."; return }
                var sent = 0
                for session in batch {
                    message = "Sending \(sent + 1) of \(batch.count)…"
                    do {
                        try await client.send(session, source: source)
                        UserDefaults.standard.set(stamp(session), forKey: receiptKey(session))
                        results[session.id] = "Sent"
                        sent += 1
                        try await Task.sleep(nanoseconds: 800_000_000)
                    } catch {
                        results[session.id] = "Needs retry"
                        message = "\(sent) of \(batch.count) sent. \(error.localizedDescription) Your local history is safe."
                        return
                    }
                }
                message = "\(sent) session\(sent == 1 ? "" : "s") sent to Notion."
            } catch { message = error.localizedDescription }
        }
    }
}
