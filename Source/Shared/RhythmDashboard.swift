import SwiftUI
import Charts

struct RhythmDashboard: View {
    @ObservedObject var store: FocusStore
    var onNotion: () -> Void
    @FocusState private var availableWidth: CGFloat = 0
    private let mint = adaptiveColor(light: NSColor(red: 0.16, green: 0.43, blue: 0.29, alpha: 1), dark: NSColor(red: 0.65, green: 0.84, blue: 0.70, alpha: 1))
    private let peach = adaptiveColor(light: NSColor(red: 0.65, green: 0.32, blue: 0.18, alpha: 1), dark: NSColor(red: 0.95, green: 0.72, blue: 0.58, alpha: 1))
    private var tracked: Double { store.appTotals.reduce(0) { $0 + $1.seconds } }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ViewThatFits(in: .horizontal) {
                HStack { introduction; Spacer(); periodControls.frame(width: 240) }
                VStack(alignment: .leading, spacing: 16) { introduction; periodControls }
            }
            if availableWidth >= 850 {
                HStack(alignment: .top, spacing: 20) {
                    primary.frame(maxWidth: .infinity)
                    sidebar.frame(width: 285)
                }
            } else {
                VStack(spacing: 20) { primary; sidebar }
            }
            ViewThatFits(in: .horizontal) {
                HStack { exportButtons }
                VStack(alignment: .leading, spacing: 12) { exportButtons }
            }.font(.caption).foregroundStyle(focusAccent)
        }
        .background(GeometryReader { geometry in
            Color.clear.onAppear { availableWidth = geometry.size.width }
                .onChange(of: geometry.size.width) { availableWidth = geometry.size.width }
        })
    }

    private var journal: some View {
            card("Session journal") {
                if store.reportSessions.isEmpty { empty("Your completed and paused sessions will appear here.") }
                ForEach(store.reportSessions) { session in
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(session.title).font(.headline)
                            Text("\(session.activity) · \(session.started.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(durationText(store.focusedSeconds(session, within: store.selectedInterval))).foregroundStyle(focusAccent)
                        Button("Edit") { store.editingSession = session }.buttonStyle(.borderless)
                    }.padding(.vertical, 7)
                    Divider().overlay(focusAccent.opacity(0.15))
                }
            }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("See where your attention goes.").font(.custom("Georgia", size: 31))
                .fixedSize(horizontal: false, vertical: true)
            Text("Small moments. Meaningful progress.").foregroundStyle(.secondary)
        }
    }

    private var periodControls: some View {
        VStack(spacing: 10) {
            Picker("Period", selection: $store.reportPeriod) {
                ForEach(ReportPeriod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            HStack {
                Button { store.reportOffset -= 1 } label: { Image(systemName: "chevron.left") }.help("Previous period")
                Spacer()
                Text(store.periodTitle).font(.caption).multilineTextAlignment(.center)
                Spacer()
                Button { store.reportOffset += 1 } label: { Image(systemName: "chevron.right") }
                    .disabled(store.reportOffset >= 0).help("Next period")
            }.buttonStyle(.plain)
        }
    }

    private var primary: some View {
        VStack(spacing: 20) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                metric("Focus timer", value: durationText(store.total(within: store.selectedInterval)), icon: "stopwatch", color: focusAccent)
                metric("Tracked activity", value: durationText(tracked), icon: "desktopcomputer", color: mint)
                metric("Sessions", value: "\(store.reportSessions.count)", icon: "square.stack.3d.up", color: peach)
            }
            timeline
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) { apps.frame(minWidth: 255); browser.frame(minWidth: 275) }
                VStack(spacing: 20) { apps; browser }
            }
            journal
        }
    }

    private var timeline: some View {
        card("Your focus timeline") {
            let spans = store.reportSessions.flatMap { session in
                session.spans.compactMap { span -> TimelineSpan? in
                    let start = max(span.start, store.selectedInterval.start)
                    let end = min(span.end, store.selectedInterval.end)
                    return end > start ? TimelineSpan(label: session.activity, start: start, end: end) : nil
                }
            }
            if spans.isEmpty { empty("Start a focus session to build your timeline.") }
            else {
                Chart(spans) { span in
                    BarMark(xStart: .value("Started", span.start), xEnd: .value("Finished", span.end), y: .value("Label", span.label))
                        .foregroundStyle(by: .value("Label", span.label)).cornerRadius(5)
                }
                .chartXScale(domain: timelineDomain(spans))
                .chartForegroundStyleScale(range: [focusAccent, mint, peach, Color.blue.opacity(0.7)])
                .frame(height: max(110, CGFloat(Set(spans.map(\.label)).count) * 28))
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                    AxisValueLabel(format: store.reportPeriod == .day ? .dateTime.hour().minute() : .dateTime.weekday(.abbreviated).hour())
                } }
            }
            Text("Recorded focus spans by label · pauses and breaks excluded")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func timelineDomain(_ spans: [TimelineSpan]) -> ClosedRange<Date> {
        let first = spans.map(\.start).min() ?? store.selectedInterval.start
        let last = spans.map(\.end).max() ?? first
        let start = Calendar.current.dateInterval(of: .hour, for: first)?.start ?? first
        return start...max(start.addingTimeInterval(3600), last)
    }

    private var apps: some View {
        card("Apps in focus") {
            if store.appTotals.isEmpty {
                empty("No app activity recorded for this period. Enable app tracking below, then start or resume a focus session.")
            }
            ForEach(Array(store.appTotals.enumerated()), id: \.element.id) { index, total in
                HStack(spacing: 12) {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: total.id) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                            .resizable().scaledToFit().frame(width: 30, height: 30)
                    } else {
                        Image(systemName: "app.fill").font(.title2).foregroundStyle(focusAccent).frame(width: 30)
                    }
                    bar(total.name, seconds: total.seconds, maximum: store.appTotals.map(\.seconds).max() ?? 1,
                        color: total.id == "com.google.Chrome" ? mint : [focusAccent, peach, Color.blue.opacity(0.7)][index % 3])
                }
            }
            Divider()
            Text("\(durationText(tracked)) tracked · Chrome websites are included, not added twice")
                .font(.caption2).italic().foregroundStyle(.secondary)
        }
    }

    private var labels: some View {
        card("Focus by label") {
            if store.activityTotals.isEmpty { empty("Label your sessions to see how your time is divided.") }
            ForEach(store.activityTotals) { total in
                bar(total.name, seconds: total.seconds, maximum: store.activityTotals.map(\.seconds).max() ?? 1, color: focusAccent)
            }
            Text("Your session labels, not automatic app tracking").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var browser: some View {
        card("Browser activity") {
            Label("Chrome", systemImage: "globe").font(.caption.weight(.semibold)).foregroundStyle(mint)
            if store.browserTotals.isEmpty { empty("No Chrome activity for this period. Connect Chrome below to begin.") }
            ForEach(store.browserTotals) { total in
                bar(total.name, seconds: total.seconds, maximum: store.browserTotals.map(\.seconds).max() ?? 1, color: mint)
            }
            Divider()
            Text("Part of focus time, not extra time").font(.caption2).italic().foregroundStyle(.secondary)
        }
    }

    private var sidebar: some View {
        VStack(spacing: 20) {
            card("Your consistency") {
                Label("\(store.focusStreak.current)-day streak", systemImage: "flame.fill")
                    .font(.custom("Georgia", size: 27)).foregroundStyle(focusAccent)
                Text("Longest · \(store.focusStreak.longest) days").foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(0..<7) { index in
                        let day = Calendar.current.date(byAdding: .day, value: index - 6, to: store.todayInterval.start)!
                        let done = store.archive.sessions.contains { session in
                            guard let end = session.finished else { return false }
                            return session.seconds > 0 && Calendar.current.isDate(end, inSameDayAs: day)
                        }
                        VStack(spacing: 7) {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 23)).foregroundStyle(done ? focusAccent : Color.secondary.opacity(0.4))
                            Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption2)
                        }.frame(maxWidth: .infinity).accessibilityLabel("\(day.formatted(date: .abbreviated, time: .omitted)): \(done ? "completed" : "no completed session")")
                    }
                }.padding(.vertical, 10)
                Text("Last 7 days · one completed focus session a day").font(.caption2).italic().foregroundStyle(.secondary)
            }
            card("Weekly rhythm") {
                Chart(store.dailyTotals) { day in
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value("Minutes", day.seconds / 60))
                        .foregroundStyle(focusAccent.gradient).cornerRadius(5)
                }.chartXAxis { AxisMarks(values: .stride(by: .day)) { AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                    .chartYAxisLabel("Minutes").frame(height: 145)
            }
            card("Activity tracking") {
                Toggle("Track apps during focus", isOn: $store.appTrackingEnabled).toggleStyle(.switch)
                Text("App names and durations only. Browser apps are excluded here; Chrome is counted separately after checking its window mode.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Track Chrome websites", isOn: $store.browserTrackingEnabled).toggleStyle(.switch)
                Text("No extension needed. Incognito windows, idle time, breaks and pauses are excluded.")
                    .font(.caption).foregroundStyle(.secondary)
                Text(store.chromeTrackingStatus).font(.caption).foregroundStyle(focusAccent)
                Button("Connect Chrome") { store.onConnectChrome?() }.buttonStyle(.bordered)
                Text("For privacy, all Chrome tracking pauses while any Incognito window is open. Turning either switch off stops new collection; existing records remain.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var exportButtons: some View {
        Button("Current period") { store.reportOffset = 0 }
        Button("Send to Notion", action: onNotion)
        Button("Export CSV") { store.exportHistory() }
    }
    private func metric(_ title: String, value: String, icon: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title2).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.custom("Georgia", size: 25)).minimumScaleFactor(0.7).lineLimit(1)
            }
            Spacer(minLength: 0)
        }.padding(16).frame(maxWidth: .infinity, minHeight: 85)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(color.opacity(0.35)))
    }
    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.custom("Georgia", size: 23))
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
            .background(LinearGradient(colors: [Color.primary.opacity(0.055), Color.primary.opacity(0.025)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(focusAccent.opacity(0.35)))
    }
    private func empty(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 65, alignment: .leading)
    }
    private func bar(_ name: String, seconds: Double, maximum: Double, color: Color) -> some View {
        VStack(spacing: 7) {
            HStack { Text(name).lineLimit(1); Spacer(); Text(durationText(seconds)).monospacedDigit() }.font(.caption)
            ProgressView(value: seconds, total: max(1, maximum)).tint(color)
        }.padding(.vertical, 4)
    }
}
private struct TimelineSpan: Identifiable {
    let id = UUID()
    let label: String
    let start: Date
    let end: Date
}
