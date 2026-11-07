import Foundation
import SQLite3

// MARK: - 同步（方案 B：共享文件夹）
//
// 思路：每台设备的数据始终在本地 SQLite 里；同步只是在设备之间交换「变更记录」。
//
// 共享文件夹（通常放在 iCloud 云盘里，可在访达中共享给同事）的结构：
//
//   TimeNote 同步/
//     devices/<设备编号>/info.json                 设备名称、最近同步时间
//     devices/<设备编号>/journal-20261107.jsonl    这台设备的变更记录（只追加，只有它自己写）
//     media/attachments/<项目>/...                 附件与录音文件（相对路径与本地一致）
//
// 每台设备只写自己的变更文件，读别人的，所以多人同时使用也不会把同一个文件写坏。
// 同一条记录被多处修改时，以变更时间最晚的为准（last-writer-wins）。
//
// 本地变更由数据库触发器写入 sync_outbox（仅在开启同步后），因此业务代码不需要改动。
// 以后换成 iCloud（CloudKit）时，只需要替换「交换变更」这一层，本地数据与界面不变。

/// 参与同步的表，顺序即依赖顺序（先父后子）
enum SyncTable: String, CaseIterable, Sendable {
    case projects
    case tabs
    case logEntries = "log_entries"
    case attachments
    case recordings
    case transcriptSegments = "transcript_segments"

    var priority: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }

    /// 带文件的表：relative_path 指向数据目录下的文件
    var hasMedia: Bool {
        self == .attachments || self == .recordings
    }
}

