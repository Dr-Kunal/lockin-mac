import AppKit
import SwiftUI

// MARK: look

enum Look {
    static let ink = Color(red: 0.055, green: 0.075, blue: 0.095)
    static let text = Color(red: 0.95, green: 0.94, blue: 0.91)
    static let soft = text.opacity(0.62)
    static let panel = Color.white.opacity(0.055)
    static let line = Color.white.opacity(0.09)
    static func accent(_ m: Mode) -> Color {
        m == .block ? Color(red: 1.0, green: 0.62, blue: 0.38) : Color(red: 0.40, green: 0.83, blue: 0.75)
    }
    static let challenge = Color(red: 0.72, green: 0.62, blue: 1.0)
    static func number(_ size: CGFloat) -> Font { .system(size: size, weight: .medium, design: .rounded) }
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Look.panel, in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Look.line))
    }
}

struct PillStyle: ButtonStyle {
    var selected = false
    var tint = Look.text
    @Environment(\.isEnabled) private var enabled
    @SwiftUI.State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.callout.weight(.medium)).lineLimit(1).fixedSize()
            .padding(.horizontal, 13).padding(.vertical, 7)
            .foregroundStyle(selected ? Look.ink : Look.text)
            .background(selected ? tint : Color.white.opacity(hover ? 0.14 : 0.07), in: .capsule)
            .contentShape(.capsule)
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .onHover { hover = $0 }
    }
}

struct PrimaryStyle: ButtonStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.title3.weight(.semibold)).foregroundStyle(Look.ink)
            .frame(maxWidth: .infinity).padding(.vertical, 13)
            .background(tint, in: .rect(cornerRadius: 14)).contentShape(.rect(cornerRadius: 14))
            .brightness(configuration.isPressed ? -0.08 : 0)
    }
}

/// Lays children left to right, wrapping onto new rows.
struct Flow: Layout {
    var gap: CGFloat = 8
    private func place(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, out: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += row + gap; row = 0 }
            out.append(CGPoint(x: x, y: y))
            x += s.width + gap; row = max(row, s.height)
        }
        return (out, y + row)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 400
        return CGSize(width: w, height: place(w, subviews).height)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(b.width, subviews).points) {
            v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified)
        }
    }
}

// MARK: dial

struct Dial<Center: View>: View {
    let fraction: Double
    let tint: Color
    var drag: ((Double) -> Void)?
    @ViewBuilder var center: Center
    private let size: CGFloat = 264, ticks = 72

    var body: some View {
        ZStack {
            Canvas { ctx, s in draw(&ctx, s) }
            center
        }
        .frame(width: size, height: size)
        .contentShape(.circle)
        .gesture(DragGesture(minimumDistance: 0).onChanged(moved), including: drag == nil ? .none : .all)
    }

    private func point(_ turn: Double, _ radius: CGFloat) -> CGPoint {
        let a: Double = turn * 2 * Double.pi - Double.pi / 2
        return CGPoint(x: size / 2 + CGFloat(cos(a)) * radius, y: size / 2 + CGFloat(sin(a)) * radius)
    }

    private func draw(_ ctx: inout GraphicsContext, _ s: CGSize) {
        let outer: CGFloat = size / 2 - 8
        for i in 0..<ticks {
            let turn = Double(i) / Double(ticks)
            let length: CGFloat = i % 6 == 0 ? 22 : 15
            var p = Path()
            p.move(to: point(turn, outer - length))
            p.addLine(to: point(turn, outer))
            let color: Color = turn < fraction ? tint : Color.white.opacity(0.13)
            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        }
        guard drag != nil else { return }
        let c = point(fraction, outer - 8)
        for (r, color) in [(CGFloat(15), Look.ink), (CGFloat(11), Look.text)] {
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(color))
        }
    }

    private func moved(_ g: DragGesture.Value) {
        let dx = Double(g.location.x - size / 2), dy = Double(g.location.y - size / 2)
        guard let drag, hypot(dx, dy) > 60 else { return }
        var f = (atan2(dy, dx) + Double.pi / 2) / (2 * Double.pi)
        if f < 0 { f += 1 }
        // Dragging past the top stops at the end instead of jumping to the other one.
        if g.translation != .zero, abs(f - fraction) > 0.5 { f = fraction > 0.5 ? 1 : 0 }
        drag(f)
    }
}

