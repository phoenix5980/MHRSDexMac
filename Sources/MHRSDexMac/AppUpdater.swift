import SwiftUI
import AppKit
import DexCore

@MainActor final class AppUpdater: ObservableObject {
    enum Phase { case idle, checking, available, current, downloading, preparing, installing, failed }
    @Published var phase: Phase = .idle
    @Published var release: AppRelease?
    @Published var progress: Double = 0
    @Published var message = "从 GitHub Release 检查正式版本。"
    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    private var task: Task<Void, Never>?
    private let client = AppUpdateClient()
    var busy: Bool { [.checking, .downloading, .preparing, .installing].contains(phase) }
    var canUpdate: Bool { release?.version.map { $0 > (AppVersion(currentVersion) ?? AppVersion("0.0.0")!) } ?? false }

    func check() {
        guard !busy else { return }
        phase = .checking; message = "正在检查 GitHub Release…"; release = nil
        task = Task {
            do {
                let latest = try await client.latest(); try Task.checkCancellation()
                release = latest
                phase = canUpdate ? .available : .current
                message = canUpdate ? "发现新版本 \(latest.version!.description)" : "当前无需更新。"
            } catch is CancellationError { phase = .idle; message = "已取消检查。" }
            catch {
                if (error as? URLError)?.code == .cancelled { phase = .idle; message = "已取消检查。" }
                else { phase = .failed; message = error.localizedDescription }
            }
        }
    }
    func cancel() { task?.cancel() }
    func install(library: GameLibrary) {
        guard !busy, canUpdate, let release, let version = release.version?.description else { return }
        phase = .downloading; progress = 0; message = "正在下载安装包…"
        task = Task { [self] in
            var work: URL?; var handedOff = false
            defer { if !handedOff, let work { try? FileManager.default.removeItem(at: work) } }
            do {
                let destination = Bundle.main.bundleURL.standardizedFileURL.resolvingSymlinksInPath()
                try UpdateInstaller.checkDestination(destination)
                let fm = FileManager.default
                let cache = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("MHRS Dex Mac/Updates", isDirectory: true)
                let directory = cache.appendingPathComponent(UUID().uuidString, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
                try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); work = directory
                let archive = try await client.download(release, into: directory) { [weak self] fraction in
                    Task { @MainActor in self?.progress = fraction }
                }
                try Task.checkCancellation(); phase = .preparing; message = "正在验证应用并准备更新…"
                let extracted = try await Task.detached(priority: .userInitiated) { try UpdateInstaller.unpack(archive, in: directory, version: version) }.value
                try Task.checkCancellation()
                let plan = UpdatePlan(source: extracted, destination: destination,
                                      profile: AppModel.profileRoot().standardizedFileURL.resolvingSymlinksInPath(),
                                      directory: directory, version: version, currentVersion: currentVersion, parentPID: ProcessInfo.processInfo.processIdentifier)
                try plan.validate()
                let helper = directory.appendingPathComponent("MHRSDexUpdater")
                try fm.copyItem(at: destination.appendingPathComponent("Contents/Helpers/MHRSDexUpdater"), to: helper)
                let planURL = directory.appendingPathComponent("plan.json")
                try JSONEncoder().encode(plan).write(to: planURL, options: .atomic)
                try library.flushForUpdate()
                let process = Process(); process.executableURL = helper; process.arguments = [planURL.path]
                process.standardInput = FileHandle.nullDevice; process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
                try process.run()
                // Do not exit until the independent helper has validated the payload and
                // acquired the install lock. No application files change before we exit.
                phase = .installing; message = "即将重新启动，配装和设置将保留…"
                for _ in 0..<100 {
                    if fm.fileExists(atPath: plan.ready.path) { handedOff = true; NSApplication.shared.terminate(nil); return }
                    if !process.isRunning { break }
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
                if process.isRunning { process.terminate() }
                if let data = try? Data(contentsOf: plan.result), let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let message = result["message"] as? String { throw DexError(message) }
                throw DexError("更新助手未能启动，原应用未改动。请重新尝试。")
            } catch is CancellationError { phase = .available; message = "已取消更新，仍使用当前版本。" }
            catch {
                if (error as? URLError)?.code == .cancelled { phase = .available; message = "已取消更新，仍使用当前版本。" }
                else { phase = .failed; message = error.localizedDescription }
            }
        }
    }
}

struct AppUpdateCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var updater: AppUpdater
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("关于 MHRS Dex Mac") {
                NSApplication.shared.orderFrontStandardAboutPanel(options: [.applicationName: "MHRS Dex Mac", .credits: NSAttributedString(string: "崛起／曙光 · 世界／冰原 · 荒野\n数据：Ping’s MHRS Dex、Gathering Hall Studios、MHDB\n伤害公式参考：kuroyonhon.com\n离线快照及收录范围见各作图鉴来源。\n怪物猎人内容及图片归 CAPCOM / 相应权利人所有。")])
            }
            Button("检查更新…") { openWindow(id: "app-update"); updater.check() }
        }
    }
}

struct AppUpdateView: View {
    @ObservedObject var updater: AppUpdater
    @ObservedObject var library: GameLibrary
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: "arrow.down.circle.fill").font(.system(size: 40)).foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 5) {
                    Text("检查更新").font(.title2.bold())
                    Text("MHRS Dex Mac · 当前版本 \(updater.currentVersion)").foregroundStyle(.secondary)
                }
                Spacer()
            }
            Text(updater.message).font(.headline).foregroundStyle(updater.phase == .failed ? .orange : .primary).textSelection(.enabled)
            if updater.phase == .downloading { ProgressView(value: updater.progress); Text("下载 \(Int(updater.progress * 100))%").font(.callout).foregroundStyle(.secondary) }
            else if updater.busy { ProgressView().controlSize(.small) }
            if let release = updater.release {
                Text("GitHub 最新正式版本：\(release.version?.description ?? release.tag)").foregroundStyle(.secondary)
                if updater.canUpdate, let notes = release.body, !notes.isEmpty {
                    ScrollView { Text(notes).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(height: 180).padding(12).background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
                }
            }
            Text("更新将重新启动应用。原有配装、护石、收藏和页面设置会保留，安装前会自动备份。").font(.callout).foregroundStyle(.secondary)
            HStack {
                Link("打开 GitHub Release", destination: AppUpdateClient.releasesURL)
                Spacer()
                if updater.busy {
                    if updater.phase != .installing { Button("取消", action: updater.cancel) }
                } else {
                    Button("重新检查", action: updater.check)
                    if updater.canUpdate { Button("更新并重新启动") { updater.install(library: library) }.buttonStyle(.borderedProminent).tint(.teal) }
                }
            }
        }.padding(26).frame(width: 560).font(.system(size: 15))
            .onAppear {
                if library.current.catalog != nil { UpdatePlan.acknowledgeLaunch(arguments: CommandLine.arguments) }
                if updater.phase == .idle { updater.check() }
            }
    }
}
