import AppKit
import Combine
import CryptoKit
import Foundation

/// Parsed semantic version for comparing app bundle versions against GitHub release tags.
nonisolated struct SemanticVersion: Comparable, Equatable, Sendable {
    let components: [Int]

    init?(_ rawString: String) {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
            ? String(trimmed.dropFirst())
            : trimmed
        let coreVersion = stripped.split(separator: "-", maxSplits: 1).first.map(String.init) ?? stripped
        let parts = coreVersion.split(separator: ".")
        guard !parts.isEmpty else { return nil }

        var parsed: [Int] = []
        for part in parts {
            guard let number = Int(part), number >= 0 else {
                return nil
            }
            parsed.append(number)
        }
        self.components = parsed
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right {
                return left < right
            }
        }
        return false
    }
}

/// Subset of the GitHub Releases API payload needed for self-updating.
nonisolated struct GitHubRelease: Decodable, Equatable, Sendable {
    struct Asset: Decodable, Equatable, Sendable {
        let name: String
        let size: Int64
        let digest: String?
        let browserDownloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name
            case size
            case digest
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let name: String?
    let htmlURL: URL
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case htmlURL = "html_url"
        case draft
        case prerelease
        case assets
    }

    var versionString: String {
        let trimmed = tagName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            return String(trimmed.dropFirst())
        }
        return trimmed
    }

    var semanticVersion: SemanticVersion? {
        SemanticVersion(tagName)
    }

    /// Selects the `.zip` archive asset for macOS (preferring Universal or matching architecture).
    var preferredZipAsset: Asset? {
        let zipAssets = assets.filter { $0.name.lowercased().hasSuffix(".zip") }
        if let universal = zipAssets.first(where: { $0.name.localizedCaseInsensitiveContains("universal") }) {
            return universal
        }
        #if arch(arm64)
        if let armAsset = zipAssets.first(where: { $0.name.localizedCaseInsensitiveContains("arm64") }) {
            return armAsset
        }
        #elseif arch(x86_64)
        if let intelAsset = zipAssets.first(where: {
            $0.name.localizedCaseInsensitiveContains("x86_64")
                || $0.name.localizedCaseInsensitiveContains("intel")
        }) {
            return intelAsset
        }
        #endif
        return zipAssets.first(where: { $0.name.localizedCaseInsensitiveContains("mac") })
            ?? zipAssets.first
    }
}

nonisolated enum UpdaterError: Error, LocalizedError, Sendable {
    case invalidResponse
    case httpError(statusCode: Int)
    case noInstallableAsset
    case checksumMismatch
    case extractionFailed(String)
    case missingAppBundle
    case bundleIdentifierMismatch
    case codeSignatureInvalid(String)
    case targetNotWritable(String)
    case relaunchFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Received an invalid response from GitHub."
        case .httpError(let statusCode):
            return "GitHub update check failed (HTTP \(statusCode))."
        case .noInstallableAsset:
            return "Latest release does not include a macOS .zip archive."
        case .checksumMismatch:
            return "Downloaded update failed SHA-256 verification."
        case .extractionFailed(let details):
            return "Failed to extract update archive: \(details)"
        case .missingAppBundle:
            return "No ClipVault.app bundle was found inside the release archive."
        case .bundleIdentifierMismatch:
            return "Downloaded app bundle identifier does not match ClipVault."
        case .codeSignatureInvalid(let details):
            return "Downloaded app signature check failed: \(details)"
        case .targetNotWritable(let path):
            return "Insufficient permissions to replace \(path)."
        case .relaunchFailed(let details):
            return "Failed to launch update installer: \(details)"
        }
    }
}

