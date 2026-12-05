import Foundation
import Darwin

public enum UpdateInstaller {
    public static let bundleIdentifier = "app.phoenix.mhrsdex.mac"
    public static let appName = "MHRS Dex Mac.app"
    public static func tool(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process(); process.executableURL = URL(fileURLWithPath: executable); process.arguments = arguments
        let pipe = Pipe(); process.standardOutput = pipe; process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0 else { throw DexError("更新验证失败：\(output.prefix(600))") }
        return output
    }
    public static func validateArchivePaths(_ paths: [String], details: String) throws {
        guard !paths.isEmpty, paths.count < 30000, paths.allSatisfy({ path in
            path.hasPrefix(appName + "/") && !path.contains("\\") &&
            !path.split(separator: "/", omittingEmptySubsequences: false).contains("..") &&
            !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        }), !details.split(whereSeparator: \.isNewline).contains(where: { line in
            // Our bundles contain regular files and directories, never links or devices.
            guard let first = line.first else { return false }
            return "lbcps".contains(first) && line.count > 10 && line.dropFirst().prefix(9).allSatisfy { "rwxstST-".contains($0) }
        }) else { throw DexError("安装包包含异常路径或链接，已停止更新。") }
    }
    public static func unpack(_ archive: URL, in directory: URL, version: String) throws -> URL {
        let paths = try tool("/usr/bin/zipinfo", ["-1", archive.path]).split(whereSeparator: \.isNewline).map(String.init)
        let details = try tool("/usr/bin/zipinfo", ["-l", archive.path])
        try validateArchivePaths(paths, details: details)
        let totals = try tool("/usr/bin/zipinfo", ["-t", archive.path])
        guard let range = totals.range(of: "[0-9]+ bytes uncompressed", options: .regularExpression),
              let size = Int64(totals[range].split(separator: " ")[0]), size <= 1024 * 1024 * 1024 else {
            throw DexError("安装包解压大小异常，已停止更新。")
        }
        let output = directory.appendingPathComponent("Extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
        _ = try tool("/usr/bin/ditto", ["-x", "-k", "--norsrc", "--noextattr", archive.path, output.path])
        let app = output.appendingPathComponent(appName)
        try validateApplication(app, version: version)
        return app
    }
    public static func validateApplication(_ app: URL, version: String) throws {
        let fm = FileManager.default
        guard let files = fm.enumerator(at: app, includingPropertiesForKeys: [.isSymbolicLinkKey]) else { throw DexError("找不到更新后的应用。") }
        for case let file as URL in files {
            guard try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw DexError("更新应用包含异常链接。") }
        }
        let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")), format: nil) as? [String: Any]
        guard info?["CFBundleIdentifier"] as? String == bundleIdentifier,
              info?["CFBundleShortVersionString"] as? String == version,
              info?["CFBundleExecutable"] as? String == "MHRSDexMac",
              AppVersion(version) != nil else { throw DexError("安装包的应用标识或版本与 Release 不一致。") }
        let minimumParts = (info?["LSMinimumSystemVersion"] as? String ?? "14.0").split(separator: ".", omittingEmptySubsequences: false)
        let minimum = minimumParts.compactMap { Int($0) }
        guard !minimum.isEmpty, minimum.count <= 3, minimum.count == minimumParts.count, minimum.allSatisfy({ $0 >= 0 }),
              ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: minimum[0], minorVersion: minimum.count > 1 ? minimum[1] : 0, patchVersion: minimum.count > 2 ? minimum[2] : 0)) else { throw DexError("该版本需要更高版本的 macOS。") }
        let binary = app.appendingPathComponent("Contents/MacOS/MHRSDexMac")
        guard fm.isExecutableFile(atPath: binary.path), try isARM64Executable(binary) else { throw DexError("安装包不支持此 Mac。") }
        _ = try tool("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
    }
    public static func isARM64Executable(_ binary: URL) throws -> Bool {
        // Read the thin arm64 Mach-O header directly. /usr/bin/lipo can require
        // Command Line Tools, which users of the standalone app do not need.
        let handle = try FileHandle(forReadingFrom: binary); defer { try? handle.close() }
        let header = try handle.read(upToCount: 8) ?? Data()
        return header == Data([0xcf, 0xfa, 0xed, 0xfe, 0x0c, 0x00, 0x00, 0x01])
    }
    public static func checkDestination(_ app: URL) throws {
        let fm = FileManager.default
        guard app.pathExtension == "app", app.path == app.standardizedFileURL.resolvingSymlinksInPath().path,
              fm.fileExists(atPath: app.appendingPathComponent("Contents/MacOS/MHRSDexMac").path),
              !app.path.contains("/AppTranslocation/") else {
            throw DexError("请先将应用移入“应用程序”或个人 Applications 文件夹，再检查更新。")
        }
        guard fm.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw DexError("当前应用目录不可写。请将应用移入个人 Applications 文件夹后重新打开，再更新。")
        }
    }
    public static func swap(_ first: URL, _ second: URL) throws {
        let result = first.withUnsafeFileSystemRepresentation { a in second.withUnsafeFileSystemRepresentation { b in
            renameatx_np(AT_FDCWD, a!, AT_FDCWD, b!, UInt32(RENAME_SWAP))
        } }
        guard result == 0 else { throw DexError("无法替换应用（\(String(cString: strerror(errno)))），原应用保留。") }
    }
    /// Both bundles stay on the same volume. A launch failure swaps the old app back.
    public static func install(_ plan: UpdatePlan, launch: (URL) async throws -> Void) async throws -> URL {
        try plan.validate()
        let fm = FileManager.default
        try checkDestination(plan.destination)
        let backup = plan.profile.appendingPathComponent("Update Backups/\(plan.id)", isDirectory: true)
        try fm.createDirectory(at: backup, withIntermediateDirectories: true)
        let dataBackup = backup.appendingPathComponent("Data", isDirectory: true)
        try fm.createDirectory(at: dataBackup, withIntermediateDirectories: false)
        for item in try fm.contentsOfDirectory(at: plan.profile, includingPropertiesForKeys: nil) where item.lastPathComponent != "Update Backups" {
            try fm.copyItem(at: item, to: dataBackup.appendingPathComponent(item.lastPathComponent))
        }
        try fm.copyItem(at: plan.destination, to: backup.appendingPathComponent(appName))
        let staged = plan.destination.deletingLastPathComponent().appendingPathComponent(".MHRS-Dex-Update-\(plan.id).app")
        guard !fm.fileExists(atPath: staged.path) else { throw DexError("已有更新正在等待完成，请重新检查更新。") }
        try fm.copyItem(at: plan.source, to: staged)
        var cleanStaged = true
        defer { if cleanStaged { try? fm.removeItem(at: staged) } }
        try swap(staged, plan.destination)
        do { try await launch(plan.destination) }
        catch {
            do { try swap(staged, plan.destination) }
            catch { cleanStaged = false; throw DexError("更新未完成，旧版备份位于 \(backup.path)。请从备份恢复应用。") }
            // Keep any partially migrated data too, then restore the pre-update snapshot.
            let failedData = backup.appendingPathComponent("Failed Update Data", isDirectory: true)
            try fm.createDirectory(at: failedData, withIntermediateDirectories: true)
            for item in try fm.contentsOfDirectory(at: dataBackup, includingPropertiesForKeys: nil) {
                let target = plan.profile.appendingPathComponent(item.lastPathComponent)
                if fm.fileExists(atPath: target.path) { try fm.moveItem(at: target, to: failedData.appendingPathComponent(item.lastPathComponent)) }
                try fm.copyItem(at: item, to: target)
            }
            throw DexError("新版启动未完成，已恢复原应用。\(error.localizedDescription)")
        }
        return backup
    }
}

