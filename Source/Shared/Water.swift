import AppKit
import SwiftUI

struct WaterEntry: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var millilitres: Int
}
struct WaterArchive: Codable {
    var entries: [WaterEntry] = []
    var serving = 250
}
func waterQuantity(_ ml: Int) -> String {
    if ml < 1000 { return "\(ml) ml" }
    return String(format: "%.2f", Double(ml) / 1000).replacingOccurrences(of: "0+$", with: "", options: .regularExpression).replacingOccurrences(of: "\\.$", with: "", options: .regularExpression) + " L"
}
final class WaterStore: ObservableObject {
    @Published private(set) var archive = WaterArchive()
    @Published var error: String?
    private let url: URL
    private let clock: () -> Date
    private var readable = true
    init(directory: URL? = nil, clock: @escaping () -> Date = Date.init) {
        self.clock = clock
        let root = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("StillFocus")
        url = root.appendingPathComponent("water.json")
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: url.path) {
                let loaded = try JSONDecoder().decode(WaterArchive.self, from: Data(contentsOf: url))
                guard (50...2000).contains(loaded.serving), loaded.entries.allSatisfy({ (50...2000).contains($0.millilitres) && $0.date.timeIntervalSince1970.isFinite }), Set(loaded.entries.map(\.id)).count == loaded.entries.count else { throw CocoaError(.fileReadCorruptFile) }
                archive = loaded
            }
        } catch { readable = false; self.error = "Water history could not be opened. The existing file has been preserved. \(error.localizedDescription)" }
    }
    var today: Date { clock() }
    var canSave: Bool { readable }
    func entries(on day: Date, calendar: Calendar = .current) -> [WaterEntry] {
        archive.entries.filter { calendar.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
    }
    func total(on day: Date, calendar: Calendar = .current) -> Int { entries(on: day, calendar: calendar).reduce(0) { $0 + $1.millilitres } }
    private func commit(_ updated: WaterArchive) {
        guard readable else { return }
        do {
            try JSONEncoder().encode(updated).write(to: url, options: .atomic)
            archive = updated; error = nil
        } catch { self.error = "Your drink was not saved. Please retry. \(error.localizedDescription)" }
    }
    func setServing(_ ml: Int) {
        guard (50...2000).contains(ml) else { return }
        var updated = archive; updated.serving = ml; commit(updated)
    }
    func log() {
        var updated = archive
        updated.entries.append(WaterEntry(date: clock(), millilitres: updated.serving)); commit(updated)
    }
    func undoToday() {
        guard let entry = entries(on: clock()).last else { return }
        var updated = archive; updated.entries.removeAll { $0.id == entry.id }; commit(updated)
    }
}

