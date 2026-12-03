import CoreText
import SwiftUI

// MARK: - Menu-bar label

struct MenuLabel: View {
    @ObservedObject var label: MenuLabelModel
    var body: some View {
        HStack(spacing: 3) {
            if let img = label.image {
                Image(nsImage: img)               // usage loader ring (colored)
            } else {
                Image(systemName: label.running > 0 ? "circle.fill" : "circle")
                    .symbolRenderingMode(.multicolor)
                    .foregroundStyle(label.running > 0 ? Theme.runningModel : .secondary)
            }
            // Just the ring/circle in the menu bar — the running count lives in the popover header.
        }
    }
}

/// Aurora's menu-bar tile: the glyph on the icon's navy, so it reads as the app on any menu bar.
struct MenuTile<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .frame(width: 22, height: 22)
            // The icon's lighter navy: Theme.bgWindow is too close to a dark menu bar to show.
            .background(Color(hex: 0x252C3D), in: Circle())
    }
}

/// Menu-bar dot for Aurora when there's no usage data: filled while sessions run, hollow when idle.
struct StatusDot: View {
    let running: Bool
    var body: some View {
        if running {
            Circle().fill(Theme.runningModel).frame(width: 9, height: 9)
        } else {
            Circle().stroke(Theme.textSecondary, lineWidth: 1.5).frame(width: 9, height: 9)
        }
    }
}

/// The menu-bar intro until the first usage fetch returns: a dot that opens into a ring at
/// LoaderRing's stroke and widens to its size, so the first reading takes over in place. Neutral
/// gray: there's no reading yet, so no usage color.
struct LoadingDot: View {
    /// First half: the solid dot grows to two strokes wide, the widest it can be at the ring's
    /// stroke. Second half: the ring widens to full size.
    let grow: Double                                   // 0 → 1
    let theme: AppTheme
    var size: CGFloat = 18

    var body: some View {
        let lineWidth = size * 0.13                    // LoaderRing's stroke
        let dot = 2 * lineWidth
        let outer = grow < 0.5 ? 2 + (dot - 2) * grow / 0.5 : dot + (size - dot) * (grow - 0.5) / 0.5
        let w = min(outer / 2, lineWidth)
        Circle().inset(by: w / 2).stroke(Theme.loading(theme), lineWidth: w)
            .frame(width: outer, height: outer)
            .frame(width: size, height: size)
    }
}

/// Circular usage gauge used both in the menu bar (rendered to an image) and the popover.
/// Colored per `theme` (see Theme.usage).
struct LoaderRing: View {
    let pct: Double
    let theme: AppTheme
    var size: CGFloat = 18
    /// At the limit: the share of the wait until the reset still left (1 → 0). The ring shows this
    /// instead of the usage, emptying as the reset approaches.
    var drain: Double? = nil
    /// At the limit: the part of the heartbeat trace drawn, as shares of its length. The
    /// once-a-minute beat erases it from the left, then draws it back in from the left.
    var trace: (from: Double, to: Double) = (0, 1)
    /// The menu-bar intro's hand-off (0 → 1): the full outline unwinds to the reading, its gray
    /// turns to the reading's color, and the number fades in.
    var reveal: Double = 1
    /// Share of the usage window already passed: a dot on the ring at that point, like the time mark
    /// on the popover's bars. Usage past the dot is ahead of pace. Not shown at the limit.
    var passed: Double? = nil

    private var clamped: Double { min(max(pct, 0), 100) }
    private var reading: Double { clamped >= 100 ? min(max(drain ?? 1, 0), 1) : clamped / 100 }
    private var fill: Double { 1 - (1 - reading) * reveal }
    var body: some View {
        let color = Theme.usage(pct, theme)
        let lineWidth = size * 0.13
        ZStack {
            // Inset by half the line width so the stroke stays inside `size`: ImageRenderer clips
            // anything past the frame, which cut off the ring's outer edge in the menu bar.
            let arc = Circle().inset(by: lineWidth / 2).trim(from: 0, to: fill)
            let stroke = StrokeStyle(lineWidth: lineWidth, lineCap: .round)
            ZStack {
                // Color.mix needs macOS 15: fade the color in over the intro's gray instead.
                if reveal < 1 { arc.stroke(Theme.loading(theme), style: stroke) }
                arc.stroke(color, style: stroke).opacity(reveal)
            }
            .rotationEffect(.degrees(-90))
            if let passed, clamped < 100 {
                Circle().fill(Theme.loading(theme))
                    .frame(width: lineWidth, height: lineWidth)   // as thick as the ring's line
                    .offset(y: -(size - lineWidth) / 2)          // on the ring's centerline, at 12 o'clock
                    .rotationEffect(.degrees(passed * 360))     // then clockwise, like the fill
                    .opacity(reveal)
            }
            if clamped >= 100 {
                // At the limit, which lasts until the reset: "100" doesn't fit inside the ring, so
                // show a heartbeat trace instead.
                HeartbeatTrace().trim(from: trace.from, to: trace.to)
                    .stroke(color, style: StrokeStyle(lineWidth: size * 0.05, lineCap: .round,
                                                      lineJoin: .round))
                    .frame(width: size * 0.39, height: size * 0.40)
                    .opacity(reveal)
            } else {
                let number = "\(Int(clamped.rounded()))"      // the % inside the ring
                let ink = Self.inkBounds(number, size: size * 0.44)
                Text(number)
                    .font(.system(size: size * 0.44, weight: .bold, design: .rounded))
                    .lineLimit(1).fixedSize()
                    .foregroundStyle(color)
                    .opacity(reveal)
                    // Center the ink, not the line box: the box leaves digits ~0.4pt high (room for
                    // descenders) and some, like "1", off to one side. Visible at menu-bar size.
                    .alignmentGuide(HorizontalAlignment.center) { $0[.leading] + ink.midX }
                    .alignmentGuide(VerticalAlignment.center) { $0[.firstTextBaseline] - ink.midY }
            }
        }
        .frame(width: size, height: size)
    }