/// Checks GitHub Releases for newer ClipVault versions and performs in-place self-updates.
final class AppUpdater: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case updateAvailable(GitHubRelease)
        case installing(version: String)
        case failed(String)
    }

    private static let latestReleaseURL = URL(
        string: "https://api.github.com/repos/arkaskr/ClipVault/releases/latest"
    )!
    private static let checkInterval: TimeInterval = 4 * 60 * 60

    private let session: URLSession
    private var periodicTimer: Timer?
    private var cachedETag: String?
    private var cachedLatestRelease: GitHubRelease?

    @Published private(set) var status: Status = .idle

    var currentVersionString: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    var availableRelease: GitHubRelease? {
        if case .updateAvailable(let release) = status {
            return release
        }
        return nil
    }

    var isInstalling: Bool {
        if case .installing = status {
            return true
        }
        return false
    }

    var isChecking: Bool {
        if case .checking = status {
            return true
        }
        return false
    }

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Starts an immediate initial check and a periodic background check for updates.
    func start() {
        guard periodicTimer == nil else { return }

        Task { [weak self] in
            await self?.checkForUpdates(silent: true)
        }

        let timer = Timer(timeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.checkForUpdates(silent: true)
            }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        periodicTimer = timer
    }

    func stop() {
        periodicTimer?.invalidate()
        periodicTimer = nil
    }

    /// Triggers an update check every time the user opens the popover or cursor popup.
    func checkIfNeededOnOpen() {
        guard !isInstalling, !isChecking else { return }
        Task { [weak self] in
            await self?.checkForUpdates(silent: true)
        }
    }

    /// Queries GitHub Releases for the latest release and updates `status`.
    func checkForUpdates(silent: Bool = false) async {
        guard !isInstalling, !isChecking else { return }

        let previousRelease = availableRelease
        if !silent || status == .idle {
            status = .checking
        }

        do {
            let release = try await fetchLatestRelease()

            if isNewerRelease(release), release.preferredZipAsset != nil {
                status = .updateAvailable(release)
            } else {
                status = .upToDate
            }
        } catch {
            if silent {
                if let previousRelease {
                    status = .updateAvailable(previousRelease)
                } else {
                    status = .idle
                }
            } else {
                status = .failed(error.localizedDescription)
            }
        }
    }

    /// Downloads, verifies, extracts, swaps, and relaunches the latest GitHub release.
    func installAvailableUpdate() async {
        guard let release = availableRelease, !isInstalling else { return }
        guard let asset = release.preferredZipAsset else {
            status = .failed(UpdaterError.noInstallableAsset.localizedDescription)
            return
        }

        status = .installing(version: release.versionString)

        do {
            let stagedApp = try await downloadAndStageUpdate(asset: asset)
            let targetAppURL = Self.resolvedTargetAppURL()

            try Self.ensureWritableTarget(targetAppURL)
            try Self.spawnSwapAndRelaunch(
                sourceAppURL: stagedApp.appURL,
                targetAppURL: targetAppURL,
                stagingDirectoryURL: stagedApp.stagingDirectoryURL
            )

            NSApp.terminate(nil)
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    // MARK: - Networking & Verification

    private func fetchLatestRelease() async throws -> GitHubRelease {
        var request = URLRequest(url: Self.latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ClipVault/\(currentVersionString)", forHTTPHeaderField: "User-Agent")
        if let cachedETag {
            request.setValue(cachedETag, forHTTPHeaderField: "If-None-Match")
        }
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw UpdaterError.invalidResponse
        }

        if httpResponse.statusCode == 304, let cachedLatestRelease {
            return cachedLatestRelease
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            throw UpdaterError.httpError(statusCode: httpResponse.statusCode)
        }

        let decoded = try JSONDecoder().decode(GitHubRelease.self, from: data)
        if let etag = httpResponse.value(forHTTPHeaderField: "ETag") {
            cachedETag = etag
        }
        cachedLatestRelease = decoded
        return decoded
    }

    private func isNewerRelease(_ release: GitHubRelease) -> Bool {
        guard !release.draft, !release.prerelease else {
            return false
        }
        guard let remoteVersion = release.semanticVersion,
              let localVersion = SemanticVersion(currentVersionString) else {
            return false
        }
        return remoteVersion > localVersion
    }

    private func downloadAndStageUpdate(
        asset: GitHubRelease.Asset
    ) async throws -> (appURL: URL, stagingDirectoryURL: URL) {
        var request = URLRequest(url: asset.browserDownloadURL)
        request.setValue("ClipVault/\(currentVersionString)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 120

        let (downloadedTempURL, response) = try await session.download(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw UpdaterError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw UpdaterError.httpError(statusCode: httpResponse.statusCode)
        }

        let expectedBundleID = Bundle.main.bundleIdentifier
        let expectedDigest = asset.digest

        return try await Task.detached(priority: .userInitiated) {
            let fileManager = FileManager.default
            let stagingDir = fileManager.temporaryDirectory
                .appendingPathComponent("ClipVaultUpdate-\(UUID().uuidString)", isDirectory: true)
            let zipURL = stagingDir.appendingPathComponent(asset.name, isDirectory: false)
            let extractDir = stagingDir.appendingPathComponent("Extracted", isDirectory: true)

            try fileManager.createDirectory(at: extractDir, withIntermediateDirectories: true)
            try fileManager.moveItem(at: downloadedTempURL, to: zipURL)

            if let expectedDigest, expectedDigest.lowercased().hasPrefix("sha256:") {
                let expectedHash = String(expectedDigest.dropFirst("sha256:".count)).lowercased()
                let actualHash = try Self.sha256Hex(forFileAt: zipURL)
                guard actualHash == expectedHash else {
                    try? fileManager.removeItem(at: stagingDir)
                    throw UpdaterError.checksumMismatch
                }
            }

            let dittoOutput = try Self.runProcess(
                executablePath: "/usr/bin/ditto",
                arguments: ["-xk", zipURL.path, extractDir.path]
            )
            guard dittoOutput.exitCode == 0 else {
                try? fileManager.removeItem(at: stagingDir)
                throw UpdaterError.extractionFailed(dittoOutput.stderr)
            }

            guard let appURL = Self.findAppBundle(in: extractDir) else {
                try? fileManager.removeItem(at: stagingDir)
                throw UpdaterError.missingAppBundle
            }

            if let expectedBundleID {
                let extractedBundleID = Bundle(url: appURL)?.bundleIdentifier
                guard extractedBundleID == expectedBundleID else {
                    try? fileManager.removeItem(at: stagingDir)
                    throw UpdaterError.bundleIdentifierMismatch
                }
            }

            let verifyOutput = try Self.runProcess(
                executablePath: "/usr/bin/codesign",
                arguments: ["--verify", "--deep", "--strict", appURL.path]
            )
            guard verifyOutput.exitCode == 0 else {
                try? fileManager.removeItem(at: stagingDir)
                throw UpdaterError.codeSignatureInvalid(verifyOutput.stderr)
            }

            return (appURL: appURL, stagingDirectoryURL: stagingDir)
        }.value
    }

    // MARK: - Nonisolated File & Process Helpers

    nonisolated private static func sha256Hex(forFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 65_536) ?? Data()
            if chunk.isEmpty {
                break
            }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func findAppBundle(in directory: URL) -> URL? {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        for case let candidate as URL in enumerator {
            if candidate.lastPathComponent == "__MACOSX" {
                enumerator.skipDescendants()
                continue
            }
            if candidate.pathExtension.lowercased() == "app" {
                return candidate
            }
        }
        return nil
    }

    nonisolated private static func resolvedTargetAppURL() -> URL {
        let currentURL = Bundle.main.bundleURL
        if currentURL.path.hasPrefix("/Volumes/") {
            return URL(fileURLWithPath: "/Applications/ClipVault.app", isDirectory: true)
        }
        return currentURL
    }

    nonisolated private static func ensureWritableTarget(_ targetAppURL: URL) throws {
        let fileManager = FileManager.default
        let parentPath = targetAppURL.deletingLastPathComponent().path
        guard fileManager.isWritableFile(atPath: parentPath) else {
            throw UpdaterError.targetNotWritable(parentPath)
        }
        if fileManager.fileExists(atPath: targetAppURL.path),
           !fileManager.isWritableFile(atPath: targetAppURL.path) {
            throw UpdaterError.targetNotWritable(targetAppURL.path)
        }
    }

    nonisolated private static func spawnSwapAndRelaunch(
        sourceAppURL: URL,
        targetAppURL: URL,
        stagingDirectoryURL: URL
    ) throws {
        let script = """
        PID="$1"
        SOURCE_APP="$2"
        TARGET_APP="$3"
        STAGING_DIR="$4"
        BACKUP_APP="${TARGET_APP}.backup-$$"

        ATTEMPTS=0
        while kill -0 "$PID" 2>/dev/null; do
            ATTEMPTS=$((ATTEMPTS + 1))
            if [ "$ATTEMPTS" -ge 150 ]; then
                exit 1
            fi
            sleep 0.1
        done

        rm -rf "$BACKUP_APP"
        if [ -e "$TARGET_APP" ]; then
            mv "$TARGET_APP" "$BACKUP_APP"
        fi

        if mv "$SOURCE_APP" "$TARGET_APP"; then
            rm -rf "$BACKUP_APP"
            rm -rf "$STAGING_DIR"
            xattr -dr com.apple.quarantine "$TARGET_APP" 2>/dev/null || true
            open -n "$TARGET_APP"
        else
            if [ -e "$BACKUP_APP" ]; then
                mv "$BACKUP_APP" "$TARGET_APP" || true
            fi
            rm -rf "$STAGING_DIR"
            exit 1
        fi
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            script,
            "ClipVaultUpdater",
            String(ProcessInfo.processInfo.processIdentifier),
            sourceAppURL.path,
            targetAppURL.path,
            stagingDirectoryURL.path,
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            throw UpdaterError.relaunchFailed(error.localizedDescription)
        }
    }

    nonisolated private static func runProcess(
        executablePath: String,
        arguments: [String]
    ) throws -> (exitCode: Int32, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let errorPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errorPipe

        try process.run()
        process.waitUntilExit()

        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let stderr = String(data: errorData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (process.terminationStatus, stderr)
    }
}
