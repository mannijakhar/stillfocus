import AppKit
import SwiftUI

struct TaskResource: Codable, Identifiable {
    var id = UUID()
    var name: String
    var address: String
    var bookmark: Data?
    static func webURL(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return nil }
        return url
    }
    func open() throws {
        let url: URL
        if let bookmark {
            var stale = false
            url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
            guard FileManager.default.fileExists(atPath: url.path) else { throw ResourceError.missing }
        } else {
            guard let link = Self.webURL(address) else { throw ResourceError.invalid }
            url = link
        }
        guard NSWorkspace.shared.open(url) else { throw ResourceError.missing }
    }
}
enum ResourceError: LocalizedError {
    case invalid, missing
    var errorDescription: String? {
        self == .invalid ? "Enter a complete http:// or https:// link." : "This resource could not be opened. It may have moved or been deleted. Edit the task to attach it again."
    }
}
struct RoadmapTask: Codable, Identifiable {
    var id = UUID()
    var title = ""
    var day = Calendar.current.startOfDay(for: Date())
    var minutes = 25
    var label = ""
    var notes = ""
    var color: PlanColor = .lavender
    var resources: [TaskResource] = []
    var completedAt: Date?
    var valid: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (1...240).contains(minutes) }
}

extension FocusStore {
    var roadmapTasks: [RoadmapTask] { archive.roadmapTasks ?? [] }
    func putTask(_ task: RoadmapTask) {
        guard canEditRoadmap, task.valid else { return }
        var tasks = roadmapTasks
        if let index = tasks.firstIndex(where: { $0.id == task.id }) { tasks[index] = task }
        else { tasks.append(task) }
        archive.roadmapTasks = tasks
        save()
    }
    func deleteTask(_ id: UUID) {
        guard canEditRoadmap, activeSession?.roadmapTaskID != id else { return }
        archive.roadmapTasks = roadmapTasks.filter { $0.id != id }; save()
    }
    func setTaskDone(_ task: RoadmapTask) {
        guard activeSession?.roadmapTaskID != task.id else { return }
        var updated = task; updated.completedAt = task.completedAt == nil ? Date() : nil; putTask(updated)
    }
    @discardableResult func startTask(_ task: RoadmapTask) -> Bool {
        guard canEditRoadmap, !hasActiveSession, task.valid, task.completedAt == nil,
              roadmapTasks.contains(where: { $0.id == task.id }) else { return false }
        archive.label = task.title; archive.category = task.label; archive.notes = task.notes
        archive.minutes = task.minutes; editingSession = nil; showingReports = false
        startOrResume()
        guard let id = archive.active, let index = archive.sessions.firstIndex(where: { $0.id == id }) else { return false }
        archive.sessions[index].roadmapTaskID = task.id; save()
        return running
    }
    func openResource(_ resource: TaskResource) {
        do { try resource.open() } catch { errorMessage = error.localizedDescription }
    }
}