    /// The ink of `text` in the ring's font, relative to the text origin (x right, y up from the
    /// baseline).
    private static func inkBounds(_ text: String, size: CGFloat) -> CGRect {
        let base = NSFont.systemFont(ofSize: size, weight: .bold)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        return CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    }
}

/// The heartbeat inside the ring at the limit: SF Symbols' waveform.path.ecg, redrawn as one path
/// so it can be drawn and erased along its length (a symbol can only be masked, which cut the
/// stroke with a straight edge).
struct HeartbeatTrace: Shape {
    func path(in rect: CGRect) -> Path {
        // The symbol's centerline, as shares of the rect (y down): baseline, spike up, dip below
        // the baseline, a smaller peak, back to the baseline.
        let points: [(CGFloat, CGFloat)] = [
            (0, 0.54), (0.255, 0.54), (0.375, 0), (0.543, 1), (0.717, 0.24), (0.8, 0.54), (1, 0.54),
        ]
        var p = Path()
        p.addLines(points.map { CGPoint(x: rect.minX + $0.0 * rect.width, y: rect.minY + $0.1 * rect.height) })
        return p
    }
}

/// Strip under the header showing the two subscription windows (only when data is fresh). Each is a
/// caption row over a bar; side by side, the two line up with the card columns below.
struct UsageStripView: View {
    let usage: RateUsage
    let theme: AppTheme
    var narrow = false                                 // single-column popover: stack the two windows
    var split: WeekStats? = nil                        // set: the Weekly fill is split into days (footer's bar view)