// MARK: shell

enum Page: String, CaseIterable { case session = "Session", challenge = "Challenge", breaks = "Breaks", apps = "Apps", schedule = "Plans"
    var icon: String { switch self { case .session: "timer"; case .challenge: "flag"; case .breaks: "moon"; case .apps: "square.grid.2x2"; case .schedule: "calendar" } }
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @AppStorage("mode") private var mode = Mode.block
    @SwiftUI.State private var page = Page.session

    var body: some View {
        let tint = Look.accent(store.state.active ? store.state.mode : mode)
        VStack(spacing: 18) {
            HStack(spacing: 6) {
                ForEach(Page.allCases, id: \.self) { p in
                    Button { page = p } label: { Label(p.rawValue, systemImage: p.icon) }
                        .buttonStyle(PillStyle(selected: page == p))
                        .accessibilityAddTraits(page == p ? .isSelected : [])
                }
            }
            ForEach([store.state.warning, store.error].compactMap { $0 }, id: \.self) {
                Label($0, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
            }
            if store.installed {
                if store.state.portal && store.state.locked {
                    Label("No internet yet. If your Wi-Fi has a login page, you can sign in now.", systemImage: "wifi.exclamationmark")
                        .font(.callout).foregroundStyle(Look.soft)
                }
                switch page {
                case .session: SessionView()
                case .challenge: ChallengeView()
                case .breaks: BreaksView()
                case .apps: AppsView()
                case .schedule: ScheduleView()
                }
            } else {
                ContentUnavailableView("Service not installed", systemImage: "lock.slash", description: Text("Run install.sh from the LockIn folder."))
            }
        }
        .padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 24)   // clear of the window buttons
        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Look.text)
        .tint(tint)
        .onChange(of: store.requested?.minutes) { if store.requested != nil { page = .session } }
        .background {
            ZStack {
                Look.ink
                RadialGradient(colors: [tint.opacity(0.17), .clear], center: .init(x: 0.5, y: 0.24), startRadius: 20, endRadius: 420)
            }.ignoresSafeArea()
        }
    }
}

// MARK: session

struct SessionView: View {
    @EnvironmentObject var store: Store
    @AppStorage("minutes") private var minutes = 60
    @AppStorage("mode") private var mode = Mode.block
    @SwiftUI.State private var confirming = false
    @SwiftUI.State private var confirmingDay = false

    var body: some View {
        if store.state.inChallenge { Panel { ChallengeProgress() } }
        if store.state.active { running } else { setup }
    }

    private var setup: some View {
        VStack(spacing: 18) {
            let last = Double(lengthStops.count - 1), stop = Double(lengthStops.lastIndex { $0 <= minutes } ?? 0)
            Dial(fraction: stop / last, tint: Look.accent(mode), drag: { minutes = lengthStops[Int(($0 * last).rounded())] }) {
                VStack(spacing: 8) {
                    Text(lengthText(minutes)).font(Look.number(38)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: 172)
                    HStack(spacing: 6) {
                        Button { minutes = max(1, minutes - 1) } label: { Image(systemName: "minus").frame(height: 12) }.accessibilityLabel("One minute less")
                        Button { minutes = min(1440, minutes + 1) } label: { Image(systemName: "plus").frame(height: 12) }.accessibilityLabel("One minute more")
                    }.buttonStyle(PillStyle()).buttonRepeatBehavior(.enabled)
                }
            }
            HStack(spacing: 6) {
                ForEach([25, 60, 120, 240, 480, 1440], id: \.self) { m in
                    Button(lengthText(m)) { minutes = m }.buttonStyle(PillStyle(selected: minutes == m, tint: Look.accent(mode)))
                }
            }
            HStack(spacing: 10) {
                modeCard(.block, "Block distractions", "Everything opens except your list", "hand.raised.fill")
                modeCard(.allowOnly, "Deep work", "Nothing opens except your list", "scope")
            }
            SiteList(mode: mode)
            Button("Start session") { confirming = true }.buttonStyle(PrimaryStyle(tint: Look.accent(mode)))
        }
        .onAppear(perform: takeRequest)
        .onChange(of: store.requested?.minutes) { takeRequest() }
        .confirmationDialog("Start a session of \(lengthText(minutes))?", isPresented: $confirming) {
            Button("Start, lock me in") { store.send(Request(action: .start, minutes: minutes, mode: mode)) }
        } message: {
            Text("It can't be stopped early. Pages loading right now are interrupted, so save your work first. Firefox, Edge, Arc and other browsers are closed.")
        }
    }

