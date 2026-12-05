import XCTest
@testable import DexCore

private final class UpdateURLProtocol: URLProtocol {
    static var responseCode = 200
    static var responseData = Data()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.responseCode, httpVersion: "HTTP/1.1", headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.responseData)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class AppUpdateTests: XCTestCase {
    private func releaseData(tag: String = "v0.3.10", prerelease: Bool = false, repo: String = AppUpdateClient.repository, filename: String = "MHRS-Dex-Mac-0.3.10-arm64.zip") throws -> Data {
        try JSONSerialization.data(withJSONObject: ["tag_name": tag, "name": "新版", "body": "更新说明", "draft": false, "prerelease": prerelease,
            "html_url": "https://github.com/\(repo)/releases/tag/\(tag)",
            "assets": [["name": filename, "size": 123, "browser_download_url": "https://github.com/\(repo)/releases/download/\(tag)/\(filename)"]]])
    }
    func testVersionComparisonAndStrictStableTags() throws {
        XCTAssertGreaterThan(AppVersion("v0.3.10")!, AppVersion("0.3.9")!)
        XCTAssertGreaterThan(AppVersion("1.0.0")!, AppVersion("0.99.999")!)
        XCTAssertEqual(AppVersion("v0.3.6"), AppVersion("0.3.6"))
        for bad in ["", "0.3", "0.03.6", "0.3.6-beta", "0.3.6+build", "../0.3.6", "0.3.-1", "9999999999999.1.1"] { XCTAssertNil(AppVersion(bad), bad) }
    }
    func testReleaseMustBeStableAndBelongToThisRepository() throws {
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode(AppRelease.self, from: releaseData()).package().name, "MHRS-Dex-Mac-0.3.10-arm64.zip")
        XCTAssertThrowsError(try decoder.decode(AppRelease.self, from: releaseData(prerelease: true)).package())
        XCTAssertThrowsError(try decoder.decode(AppRelease.self, from: releaseData(repo: "another/project")).package())
        XCTAssertThrowsError(try decoder.decode(AppRelease.self, from: releaseData(filename: "Source code.zip")).package())
    }
    func testChecksumParsingAndFileHash() throws {
        let root = try temporary(), file = root.appendingPathComponent("file")
        try Data("abc".utf8).write(to: file)
        let hash = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        XCTAssertEqual(try AppUpdateClient.sha256(file), hash)
        XCTAssertEqual(AppUpdateClient.digest("sha256:" + hash), hash)
        XCTAssertNil(AppUpdateClient.digest("sha256:123"))
        XCTAssertEqual(try AppUpdateClient.checksum(hash + "  app.zip\n", filename: "app.zip"), hash)
        XCTAssertThrowsError(try AppUpdateClient.checksum(hash + "  other.zip\n", filename: "app.zip"))
        XCTAssertThrowsError(try AppUpdateClient.checksum(String(repeating: hash + "  app.zip\n", count: 2), filename: "app.zip"))
    }
    func testUnsafeArchivePathsAndLinksAreRejected() throws {
        try UpdateInstaller.validateArchivePaths(["MHRS Dex Mac.app/", "MHRS Dex Mac.app/Contents/Info.plist"], details: "-rw-r--r-- file\ndrwxr-xr-x dir")
        for bad in ["/tmp/escape", "MHRS Dex Mac.app/../escape", "Other.app/Contents/Info.plist", "MHRS Dex Mac.app/Contents/../../escape", "MHRS Dex Mac.app/a\nb"] {
            XCTAssertThrowsError(try UpdateInstaller.validateArchivePaths([bad], details: ""), bad)
        }
        XCTAssertThrowsError(try UpdateInstaller.validateArchivePaths(["MHRS Dex Mac.app/link"], details: "lrwxr-xr-x link -> outside"))
    }
    func testCorruptOrIncompleteDownloadsAreRejected() throws {
        let file = try temporary().appendingPathComponent("update.zip")
        try Data("abc".utf8).write(to: file)
        let hash = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        try AppUpdateClient.validateDownload(file, size: 3, expectedHash: hash)
        XCTAssertThrowsError(try AppUpdateClient.validateDownload(file, size: 4, expectedHash: hash))
        try Data("abd".utf8).write(to: file)
        XCTAssertThrowsError(try AppUpdateClient.validateDownload(file, size: 3, expectedHash: hash))
    }
    func testArchitectureCheckDoesNotRequireDeveloperTools() throws {
        let file = try temporary().appendingPathComponent("binary")
        try Data([0xcf, 0xfa, 0xed, 0xfe, 0x0c, 0, 0, 1, 0, 0, 0, 0]).write(to: file)
        XCTAssertTrue(try UpdateInstaller.isARM64Executable(file))
        try Data([0xcf, 0xfa, 0xed, 0xfe, 0x07, 0, 0, 1]).write(to: file)
        XCTAssertFalse(try UpdateInstaller.isARM64Executable(file))
        try Data([0xcf]).write(to: file)
        XCTAssertFalse(try UpdateInstaller.isARM64Executable(file))
    }
    func testGitHubMetadataAndRateLimitErrors() async throws {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [UpdateURLProtocol.self]
        let session = URLSession(configuration: config); defer { session.invalidateAndCancel() }
        let client = AppUpdateClient(session: session)
        UpdateURLProtocol.responseCode = 200; UpdateURLProtocol.responseData = try releaseData()
        let fetched = try await client.latest(); XCTAssertEqual(fetched.version, AppVersion("0.3.10"))
        UpdateURLProtocol.responseCode = 429
        do { _ = try await client.latest(); XCTFail("Rate limiting must not be treated as no update") }
        catch { XCTAssertTrue(error.localizedDescription.contains("限制")) }
        UpdateURLProtocol.responseCode = 404
        do { _ = try await client.latest(); XCTFail("Missing release must produce a useful error") }
        catch { XCTAssertTrue(error.localizedDescription.contains("Release")) }
    }
    func testSuccessfulSwapPreservesAllPersonalFilesAndKeepsBackup() async throws {
        let plan = try fixture()
        let before = try personalFiles(plan.profile)
        let backup = try await UpdateInstaller.install(plan) { destination in
            XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("Contents/MacOS/MHRSDexMac")), "new")
        }
        XCTAssertEqual(try personalFiles(plan.profile), before)
        XCTAssertEqual(try personalFiles(backup.appendingPathComponent("Data")), before)
        XCTAssertEqual(try String(contentsOf: backup.appendingPathComponent("MHRS Dex Mac.app/Contents/MacOS/MHRSDexMac")), "old")
    }
    func testLaunchFailureRestoresApplicationAndPreUpdateData() async throws {
        let plan = try fixture(), before = try personalFiles(plan.profile)
        do {
            _ = try await UpdateInstaller.install(plan) { _ in
                try Data("migration".utf8).write(to: plan.profile.appendingPathComponent("user.json"))
                throw DexError("simulated launch failure")
            }
            XCTFail("Expected rollback")
        } catch { XCTAssertTrue(error.localizedDescription.contains("已恢复原应用")) }
        XCTAssertEqual(try String(contentsOf: plan.destination.appendingPathComponent("Contents/MacOS/MHRSDexMac")), "old")
        XCTAssertEqual(try personalFiles(plan.profile), before)
        let saved = plan.profile.appendingPathComponent("Update Backups/\(plan.id)/Failed Update Data/user.json")
        XCTAssertEqual(try String(contentsOf: saved), "migration")
    }
    func testInvalidInstallPathsAndDowngradeLeaveOriginalAlone() throws {
        let plan = try fixture()
        let unsafe = UpdatePlan(source: plan.source, destination: plan.destination, profile: plan.destination.appendingPathComponent("Data"), directory: plan.directory, version: "0.3.6", currentVersion: "0.3.5", parentPID: 123)
        XCTAssertThrowsError(try unsafe.validate())
        let downgrade = UpdatePlan(source: plan.source, destination: plan.destination, profile: plan.profile, directory: plan.directory, version: "0.3.4", currentVersion: "0.3.5", parentPID: 123)
        XCTAssertThrowsError(try downgrade.validate())
        XCTAssertEqual(try String(contentsOf: plan.destination.appendingPathComponent("Contents/MacOS/MHRSDexMac")), "old")
    }
    private func temporary() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mhdex-update-test-\(UUID())").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }; return root
    }
    private func fixture() throws -> UpdatePlan {
        let root = try temporary(), work = root.appendingPathComponent("work"), profile = root.appendingPathComponent("Profile")
        let old = root.appendingPathComponent("MHRS Dex Mac.app"), new = work.appendingPathComponent("Extracted/MHRS Dex Mac.app")
        for (app, text) in [(old, "old"), (new, "new")] {
            let bin = app.appendingPathComponent("Contents/MacOS"); try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: bin.appendingPathComponent("MHRSDexMac"))
        }
        try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
        for name in ["user.json", "user-iceborne.json", "user-wilds.json", "session-sunbreak.json", "session-iceborne.json", "session-wilds.json", "selected-game.txt"] {
            try Data((name + "：配装护石收藏筛选技能").utf8).write(to: profile.appendingPathComponent(name))
        }
        return UpdatePlan(source: new, destination: old, profile: profile, directory: work, version: "0.3.6", currentVersion: "0.3.5", parentPID: 123)
    }
    private func personalFiles(_ root: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        for file in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) where file.lastPathComponent != "Update Backups" {
            result[file.lastPathComponent] = try Data(contentsOf: file)
        }
        return result
    }
}