    var body: some View {
        // TimelineView re-evaluates on open (and every 15s while open) so the reset countdowns and
        // time marks are current each time the popover appears — no API call, just the clock.
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            let usage = usage.current(now: ctx.date)
            let layout = narrow ? AnyLayout(VStackLayout(spacing: 10))
                                : AnyLayout(HStackLayout(alignment: .top, spacing: 34))
            layout {
                window("5-hour", short: "5h", usage.fiveH, usage.fiveHReset, length: 5 * 3600, ctx.date)
                window("Weekly", short: "7d", usage.sevenD, usage.sevenDReset, length: 7 * 86400, ctx.date,
                       split: split)
            }
        }
        // 24 = grid padding + card padding, and 34 above = the gap between two cards' contents, so
        // in two columns each window sits exactly over a card's content.
        // Room under the bars; the split Weekly bar puts its day labels there.
        .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, split == nil ? 14 : 24)
        .background(Theme.scrim)
    }

    @ViewBuilder
    private func window(_ title: String, short: String, _ pct: Double?, _ reset: Date?,
                        length: TimeInterval, _ now: Date, split: WeekStats? = nil) -> some View {
        if let pct {
            let slices = split.flatMap { s in reset.flatMap { weekSlices(s, pct: pct, reset: $0) } }
            let c = Theme.usage(pct, theme)
            // Share of the window already passed, known only from its reset time.
            let passed = reset.map { min(max(1 - $0.timeIntervalSince(now) / length, 0), 1) }
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title.uppercased()).font(.system(size: 9)).tracking(0.4)
                        .foregroundStyle(Theme.textTertiary)
                    if let r = resetIn(reset, now: now) {
                        Text(r == "now" ? "resets now" : "resets in \(r)")
                            .font(.system(size: 9)).monospacedDigit().foregroundStyle(Theme.textTertiary)
                    }
                    Spacer(minLength: 4)
                    Text("\(Int(pct))%").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(pct >= 100 ? Theme.danger : Theme.textPrimary)
                }
                .help(windowHelp(title, pct, reset))
                track(pct, color: c, passed: passed, short: short, length: length, slices: slices)
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// The usage fill over a faint band showing how much of the window has passed, ending in a mark.
    /// Fill past the mark means usage is running ahead of time.
    private static let barHeight: CGFloat = 6

    /// A non-zero fill is at least as wide as the bar is tall. Narrower, the capsule turns into an
    /// upright pill whose left end is tighter than the track's, which looks cut off.
    private static func span(_ width: CGFloat) -> CGFloat { width > 0 ? max(width, barHeight) : 0 }

    /// One day of the split Weekly bar: where it starts, how wide it is, and whether it is today.
    private struct Segment {
        let slice: WeekSlice
        let x: CGFloat
        var width: CGFloat
        let today: Bool
    }

    /// Lays the days end to end over the fill's width, a 2pt gap after each but the last. A day
    /// narrower than a capsule plus its gap folds into the next day (the last into the one before):
    /// widened to a capsule it would overlap its neighbour, and the overlap of two muted days shows as
    /// a brighter line.
    private static func segments(_ slices: [WeekSlice], fill: CGFloat) -> [Segment] {
        let total = slices.reduce(0) { $0 + $1.pct }
        let today = slices.last?.day.id
        var out: [Segment] = [], start: CGFloat = 0, end: CGFloat = 0
        for s in slices where s.pct > 0 {
            end += fill * s.pct / total
            guard end - start >= barHeight + 2 else { continue }
            out.append(Segment(slice: s, x: start, width: end - start - 2, today: s.day.id == today))
            start = end
        }
        guard !out.isEmpty else {                      // every day too small: one plain piece
            return slices.last(where: { $0.pct > 0 }).map {
                [Segment(slice: $0, x: 0, width: span(fill), today: $0.day.id == today)]
            } ?? []
        }
        out[out.count - 1].width = end - out[out.count - 1].x   // runs to the fill's end, no gap after
        return out
    }

    private static func sliceHelp(_ s: WeekSlice) -> String {
        let pct = s.pct < 1 ? "under 1" : String(Int(s.pct.rounded()))
        return s.day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            + ": about \(pct)% of the weekly limit (" + usd(s.day.totals.cost, estimated: s.day.totals.estimated)
            + " at list prices). The weekly % is split by each day's cost in this Mac's transcripts, "
            + "so a day's share is an estimate."
    }

    private func track(_ pct: Double, color: Color, passed: Double?, short: String,
                       length: TimeInterval, slices: [WeekSlice]? = nil) -> some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                // Explicit heights: the mark's taller hover area sets the ZStack's height, and
                // unsized capsules would stretch to it.
                Capsule().fill(Theme.hairline).frame(height: Self.barHeight)
                if let passed {
                    Capsule().fill(Theme.textTertiary.opacity(0.22))
                        .frame(width: Self.span(w * passed), height: Self.barHeight)
                }
                let fill = w * min(max(pct, 0), 100) / 100
                if let slices {
                    // Today in full color, earlier days muted, as in the 7-day row.
                    ForEach(Self.segments(slices, fill: fill), id: \.slice.day.id) { s in
                        Capsule().fill(color).opacity(s.today ? 1 : 0.55)
                            .frame(width: s.width, height: Self.barHeight)
                            .contentShape(Rectangle())
                            .help(Self.sliceHelp(s.slice))
                            .offset(x: s.x)
                        if s.width >= 14 {
                            Text(s.slice.day.date.formatted(.dateTime.weekday(.short)))
                                .font(.system(size: 8, weight: s.today ? .semibold : .regular))
                                .foregroundStyle(s.today ? Theme.textSecondary : Theme.textTertiary)
                                .frame(width: s.width)
                                .offset(x: s.x, y: 11)
                        }
                    }
                } else {
                    Capsule().fill(color).frame(width: Self.span(fill), height: Self.barHeight)
                }
                if let passed {
                    let elapsed = Int(length * passed)
                    Capsule().fill(Theme.textSecondary).frame(width: 2, height: Self.barHeight + 4)
                        .frame(width: 14, height: 16)          // easier to hover than the 2pt mark
                        .contentShape(Rectangle())
                        .help("Time mark: \(durStr(elapsed)) of \(short) passed (\(Int((passed * 100).rounded()))%). "
                              + "Usage past the mark is ahead of pace.")
                        .offset(x: min(max(w * passed, 1), w - 1) - 7)
                }
            }
            .frame(height: g.size.height)
        }
        .frame(height: Self.barHeight)
    }

    private func windowHelp(_ title: String, _ pct: Double, _ reset: Date?) -> String {
        var s = "\(title) limit: \(Int(pct))% used"
        if let reset { s += ", resets \(reset.formatted(date: .abbreviated, time: .shortened))" }
        return s
    }
}