    private func takeRequest() {
        guard let r = store.requested else { return }
        store.requested = nil
        minutes = r.minutes; mode = r.mode
        confirming = true
    }

    private func modeCard(_ m: Mode, _ title: String, _ detail: String, _ icon: String) -> some View {
        let on = mode == m
        return Button { mode = m } label: {
            VStack(alignment: .leading, spacing: 5) {
                Label(title, systemImage: icon).font(.headline).foregroundStyle(on ? Look.accent(m) : Look.text)
                Text(detail).font(.callout).foregroundStyle(Look.soft).fixedSize(horizontal: false, vertical: true)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(on ? Look.accent(m).opacity(0.12) : Look.panel, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(on ? Look.accent(m).opacity(0.75) : Look.line, lineWidth: on ? 1.5 : 1))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var running: some View {
        let left = store.state.remaining, tint = Look.accent(store.state.mode)
        return VStack(spacing: 18) {
            Dial(fraction: left / max(store.total, left, 1), tint: tint) {
                VStack(spacing: 8) {
                    Image(systemName: "lock.fill").font(.title3).foregroundStyle(tint)
                    Text(clock(left)).font(Look.number(left >= 86400 ? 30 : 42)).monospacedDigit()
                    Text("Ends \(Date().addingTimeInterval(left).formatted(left >= 43200 ? .dateTime.weekday().hour().minute() : .dateTime.hour().minute()))")
                        .font(.callout).foregroundStyle(Look.soft)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 6) {
                ForEach([15, 60, 240], id: \.self) { m in
                    Button("Add \(lengthText(m))") { store.send(Request(action: .extend, minutes: m)) }
                }
                Button("Add 1 day") { confirmingDay = true }
            }
            .buttonStyle(PillStyle())
            .disabled(left >= maxSessionSeconds - 1)
            .confirmationDialog("Add a whole day to this session?", isPresented: $confirmingDay) {
                Button("Add 1 day") { store.send(Request(action: .extend, minutes: 1440)) }
            } message: { Text("Added time can't be taken back. A session can run for up to 30 days in total.") }
            SiteList(mode: store.state.mode)
        }
    }
}

/// The list behind a mode. Blocked sites can always be added to; everything else waits until no session is running.
struct SiteList: View {
    @EnvironmentObject var store: Store
    let mode: Mode
    var challenge = false
    @SwiftUI.State private var text = ""
    @SwiftUI.State private var hiding: [String] = []
    @SwiftUI.State private var note: String?

    private var key: WritableKeyPath<Config, [String]> { challenge ? \.challengeSites : mode == .block ? \.sites : \.allowed }
    private var active: Bool { challenge ? store.state.inChallenge : store.state.active }
    private var canAdd: Bool { mode == .block || !active }
    private var entered: [String] { text.split { $0 == "," || $0.isWhitespace }.compactMap { normalizeDomain(String($0)) } }
    private var title: String {
        if challenge { return active ? "Blocked for the whole challenge. You can add more now." : "Blocked for the whole challenge" }
        if mode == .block { return active ? "Blocked sites. You can add more now." : "Blocked during a focus session" }
        return active ? "Only these sites are open" : "Only these sites stay open"
    }

    var body: some View {
        let sites = Array(store.state.config[keyPath: key].reversed())      // newest on top
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                HStack { Text(title).font(.headline); Spacer(); Text("\(sites.count)").foregroundStyle(Look.soft).monospacedDigit() }
                if canAdd {
                    HStack(spacing: 8) {
                        TextField("Add a site, like example.com", text: $text).textFieldStyle(.plain).onSubmit(add)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(.black.opacity(0.25), in: .rect(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Look.line))
                        Button("Add", action: add).buttonStyle(PillStyle(selected: !entered.isEmpty, tint: challenge ? Look.challenge : Look.accent(mode))).disabled(entered.isEmpty)
                        if mode == .block && !challenge {
                            Button(action: askToHide) { Image(systemName: "eye.slash").frame(height: 15) }
                                .buttonStyle(PillStyle()).disabled(entered.isEmpty)
                                .help("Add privately: blocked for good, never listed").accessibilityLabel("Add privately")
                        }
                    }
                    if let note { Text(note).font(.callout).foregroundStyle(Look.soft) }
                }
                ScrollView {
                    if sites.isEmpty { Text("No sites yet.").foregroundStyle(Look.soft).frame(maxWidth: .infinity, alignment: .leading) }
                    Flow { ForEach(sites, id: \.self, content: tag) }
                }.frame(minHeight: 70)
            }
        }
        .confirmationDialog("Block \(hiding.joined(separator: ", ")) for good?", isPresented: Binding(get: { !hiding.isEmpty }, set: { if !$0 { hiding = [] } })) {
            Button("Block privately") {
                store.hide(hiding)
                note = "Done. It's blocked in every session from now on."
                text = ""
            }
        } message: { Text("It won't appear in your list, and you won't be able to remove it. Check the spelling first.") }
        .onChange(of: text) { if !text.isEmpty { note = nil } }
    }

    private func askToHide() {
        let refused = entered.filter { !canHide($0, store.state.config) }
        if refused.isEmpty { hiding = entered }
        else { note = "\(refused.joined(separator: ", ")) is needed by your work sites or your Mac, so it can't be blocked for good." }
    }

    private func tag(_ d: String) -> some View {
        HStack(spacing: 6) {
            Text(d).font(.callout)
            if !active {
                Button { store.update { $0[keyPath: key].removeAll { $0 == d } } } label: {
                    Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(Look.soft).padding(4).contentShape(.circle)
                }.buttonStyle(.plain).accessibilityLabel("Remove \(d)").help("Remove \(d)")
            }
        }
        .padding(.leading, 11).padding(.trailing, active ? 11 : 6).padding(.vertical, active ? 6 : 3)
        .background(Color.white.opacity(0.08), in: .capsule)
    }

    private func add() {
        let new = entered
        guard !new.isEmpty else { return }
        store.update { $0[keyPath: key] += new }
        text = ""
    }
}

// MARK: apps

struct AppsView: View {
    @EnvironmentObject var store: Store
    @SwiftUI.State private var forChallenge = false
    @SwiftUI.State private var apps: [(id: String, name: String, icon: NSImage)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Apps to close").font(.title2.weight(.semibold))
                Text("Pick the ones that pull you away. They stay closed while that timer runs.").foregroundStyle(Look.soft)
            }
            Picker("Close during", selection: $forChallenge) {
                Text("Focus session").tag(false)
                Text("Challenge").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) { ForEach(apps, id: \.id, content: tile) }
            }
        }
        .onAppear(perform: load)
    }

    private func tile(_ a: (id: String, name: String, icon: NSImage)) -> some View {
        let key: WritableKeyPath<Config, [String]> = forChallenge ? \.challengeApps : \.apps
        let on = store.state.config[keyPath: key].contains(a.id), tint = forChallenge ? Look.challenge : Look.accent(.block)
        let running = forChallenge ? store.state.inChallenge : store.state.active
        return Button {
            store.update { c in c[keyPath: key].removeAll { $0 == a.id }; if !on { c[keyPath: key].append(a.id) } }
        } label: {
            VStack(spacing: 8) {
                Image(nsImage: a.icon).resizable().frame(width: 48, height: 48).saturation(on ? 0.15 : 1).opacity(on ? 0.6 : 1)
                Text(a.name).font(.callout).lineLimit(1).truncationMode(.tail)
            }
            .padding(12).frame(maxWidth: .infinity)
            .background(on ? tint.opacity(0.12) : Look.panel, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(on ? tint.opacity(0.75) : Look.line, lineWidth: on ? 1.5 : 1))
            .overlay(alignment: .topTrailing) { if on { Image(systemName: "lock.circle.fill").font(.title3).foregroundStyle(tint).padding(8) } }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain).disabled(on && running).help(a.name)
        .accessibilityLabel(a.name).accessibilityValue(on ? "Blocked" : "Not blocked")
    }

    private func load() {
        var seen = Set<String>()
        apps = ["/Applications", NSHomeDirectory() + "/Applications"]
            .flatMap { d in ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).filter { $0.hasSuffix(".app") }.map { d + "/" + $0 } }
            .compactMap { p in
                guard let id = Bundle(path: p)?.bundleIdentifier, validAppID(id), seen.insert(id).inserted else { return nil }
                return (id, ((p as NSString).lastPathComponent as NSString).deletingPathExtension, NSWorkspace.shared.icon(forFile: p))
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

// MARK: plans

func clockTime(_ minute: Int) -> String {
    Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(minute) * 60).formatted(date: .omitted, time: .shortened)
}