struct WaterDropShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addCurve(to: CGPoint(x: rect.maxX, y: rect.height * 0.64 + rect.minY), control1: CGPoint(x: rect.width * 0.60 + rect.minX, y: rect.height * 0.28 + rect.minY), control2: CGPoint(x: rect.maxX, y: rect.height * 0.40 + rect.minY))
        p.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control1: CGPoint(x: rect.maxX, y: rect.height * 0.88 + rect.minY), control2: CGPoint(x: rect.width * 0.82 + rect.minX, y: rect.maxY))
        p.addCurve(to: CGPoint(x: rect.minX, y: rect.height * 0.64 + rect.minY), control1: CGPoint(x: rect.width * 0.18 + rect.minX, y: rect.maxY), control2: CGPoint(x: rect.minX, y: rect.height * 0.88 + rect.minY))
        p.addCurve(to: CGPoint(x: rect.midX, y: rect.minY), control1: CGPoint(x: rect.minX, y: rect.height * 0.40 + rect.minY), control2: CGPoint(x: rect.width * 0.40 + rect.minX, y: rect.height * 0.28 + rect.minY))
        return p
    }
}
struct WaterDropView: View {
    @ObservedObject var store: WaterStore
    var open: () -> Void
    var hide: () -> Void
    @FocusState private var hovering = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { _ in
            ZStack(alignment: .topTrailing) {
                ZStack {
                    WaterDropShape().fill(LinearGradient(colors: [Color(red: 0.58, green: 0.94, blue: 0.90), Color(red: 0.10, green: 0.24, blue: 0.29), Color(red: 0.20, green: 0.66, blue: 0.66)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    WaterDropShape().stroke(Color(red: 0.65, green: 0.96, blue: 0.92).opacity(0.8), lineWidth: 1)
                    Text(waterQuantity(store.total(on: store.today)))
                        .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.65), radius: 2)
                        .minimumScaleFactor(0.65).lineLimit(1).padding(.horizontal, 7).offset(y: 18)
                }.frame(width: 78, height: 98).padding(10)
                    .overlay(WaterMouseSurface(open: open, hide: hide, hover: { hovering = $0 }))
                if hovering {
                    Button(action: hide) { Image(systemName: "minus").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).frame(width: 24, height: 24).background(.black.opacity(0.55), in: Circle()) }
                        .buttonStyle(.plain).help("Hide water counter — restore from the menu bar")
                }
            }.frame(width: 104, height: 118)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Water today: \(waterQuantity(store.total(on: store.today)))")
                .accessibilityAction { open() }
                .accessibilityAction(named: Text("Hide water counter")) { hide() }
        }
    }
}
struct WaterMouseSurface: NSViewRepresentable {
    var open: () -> Void
    var hide: () -> Void
    var hover: (Bool) -> Void
    func makeNSView(context: Context) -> WaterMouseView { WaterMouseView() }
    func updateNSView(_ view: WaterMouseView, context: Context) {
        view.openAction = open; view.hideAction = hide; view.hover = hover
        view.toolTip = "Click for water journal · Drag to move · Right-click to hide"
    }
}
final class WaterMouseView: NSView {
    var openAction: (() -> Void)?
    var hideAction: (() -> Void)?
    var hover: ((Bool) -> Void)?
    private var tracking: NSTrackingArea?
    private var start = NSPoint.zero
    private var dragged = false
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        tracking = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(tracking!)
    }
    override func mouseEntered(with event: NSEvent) { hover?(true) }
    override func mouseExited(with event: NSEvent) { hover?(false) }
    override func mouseDown(with event: NSEvent) { start = NSEvent.mouseLocation; dragged = false }
    override func mouseDragged(with event: NSEvent) {
        let current = NSEvent.mouseLocation
        guard hypot(current.x - start.x, current.y - start.y) > 3 else { return }
        dragged = true; window?.performDrag(with: event)
    }
    override func mouseUp(with event: NSEvent) { if !dragged { openAction?() }; dragged = false }
    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu(); let item = menu.addItem(withTitle: "Hide water counter", action: #selector(hideCounter), keyEquivalent: ""); item.target = self
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    @objc private func hideCounter() { hideAction?() }
}