private struct RoadmapCard: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.12)))
    }
}
struct RoadmapDashboard: View {
    @ObservedObject var store: FocusStore
    var start: (RoadmapTask) -> Void
    @FocusState private var day = Date()
    @FocusState private var selected: UUID?
    @FocusState private var editing: RoadmapTask?
    @FocusState private var deleting: RoadmapTask?
    @FocusState private var showCompleted = false
    private var tasks: [RoadmapTask] { store.roadmapTasks.filter { Calendar.current.isDate($0.day, inSameDayAs: day) } }
    private var pending: [RoadmapTask] { tasks.filter { $0.completedAt == nil } }
    private var current: RoadmapTask? { pending.first(where: { $0.id == selected }) ?? pending.first }
    private var focused: Double {
        guard let interval = Calendar.current.dateInterval(of: .day, for: day) else { return 0 }
        return store.archive.sessions.reduce(0) { $0 + focusedSeconds($1, within: interval) }
    }
    var body: some View {
        GeometryReader { geometry in
        let wide = geometry.size.width >= 800
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                (wide ? AnyLayout(HStackLayout(alignment: .top)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your day, at your pace.").font(.custom("Georgia", size: 34))
                        Text("A little structure. Plenty of breathing room.").foregroundStyle(.secondary)
                    }
                    Spacer()
                    DatePicker("Day", selection: $day, displayedComponents: .date).labelsHidden()
                    Button("Today") { day = Date() }
                }
                (wide ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 12))) {
                    metric("Planned", value: durationText(Double(tasks.reduce(0) { $0 + $1.minutes } * 60)), icon: "calendar")
                    metric("Focused on this day", value: durationText(focused), icon: "leaf")
                    metric("Completed", value: "\(tasks.count - pending.count) of \(tasks.count)", icon: "checkmark.circle")
                }
                (wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 20)) : AnyLayout(VStackLayout(spacing: 20))) {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("YOUR NEXT STEP").font(.caption).tracking(2).foregroundStyle(focusAccent)
                        if let task = current {
                            Text(task.title).font(.custom("Georgia", size: 30)).fixedSize(horizontal: false, vertical: true)
                            Label("\(task.label.isEmpty ? "Focus" : task.label) · \(task.minutes) min", systemImage: "circle.fill").foregroundStyle(task.color.display)
                            if !task.notes.isEmpty { Text(task.notes).foregroundStyle(.secondary).lineLimit(4) }
                            resourceButtons(task)
                            HStack {
                                Button { start(task) } label: { Label("Start focus", systemImage: "play.fill").padding(7) }
                                    .buttonStyle(.borderedProminent).disabled(store.hasActiveSession || !store.canEditRoadmap)
                                Button("Mark done") { store.setTaskDone(task) }.disabled(store.activeSession?.roadmapTaskID == task.id)
                                Spacer()
                                taskMenu(task)
                            }
                            if store.hasActiveSession { Text("Finish your current session before starting another task.").font(.caption).foregroundStyle(.secondary) }
                        } else {
                            Text(tasks.isEmpty ? "A little room for something meaningful." : "You’ve finished your roadmap.").font(.custom("Georgia", size: 28))
                            Text("Choose one small step. You can always add more later.").foregroundStyle(.secondary)
                            Button("Add a task") { editing = RoadmapTask(day: day) }.buttonStyle(.borderedProminent)
                        }
                    }.frame(minHeight: 245, alignment: .topLeading).modifier(RoadmapCard())
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Your day").font(.custom("Georgia", size: 25))
                        ForEach(pending) { task in
                            Button { selected = task.id } label: {
                                HStack {
                                    Image(systemName: current?.id == task.id ? "circle.inset.filled" : "circle").foregroundStyle(task.color.display)
                                    Text(task.title).lineLimit(2); Spacer(); Text("\(task.minutes)m").foregroundStyle(.secondary)
                                }.padding(.vertical, 4)
                            }.buttonStyle(.plain)
                        }
                        if pending.isEmpty { Text("Nothing waiting. Breathe easy.").foregroundStyle(.secondary) }
                        DisclosureGroup("Completed (\(tasks.count - pending.count))", isExpanded: $showCompleted) {
                            ForEach(tasks.filter { $0.completedAt != nil }) { task in
                                HStack { Text(task.title).strikethrough().foregroundStyle(.secondary); Spacer(); taskMenu(task) }.padding(.top, 8)
                            }
                        }
                    }.modifier(RoadmapCard()).frame(width: wide ? 285 : nil)
                }
                HStack { Text("YOUR TASKS").font(.caption).tracking(2).foregroundStyle(.secondary); Spacer(); Button("+ Add task") { editing = RoadmapTask(day: day) } }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 16)], spacing: 16) {
                    ForEach(pending) { task in
                        VStack(alignment: .leading, spacing: 12) {
                            HStack { Text(task.label.isEmpty ? "Focus" : task.label).font(.caption).foregroundStyle(task.color.display); Spacer(); taskMenu(task) }
                            Button { selected = task.id } label: { Text(task.title).font(.custom("Georgia", size: 22)).multilineTextAlignment(.leading) }.buttonStyle(.plain)
                            Text("\(task.minutes) min").foregroundStyle(.secondary)
                            resourceButtons(task)
                        }.modifier(RoadmapCard())
                    }
                    Button { editing = RoadmapTask(day: day) } label: {
                        VStack(alignment: .leading, spacing: 14) { Image(systemName: "plus").font(.title); Text("Plan a small next step") }.frame(minHeight: 100).modifier(RoadmapCard())
                    }.buttonStyle(.plain).foregroundStyle(focusAccent)
                }
            }.padding(28)
        }
        }
        .background(LinearGradient(colors: [Color(red: 0.14, green: 0.12, blue: 0.21), focusBackground], startPoint: .topLeading, endPoint: .bottomTrailing))
        .foregroundStyle(Color(red: 0.933, green: 0.918, blue: 0.976)).tint(focusAccent).preferredColorScheme(.dark)
        .sheet(item: $editing) { task in RoadmapEditor(store: store, task: task) }
        .alert("Delete this task?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete task", role: .destructive) { if let task = deleting { store.deleteTask(task.id) }; deleting = nil }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { Text("Saved focus sessions and attached files will be kept.") }
    }

    private func metric(_ title: String, value: String, icon: String) -> some View {
        HStack(spacing: 16) { Image(systemName: icon).font(.title2).foregroundStyle(focusAccent); VStack(alignment: .leading, spacing: 6) { Text(title).font(.caption).foregroundStyle(.secondary); Text(value).font(.custom("Georgia", size: 26)) } }.modifier(RoadmapCard())
    }
    private func resourceButtons(_ task: RoadmapTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(task.resources) { resource in
                Button { store.openResource(resource) } label: { Label(resource.name, systemImage: resource.bookmark == nil ? "arrow.up.right.square" : "doc").lineLimit(1) }.buttonStyle(.bordered)
            }
        }
    }
    private func taskMenu(_ task: RoadmapTask) -> some View {
        Menu {
            Button("Edit task") { editing = task }
            Button(task.completedAt == nil ? "Mark done" : "Reopen task") { store.setTaskDone(task) }.disabled(store.activeSession?.roadmapTaskID == task.id)
            Button("Move to today") { var moved = task; moved.day = Calendar.current.startOfDay(for: Date()); store.putTask(moved) }
            Button("Delete task", role: .destructive) { deleting = task }.disabled(store.activeSession?.roadmapTaskID == task.id)
        } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
    }
}