struct ScheduleView: View {
    @EnvironmentObject var store: Store
    @SwiftUI.State private var open: String?

    var body: some View {
        let plans = store.state.config.plans.sorted { ($0.date ?? "", $0.startMinute) < ($1.date ?? "", $1.startMinute) }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Focus plans").font(.title2.weight(.semibold))
                    Text("Sessions that start on time, without you deciding.").foregroundStyle(Look.soft)
                }
                Spacer()
                Button("Add plan") {
                    let p = Plan(enabled: false)
                    store.update { $0.plans.append(p) }
                    open = p.id
                }.buttonStyle(PillStyle(selected: true, tint: Look.accent(.block))).disabled(store.state.active)
            }
            if store.state.active { Text("Plans can be changed when this session ends.").foregroundStyle(Look.soft) }
            ScrollView {
                VStack(spacing: 10) {
                    if plans.isEmpty { Panel { Text("No plans yet. Add one, or ask Claude to plan your day.").foregroundStyle(Look.soft) } }
                    ForEach(plans) { p in PlanCard(plan: p, open: open == p.id) { open = open == p.id ? nil : p.id } }
                }
            }
        }
    }
}

struct PlanCard: View {
    @EnvironmentObject var store: Store
    let plan: Plan
    let open: Bool
    let toggleOpen: () -> Void

