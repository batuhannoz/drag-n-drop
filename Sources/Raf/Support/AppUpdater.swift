import CryptoKit
import Foundation

/// Installs a downloaded release over the running app.
///
/// The release asset is the notarized Raf.dmg. Installation mounts it
/// read-only, verifies the app inside (newer version, valid code
/// signature, DMG digest when GitHub reports one), swaps the running
/// bundle for the new one (keeping a backup until the swap succeeds),
/// and spawns a detached helper that relaunches the app once this
/// process exits — LaunchServices would otherwise just reactivate
/// the still-running old instance if asked to open the replaced path.
enum AppUpdater {
    enum Failure: Error {
        case download
        case digestMismatch
        case mount
        case appNotFound
        case versionNotNewer
        case signatureInvalid
        case notWritable
        case swapFailed
    }

    /// Downloads the DMG, verifies it, swaps the app bundle in place,
    /// and arranges the relaunch. Returns after the swap; the caller
    /// should terminate the app so the relauncher can take over.
    static func install(assetURL: URL, expectedDigest: String?) async throws {
        try await Task.detached(priority: .userInitiated) {
            try performInstall(assetURL: assetURL, expectedDigest: expectedDigest)
        }.value
    }

    private static func performInstall(assetURL: URL, expectedDigest: String?) throws {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory
            .appendingPathComponent("raf-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workDir) }

        // 1. Download the DMG next to nothing else precious.
        let dmg = workDir.appendingPathComponent("Raf.dmg")
        let (downloaded, response) = try awaitDownload(assetURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Failure.download
        }
        try fm.moveItem(at: downloaded, to: dmg)

        if let expectedDigest {
            try verifyDigest(of: dmg, expected: expectedDigest)
        }

        // 2. Mount read-only and locate the app inside.
        let mountPoint = try attach(dmg)
        defer { detach(mountPoint) }
        guard let newApp = findApp(in: mountPoint) else { throw Failure.appNotFound }

        // 3. The replacement must be a newer, validly signed Raf.
        let plistPath = newApp.appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOfFile: plistPath.path) as? [String: Any],
            let newVersion = info["CFBundleShortVersionString"] as? String,
            UpdateChecker.isNewer(newVersion, than: UpdateChecker.currentVersion)
        else { throw Failure.versionNotNewer }

        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path]) else {
            throw Failure.signatureInvalid
        }

        // 4. Swap bundles: old → backup (inside workDir, deleted on
        // exit), new → place. Restore the backup if the copy fails.
        let bundleURL = URL(fileURLWithPath: Bundle.main.bundlePath)
        guard bundleURL.pathExtension == "app" else { throw Failure.swapFailed }
        guard fm.isWritableFile(atPath: bundleURL.deletingLastPathComponent().path) else {
            throw Failure.notWritable
        }
        let backup = workDir.appendingPathComponent("Raf-backup.app")
        try fm.moveItem(at: bundleURL, to: backup)
        guard run("/usr/bin/ditto", [newApp.path, bundleURL.path]) else {
            try? fm.removeItem(at: bundleURL)
            try? fm.moveItem(at: backup, to: bundleURL)
            throw Failure.swapFailed
        }

        // 5. Relaunch once this process is gone.
        spawnRelauncher(bundlePath: bundleURL.path)
    }

    // MARK: - Download

    /// `URLSession.download(from:)` as a throwing helper that also
    /// surfaces non-200 responses instead of treating them as success.
    private static func awaitDownload(_ url: URL) throws -> (URL, URLResponse) {
        var result: (URL, URLResponse)?
        var failure: Error?
        let semaphore = DispatchSemaphore(value: 0)
        URLSession.shared.downloadTask(with: url) { downloaded, response, error in
            if let downloaded, let response {
                result = (downloaded, response)
            }
            failure = error
            semaphore.signal()
        }.resume()
        semaphore.wait()
        if let failure { throw failure }
        guard let result else { throw Failure.download }
        return result
    }

    private static func verifyDigest(of file: URL, expected: String) throws {
        let expectedHex = String(expected.dropFirst("sha256:".count)).lowercased()
        guard !expectedHex.isEmpty, expected.hasPrefix("sha256:") else { return }
        let data = try Data(contentsOf: file)
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard actual == expectedHex else { throw Failure.digestMismatch }
    }

    // MARK: - DMG mounting

    private static func attach(_ dmg: URL) throws -> URL {
        guard let output = runCapturing("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-plist", dmg.path]),
            let plist = try? PropertyListSerialization.propertyList(from: output, options: [], format: nil)
                as? [String: Any],
            let entities = plist["system-entities"] as? [[String: Any]]
        else { throw Failure.mount }

        for entity in entities {
            if let mountPoint = entity["mount-point"] as? String {
                return URL(fileURLWithPath: mountPoint)
            }
        }
        throw Failure.mount
    }

    private static func detach(_ mountPoint: URL) {
        _ =
            runCapturing("/usr/bin/hdiutil", ["detach", mountPoint.path])
            ?? runCapturing("/usr/bin/hdiutil", ["detach", "-force", mountPoint.path])
    }

    private static func findApp(in mountPoint: URL) -> URL? {
        let fm = FileManager.default
        guard
            let entries = try? fm.contentsOfDirectory(
                at: mountPoint, includingPropertiesForKeys: nil)
        else { return nil }
        let apps = entries.filter { $0.pathExtension == "app" }
        return apps.first(where: { $0.lastPathComponent == "Raf.app" }) ?? apps.first
    }

    // MARK: - Process helpers

    @discardableResult
    private static func run(_ executable: String, _ arguments: [String]) -> Bool {
        runCapturing(executable, arguments) != nil
    }

    /// Runs a tool to completion; returns its stdout on exit 0, else nil.
    private static func runCapturing(_ executable: String, _ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return nil
        }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? output : nil
    }

    /// Detached shell that waits for this process to exit, then opens
    /// the (already swapped) bundle.
    private static func spawnRelauncher(bundlePath: String) {
        let escaped =
            bundlePath
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script =
            "while kill -0 \(ProcessInfo.processInfo.processIdentifier) >/dev/null 2>&1; do sleep 0.2; done; exec /usr/bin/open \"\(escaped)\""
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try? process.run()
    }
}