struct WaterJournal: View {
    @ObservedObject var store: WaterStore
    var close: () -> Void
    @FocusState private var selected: Date? = nil
    @FocusState private var choosingDate = false
    @FocusState private var customML = 250
    @FocusState private var custom = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { _ in
            let day = selected ?? store.today
            let isToday = Calendar.current.isDate(day, inSameDayAs: store.today)
            VStack(alignment: .leading, spacing: 16) {
                HStack { Text("Water journal").font(.custom("Georgia", size: 24)); Spacer(); Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.plain).help("Close journal") }
                HStack {
                    Button { selected = Calendar.current.date(byAdding: .day, value: -1, to: day) } label: { Image(systemName: "chevron.left") }
                    Spacer()
                    Text(isToday ? "Today" : day.formatted(date: .abbreviated, time: .omitted)).font(.headline)
                    Spacer()
                    Button {
                        if let next = Calendar.current.date(byAdding: .day, value: 1, to: day) { selected = Calendar.current.isDate(next, inSameDayAs: store.today) ? nil : next }
                    } label: { Image(systemName: "chevron.right") }.disabled(isToday)
                    Button { choosingDate.toggle() } label: { Image(systemName: "calendar") }.help("Choose a day")
                }
                if choosingDate {
                    DatePicker("Day", selection: Binding(get: { selected ?? store.today }, set: { selected = $0 }), in: ...store.today, displayedComponents: .date).datePickerStyle(.graphical)
                }
                Text(waterQuantity(store.total(on: day))).font(.system(size: 34, weight: .medium, design: .rounded)).foregroundStyle(Color(red: 0.65, green: 0.94, blue: 0.90))
                Text(isToday ? "Water logged today" : "Water logged on this day").font(.caption).foregroundStyle(.secondary)
                if isToday {
                    Button { store.log() } label: { Label("Log \(store.archive.serving) ml", systemImage: "plus").frame(maxWidth: .infinity).padding(7) }.buttonStyle(.borderedProminent).disabled(!store.canSave)
                    HStack {
                        Text("Drink size"); Spacer()
                        Menu("\(store.archive.serving) ml") {
                            ForEach([150, 200, 250, 330, 500, 750, 1000], id: \.self) { ml in Button("\(ml) ml") { store.setServing(ml) } }
                            Button("Custom…") { customML = store.archive.serving; custom.toggle() }
                        }.fixedSize()
                    }
                    if custom {
                        HStack {
                            TextField("ml", value: $customML, format: .number).frame(width: 80)
                            Text("ml")
                            Button("Set") { store.setServing(customML); custom = false }.disabled(!(50...2000).contains(customML))
                        }
                        Text("Choose 50–2,000 ml per drink.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("Logged drinks").font(.headline)
                ScrollView {
                    VStack(spacing: 10) {
                        if store.entries(on: day).isEmpty { Text("No water logged for this day.").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
                        ForEach(store.entries(on: day)) { entry in
                            HStack { Text(entry.date, style: .time); Spacer(); Text("\(entry.millilitres) ml").foregroundStyle(.secondary) }
                        }
                    }
                }.frame(height: 100)
                if isToday {
                    Button("Undo last drink") { store.undoToday() }.disabled(store.entries(on: day).isEmpty || !store.canSave)
                } else {
                    Button("Back to today") { selected = nil; choosingDate = false }.buttonStyle(.borderedProminent)
                }
                if let error = store.error { Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            }.padding(22).frame(width: 320).background(focusBackground).foregroundStyle(Color.primary).tint(focusAccent).modifier(FocusThemeModifier())
        }
    }
}

@MainActor final class WaterController: NSObject, NSWindowDelegate {
    let store = WaterStore()
    private let window: NSPanel
    private let popover = NSPopover()
    override init() {
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 104, height: 118), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        window.title = "Water counter"; window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false; window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
        window.level = .floating; window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.delegate = self
        window.contentView = NSHostingView(rootView: WaterDropView(store: store, open: { [weak self] in self?.openJournal() }, hide: { [weak self] in self?.hide() }))
        popover.behavior = .transient
        if !window.setFrameUsingName("StillFocusWaterPosition") { resetPosition() }
        clampPosition()
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        if !UserDefaults.standard.bool(forKey: "waterCounterHidden") { show() }
    }
    func show() {
        UserDefaults.standard.set(false, forKey: "waterCounterHidden"); clampPosition(); window.orderFrontRegardless()
    }
    func hide() {
        popover.close(); window.orderOut(nil); UserDefaults.standard.set(true, forKey: "waterCounterHidden")
    }
    func openJournal() {
        if popover.isShown { popover.close(); return }
        popover.contentViewController = NSHostingController(rootView: WaterJournal(store: store, close: { [weak self] in self?.popover.close() }))
        guard let view = window.contentView else { return }
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .maxY)
    }
    private func resetPosition() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let frame = screen.visibleFrame
        window.setFrameOrigin(NSPoint(x: frame.maxX - 128, y: frame.minY + 20))
    }
    private func clampPosition() {
        guard let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(window.frame) }) else { resetPosition(); return }
        let f = screen.visibleFrame
        window.setFrameOrigin(NSPoint(x: max(f.minX, min(window.frame.minX, f.maxX - window.frame.width)), y: max(f.minY, min(window.frame.minY, f.maxY - window.frame.height))))
    }
    func windowDidMove(_ notification: Notification) { window.saveFrame(usingName: "StillFocusWaterPosition"); popover.close() }
    @objc private func screenChanged() { clampPosition() }
}