    private func change(_ f: (inout Plan) -> Void) {
        store.update { c in if let i = c.plans.firstIndex(where: { $0.id == plan.id }) { f(&c.plans[i]) } }
    }
    private func bind<T>(_ k: WritableKeyPath<Plan, T>) -> Binding<T> {
        Binding(get: { plan[keyPath: k] }, set: { v in change { $0[keyPath: k] = v } })
    }
    private var start: Binding<Date> {
        Binding(get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(plan.startMinute) * 60) },
                set: { d in let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                    change { $0.startMinute = c.hour! * 60 + c.minute! } })
    }
    private var when: String {
        if let d = plan.date { return d == dayKey(Date()) ? "Today only" : "Once, on \(d)" }
        if plan.days.count == 7 { return "Every day" }
        if plan.days == [2, 3, 4, 5, 6] { return "Weekdays" }
        return plan.days.isEmpty ? "No days picked" : plan.days.map { Calendar.current.shortWeekdaySymbols[$0 - 1] }.joined(separator: ", ")
    }

    var body: some View {
        let tint = Look.accent(plan.mode)
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Capsule().fill(tint).frame(width: 4, height: 40)
                    Button(action: toggleOpen) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(clockTime(plan.startMinute)) to \(clockTime(plan.startMinute + plan.durationMinutes))").font(Look.number(20)).monospacedDigit()
                            Text([plan.title, when, plan.mode == .block ? "Block distractions" : "Deep work"].filter { !$0.isEmpty }.joined(separator: ", "))
                                .font(.callout).foregroundStyle(Look.soft).lineLimit(1)
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }.buttonStyle(.plain).help("Edit plan")
                    Toggle("On", isOn: bind(\.enabled)).toggleStyle(.switch).labelsHidden().disabled(store.state.active)
                }
                .opacity(plan.enabled ? 1 : 0.6)
                if open { editor(tint).disabled(store.state.active) }
            }
        }
    }

    @ViewBuilder private func editor(_ tint: Color) -> some View {
        Divider()
        if plan.date == nil {
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { d in
                    let on = plan.days.contains(d)
                    Button(Calendar.current.shortWeekdaySymbols[d - 1]) {
                        change { $0.days.removeAll { $0 == d }; if !on { $0.days.append(d) } }
                    }.buttonStyle(PillStyle(selected: on, tint: tint)).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        HStack {
            Text("Starts at"); Spacer()
            DatePicker("Starts at", selection: start, displayedComponents: .hourAndMinute).labelsHidden()
        }
        Stepper(value: bind(\.durationMinutes), in: 15...720, step: 15) {
            HStack { Text("Lasts"); Spacer(); Text(lengthText(plan.durationMinutes)).monospacedDigit() }
        }
        Picker("Mode", selection: bind(\.mode)) {
            Text("Block distractions").tag(Mode.block)
            Text("Deep work").tag(Mode.allowOnly)
        }.pickerStyle(.segmented)
        Button("Delete plan") { store.update { $0.plans.removeAll { $0.id == plan.id } } }.buttonStyle(PillStyle())
    }
}

// MARK: challenge

struct ChallengeProgress: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let s = store.state, len = max(s.challengeLength, s.challenge, 1), total = max(1, Int((len / 86400).rounded(.up)))
        let day = min(Int((len - s.challenge) / 86400) + 1, total)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Challenge · day \(day) of \(total)", systemImage: "flag.fill").font(.headline).foregroundStyle(Look.challenge)
                Spacer()
                Text("\(clock(s.challenge)) left").monospacedDigit().foregroundStyle(Look.soft)
            }
            ProgressView(value: (len - s.challenge) / len).tint(Look.challenge)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The long timer. It runs on its own, and focus sessions can start and end on top of it.