public struct UpdatePlan: Codable, Sendable {
    public let id: String
    public let source: URL
    public let destination: URL
    public let profile: URL
    public let directory: URL
    public let version: String
    public let currentVersion: String
    public let parentPID: Int32
    public var ready: URL { directory.appendingPathComponent("helper-ready") }
    public var receipt: URL { directory.appendingPathComponent("launch-receipt") }
    public var result: URL { directory.appendingPathComponent("result.json") }
    public init(source: URL, destination: URL, profile: URL, directory: URL, version: String, currentVersion: String, parentPID: Int32) {
        id = UUID().uuidString; self.source = source; self.destination = destination; self.profile = profile
        self.directory = directory; self.version = version; self.currentVersion = currentVersion; self.parentPID = parentPID
    }
    public func validate() throws {
        guard UUID(uuidString: id) != nil, let newer = AppVersion(version), let current = AppVersion(currentVersion), newer > current, parentPID > 1,
              [source, destination, profile, directory].allSatisfy({ $0.isFileURL && $0.path == $0.standardizedFileURL.resolvingSymlinksInPath().path }),
              source.path.hasPrefix(directory.path + "/"), source.pathExtension == "app",
              !profile.path.hasPrefix(destination.path + "/"), profile != destination,
              !directory.path.hasPrefix(destination.path + "/"), destination != directory,
              !destination.path.hasPrefix(directory.path + "/") else { throw DexError("更新路径无效，原应用未改动。") }
    }
    public static func acknowledgeLaunch(arguments: [String], bundle: Bundle = .main) {
        guard let i = arguments.firstIndex(of: "--complete-update"), arguments.indices.contains(i + 1),
              let data = try? Data(contentsOf: URL(fileURLWithPath: arguments[i + 1])),
              let plan = try? JSONDecoder().decode(Self.self, from: data), (try? plan.validate()) != nil,
              bundle.bundleURL.resolvingSymlinksInPath().path == plan.destination.path,
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == plan.version else { return }
        try? Data(plan.version.utf8).write(to: plan.receipt, options: .atomic)
    }
}
