import Foundation
import SQLite3

public typealias Row = [String: String]
public extension Dictionary where Key == String, Value == String {
    func int(_ key: String) -> Int { Int(self[key] ?? "") ?? 0 }
    func double(_ key: String) -> Double { Double(self[key] ?? "") ?? 0 }
    func text(_ key: String) -> String { self[key] ?? "" }
}

public struct DexError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public final class Database {
    private var handle: OpaquePointer?
    public init(url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw DexError("找不到数据库：\(url.lastPathComponent)") }
        let status = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil)
        guard status == SQLITE_OK else {
            let error = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "未知错误"
            if let handle { sqlite3_close(handle) }
            handle = nil
            throw DexError("无法读取数据库：\(error)")
        }
    }
    deinit { if let handle { sqlite3_close(handle) } }

    public func query(_ sql: String, _ parameters: [String] = []) throws -> [Row] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw DexError("查询失败：\(String(cString: sqlite3_errmsg(handle)))")
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in parameters.enumerated() {
            guard sqlite3_bind_text(statement, Int32(index + 1), value, -1, transient) == SQLITE_OK else { throw DexError("查询参数无效") }
        }
        var rows: [Row] = []
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW else { throw DexError("读取失败：\(String(cString: sqlite3_errmsg(handle)))") }
            var row: Row = [:]
            for column in 0..<sqlite3_column_count(statement) {
                let name = String(cString: sqlite3_column_name(statement, column))
                if let value = sqlite3_column_text(statement, column) { row[name] = String(cString: value) }
            }
            rows.append(row)
        }
        return rows
    }
}
