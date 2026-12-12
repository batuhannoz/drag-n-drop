import Foundation

/// Checks GitHub Releases for a newer Raf than the running build.
///
/// Deliberately dependency-free (no Sparkle): the app is a single-binary
/// SwiftPM executable, so a release-API check keeps the build simple while
/// still prompting on launch and on demand from Settings.
enum UpdateChecker {
    enum Result {
        case upToDate
        case available(version: String, url: URL)
        case failed
    }

    private static let latestReleaseURL =
        "https://api.github.com/repos/batuhannoz/drag-n-drop/releases/latest"
    private static let lastCheckKey = "raf.updateCheck.lastDate"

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
                completion(.available(version: payload.tagName, url: payload.htmlURL))
            } else {
                completion(.upToDate)
            }
        }.resume()
    }

    private struct LatestRelease: Decodable {
        let tagName: String
        let htmlURL: URL

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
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