/// One line under the usage strip: tokens and cost for the last 7 calendar days, with a bar per day.
/// Drawn at full height with placeholders while `stats` is nil, so the popover doesn't jump.
/// The hovered day bar's tooltip. The bar publishes it and the popover draws it over everything,
/// so it floats over the cards below the row instead of covering the row or sliding under the grid.
struct StatsTip {
    let anchor: Anchor<CGRect>
    let date, usage: String
}

struct StatsTipKey: PreferenceKey {
    static var defaultValue: StatsTip? { nil }
    static func reduce(value: inout StatsTip?, nextValue: () -> StatsTip?) { value = value ?? nextValue() }
}

struct StatsTipView: View {
    let tip: StatsTip

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tip.date).foregroundStyle(Theme.textSecondary)
            Text(tip.usage).foregroundStyle(Theme.textPrimary)
        }
        .font(.system(size: 10)).monospacedDigit()
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
        .fixedSize()
    }
}

/// A day's date and its tokens and cost, for the day bars' tooltips.
func statsDayLabel(_ d: StatDay) -> (date: String, usage: String) {
    (d.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)),
     "\(human(d.totals.inTok + d.totals.outTok)) tok · " + usd(d.totals.cost, estimated: d.totals.estimated))
}

/// The week's tokens and cost, right-aligned in the row and the columns view.
struct StatsTotalsView: View {
    let stats: WeekStats?

    var body: some View {
        if let stats {
            let t = stats.total
            HStack(spacing: 8) {
                Text(human(t.inTok + t.outTok) + " tok")
                Text(usd(t.cost, estimated: t.estimated))
            }
            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
            .foregroundStyle(Theme.textPrimary).fixedSize()
            .help("Last 7 calendar days, today included (not the subscription week). "
                  + "All sessions on this Mac, sub-agents included: \(t.inTok.formatted()) in + \(t.outTok.formatted()) out, "
                  + "plus \(t.cw.formatted()) cache written and \(t.cr.formatted()) cache read. "
                  + "Cost at API list prices (not billed on a subscription)"
                  + (t.estimated ? ". ~ = a model missing from the price table, priced at Opus 5.5 rates" : ""))
        } else {
            Text("…").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textTertiary)
        }
    }
}

struct StatsRowView: View {
    let stats: WeekStats?
    var narrow = false
    @State private var hovered: Int?                    // index of the day bar under the pointer
    @Environment(\.popoverVisible) private var visible

    private func dayLabel(_ d: StatDay) -> (date: String, usage: String) { statsDayLabel(d) }

    var body: some View {
        let peak = stats?.days.map(\.totals.cost).max() ?? 0
        HStack(spacing: 8) {
            Text(narrow ? "7 DAYS" : "LAST 7 DAYS").font(.system(size: 9)).tracking(0.4)
                .foregroundStyle(Theme.textTertiary).fixedSize()
            HStack(alignment: .bottom, spacing: 0) {
                if let stats {
                    ForEach(Array(stats.days.enumerated()), id: \.element.id) { i, d in
                        let cost = d.totals.cost
                        // Today (the last bar) and the hovered one in full color, the rest muted.
                        let lit = i == stats.days.count - 1 || i == hovered
                        RoundedRectangle(cornerRadius: 1)
                            .fill(cost > 0 ? Theme.accent : Theme.hairline)
                            .saturation(lit ? 1 : 0.35).opacity(lit ? 1 : 0.7)
                            .frame(width: 4, height: cost > 0 ? max(2, 14 * cost / peak) : 2)
                            .frame(width: 6, height: 14, alignment: .bottom)  // gapless hover targets, even for a 2pt bar
                            .contentShape(Rectangle())
                            .onHover { inside in
                                if inside { hovered = i } else if hovered == i { hovered = nil }
                            }
                            .accessibilityLabel(dayLabel(d).date + ", " + dayLabel(d).usage)
                            .anchorPreference(key: StatsTipKey.self, value: .bounds) { a in
                                guard i == hovered else { return nil }
                                let l = dayLabel(d)
                                return StatsTip(anchor: a, date: l.date, usage: l.usage)
                            }
                    }
                } else {
                    ForEach(0..<7, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 1).fill(Theme.hairline).frame(width: 4, height: 2).frame(width: 6)
                    }
                }
            }
            Spacer(minLength: 6)
            StatsTotalsView(stats: stats)
        }
        .padding(.horizontal, 24)
        .frame(height: 32)
        .background(Theme.scrim)
        .onChange(of: visible) { hovered = nil }        // closing under the pointer sends no hover-out
    }
}