struct RoadmapEditor: View {
    @ObservedObject var store: FocusStore
    @FocusState var task: RoadmapTask
    @Environment(\.dismiss) private var dismiss
    @FocusState private var linkName = ""
    @FocusState private var linkAddress = ""
    @FocusState private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Plan one small step.").font(.custom("Georgia", size: 28))
            Form {
                TextField("Task", text: $task.title)
                DatePicker("Scheduled", selection: $task.day, displayedComponents: .date)
                Stepper("Focus time: \(task.minutes) minutes", value: $task.minutes, in: 1...240)
                TextField("Label", text: $task.label)
                Picker("Colour", selection: $task.color) { ForEach(PlanColor.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                TextField("Notes", text: $task.notes, axis: .vertical).lineLimit(3...5)
            }
            Text("Resources").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(task.resources) { resource in
                        HStack { Label(resource.name, systemImage: resource.bookmark == nil ? "link" : "doc"); Spacer(); Button("Remove") { task.resources.removeAll { $0.id == resource.id } } }
                    }
                }
            }.frame(maxHeight: 110)
            HStack { TextField("Link name", text: $linkName); TextField("https://…", text: $linkAddress); Button("Add link") { addLink() }.disabled(linkAddress.isEmpty) }
            Button("Attach a file") { attachFile() }
            Text("Files stay in their original location on this Mac. Links open in your browser.").font(.caption).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
            HStack { Button("Cancel") { dismiss() }; Spacer(); Button("Save task") {
                if !linkAddress.isEmpty || !linkName.isEmpty { guard addLink() else { return } }
                task.title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
                task.day = Calendar.current.startOfDay(for: task.day)
                store.putTask(task)
                if store.errorMessage == nil { dismiss() } else { error = store.errorMessage; store.errorMessage = nil }
            }.buttonStyle(.borderedProminent).disabled(!task.valid || !store.canEditRoadmap) }
        }.padding(28).frame(width: 560).background(focusBackground).tint(focusAccent).preferredColorScheme(.dark)
    }
    @discardableResult private func addLink() -> Bool {
        guard let url = TaskResource.webURL(linkAddress) else { error = ResourceError.invalid.localizedDescription; return false }
        task.resources.append(TaskResource(name: linkName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (url.host ?? "Link") : linkName, address: url.absoluteString))
        linkName = ""; linkAddress = ""; error = nil; return true
    }
    private func attachFile() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        do {
            for url in panel.urls {
                let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
                task.resources.append(TaskResource(name: url.lastPathComponent, address: url.absoluteString, bookmark: bookmark))
            }
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