struct ChallengeView: View {
    @EnvironmentObject var store: Store
    @AppStorage("challengeDays") private var days = 30
    @SwiftUI.State private var confirming = false
    @SwiftUI.State private var adding: Int?

    var body: some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Challenge").font(.title2.weight(.semibold))
                Text("A long lock, counted in days, for what you never need. Focus sessions still work on top of it.").foregroundStyle(Look.soft)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Panel {
                if store.state.inChallenge {
                    VStack(alignment: .leading, spacing: 12) {
                        ChallengeProgress()
                        HStack(spacing: 6) {
                            ForEach([1, 7], id: \.self) { d in Button(d == 1 ? "Add 1 day" : "Add \(d) days") { adding = d } }
                        }
                        .buttonStyle(PillStyle())
                        .disabled(store.state.challenge >= Double(maxChallengeDays) * 86400 - 60)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(days)").font(Look.number(44)).monospacedDigit()
                            Text(days == 1 ? "day" : "days").foregroundStyle(Look.soft)
                            Spacer()
                            Stepper("Days", value: $days, in: 1...maxChallengeDays).labelsHidden()
                        }
                        HStack(spacing: 6) {
                            ForEach([7, 14, 21, 30], id: \.self) { d in
                                Button("\(d) days") { days = d }.buttonStyle(PillStyle(selected: days == d, tint: Look.challenge))
                            }
                        }
                        Button("Start challenge") { confirming = true }.buttonStyle(PrimaryStyle(tint: Look.challenge))
                    }
                }
            }
            SiteList(mode: .block, challenge: true)
        }
        .confirmationDialog("Start a \(days)-day challenge?", isPresented: $confirming) {
            Button("Start, lock me in") { store.send(Request(action: .challenge, minutes: days * 1440)) }
        } message: {
            Text("It can't be stopped early. These sites, the apps picked for the challenge and the safety filter stay on for \(days) \(days == 1 ? "day" : "days"). Anything you'll need in that time has to come off the list now.")
        }
        .confirmationDialog("Add \(adding ?? 0) \(adding == 1 ? "day" : "days") to the challenge?", isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } })) {
            Button("Add") { if let d = adding { store.send(Request(action: .challenge, minutes: d * 1440)) } }
        } message: { Text("Added time can't be taken back. A challenge can have up to 30 days left at a time.") }
    }
}
