import Foundation

/// Checks GitHub Releases for a newer Raf than the running build.
///
/// Deliberately dependency-free (no Sparkle): the app is a single-binary
/// SwiftPM executable, so a release-API check keeps the build simple while
/// still prompting on launch and on demand from Settings. When the user
/// has opted in (or approves the prompt with the auto-update box ticked),
/// `AppUpdater` downloads the release DMG and installs it in place.
enum UpdateChecker {
    enum Result {
        case upToDate
        /// `url` is the release page; `assetURL`/`assetDigest` point at
        /// the downloadable Raf.dmg (absent on older releases).
        case available(version: String, url: URL, assetURL: URL?, assetDigest: String?)
        case failed
    }

    private static let latestReleaseURL =
        "https://api.github.com/repos/batuhannoz/drag-n-drop/releases/latest"
    private static let lastCheckKey = "raf.updateCheck.lastDate"
    private static let promptedKey = "raf.updateCheck.prompted"
    private static let dismissedVersionKey = "raf.updateCheck.dismissedVersion"

    /// Whether the update prompt has ever been shown. The first time
    /// it appears its auto-update checkbox starts ticked.
    static var promptedBefore: Bool {
        UserDefaults.standard.bool(forKey: promptedKey)
    }

    static func markPrompted() {
        UserDefaults.standard.set(true, forKey: promptedKey)
    }

    /// Version the user last answered "Later" to; automatic checks
    /// don't re-ask for the same version (manual checks still do).
    static var dismissedVersion: String? {
        UserDefaults.standard.string(forKey: dismissedVersionKey)
    }

    static func dismiss(_ version: String) {
        UserDefaults.standard.set(version, forKey: dismissedVersionKey)
    }

    /// The version baked into this build's Info.plist.
    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// True when the automatic (launch-time) check is due again.
    static var automaticCheckDue: Bool {
        guard let last = UserDefaults.standard.object(forKey: lastCheckKey) as? Date else { return true }
        return Date().timeIntervalSince(last) > 24 * 60 * 60
    }

    static func check(completion: @escaping @Sendable (Result) -> Void) {
        guard let url = URL(string: latestReleaseURL) else {
            completion(.failed)
            return
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        URLSession.shared.dataTask(with: request) { data, _, _ in
            UserDefaults.standard.set(Date(), forKey: lastCheckKey)

            guard let data,
                let payload = try? JSONDecoder().decode(LatestRelease.self, from: data)
            else {
                completion(.failed)
                return
            }

            let remote = normalized(payload.tagName)

            if isNewer(remote, than: currentVersion) {
                let asset = payload.assets?.first(where: { $0.name == "Raf.dmg" })
                completion(
                    .available(
                        version: payload.tagName,
                        url: payload.htmlURL,
                        assetURL: asset?.browserDownloadURL,
                        assetDigest: asset?.digest
                    ))
            } else {
                completion(.upToDate)
            }
        }.resume()
    }

    private struct LatestRelease: Decodable {
        let tagName: String
        let htmlURL: URL
        let assets: [Asset]?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case assets
        }

        struct Asset: Decodable {
            let name: String
            let browserDownloadURL: URL?
            /// "sha256:<hex>" as reported by the GitHub API; may be
            /// absent on older API responses.
            let digest: String?

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
                case digest
            }
        }
    }

    static func normalized(_ version: String) -> String {
        version.hasPrefix("v") ? String(version.dropFirst()) : version
    }

    /// Dotted-numeric comparison: "1.10.0" > "1.9.9".
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let candidateParts = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let currentParts = current.split(separator: ".").map { Int($0) ?? 0 }

        for index in 0..<max(candidateParts.count, currentParts.count) {
            let candidateValue = index < candidateParts.count ? candidateParts[index] : 0
            let currentValue = index < currentParts.count ? currentParts[index] : 0
            if candidateValue != currentValue {
                return candidateValue > currentValue
            }
        }
        return false
    }
}