/// The 7-day stats as full-width day columns (the footer's columns view): cost per calendar day,
/// scaled to the busiest day, each with its weekday and cost underneath. Fixed height, placeholders
/// while `stats` is nil, so the popover doesn't jump.
struct StatsColumnsView: View {
    let stats: WeekStats?
    static let height: CGFloat = 110

    var body: some View {
        let peak = stats?.days.map(\.totals.cost).max() ?? 0
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("LAST 7 DAYS").font(.system(size: 9)).tracking(0.4).foregroundStyle(Theme.textTertiary)
                Spacer(minLength: 6)
                StatsTotalsView(stats: stats)
            }
            HStack(alignment: .bottom, spacing: 8) {
                if let stats {
                    ForEach(Array(stats.days.enumerated()), id: \.element.id) { i, d in
                        column(d, today: i == stats.days.count - 1, peak: peak)
                    }
                } else {
                    ForEach(0..<7, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 1).fill(Theme.hairline).frame(height: 2)
                            .frame(maxWidth: 28).frame(maxWidth: .infinity, maxHeight: 36, alignment: .bottom)
                    }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 10)
        .frame(height: Self.height, alignment: .top)
        .background(Theme.scrim)
    }

    private func column(_ d: StatDay, today: Bool, peak: Double) -> some View {
        let cost = d.totals.cost
        let label = statsDayLabel(d)
        return VStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 2)
                .fill(cost > 0 ? Theme.accent : Theme.hairline)
                .saturation(today ? 1 : 0.35).opacity(today ? 1 : 0.7)
                .frame(height: cost > 0 ? max(2, 36 * cost / peak) : 2)
                .frame(maxWidth: 28)
                .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36, alignment: .bottom)
            Text(d.date.formatted(.dateTime.weekday(.short)))
                .font(.system(size: 9, weight: today ? .semibold : .regular))
                .foregroundStyle(today ? Theme.textPrimary : Theme.textTertiary)
            // Whole dollars: the cents don't fit under a column in the one-column popover.
            Text((d.totals.estimated ? "~" : "") + "$" + String(Int(cost.rounded())))
                .font(.system(size: 9, weight: today ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(today ? Theme.textPrimary : Theme.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .contentShape(Rectangle())
        .help(label.date + ": " + label.usage)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.date + ", " + label.usage)
    }
}

// MARK: - Popover

struct PopoverView: View {
    @ObservedObject var store: Store
    @State private var visible = false
    @State private var gridHeight: CGFloat = 0
    @State private var contentSize: CGSize = .zero

    /// Room left for the grid under the header, usage strip and footer.
    private var maxGridHeight: CGFloat {
        let stats: CGFloat = switch store.showStats ? statsStyle : nil {
        case .row: 33
        case .columns: StatsColumnsView.height + 1
        case .bar: 10                                  // the day labels under the Weekly bar
        case nil: 0
        }
        return (NSScreen.main?.visibleFrame.height ?? 800) - 200 - stats
    }

    /// The 7-day view to draw. The split bar needs the Weekly reading, so without one it falls back to the row.
    private var statsStyle: StatsStyle {
        store.statsStyle == .bar && store.freshUsage?.sevenD == nil ? .row : store.statsStyle
    }

    private func columns(_ n: Int) -> Int { n <= 1 ? 1 : n <= 4 ? 2 : 3 }

    var body: some View {
        let blocks = store.shown.blocks
        let cols = columns(blocks.count)
        let compact = blocks.count > 6

        VStack(spacing: 0) {
            HeaderView(store: store)
            if let u = store.freshUsage {
                Divider().overlay(Theme.hairline)
                UsageStripView(usage: u, theme: store.theme, narrow: cols == 1,
                               split: store.showStats && statsStyle == .bar ? store.stats : nil)
            }
            if store.showStats && statsStyle != .bar {
                Divider().overlay(Theme.hairline)
                if statsStyle == .columns {
                    StatsColumnsView(stats: store.stats)
                } else {
                    StatsRowView(stats: store.stats, narrow: cols == 1)
                }
            }
            Divider().overlay(Theme.hairline)

            if blocks.isEmpty {
                EmptyStateView()
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(264), spacing: 10), count: cols),
                              spacing: 10) {
                        ForEach(blocks) { SessionCardView(block: $0, compact: compact) }
                    }
                    .padding(12)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { gridHeight = $0 }
                }
                // Show every card; scroll only once the grid would run off the screen.
                .frame(height: min(gridHeight, maxGridHeight))
            }

            Divider().overlay(Theme.hairline)
            FooterView(store: store, narrow: cols == 1)
        }
        .overlayPreferenceValue(StatsTipKey.self) { tip in
            if let tip {
                GeometryReader { p in
                    let bar = p[tip.anchor]
                    StatsTipView(tip: tip).offset(x: bar.minX - 4, y: bar.maxY + 6)   // floats below the bar
                }
                .allowsHitTesting(false)                // or it would steal the bar's hover and flicker
            }
        }
        .id(store.theme)                               // rebuild so every child picks up the new Theme colors
        .frame(width: CGFloat(cols) * 264 + CGFloat(cols - 1) * 10 + 24)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.bgWindow.opacity(0.92))
        .background(.ultraThinMaterial)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { contentSize = $0 }
        .background(WindowFitter(size: contentSize))
        .background(WindowVisibilityReader(visible: $visible))
        .onChange(of: visible) { _, v in store.popoverOpen = v }
        .environment(\.popoverVisible, visible)
    }
}

