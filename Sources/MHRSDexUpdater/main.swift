import AppKit
import Foundation
import Darwin
import DexCore

@main struct UpdateHelper {
    static func main() async {
        guard CommandLine.arguments.count == 2 else { exit(2) }
        let planURL = URL(fileURLWithPath: CommandLine.arguments[1])
        guard let data = try? Data(contentsOf: planURL), let plan = try? JSONDecoder().decode(UpdatePlan.self, from: data) else { exit(2) }
        var lock: Int32 = -1
        defer { if lock >= 0 { flock(lock, LOCK_UN); close(lock) } }
        do {
            try plan.validate()
            try UpdateInstaller.checkDestination(plan.destination)
            try verifyCurrentVersion(plan)
            let lockURL = plan.destination.deletingLastPathComponent().appendingPathComponent(".\(plan.destination.lastPathComponent).update.lock")
            lock = open(lockURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
            guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw DexError("另一个更新正在进行。") }
            try UpdateInstaller.validateApplication(plan.source, version: plan.version)
            try Data("ready".utf8).write(to: plan.ready, options: .atomic)
            let deadline = Date().addingTimeInterval(90)
            while kill(plan.parentPID, 0) == 0 {
                guard Date() < deadline else { throw DexError("应用尚未退出，更新已取消。原应用未改动。") }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            try verifyCurrentVersion(plan)
            let backup = try await UpdateInstaller.install(plan) { app in
                let running = try await launch(app, profile: plan.profile, completionPlan: planURL)
                do {
                    let deadline = Date().addingTimeInterval(30)
                    while (try? String(contentsOf: plan.receipt, encoding: .utf8)) != plan.version {
                        guard !running.isTerminated, Date() < deadline else { throw DexError("未收到新版启动确认。") }
                        try await Task.sleep(nanoseconds: 100_000_000)
                    }
                } catch {
                    running.terminate()
                    for _ in 0..<50 where !running.isTerminated { try? await Task.sleep(nanoseconds: 100_000_000) }
                    if !running.isTerminated { running.forceTerminate() }
                    throw error
                }
            }
            writeResult(plan, success: true, message: "已更新至 \(plan.version)", backup: backup.path)
            // The external helper and receipt remain for diagnosing failures. They are small;
            // the archive and extracted payload can be removed after a confirmed launch.
            try? FileManager.default.removeItem(at: plan.directory.appendingPathComponent("update.zip"))
            try? FileManager.default.removeItem(at: plan.directory.appendingPathComponent("Extracted"))
        } catch {
            writeResult(plan, success: false, message: error.localizedDescription)
            if kill(plan.parentPID, 0) != 0 {
                _ = try? await launch(plan.destination, profile: plan.profile)
                await MainActor.run {
                    let alert = NSAlert(); alert.messageText = "更新未完成"
                    alert.informativeText = error.localizedDescription + "\n个人数据备份保存在个人数据目录的 Update Backups 中。"
                    alert.addButton(withTitle: "好"); alert.runModal()
                }
            }
            exit(1)
        }
    }
    static func verifyCurrentVersion(_ plan: UpdatePlan) throws {
        let data = try Data(contentsOf: plan.destination.appendingPathComponent("Contents/Info.plist"))
        let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard info?["CFBundleShortVersionString"] as? String == plan.currentVersion,
              info?["CFBundleIdentifier"] as? String == UpdateInstaller.bundleIdentifier else {
            throw DexError("应用文件已发生变化，请退出并重新打开应用后再检查更新。")
        }
    }
    @MainActor static func launch(_ app: URL, profile: URL, completionPlan: URL? = nil) async throws -> NSRunningApplication {
        let config = NSWorkspace.OpenConfiguration(); config.createsNewApplicationInstance = true
        config.arguments = ["--profile", profile.path] + (completionPlan.map { ["--complete-update", $0.path] } ?? [])
        return try await NSWorkspace.shared.openApplication(at: app, configuration: config)
    }
    static func writeResult(_ plan: UpdatePlan, success: Bool, message: String, backup: String = "") {
        let result: [String: Any] = ["success": success, "version": plan.version, "message": message, "backup": backup]
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) { try? data.write(to: plan.result, options: .atomic) }
    }
}
