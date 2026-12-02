import Foundation

let STATS_FILE = VITALS_DIR.appendingPathComponent("stats.json")
/// A day is only stored once it has been over for this long, so a message stamped just before
/// midnight but written to disk just after it is still counted.
let STATS_CLOSE_GRACE: TimeInterval = 600

struct StatDay: Sendable, Equatable, Identifiable {
    let key: String
    let date: Date                                  // start of that day
    let totals: DayTotals
    var id: String { key }
}

struct WeekStats: Sendable, Equatable {
    let days: [StatDay]                             // always 7, oldest first, today last
    let complete: Bool                              // false when the scan could not read everything
    var total: DayTotals { days.reduce(into: DayTotals()) { $0.add($1.totals) } }
}

/// Every transcript under `root` (any depth: subagents and workflows nest) modified at or after `since`.
/// Nil only when the root is missing. `complete` is false when a folder below it could not be listed;
/// the files that could be listed are still returned, so one locked folder does not blank the row.
func statsFiles(root: URL, since: Date) -> (paths: [String], complete: Bool)? {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else { return nil }
    var complete = true
    guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey],
                                                  options: [], errorHandler: { _, _ in complete = false; return true })
    else { return nil }
    var out: [String] = []
    for case let url as URL in en where url.pathExtension == "jsonl" {
        if let m = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, m >= since {
            out.append(url.path)
        }
    }
    return (out, complete)
}

private struct StatsFile: Codable { let v: Int; let days: [String: DayTotals] }

func loadStats(_ url: URL) -> [String: DayTotals] {
    guard let data = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(StatsFile.self, from: data),
          f.v == STATS_VERSION else { return [:] }
    return f.days
}

func saveStats(_ days: [String: DayTotals], to url: URL) -> Bool {
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    do {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try enc.encode(StatsFile(v: STATS_VERSION, days: days)).write(to: url, options: .atomic)
        return true
    } catch { return false }
}

/// One rule for the UI and `--stats`: finished days come from the file when it has them, anything
/// missing is rescanned, today is always rescanned. A day is written only from a complete scan.
/// Returns nil when cancelled, with nothing written.
func refreshStats(parser: TranscriptParser, root: URL, file: URL, now: Date, write: Bool,
                  cancelled: () -> Bool = { false }) -> WeekStats? {
    let cal = parser.calendar
    let today = cal.startOfDay(for: now)
    let window = (0..<7).reversed().map { cal.date(byAdding: .day, value: -$0, to: today)! }
    let stored = loadStats(file)
    let missing = window.dropLast().filter { stored[dayKey($0, cal)] == nil }
    let since = missing.first ?? today

    let files = statsFiles(root: root, since: since)
    var scan: [String: DayTotals] = [:]
    var complete = files?.complete ?? false
    let paths = files?.paths ?? []
    for path in paths {
        if cancelled() { return nil }
        let r = parser.read(path: path)
        complete = complete && r.ok
        for (k, t) in r.effort.days { scan[k, default: DayTotals()].add(t) }
    }
    parser.prune(keep: Set(paths))

    var merged = stored
    if write && complete && !missing.isEmpty && now >= today.addingTimeInterval(STATS_CLOSE_GRACE) {
        for d in missing { let k = dayKey(d, cal); merged[k] = scan[k] ?? DayTotals() }
        if cancelled() { return nil }
        _ = saveStats(merged, to: file)
    }
    return WeekStats(days: window.map { d in
        let k = dayKey(d, cal)
        let useStored = d != today
        return StatDay(key: k, date: d, totals: (useStored ? stored[k] : nil) ?? scan[k] ?? DayTotals())
    }, complete: complete)
}

actor StatsCollector {
    private let parser = TranscriptParser()
    func refresh() -> WeekStats? {
        refreshStats(parser: parser, root: PROJ, file: STATS_FILE, now: Date(), write: true,
                     cancelled: { Task.isCancelled })
    }
}

/// How the popover draws the 7-day stats; the footer button cycles through these.
enum StatsStyle: String, CaseIterable {
    case row, bar, columns
    var title: String {
        switch self {
        case .row: "row"
        case .bar: "split weekly bar"
        case .columns: "columns"
        }
    }
    var symbol: String {
        switch self {
        case .row: "chart.bar.xaxis"
        case .bar: "rectangle.split.3x1.fill"
        case .columns: "chart.bar.fill"
        }
    }
}

/// One day's share of the weekly limit, for the split Weekly bar.
struct WeekSlice: Equatable {
    let day: StatDay
    let pct: Double
}

/// Splits `pct` (weekly limit used) across the days the current window covers, by each day's cost.
/// The window opens 7 days before `reset`, but stats count whole calendar days, so the first day also
/// holds usage from before the window opened, and usage from other machines or claude.ai is not in
/// local transcripts. The total is exact; the split is an estimate. Nil when there is nothing to split.
func weekSlices(_ stats: WeekStats, pct: Double, reset: Date) -> [WeekSlice]? {
    let start = reset.addingTimeInterval(-7 * 86400)
    let ds = stats.days
    let covered = ds.indices.filter { i in (i + 1 < ds.count ? ds[i + 1].date : .distantFuture) > start }.map { ds[$0] }
    let cost = covered.reduce(0) { $0 + $1.totals.cost }
    guard pct > 0, cost > 0 else { return nil }
    return covered.map { WeekSlice(day: $0, pct: pct * $0.totals.cost / cost) }
}