/// 一个字段的值
enum SyncValue: Codable, Equatable, Sendable {
    case text(String)
    case integer(Int64)
    case real(Double)
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Int64.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .real(value)
        } else {
            self = .text(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .real(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    var sqliteValue: SQLiteValue {
        switch self {
        case .text(let value): return .text(value)
        case .integer(let value): return .int64(value)
        case .real(let value): return .double(value)
        case .null: return .null
        }
    }

    var stringValue: String? {
        if case .text(let value) = self { return value }
        return nil
    }
}

/// 一条变更记录（变更文件里的一行 JSON）
struct SyncEvent: Codable, Equatable, Sendable {
    enum Operation: String, Codable, Sendable {
        case upsert
        case delete
    }

    var v = 1
    let device: String
    /// 变更时间（ISO 8601，毫秒），用于判断谁更新
    let at: String
    let table: String
    let id: String
    let op: Operation
    let row: [String: SyncValue]?
}

// MARK: - 数据库中的同步状态

extension SQLiteDatabase {
    /// 同步用的表与触发器（只新增，不改动业务表）
    func createSyncSchema() throws {
        try execute(
            """
            CREATE TABLE IF NOT EXISTS sync_outbox (
              seq INTEGER PRIMARY KEY AUTOINCREMENT,
              table_name TEXT NOT NULL,
              row_id TEXT NOT NULL,
              op TEXT NOT NULL,
              changed_at TEXT NOT NULL
            );
            """
        )
        try execute(
            """
            CREATE TABLE IF NOT EXISTS sync_versions (
              table_name TEXT NOT NULL,
              row_id TEXT NOT NULL,
              version TEXT NOT NULL,
              device TEXT NOT NULL,
              deleted INTEGER NOT NULL DEFAULT 0,
              PRIMARY KEY (table_name, row_id)
            );
            """
        )
        try execute(
            """
            CREATE TABLE IF NOT EXISTS sync_cursors (
              device_id TEXT NOT NULL,
              file_name TEXT NOT NULL,
              byte_offset INTEGER NOT NULL,
              PRIMARY KEY (device_id, file_name)
            );
            """
        )
        try execute(
            """
            CREATE TABLE IF NOT EXISTS sync_pending (
              seq INTEGER PRIMARY KEY AUTOINCREMENT,
              payload TEXT NOT NULL
            );
            """
        )

        // 只有 app_meta.sync_capture = '1'（已开启同步、且不是在应用别人的变更）时才记录
        let condition = "(SELECT value FROM app_meta WHERE key = 'sync_capture') = '1'"
        let now = "strftime('%Y-%m-%dT%H:%M:%fZ', 'now')"
        for table in SyncTable.allCases {
            let name = table.rawValue
            try execute(
                """
                CREATE TRIGGER IF NOT EXISTS sync_\(name)_insert AFTER INSERT ON \(name)
                WHEN \(condition)
                BEGIN
                  INSERT INTO sync_outbox (table_name, row_id, op, changed_at) VALUES ('\(name)', NEW.id, 'upsert', \(now));
                END;
                """
            )
            try execute(
                """
                CREATE TRIGGER IF NOT EXISTS sync_\(name)_update AFTER UPDATE ON \(name)
                WHEN \(condition)
                BEGIN
                  INSERT INTO sync_outbox (table_name, row_id, op, changed_at) VALUES ('\(name)', NEW.id, 'upsert', \(now));
                END;
                """
            )
            try execute(
                """
                CREATE TRIGGER IF NOT EXISTS sync_\(name)_delete AFTER DELETE ON \(name)
                WHEN \(condition)
                BEGIN
                  INSERT INTO sync_outbox (table_name, row_id, op, changed_at) VALUES ('\(name)', OLD.id, 'delete', \(now));
                END;
                """
            )
        }
    }

    // MARK: 元信息

    func metaValue(_ key: String) throws -> String? {
        try query("SELECT value FROM app_meta WHERE key = ? LIMIT 1", bindings: [.text(key)]) { $0.text(at: 0) }.first
    }

    func setMetaValue(_ key: String, _ value: String?) throws {
        if let value {
            try execute(
                "INSERT INTO app_meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                bindings: [.text(key), .text(value)]
            )
        } else {
            try execute("DELETE FROM app_meta WHERE key = ?", bindings: [.text(key)])
        }
    }

    /// 本机的设备编号（第一次调用时生成）
    func syncDeviceID() throws -> String {
        if let existing = try metaValue("sync_device_id"), existing.isEmpty == false {
            return existing
        }
        let id = UUID().uuidString
        try setMetaValue("sync_device_id", id)
        return id
    }

    var isSyncCaptureEnabled: Bool {
        (try? metaValue("sync_capture")) == "1"
    }

    func setSyncCaptureEnabled(_ enabled: Bool) throws {
        try setMetaValue("sync_capture", enabled ? "1" : "0")
    }

    // MARK: 待发送的本地变更

    struct OutboxItem: Equatable {
        let seq: Int64
        let table: String
        let rowID: String
        let op: SyncEvent.Operation
        let changedAt: String
    }

    func syncOutbox(limit: Int = 2000) throws -> [OutboxItem] {
        try query(
            "SELECT seq, table_name, row_id, op, changed_at FROM sync_outbox ORDER BY seq ASC LIMIT ?",
            bindings: [.int(limit)]
        ) { statement in
            OutboxItem(
                seq: statement.int64(at: 0),
                table: statement.text(at: 1),
                rowID: statement.text(at: 2),
                op: SyncEvent.Operation(rawValue: statement.text(at: 3)) ?? .upsert,
                changedAt: statement.text(at: 4)
            )
        }
    }

    func clearSyncOutbox(throughSeq seq: Int64) throws {
        try execute("DELETE FROM sync_outbox WHERE seq <= ?", bindings: [.int64(seq)])
    }

    func clearSyncOutbox() throws {
        try execute("DELETE FROM sync_outbox")
    }

    /// 把所有现有数据放进待发送列表（开启同步时，让别的设备拿到已有数据）
    func enqueueFullSnapshot() throws {
        try performTransaction {
            for table in SyncTable.allCases {
                try execute(
                    """
                    INSERT INTO sync_outbox (table_name, row_id, op, changed_at)
                    SELECT '\(table.rawValue)', id, 'upsert', updated_at FROM \(table.rawValue)
                    """.replacingOccurrences(
                        of: "updated_at FROM transcript_segments",
                        with: "created_at FROM transcript_segments"
                    )
                )
            }
        }
    }

    // MARK: 通用行读写

    func syncColumns(of table: SyncTable) throws -> Set<String> {
        Set(try query("PRAGMA table_info(\(table.rawValue))") { $0.text(at: 1) })
    }

    func syncRow(table: SyncTable, id: String) throws -> [String: SyncValue]? {
        try query("SELECT * FROM \(table.rawValue) WHERE id = ? LIMIT 1", bindings: [.text(id)]) { statement in
            var row: [String: SyncValue] = [:]
            let count = sqlite3_column_count(statement.raw)
            for index in 0..<count {
                let name = String(cString: sqlite3_column_name(statement.raw, index))
                switch sqlite3_column_type(statement.raw, index) {
                case SQLITE_INTEGER:
                    row[name] = .integer(sqlite3_column_int64(statement.raw, index))
                case SQLITE_FLOAT:
                    row[name] = .real(sqlite3_column_double(statement.raw, index))
                case SQLITE_NULL:
                    row[name] = .null
                default:
                    row[name] = .text(statement.text(at: index))
                }
            }
            return row
        }.first
    }

    /// 写入（或更新）一行；只写本地表里存在的字段，兼容以后新增字段的版本
    func syncUpsert(table: SyncTable, row: [String: SyncValue], knownColumns: Set<String>) throws {
        let columns = row.keys.filter { knownColumns.contains($0) }.sorted()
        guard columns.contains("id") else { return }
        let placeholders = Array(repeating: "?", count: columns.count).joined(separator: ", ")
        let updates = columns.filter { $0 != "id" }.map { "\($0) = excluded.\($0)" }.joined(separator: ", ")
        let sql = """
            INSERT INTO \(table.rawValue) (\(columns.joined(separator: ", "))) VALUES (\(placeholders))
            ON CONFLICT(id) DO \(updates.isEmpty ? "NOTHING" : "UPDATE SET \(updates)")
            """
        try execute(sql, bindings: columns.map { row[$0]?.sqliteValue ?? .null })
    }

    func syncDelete(table: SyncTable, id: String) throws {
        try execute("DELETE FROM \(table.rawValue) WHERE id = ?", bindings: [.text(id)])
    }

    // MARK: 版本（谁最后改的）

    func syncVersion(table: String, id: String) throws -> (version: String, device: String, deleted: Bool)? {
        try query(
            "SELECT version, device, deleted FROM sync_versions WHERE table_name = ? AND row_id = ? LIMIT 1",
            bindings: [.text(table), .text(id)]
        ) { ($0.text(at: 0), $0.text(at: 1), $0.int(at: 2) == 1) }.first
    }

    func setSyncVersion(table: String, id: String, version: String, device: String, deleted: Bool) throws {
        try execute(
            """
            INSERT INTO sync_versions (table_name, row_id, version, device, deleted) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(table_name, row_id) DO UPDATE SET version = excluded.version, device = excluded.device, deleted = excluded.deleted
            """,
            bindings: [.text(table), .text(id), .text(version), .text(device), .int(deleted ? 1 : 0)]
        )
    }

    // MARK: 读取进度与暂存

    func syncCursor(device: String, file: String) throws -> UInt64 {
        UInt64(try query(
            "SELECT byte_offset FROM sync_cursors WHERE device_id = ? AND file_name = ?",
            bindings: [.text(device), .text(file)]
        ) { $0.int64(at: 0) }.first ?? 0)
    }

    func setSyncCursor(device: String, file: String, offset: UInt64) throws {
        try execute(
            """
            INSERT INTO sync_cursors (device_id, file_name, byte_offset) VALUES (?, ?, ?)
            ON CONFLICT(device_id, file_name) DO UPDATE SET byte_offset = excluded.byte_offset
            """,
            bindings: [.text(device), .text(file), .int64(Int64(offset))]
        )
    }

    func syncPendingEvents() throws -> [(seq: Int64, payload: String)] {
        try query("SELECT seq, payload FROM sync_pending ORDER BY seq ASC") { ($0.int64(at: 0), $0.text(at: 1)) }
    }

    func addSyncPending(_ payload: String) throws {
        try execute("INSERT INTO sync_pending (payload) VALUES (?)", bindings: [.text(payload)])
    }

    func removeSyncPending(seq: Int64) throws {
        try execute("DELETE FROM sync_pending WHERE seq = ?", bindings: [.int64(seq)])
    }

    /// 本机是否只有一个「刚安装时自动建的空项目」（没有场记、没有文本内容、没有附件和录音），返回它的编号
    func pristineDefaultProjectID() throws -> String? {
        let projects: [(String, String)] = try query("SELECT id, title FROM projects") { ($0.text(at: 0), $0.text(at: 1)) }
        guard projects.count == 1, let (id, title) = projects.first, title == "未命名项目" else { return nil }
        let content: [Int] = try query(
            """
            SELECT (SELECT COUNT(*) FROM log_entries WHERE project_id = ?1)
                 + (SELECT COUNT(*) FROM tabs WHERE project_id = ?1 AND body != '')
                 + (SELECT COUNT(*) FROM attachments WHERE project_id = ?1)
                 + (SELECT COUNT(*) FROM recordings WHERE project_id = ?1)
            """,
            bindings: [.text(id)]
        ) { $0.int(at: 0) }
        return content.first == 0 ? id : nil
    }

    /// 有文件、但本地还没有文件的记录（等待从共享文件夹取回）
    func syncMediaPaths(table: SyncTable) throws -> [String] {
        guard table.hasMedia else { return [] }
        let extra = table == .recordings ? " WHERE status != 'recording'" : ""
        return try query("SELECT relative_path FROM \(table.rawValue)\(extra)") { $0.text(at: 0) }
    }
}

// MARK: - 同步引擎

struct SyncStatus: Equatable {
    var isEnabled = false
    var folderPath: String?
    var lastSyncAt: Date?
    var lastError: String?
    /// 共享文件夹里其他设备（名称）
    var otherDevices: [String] = []
    var isSyncing = false
}

struct SyncPassResult: Equatable {
    var sent = 0
    var received = 0
    var mediaCopied = 0
}

/// 共享文件夹同步：把本地变更写进自己的变更文件，读取别的设备的变更合并到本地，并同步录音与附件文件。
@MainActor
final class SyncEngine {
    private let database: SQLiteDatabase
    /// 本地数据目录（附件、录音的相对路径以它为根）
    private let dataRoot: URL
    private let deviceName: String
    private let fileManager = FileManager.default
    private var columnCache: [SyncTable: Set<String>] = [:]

    private(set) var folder: URL?
    let deviceID: String

    init(database: SQLiteDatabase, dataRoot: URL, deviceName: String? = nil) throws {
        self.database = database
        self.dataRoot = dataRoot
        self.deviceName = deviceName ?? Platform.deviceName
        self.deviceID = try database.syncDeviceID()
        if database.isSyncCaptureEnabled, let path = try database.metaValue("sync_folder"), path.isEmpty == false {
            folder = URL(fileURLWithPath: path, isDirectory: true)
        }
    }

    var isEnabled: Bool { folder != nil }

    /// 重新接上已开启的同步文件夹（iPhone 上每次启动都要通过书签重新获得访问权限）
    func resume(folder: URL) {
        self.folder = folder
    }

    /// 开启同步：记住文件夹，把已有数据加入待发送
    func enable(folder: URL) throws {
        let devicesDirectory = folder.appendingPathComponent("devices", isDirectory: true)
        try fileManager.createDirectory(at: devicesDirectory, withIntermediateDirectories: true)
        // 加入一个已经有其他设备的同步文件夹时，本机刚安装自动建的空项目就不必同步出去了
        let others = ((try? fileManager.contentsOfDirectory(atPath: devicesDirectory.path)) ?? [])
            .filter { $0 != deviceID && $0.hasPrefix(".") == false }
        if others.isEmpty == false, let pristine = try database.pristineDefaultProjectID() {
            try database.setSyncCaptureEnabled(false)
            try database.deleteProject(id: pristine)
        }
        try database.setMetaValue("sync_folder", folder.path)
        try database.setSyncCaptureEnabled(true)
        try database.clearSyncOutbox()
        try database.enqueueFullSnapshot()
        self.folder = folder
    }

    /// 停止同步：本地数据保留，不再记录和交换变更
    func disable() throws {
        try database.setSyncCaptureEnabled(false)
        try database.setMetaValue("sync_folder", nil)
        try database.clearSyncOutbox()
        folder = nil
    }

    // MARK: 一次完整同步

    @discardableResult
    func syncNow() throws -> SyncPassResult {
        guard let folder else { return SyncPassResult() }
        var result = SyncPassResult()
        result.sent = try sendLocalChanges(to: folder)
        result.received = try receiveRemoteChanges(from: folder)
        result.mediaCopied = pullMissingMedia(from: folder)
        try writeDeviceInfo(in: folder)
        return result
    }

    /// 其他设备的名称（来自各自的 info.json）
    func otherDeviceNames() -> [String] {
        guard let folder else { return [] }
        let devicesDirectory = folder.appendingPathComponent("devices", isDirectory: true)
        let entries = (try? fileManager.contentsOfDirectory(at: devicesDirectory, includingPropertiesForKeys: nil)) ?? []
        return entries.compactMap { directory -> String? in
            guard directory.lastPathComponent != deviceID, directory.hasDirectoryPath || isDirectory(directory) else { return nil }
            let info = directory.appendingPathComponent("info.json")
            guard
                let data = try? Data(contentsOf: info),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return directory.lastPathComponent.prefix(8).description }
            return object["name"] as? String
        }.sorted()
    }

    // MARK: 发送

    private func sendLocalChanges(to folder: URL) throws -> Int {
        let outbox = try database.syncOutbox()
        guard let lastSeq = outbox.last?.seq else { return 0 }

        // 同一行多次变更只发最后状态
        var latest: [String: SQLiteDatabase.OutboxItem] = [:]
        var order: [String] = []
        for item in outbox {
            let key = item.table + "/" + item.rowID
            if latest[key] == nil { order.append(key) }
            latest[key] = item
        }

        var lines: [String] = []
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        for key in order {
            guard let item = latest[key], let table = SyncTable(rawValue: item.table) else { continue }
            var event: SyncEvent
            if item.op == .upsert, let row = try database.syncRow(table: table, id: item.rowID) {
                event = SyncEvent(device: deviceID, at: item.changedAt, table: item.table, id: item.rowID, op: .upsert, row: row)
                if table.hasMedia, let path = row["relative_path"]?.stringValue {
                    let isRecordingInProgress = table == .recordings && row["status"]?.stringValue == "recording"
                    if isRecordingInProgress == false {
                        copyMedia(relativePath: path, toFolder: folder)
                    }
                }
            } else {
                event = SyncEvent(device: deviceID, at: item.changedAt, table: item.table, id: item.rowID, op: .delete, row: nil)
            }
            try database.setSyncVersion(table: item.table, id: item.rowID, version: event.at, device: deviceID, deleted: event.op == .delete)
            let data = try encoder.encode(event)
            lines.append(String(decoding: data, as: UTF8.self))
        }

        try appendToJournal(lines, in: folder)
        try database.clearSyncOutbox(throughSeq: lastSeq)
        return lines.count
    }

    private func journalDirectory(in folder: URL, device: String) -> URL {
        folder.appendingPathComponent("devices", isDirectory: true).appendingPathComponent(device, isDirectory: true)
    }

    private func appendToJournal(_ lines: [String], in folder: URL) throws {
        guard lines.isEmpty == false else { return }
        let directory = journalDirectory(in: folder, device: deviceID)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd"
        let file = directory.appendingPathComponent("journal-\(formatter.string(from: .now)).jsonl")
        let payload = Data((lines.joined(separator: "\n") + "\n").utf8)
        if fileManager.fileExists(atPath: file.path) {
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: payload)
        } else {
            try payload.write(to: file, options: .atomic)
        }
    }

    private func writeDeviceInfo(in folder: URL) throws {
        let directory = journalDirectory(in: folder, device: deviceID)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "name": deviceName,
            "platform": Platform.platformName,
            "app": AppInfo.version,
            "lastSync": TimeFormats.iso8601String(from: .now),
        ]
        let data = try JSONSerialization.data(withJSONObject: info, options: [.sortedKeys])
        try data.write(to: directory.appendingPathComponent("info.json"), options: .atomic)
    }

    // MARK: 接收

    private func receiveRemoteChanges(from folder: URL) throws -> Int {
        var events: [(event: SyncEvent, pendingSeq: Int64?)] = []
        let decoder = JSONDecoder()

        // 上次因为缺少上级记录（例如项目还没到）而暂存的变更
        for pending in try database.syncPendingEvents() {
            if let event = try? decoder.decode(SyncEvent.self, from: Data(pending.payload.utf8)) {
                events.append((event, pending.seq))
            } else {
                try database.removeSyncPending(seq: pending.seq)
            }
        }

        let devicesDirectory = folder.appendingPathComponent("devices", isDirectory: true)
        let deviceDirectories = (try? fileManager.contentsOfDirectory(at: devicesDirectory, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for directory in deviceDirectories where directory.lastPathComponent != deviceID && isDirectory(directory) {
            let device = directory.lastPathComponent
            for file in journalFiles(in: directory) {
                let offset = try database.syncCursor(device: device, file: file.lastPathComponent)
                guard let (data, newOffset) = readCompleteLines(of: file, from: offset) else { continue }
                for line in data.split(separator: UInt8(ascii: "\n")) where line.isEmpty == false {
                    if let event = try? decoder.decode(SyncEvent.self, from: Data(line)), event.device != deviceID {
                        events.append((event, nil))
                    }
                }
                try database.setSyncCursor(device: device, file: file.lastPathComponent, offset: newOffset)
            }
        }
        guard events.isEmpty == false else { return 0 }

        // 按时间顺序应用；同一时刻先父后子（删除则先子后父）
        let sorted = events.sorted { lhs, rhs in
            if lhs.event.at != rhs.event.at { return lhs.event.at < rhs.event.at }
            let left = SyncTable(rawValue: lhs.event.table)?.priority ?? 0
            let right = SyncTable(rawValue: rhs.event.table)?.priority ?? 0
            return lhs.event.op == .delete ? left > right : left < right
        }

        var applied = 0
        let encoder = JSONEncoder()
        try database.setSyncCaptureEnabled(false)
        defer { try? database.setSyncCaptureEnabled(true) }
        for item in sorted {
            do {
                if try apply(item.event) { applied += 1 }
                if let seq = item.pendingSeq { try database.removeSyncPending(seq: seq) }
            } catch {
                // 多半是上级记录还没同步过来（外键约束），先暂存，下次再试
                if item.pendingSeq == nil, let data = try? encoder.encode(item.event) {
                    try database.addSyncPending(String(decoding: data, as: UTF8.self))
                }
            }
        }
        return applied
    }

    /// 应用一条别的设备的变更；返回是否真正改动了本地数据
    private func apply(_ event: SyncEvent) throws -> Bool {
        guard let table = SyncTable(rawValue: event.table) else { return false }
        if let local = try database.syncVersion(table: event.table, id: event.id) {
            // 本地版本更新（或同一时刻、设备编号更大）就忽略
            if local.version > event.at || (local.version == event.at && local.device >= event.device) {
                return false
            }
        }

        return try database.performTransaction {
            switch event.op {
            case .upsert:
                guard let row = event.row else { return false }
                try database.syncUpsert(table: table, row: row, knownColumns: try columns(of: table))
            case .delete:
                let existing = try database.syncRow(table: table, id: event.id)
                try database.syncDelete(table: table, id: event.id)
                removeLocalMedia(table: table, id: event.id, row: existing)
            }
            try database.setSyncVersion(table: event.table, id: event.id, version: event.at, device: event.device, deleted: event.op == .delete)
            return true
        }
    }

    private func columns(of table: SyncTable) throws -> Set<String> {
        if let cached = columnCache[table] { return cached }
        let columns = try database.syncColumns(of: table)
        columnCache[table] = columns
        return columns
    }

    // MARK: 文件读取

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// 设备目录下的变更文件；iCloud 尚未下载的（.xxx.icloud 占位文件）会先请求下载
    private func journalFiles(in directory: URL) -> [URL] {
        let entries = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var files: [URL] = []
        for entry in entries {
            let name = entry.lastPathComponent
            if name.hasPrefix("journal-"), name.hasSuffix(".jsonl") {
                files.append(entry)
            } else if name.hasPrefix(".journal-"), name.hasSuffix(".jsonl.icloud") {
                let realName = String(name.dropFirst().dropLast(".icloud".count))
                try? fileManager.startDownloadingUbiquitousItem(at: directory.appendingPathComponent(realName))
            }
        }
        return files.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// 从 offset 开始读到最后一个换行符为止（不完整的最后一行留到下次）
    private func readCompleteLines(of file: URL, from offset: UInt64) -> (Data, UInt64)? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size > offset else { return nil }
        try? handle.seek(toOffset: offset)
        guard let data = try? handle.read(upToCount: Int(size - offset)),
              let lastNewline = data.lastIndex(of: UInt8(ascii: "\n"))
        else { return nil }
        let complete = data[data.startIndex...lastNewline]
        return (Data(complete), offset + UInt64(complete.count))
    }

    // MARK: 录音与附件文件

    private func copyMedia(relativePath: String, toFolder folder: URL) {
        let source = dataRoot.appendingPathComponent(relativePath)
        let target = folder.appendingPathComponent("media", isDirectory: true).appendingPathComponent(relativePath)
        guard fileManager.fileExists(atPath: source.path) else { return }
        if let existing = try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           let local = try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           existing == local {
            return
        }
        try? fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fileManager.removeItem(at: target)
        try? fileManager.copyItem(at: source, to: target)
    }

    /// 本地缺少的录音与附件文件，从共享文件夹取回；返回取回的数量
    private func pullMissingMedia(from folder: URL) -> Int {
        var copied = 0
        for table in SyncTable.allCases where table.hasMedia {
            for path in (try? database.syncMediaPaths(table: table)) ?? [] {
                let local = dataRoot.appendingPathComponent(path)
                guard fileManager.fileExists(atPath: local.path) == false else { continue }
                let shared = folder.appendingPathComponent("media", isDirectory: true).appendingPathComponent(path)
                if fileManager.fileExists(atPath: shared.path) {
                    try? fileManager.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if (try? fileManager.copyItem(at: shared, to: local)) != nil {
                        copied += 1
                    }
                } else {
                    // 可能是 iCloud 还没下载到本机的占位文件
                    try? fileManager.startDownloadingUbiquitousItem(at: shared)
                }
            }
        }
        return copied
    }

    private func removeLocalMedia(table: SyncTable, id: String, row: [String: SyncValue]?) {
        if table == .projects {
            try? fileManager.removeItem(at: dataRoot.appendingPathComponent("attachments", isDirectory: true).appendingPathComponent(id, isDirectory: true))
        } else if table.hasMedia, let path = row?["relative_path"]?.stringValue {
            try? fileManager.removeItem(at: dataRoot.appendingPathComponent(path))
        }
    }
}