// MARK: - Popover window sizing

/// MenuBarExtra sizes its window once and doesn't follow later content changes: it keeps the
/// launch-time height (clipping the cards) or a 2-column width after dropping to 1 column.
/// Resize it to the content ourselves, keeping the top and right edges under the menu-bar item,
/// and round its corners.
struct WindowFitter: NSViewRepresentable {
    let size: CGSize
    static let cornerRadius: CGFloat = 16

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ nsView: NSView, context: Context) {
        let size = size
        DispatchQueue.main.async {
            guard size.width > 0, size.height > 0, let window = nsView.window,
                  let screen = window.screen ?? NSScreen.main else { return }
            let bounds = screen.visibleFrame
            var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
            let top = window.frame.maxY
            frame.size.height = min(frame.height, top - bounds.minY)
            frame.origin.x = max(bounds.minX, min(window.frame.maxX, bounds.maxX) - frame.width)
            frame.origin.y = top - frame.height
            var changed = frame != window.frame
            if changed { window.setFrame(frame, display: true) }
            // The system rounds this borderless window by a small radius; round it like macOS 27
            // windows instead. The frame view already clips to its bounds, so a layer radius is enough.
            if let frameView = window.contentView?.superview {
                frameView.wantsLayer = true
                if let layer = frameView.layer, layer.cornerRadius != Self.cornerRadius {
                    layer.cornerRadius = Self.cornerRadius
                    layer.cornerCurve = .continuous
                    layer.masksToBounds = true
                    changed = true
                }
            }
            if changed { window.invalidateShadow() }   // shadow follows the new corners and size
        }
    }
}

// MARK: - Popover visibility

private struct PopoverVisibleKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False while the MenuBarExtra window is closed. Its view tree stays alive when closed, so
    /// anything that animates continuously must check this or it redraws the hidden window every frame.
    var popoverVisible: Bool {
        get { self[PopoverVisibleKey.self] }
        set { self[PopoverVisibleKey.self] = newValue }
    }
}

/// Tracks whether the hosting window is on screen. onAppear/onDisappear are unreliable inside
/// MenuBarExtra windows, so this watches the NSWindow's occlusion state directly.
struct WindowVisibilityReader: NSViewRepresentable {
    @Binding var visible: Bool

    func makeNSView(context: Context) -> NSView {
        let view = ObservingView()
        view.onChange = { v in DispatchQueue.main.async { if visible != v { visible = v } } }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class ObservingView: NSView {
        var onChange: ((Bool) -> Void)?
        nonisolated(unsafe) private var token: NSObjectProtocol?   // only touched on main + in deinit

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
            guard let window else { onChange?(false); return }
            token = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.report() } }   // queue: .main
            report()
        }

        private func report() {
            guard let window else { return }
            onChange?(window.isVisible && window.occlusionState.contains(.visible))
        }

        deinit { if let token { NotificationCenter.default.removeObserver(token) } }
    }
}

// MARK: - Header

struct HeaderView: View {
    @ObservedObject var store: Store

    var body: some View {
        let s = store.shown
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                PulseDot(color: s.running > 0 ? Theme.runningModel : Theme.idle,
                         active: s.running > 0, size: 8)
                Text("\(s.running) running")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                    .fixedSize()
            }
            .help("Sessions where Claude is working right now")
            if s.subsRunning > 0 {
                HStack(spacing: 5) {
                    Image(systemName: "diamond.fill").font(.system(size: 8)).foregroundStyle(Theme.runningTool)
                    Text("\(s.subsRunning) sub-agents")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                }
                .help("Sub-agents running across all sessions")
            }
            Spacer()
            stat(human(s.totalIn + s.totalOut) + " tok")
                .help("Tokens in the sessions shown: \(s.totalIn.formatted()) in + \(s.totalOut.formatted()) out, "
                      + "plus \((s.totalCw + s.totalCr).formatted()) cache")
            stat(usd(s.totalCost, estimated: s.costEstimated))
                .help("What the sessions shown would cost at API list prices (not billed on a subscription)"
                      + (s.costEstimated ? ". ~ = a model missing from the price table, priced at Opus 5.5 rates" : ""))
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(Theme.scrim)
    }

    private func stat(_ value: String) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
            Text("THIS SESSION").font(.system(size: 9)).tracking(0.4).foregroundStyle(Theme.textTertiary)
        }
    }
}

