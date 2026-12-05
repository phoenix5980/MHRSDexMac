import Foundation
import CryptoKit

public struct AppVersion: Comparable, Equatable, Sendable {
    public let components: [Int]
    public var description: String { components.map(String.init).joined(separator: ".") }
    public init?(_ text: String) {
        let value = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ part in
            !part.isEmpty && part.count <= 6 && part.allSatisfy({ $0.isASCII && $0.isNumber }) && (part == "0" || part.first != "0")
        }) else { return nil }
        components = parts.compactMap { Int($0) }
    }
    public static func < (a: Self, b: Self) -> Bool { a.components.lexicographicallyPrecedes(b.components) }
}

public struct AppRelease: Decodable, Sendable {
    public struct Asset: Decodable, Sendable {
        public let name: String
        public let size: Int64
        public let digest: String?
        public let url: URL
        enum CodingKeys: String, CodingKey { case name, size, digest; case url = "browser_download_url" }
    }
    public let tag: String
    public let name: String?
    public let body: String?
    public let page: URL
    public let draft: Bool
    public let prerelease: Bool
    public let assets: [Asset]
    enum CodingKeys: String, CodingKey {
        case name, body, draft, prerelease, assets
        case tag = "tag_name", page = "html_url"
    }
    public var version: AppVersion? { AppVersion(tag) }
    public func package(architecture: String = "arm64") throws -> Asset {
        guard !draft, !prerelease, let version,
              page.absoluteString == "https://github.com/\(AppUpdateClient.repository)/releases/tag/\(tag)" else {
            throw DexError("GitHub 返回的正式版本信息无效。")
        }
        let filename = "MHRS-Dex-Mac-\(version.description)-\(architecture).zip"
        let matches = assets.filter { $0.name == filename }
        guard matches.count == 1, let asset = matches.first, asset.size > 0, asset.size <= 256 * 1024 * 1024 else {
            throw DexError("该版本尚未提供适用于此 Mac 的安装包。")
        }
        try validateURL(asset)
        return asset
    }
    public func validateURL(_ asset: Asset) throws {
        guard asset.url.absoluteString == "https://github.com/\(AppUpdateClient.repository)/releases/download/\(tag)/\(asset.name)",
              !asset.name.contains("/"), !asset.name.contains("\\"), !asset.name.contains("..") else {
            throw DexError("安装包链接不属于本项目的 GitHub Release。")
        }
    }
}

private final class UpdateTransferDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let progress: @Sendable (Double) -> Void
    init(progress: @escaping @Sendable (Double) -> Void) { self.progress = progress }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 { progress(min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let hosts = ["api.github.com", "github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"]
        completionHandler(request.url?.scheme == "https" && hosts.contains(request.url?.host ?? "") ? request : nil)
    }
}

public struct AppUpdateClient: Sendable {
    public static let repository = "phoenix5980/MHRSDexMac"
    public static let releasesURL = URL(string: "https://github.com/\(repository)/releases")!
    private let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }
    private func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("MHRS-Dex-Mac-Updater", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2026-03-10", forHTTPHeaderField: "X-GitHub-Api-Version")
        return request
    }
    private func check(_ response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse else { throw DexError("GitHub 响应无效，请稍后重试。") }
        switch response.statusCode {
        case 200: return
        case 403, 429: throw DexError("GitHub 暂时限制了请求次数，请稍后重试。")
        case 404: throw DexError("尚未找到可用的正式 Release。")
        default: throw DexError("GitHub 请求失败（\(response.statusCode)），请稍后重试。")
        }
    }
    public func latest() async throws -> AppRelease {
        let url = URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!
        let (data, response) = try await session.data(for: request(url), delegate: UpdateTransferDelegate { _ in })
        try check(response)
        guard data.count < 2 * 1024 * 1024 else { throw DexError("GitHub 版本信息过大。") }
        let release = try JSONDecoder().decode(AppRelease.self, from: data)
        _ = try release.package()
        return release
    }
    public static func digest(_ value: String?) -> String? {
        guard let value, value.hasPrefix("sha256:") else { return nil }
        let hash = String(value.dropFirst(7)).lowercased()
        return validHash(hash) ? hash : nil
    }
    public static func validHash(_ value: String) -> Bool {
        value.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    public static func checksum(_ text: String, filename: String) throws -> String {
        let hashes = text.split(whereSeparator: \.isNewline).compactMap { line -> String? in
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count == 2, String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: "*")) == filename else { return nil }
            return String(parts[0]).lowercased()
        }
        guard hashes.count == 1, let hash = hashes.first, validHash(hash) else { throw DexError("安装包缺少有效的 SHA-256 校验值。") }
        return hash
    }
    public static func sha256(_ file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file); defer { try? handle.close() }
        var hasher = SHA256()
        while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty { hasher.update(data: data) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
    public static func validateDownload(_ file: URL, size: Int64, expectedHash: String) throws {
        let actualSize = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard validHash(expectedHash), Int64(actualSize ?? -1) == size, try sha256(file) == expectedHash else {
            throw DexError("安装包校验失败，原应用未改动。请重新下载。")
        }
    }
    public func download(_ release: AppRelease, into directory: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let asset = try release.package()
        let expected: String
        if let value = asset.digest {
            guard let hash = Self.digest(value) else { throw DexError("GitHub 返回的安装包校验信息无效。") }
            expected = hash
        }
        else {
            let matches = release.assets.filter { $0.name == "SHA256SUMS.txt" }
            guard matches.count == 1, let sums = matches.first, sums.size > 0, sums.size < 65536 else { throw DexError("Release 尚未提供安装包校验文件。") }
            try release.validateURL(sums)
            let (data, response) = try await session.data(for: request(sums.url), delegate: UpdateTransferDelegate { _ in })
            try check(response)
            guard data.count < 65536, let text = String(data: data, encoding: .utf8) else { throw DexError("安装包校验文件无效。") }
            expected = try Self.checksum(text, filename: asset.name)
        }
        let delegate = UpdateTransferDelegate(progress: progress)
        let (temporary, response) = try await session.download(for: request(asset.url), delegate: delegate)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try check(response); try Task.checkCancellation()
        try Self.validateDownload(temporary, size: asset.size, expectedHash: expected)
        let target = directory.appendingPathComponent("update.zip")
        try FileManager.default.moveItem(at: temporary, to: target)
        return target
    }
}
