import Testing
import Foundation
import SQLite3
import os
@testable import Casita

@Suite("SQLiteDatabase") @MainActor struct SQLiteDatabaseTests {
    private func tempURL() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sqltest-\(UUID().uuidString).sqlite")
    }

#if os(iOS)
    @Test("open flags pin first-unlock protection")
    func openFlagsPinProtection() {
        #expect(SQLiteDatabase.openFlags & SQLITE_OPEN_FILEPROTECTION_MASK
                == SQLITE_OPEN_FILEPROTECTION_COMPLETEUNTILFIRSTUSERAUTHENTICATION)
    }
    private struct Boom: Error {}

    private final class Recorder: Sendable {
        private let lock = OSAllocatedUnfairLock<[URL]>(initialState: [])
        var urls: [URL] { lock.withLock { $0 } }
        func append(_ url: URL) { lock.withLock { $0.append(url) } }
    }

    @Test("pin sets protection on db, and -wal/-shm only when they exist")
    func pinHitsExistingSiblingsOnly() throws {
        let url = tempURL()
        let wal = URL(fileURLWithPath: url.path + "-wal")
        let shm = URL(fileURLWithPath: url.path + "-shm")
        #expect(FileManager.default.createFile(atPath: url.path, contents: nil))
        #expect(FileManager.default.createFile(atPath: wal.path, contents: nil))
        let rec = Recorder()
        SQLiteDatabase.pinFileProtection(at: url) { rec.append($0) }
        #expect(rec.urls.map(\.path) == [url.path, wal.path])
        #expect(!rec.urls.contains(shm))

        #expect(FileManager.default.createFile(atPath: shm.path, contents: nil))
        let all = Recorder()
        SQLiteDatabase.pinFileProtection(at: url) { all.append($0) }
        #expect(all.urls.map(\.path) == [url.path, wal.path, shm.path])
    }

    @Test("pin skips everything when no file exists")
    func pinSkipsMissing() {
        let rec = Recorder()
        SQLiteDatabase.pinFileProtection(at: tempURL()) { rec.append($0) }
        #expect(rec.urls.isEmpty)
    }

    @Test("init pins the database URL")
    func initCallsPin() async throws {
        let url = tempURL()
        let rec = Recorder()
        _ = try SQLiteDatabase(url: url, pinProtection: { rec.append($0) })
        #expect(rec.urls == [url])
    }

    @Test("a throwing protection setter does not fail open")
    func throwingSetterStillOpens() async throws {
        let url = tempURL()
        let db = try SQLiteDatabase(url: url, pinProtection: {
            SQLiteDatabase.pinFileProtection(at: $0) { _ in throw Boom() }
        })
        try await db.execute("CREATE TABLE t (x INTEGER)")
        try await db.execute("INSERT INTO t VALUES (1)")
        let rows = try await db.query("SELECT x FROM t")
        #expect(rows.first?["x"]?.int == 1)
    }
#endif

    @Test("exec + query round-trips a row")
    func roundTrip() async throws {
        let db = try SQLiteDatabase(url: tempURL())
        try await db.execute("CREATE TABLE t (id TEXT PRIMARY KEY, n INTEGER)")
        try await db.execute("INSERT INTO t (id, n) VALUES (?, ?)", ["a", 7])
        let rows = try await db.query("SELECT id, n FROM t WHERE id = ?", ["a"])
        #expect(rows.count == 1)
        #expect(rows[0]["id"]?.text == "a")
        #expect(rows[0]["n"]?.int == 7)
    }

    @Test("transaction rolls back on error")
    func rollback() async throws {
        let db = try SQLiteDatabase(url: tempURL())
        try await db.execute("CREATE TABLE t (id TEXT PRIMARY KEY)")
        var threw = false
        do {
            try await db.transaction { conn in
                try conn.execute("INSERT INTO t (id) VALUES (?)", ["x"])
                try conn.execute("INSERT INTO t (id) VALUES (?)", ["x"]) // PK conflict
            }
        } catch {
            threw = true
        }
        #expect(threw, "transaction should have thrown on PK conflict")
        let rows = try await db.query("SELECT id FROM t", [])
        #expect(rows.isEmpty)
    }
}