// MARK: - Session card

struct SessionCardView: View {
    let block: Block
    let compact: Bool
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ContextRing(pct: block.ctxPct, tokens: block.ctx, limit: block.ctxLimit)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(block.repo).font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 0)
                        StateBadge(dot: block.dot, label: block.state)
                    }
                    if !block.branch.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.triangle.branch").font(.system(size: 9))
                            Text(block.branch).font(.system(size: 11)).lineLimit(1).truncationMode(.middle)
                        }
                        .foregroundStyle(Theme.textSecondary)
                    }
                    if !compact {
                        Text(block.model.replacingOccurrences(of: "claude-", with: ""))
                            .font(.system(size: 10)).foregroundStyle(Theme.textTertiary).lineLimit(1)
                    }
                    if !block.title.isEmpty {
                        Text(block.title)
                            .font(.system(size: 10)).italic()
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1).truncationMode(.tail)
                    }
                }
            }

            effortRow
            if block.subsTotal > 0 && !compact { subRow }
        }
        .padding(12)
        .background(hover ? Theme.cardHover : Theme.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
        .onHover { hover = $0 }
    }

    private var effortRow: some View {
        HStack(spacing: 8) {
            metric("arrow.up", human(block.inTok))
                .help("Input tokens: \(block.inTok.formatted())")
            metric("arrow.down", human(block.outTok))
                .help("Output tokens: \(block.outTok.formatted())")
            metric("arrow.triangle.2.circlepath", human(block.cw + block.cr))
                .help("Cache tokens: \(block.cw.formatted()) written, \(block.cr.formatted()) read")
            Spacer(minLength: 0)
            Text(usd(block.cost, estimated: block.estimated))
                .font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.textPrimary)
                .help("Cost at API list prices (not billed on a subscription)"
                      + (block.estimated ? ". ~ = a model missing from the price table, priced at Opus 5.5 rates" : ""))
            Text("\(block.turns)t").font(.system(size: 10)).monospacedDigit().foregroundStyle(Theme.textTertiary)
                .help("Turns: replies where Claude finished and handed back to you")
            Text("\(block.tools)⚙").font(.system(size: 10)).monospacedDigit().foregroundStyle(Theme.textTertiary)
                .help("Tool calls")
        }
        .lineLimit(1).minimumScaleFactor(0.85)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(Theme.inset, in: RoundedRectangle(cornerRadius: 6))
    }

    private func metric(_ icon: String, _ value: String) -> some View {
        HStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: 8)).foregroundStyle(Theme.textTertiary)
            Text(value).font(.system(size: 10)).monospacedDigit().foregroundStyle(Theme.textPrimary)
        }
    }

    private var subRow: some View {
        HStack(spacing: 4) {
            ForEach(0..<min(block.subsRunning, 6), id: \.self) { _ in
                Circle().fill(Theme.runningTool).frame(width: 5, height: 5)
            }
            Text("\(block.subsTotal) sub-agents").font(.system(size: 10)).foregroundStyle(Theme.textTertiary)
                .help("\(block.subsRunning) of \(block.subsTotal) sub-agents running")
            Spacer(minLength: 0)
            Text(ageStr(block.age)).font(.system(size: 10)).foregroundStyle(Theme.textTertiary)
                .help("Last activity in this session")
        }
    }
}

// MARK: - Pieces

struct ContextRing: View {
    let pct: Double
    let tokens: Int
    var limit = 0
    var body: some View {
        ZStack {
            // Inset by half the line so the stroke stays inside the frame, which then matches the
            // ring's visible size and lines up with the usage bars above.
            Circle().inset(by: 3).stroke(Theme.hairline, lineWidth: 6)
            Circle().inset(by: 3).trim(from: 0, to: min(1, max(0, pct / 100)))
                .stroke(Theme.ring(pct), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(Int(pct))%").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Text(human(tokens)).font(.system(size: 8)).foregroundStyle(Theme.textTertiary)
            }
        }
        .frame(width: 58, height: 58)
        .help(limit > 0 ? "Context window: \(tokens.formatted()) of \(limit.formatted()) tokens used"
                        : "Context: \(tokens.formatted()) tokens")
    }
}

