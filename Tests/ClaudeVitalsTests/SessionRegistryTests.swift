import XCTest
@testable import ClaudeVitals

final class SessionRegistryTests: XCTestCase {
    private var tmp: URL!

    override func setUp() {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("vitals-registry-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: tmp) }

    private func write(_ name: String, _ body: String, in dir: URL? = nil) {
        try? Data(body.utf8).write(to: (dir ?? tmp).appendingPathComponent(name))
    }

    private func entry(startedAt: Double?) -> RegistryEntry {
        RegistryEntry(pid: 7, sessionId: "s1", cwd: "/work/repo", startedAt: startedAt)
    }

    // MARK: readRegistry

    func testMissingDirectoryReturnsEmpty() {
        XCTAssertEqual(readRegistry(dir: tmp.appendingPathComponent("absent")), [])
    }

    func testEmptyDirectoryReturnsEmpty() {
        XCTAssertEqual(readRegistry(dir: tmp), [])
    }

    func testDecodesKnownFieldsAndIgnoresUnknown() {
        write("42.json", #"{"pid":42,"sessionId":"s1","cwd":"/r","startedAt":1000,"status":"busy","future":{"x":1}}"#)
        XCTAssertEqual(readRegistry(dir: tmp), [RegistryEntry(pid: 42, sessionId: "s1", cwd: "/r", startedAt: 1000, status: "busy")])
    }

    func testSkipsBrokenEntriesAndNonJsonFiles() {
        write("1.json", #"{"pid":1,"sessionId":"ok","cwd":"/r"}"#)   // startedAt is optional
        write("2.json", #"{"pid":2,"cwd":"/r"}"#)                     // no sessionId -> skipped
        write("3.json", "not json")
        write("1.abc.key", "secret")                                  // sibling key files are not entries
        XCTAssertEqual(readRegistry(dir: tmp), [RegistryEntry(pid: 1, sessionId: "ok", cwd: "/r", startedAt: nil)])
    }

    // MARK: isLiveEntry

    func testDeadPidIsNotLive() {
        XCTAssertFalse(isLiveEntry(entry(startedAt: 1_000_000), startTime: { _ in nil }))
    }

    func testProcessStartedJustBeforeSessionIsLive() {
        XCTAssertTrue(isLiveEntry(entry(startedAt: 1_000_000), startTime: { _ in Date(timeIntervalSince1970: 999.5) }))
    }

    func testProcessStartedAfterSessionIsAReusedPid() {
        let reused = Date(timeIntervalSince1970: 1000 + PID_REUSE_SKEW_S + 1)
        XCTAssertFalse(isLiveEntry(entry(startedAt: 1_000_000), startTime: { _ in reused }))
    }

    func testMissingStartedAtTrustsARunningPid() {
        XCTAssertTrue(isLiveEntry(entry(startedAt: nil), startTime: { _ in Date() }))
    }

    func testProcessStartTimeOfSelfAndOfMissingPid() {
        XCTAssertNotNil(processStartTime(getpid()))
        XCTAssertNil(processStartTime(999_999))   // above the macOS pid ceiling, so it never exists
    }

    // MARK: transcriptPath

    func testTranscriptPathPrefersTheProjectDirDerivedFromCwd() {
        let derived = tmp.appendingPathComponent(encodeRepo("/work/repo"))
        let other = tmp.appendingPathComponent("-aaa-sorts-first")   // also holds s1.jsonl; must not win
        for dir in [derived, other] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            write("s1.jsonl", "", in: dir)
        }
        XCTAssertEqual(transcriptPath(for: entry(startedAt: nil), projects: tmp),
                       derived.appendingPathComponent("s1.jsonl").path)
    }

    func testTranscriptPathFallsBackToSessionIdSearch() {
        let dir = tmp.appendingPathComponent("-some-other-project")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        write("s1.jsonl", "", in: dir)
        XCTAssertEqual(transcriptPath(for: entry(startedAt: nil), projects: tmp),
                       dir.appendingPathComponent("s1.jsonl").path)
    }

    func testTranscriptPathIsNilBeforeTheTranscriptExists() {
        XCTAssertNil(transcriptPath(for: entry(startedAt: nil), projects: tmp))
    }

    // MARK: dropIdeLeftovers

    private func ide(_ pid: Int32, _ at: Double, _ status: String = "idle", _ ep: String = "claude-vscode") -> RegistryEntry {
        RegistryEntry(pid: pid, sessionId: "s\(pid)", cwd: "/r", startedAt: 0, status: status, entrypoint: ep, updatedAt: at)
    }

    func testOnlyNewestIdleEditorSessionPerWindowStays() {
        let hosts: [Int32: Int32] = [10: 1, 11: 1, 20: 2]
        let kept = dropIdeLeftovers([ide(10, 100), ide(11, 300), ide(20, 10)], parent: { hosts[$0] })
        XCTAssertEqual(kept.map(\.pid).sorted(), [11, 20])
    }

    func testBusyEditorSessionAndTerminalSessionsAreKept() {
        let hosts: [Int32: Int32] = [10: 1, 11: 1, 12: 1, 30: 1]
        let kept = dropIdeLeftovers([ide(10, 100, "busy"), ide(11, 50, "shell"), ide(12, 300), ide(30, 1, "idle", "cli")],
                                    parent: { hosts[$0] })
        XCTAssertEqual(kept.map(\.pid).sorted(), [10, 11, 12, 30])
    }

    func testDecodesEntrypointAndUpdatedAt() {
        write("5.json", #"{"pid":5,"sessionId":"s5","cwd":"/r","entrypoint":"claude-vscode","updatedAt":5000}"#)
        let e = readRegistry(dir: tmp).first
        XCTAssertEqual(e?.entrypoint, "claude-vscode")
        XCTAssertEqual(e?.updatedAt, 5000)
    }
}