struct StateBadge: View {
    let dot: Dot
    let label: String
    var body: some View {
        HStack(spacing: 4) {
            PulseDot(color: Theme.state(dot), active: dot.isRunning, size: 6)
            Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.state(dot))
                .lineLimit(1).truncationMode(.tail)
        }
        .padding(.horizontal, 7).padding(.vertical, 3)
        // Cap the width so a long state (e.g. a tool name) truncates instead of crowding out the repo name.
        .frame(maxWidth: 130)
        .background(Theme.state(dot).opacity(0.14), in: Capsule())
        .fixedSize(horizontal: false, vertical: true)
        .help(label)
    }
}

struct PulseDot: View {
    let color: Color
    let active: Bool
    var size: CGFloat = 8
    @Environment(\.popoverVisible) private var visible
    @State private var on = false
    // Pulse only while on screen: a repeatForever animation in the hidden popover costs ~20% CPU.
    private var pulsing: Bool { active && visible }
    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
            // Scoped to opacity: with `.animation(_:value:)` a layout change landing in the same update
            // (cards catching up as the popover opens) got the endless pulse too, so the dot swung
            // between its old and new spot, out of its badge.
            .animation(pulsing ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .default) {
                $0.opacity(pulsing ? (on ? 0.35 : 1) : 1)
            }
            .onAppear { on = pulsing }
            .id(pulsing)   // new identity drops the in-flight repeatForever; swapping the animation alone doesn't stop it
            .onChange(of: pulsing) { _, nowPulsing in on = nowPulsing }   // restart pulse on each open / idle->running
    }
}

struct EmptyStateView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "moon.zzz").font(.system(size: 28)).foregroundStyle(Theme.textTertiary)
            Text("No active Claude sessions").font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
            Text("Sessions appear here when Claude is working")
                .font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 130)   // fill the popover width (no empty->loaded jump)
    }
}

// MARK: - Footer

struct FooterView: View {
    @ObservedObject var store: Store
    var narrow = false   // 1-column popover (288pt)
    @State private var sound = Chime.enabled

    /// At 1 column with the stats icon shown, the 4 left icons reach past where the centered
    /// "updated" label starts, so the label moves into the gap between the icon groups instead.
    private var crowded: Bool { narrow && store.showStats }

    var body: some View {
        HStack(spacing: 2) {
            FooterIcon("arrow.clockwise", help: "Refresh") { store.refreshNow() }

            FooterIcon("circle.lefthalf.filled", help: "Theme: \(store.theme.title), click to switch") {
                let all = AppTheme.allCases
                store.theme = all[(all.firstIndex(of: store.theme)! + 1) % all.count]
            }

            FooterIcon(sound ? "speaker.wave.2.fill" : "speaker.slash.fill",
                       help: sound ? "Sound on, click to mute" : "Sound off, click to unmute") {
                sound.toggle()
                Chime.enabled = sound
            }

            if store.showStats {
                FooterIcon(store.statsStyle.symbol, help: "7-day stats: \(store.statsStyle.title), click to switch") {
                    let all = StatsStyle.allCases
                    store.statsStyle = all[(all.firstIndex(of: store.statsStyle)! + 1) % all.count]
                }
            }

            Spacer()
            if crowded {
                updatedLabel.offset(y: 1)   // undo the row's -1pt shift below
                Spacer()
            }
            // Which Claude account is logged in, for juggling several. Only its tooltip matters.
            if let email = store.accountEmail {
                FooterIcon("person.crop.circle", help: "Logged in as \(email)") {}
            }
            FooterIcon("power", help: "Quit Claude Vitals") { NSApp.terminate(nil) }
        }
        // Icons 1pt above center: the rounded window corners make an evenly padded row read as
        // bottom-heavy. Render-only, so the "updated" label below stays on the true center.
        .offset(y: -1)
        // Centered on the whole footer, not in the gap between the icon groups, unless crowded.
        .overlay {
            if !crowded { updatedLabel }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Theme.scrim)
    }

    @ViewBuilder private var updatedLabel: some View {
        if let usage = store.freshUsage {
            // Re-evaluated on open and every 15s while open, so the age is current.
            TimelineView(.periodic(from: .now, by: 15)) { ctx in
                Text("updated \(ageStr(Int(max(0, ctx.date.timeIntervalSince(usage.capturedAt)))))")
                    .font(.system(size: 10)).foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .help("Subscription usage, last fetched at "
                          + "\(usage.capturedAt.formatted(date: .omitted, time: .shortened)). "
                          + "Refreshed at most every 5 min while agents are active.")
            }
        }
    }
}

/// Borderless footer icon button with a hover highlight; `help` is its tooltip.
struct FooterIcon: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    init(_ symbol: String, help: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 26, height: 22)
                .foregroundStyle(hover ? Theme.textPrimary : Theme.textSecondary)
                .background(hover ? Theme.cardHover : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
