import AppKit
import Combine
import Foundation

enum MediaApp: String, Sendable, Hashable {
    case system = "System"
    case music = "Music"
    case spotify = "Spotify"
}

struct NowPlayingState: Equatable, Sendable {
    let app: MediaApp
    let title: String
    let artist: String
    let isPlaying: Bool
    let artworkURL: String?
}

struct NowPlayingItem: Equatable, Sendable {
    let state: NowPlayingState
    let artworkData: Data?
}

/// Polls system-wide Now Playing info via MediaRemote (covering browsers,
/// Music, Spotify, VLC, etc.) alongside Music/Spotify AppleScript sources.
@MainActor
final class NowPlayingController: ObservableObject {
    @Published private(set) var state: NowPlayingState?
    @Published private(set) var artworkImage: NSImage?
    @Published private(set) var items: [NowPlayingItem] = []
    @Published private(set) var selectedIndex: Int = 0

    private var pollTimer: Timer?
    private var isFetching = false
    private var cachedArtworkURL: String?
    private var cachedTrackKey: String?
    private var appIconCache: [MediaApp: NSImage] = [:]

    func start() {
        guard pollTimer == nil else { return }
        refresh()

        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// The bundled application icon for a media source, used when a track has
    /// no artwork of its own. System-wide Now Playing does not expose the
    /// source app, so it deliberately falls back to the generic music symbol.
    func applicationIcon(for app: MediaApp) -> NSImage? {
        if let cached = appIconCache[app] {
            return cached
        }

        let bundleIdentifier: String
        switch app {
        case .music:
            bundleIdentifier = "com.apple.Music"
        case .spotify:
            bundleIdentifier = "com.spotify.client"
        case .system:
            return nil
        }

        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        appIconCache[app] = icon
        return icon
    }

    func selectNextPlayer() {
        guard items.count > 1 else { return }
        selectedIndex = (selectedIndex + 1) % items.count
        applySelected()
    }

    func selectPreviousPlayer() {
        guard items.count > 1 else { return }
        selectedIndex = (selectedIndex - 1 + items.count) % items.count
        applySelected()
    }

    func togglePlayPause(for target: NowPlayingState? = nil) {
        let active = target ?? state
        if active?.app == .system || active == nil {
            _ = MediaRemoteBridge.sendCommand(.togglePlayPause)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.refresh()
            }
            return
        }
        if let app = active?.app {
            sendAppleScriptCommand("playpause", to: app)
        }
    }

    func nextTrack(for target: NowPlayingState? = nil) {
        let active = target ?? state
        let wasPaused = active?.isPlaying == false
        if active?.app == .system || active == nil {
            _ = MediaRemoteBridge.sendCommand(.nextTrack)
            if wasPaused {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    _ = MediaRemoteBridge.sendCommand(.play)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.refresh()
            }
            return
        }
        if let app = active?.app {
            let cmd = wasPaused ? "next track\nplay" : "next track"
            sendAppleScriptCommand(cmd, to: app)
        }
    }

    func previousTrack(for target: NowPlayingState? = nil) {
        let active = target ?? state
        let wasPaused = active?.isPlaying == false
        if active?.app == .system || active == nil {
            _ = MediaRemoteBridge.sendCommand(.previousTrack)
            if wasPaused {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    _ = MediaRemoteBridge.sendCommand(.play)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.refresh()
            }
            return
        }
        if let app = active?.app {
            let cmd = wasPaused ? "previous track\nplay" : "previous track"
            sendAppleScriptCommand(cmd, to: app)
        }
    }

    private func sendAppleScriptCommand(_ command: String, to app: MediaApp) {
        let script = "tell application \"\(app.rawValue)\" to \(command)"
        Task.detached(priority: .userInitiated) {
            _ = Self.runAppleScript(script)
            await MainActor.run { [weak self] in
                self?.refresh()
            }
        }
    }

    func refresh() {
        guard !isFetching else { return }
        isFetching = true

        let runningApps = runningMediaApps()
        let runningBrowsers = Self.runningBrowserApps()
        MediaRemoteBridge.fetchNowPlaying { [weak self] mrState, mrArtData in
            guard let self else { return }

            Task.detached(priority: .utility) {
                var collected: [NowPlayingItem] = []

                // Prefer app-specific sources first: unlike the system-wide
                // MediaRemote item they know which app owns the track, so the
                // collapsed island can fall back to that app's icon.
                for app in runningApps {
                    if let fetched = Self.fetchState(for: app) {
                        let isDuplicate = collected.contains {
                            $0.state.title.caseInsensitiveCompare(fetched.title) == .orderedSame
                        }
                        if !isDuplicate {
                            let artData: Data? = (app == .music) ? Self.fetchMusicArtworkData() : nil
                            collected.append(NowPlayingItem(state: fetched, artworkData: artData))
                        }
                    }
                }

                if let mrState {
                    let isDuplicate = collected.contains {
                        $0.state.title.caseInsensitiveCompare(mrState.title) == .orderedSame
                    }
                    if !isDuplicate {
                        collected.append(NowPlayingItem(state: mrState, artworkData: mrArtData))
                    }
                }

                for browserName in runningBrowsers {
                    if let fetched = Self.fetchBrowserMediaState(appName: browserName) {
                        let isDuplicate = collected.contains {
                            $0.state.title.caseInsensitiveCompare(fetched.title) == .orderedSame
                                || $0.state.title.localizedCaseInsensitiveContains(fetched.title)
                                || fetched.title.localizedCaseInsensitiveContains($0.state.title)
                        }
                        if !isDuplicate {
                            collected.append(NowPlayingItem(state: fetched, artworkData: nil))
                        }
                    }
                }

                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.isFetching = false
                    self.items = collected
                    if self.selectedIndex >= collected.count {
                        self.selectedIndex = max(0, collected.count - 1)
                    }
                    self.applySelected()
                }
            }
        }
    }

    private func applySelected() {
        guard !items.isEmpty, selectedIndex < items.count else {
            apply(fetchedState: nil, artData: nil)
            return
        }
        let item = items[selectedIndex]
        apply(fetchedState: item.state, artData: item.artworkData)
    }

    private func apply(fetchedState: NowPlayingState?, artData: Data?) {
        guard let fetchedState else {
            if state != nil {
                state = nil
                artworkImage = nil
                cachedArtworkURL = nil
                cachedTrackKey = nil
            }
            return
        }

        state = fetchedState
        let trackKey = "\(fetchedState.title)|\(fetchedState.artist)"

        if let artData, let image = NSImage(data: artData) {
            if cachedTrackKey != trackKey || artworkImage == nil {
                cachedTrackKey = trackKey
                artworkImage = image
            }
        } else if let urlString = fetchedState.artworkURL, urlString != cachedArtworkURL {
            cachedArtworkURL = urlString
            cachedTrackKey = trackKey
            fetchRemoteArtwork(from: urlString)
        } else if cachedTrackKey != trackKey {
            cachedTrackKey = trackKey
            artworkImage = nil
        }
    }

    private func fetchRemoteArtwork(from urlString: String) {
        guard let url = URL(string: urlString) else { return }
        Task.detached(priority: .utility) {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                let image = NSImage(data: data)
            else {
                return
            }
            await MainActor.run { [weak self] in
                guard self?.cachedArtworkURL == urlString else { return }
                self?.artworkImage = image
            }
        }
    }

    private func runningMediaApps() -> [MediaApp] {
        let bundleIDs = Set(
            NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )
        var apps: [MediaApp] = []
        if bundleIDs.contains("com.spotify.client") {
            apps.append(.spotify)
        }
        if bundleIDs.contains("com.apple.Music") {
            apps.append(.music)
        }
        return apps
    }

    private nonisolated static func runningBrowserApps() -> [String] {
        let bundleIDs = Set(
            NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )
        let candidates: [(bundleID: String, appName: String)] = [
            ("com.google.Chrome", "Google Chrome"),
            ("company.thebrowser.Browser", "Arc"),
            ("com.brave.Browser", "Brave Browser"),
            ("com.microsoft.edgemac", "Microsoft Edge"),
            ("com.apple.Safari", "Safari"),
        ]
        return candidates.compactMap { bundleIDs.contains($0.bundleID) ? $0.appName : nil }
    }

    private nonisolated static func fetchBrowserMediaState(appName: String) -> NowPlayingState? {
        let script: String
        if appName == "Safari" {
            script = """
                tell application "Safari"
                    repeat with w in windows
                        repeat with t in tabs of w
                            set u to URL of t
                            if u contains "youtube.com/watch" or u contains "music.youtube.com" or u contains "open.spotify.com" or u contains "soundcloud.com" or u contains "twitch.tv" then
                                return name of t
                            end if
                        end repeat
                    end repeat
                end tell
                """
        } else {
            script = """
                tell application "\(appName)"
                    repeat with w in windows
                        repeat with t in tabs of w
                            set u to URL of t
                            if u contains "youtube.com/watch" or u contains "music.youtube.com" or u contains "open.spotify.com" or u contains "soundcloud.com" or u contains "twitch.tv" then
                                return title of t
                            end if
                        end repeat
                    end repeat
                end tell
                """
        }

        guard var rawTitle = runAppleScript(script)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !rawTitle.isEmpty
        else {
            return nil
        }

        for suffix in [" - YouTube", " - YouTube Music", " - Twitch"] {
            if rawTitle.hasSuffix(suffix) {
                rawTitle = String(rawTitle.dropLast(suffix.count))
                break
            }
        }

        return NowPlayingState(
            app: .system,
            title: rawTitle,
            artist: appName,
            isPlaying: true,
            artworkURL: nil
        )
    }

    private nonisolated static func fetchState(for app: MediaApp) -> NowPlayingState? {
        let script: String
        switch app {
        case .system:
            return nil
        case .spotify:
            script = """
                tell application "Spotify"
                    set pState to player state as string
                    if pState is "stopped" then return ""
                    set tName to name of current track
                    set tArtist to artist of current track
                    set tArt to artwork url of current track
                    return pState & "\n" & tName & "\n" & tArtist & "\n" & tArt
                end tell
                """
        case .music:
            script = """
                tell application "Music"
                    set pState to player state as string
                    if pState is "stopped" then return ""
                    set tName to name of current track
                    set tArtist to artist of current track
                    return pState & "\n" & tName & "\n" & tArtist & "\n"
                end tell
                """
        }

        guard let output = runAppleScript(script) else { return nil }
        let lines = output.components(separatedBy: "\n")
        guard lines.count >= 3 else { return nil }

        let pState = lines[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let title = lines[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = lines[2].trimmingCharacters(in: .whitespacesAndNewlines)
        let artURL = lines.count >= 4 ? lines[3].trimmingCharacters(in: .whitespacesAndNewlines) : ""

        guard !title.isEmpty else { return nil }

        return NowPlayingState(
            app: app,
            title: title,
            artist: artist,
            isPlaying: pState == "playing",
            artworkURL: artURL.isEmpty ? nil : artURL
        )
    }

    private nonisolated static func fetchMusicArtworkData() -> Data? {
        let tempPath = NSTemporaryDirectory() + "raf-music-art.dat"
        let script = """
            tell application "Music"
                if (count of artworks of current track) > 0 then
                    set artData to raw data of artwork 1 of current track
                    set fRef to open for access POSIX file "\(tempPath)" with write permission
                    set eof of fRef to 0
                    write artData to fRef
                    close access fRef
                    return "ok"
                end if
            end tell
            """
        guard runAppleScript(script) == "ok" else { return nil }
        defer { try? FileManager.default.removeItem(atPath: tempPath) }
        return try? Data(contentsOf: URL(fileURLWithPath: tempPath))
    }

    private nonisolated static func runAppleScript(_ source: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }
}

/// Dynamic loader for macOS `MediaRemote.framework` to read system-wide Now Playing info.
@MainActor
private enum MediaRemoteBridge {
    enum Command: UInt32 {
        case play = 0
        case togglePlayPause = 2
        case nextTrack = 4
        case previousTrack = 5
    }

    private typealias GetNowPlayingInfoFn =
        @convention(c) (
            DispatchQueue,
            @escaping ([String: Any]) -> Void
        ) -> Void
    private typealias SendCommandFn = @convention(c) (UInt32, UnsafeMutableRawPointer?) -> Bool

    private static let handle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
        RTLD_LAZY
    )

    private static let getInfoFn: GetNowPlayingInfoFn? = {
        guard let handle, let sym = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo") else {
            return nil
        }
        return unsafeBitCast(sym, to: GetNowPlayingInfoFn.self)
    }()

    private static let sendCommandFn: SendCommandFn? = {
        guard let handle, let sym = dlsym(handle, "MRMediaRemoteSendCommand") else {
            return nil
        }
        return unsafeBitCast(sym, to: SendCommandFn.self)
    }()

    static func sendCommand(_ command: Command) -> Bool {
        guard let sendCommandFn else { return false }
        return sendCommandFn(command.rawValue, nil)
    }

    @MainActor
    static func fetchNowPlaying(
        completion: @escaping @MainActor (NowPlayingState?, Data?) -> Void
    ) {
        if let getInfoFn {
            getInfoFn(DispatchQueue.main) { info in
                if let parsed = parseNowPlayingInfo(info) {
                    Task { @MainActor in
                        completion(parsed.0, parsed.1)
                    }
                    return
                }
                Task.detached(priority: .utility) {
                    let result = fetchViaOsascript()
                    await MainActor.run {
                        completion(result.0, result.1)
                    }
                }
            }
            return
        }

        Task.detached(priority: .utility) {
            let result = fetchViaOsascript()
            await MainActor.run {
                completion(result.0, result.1)
            }
        }
    }

    private static func parseNowPlayingInfo(_ info: [String: Any]) -> (NowPlayingState, Data?)? {
        let title =
            (info["kMRMediaRemoteNowPlayingInfoTitle"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else { return nil }

        let artist =
            (info["kMRMediaRemoteNowPlayingInfoArtist"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let album =
            (info["kMRMediaRemoteNowPlayingInfoAlbum"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rate = (info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double) ?? 0
        let artData = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data

        let subtitle = artist.isEmpty ? album : artist
        let state = NowPlayingState(
            app: .system,
            title: title,
            artist: subtitle,
            isPlaying: rate > 0.01,
            artworkURL: nil
        )
        return (state, artData)
    }

    private nonisolated static func fetchViaOsascript() -> (NowPlayingState?, Data?) {
        let script = """
            ObjC.import("Foundation");
            $.NSBundle.bundleWithPath("/System/Library/PrivateFrameworks/MediaRemote.framework").load;
            const cls = $.NSClassFromString("MRNowPlayingRequest");
            const item = cls ? cls.localNowPlayingItem : null;
            const info = item ? item.nowPlayingInfo : null;
            if (!info) {
                "{}";
            } else {
                const t = info.objectForKey("kMRMediaRemoteNowPlayingInfoTitle");
                const a = info.objectForKey("kMRMediaRemoteNowPlayingInfoArtist");
                const al = info.objectForKey("kMRMediaRemoteNowPlayingInfoAlbum");
                const r = info.objectForKey("kMRMediaRemoteNowPlayingInfoPlaybackRate");
                const art = info.objectForKey("kMRMediaRemoteNowPlayingInfoArtworkData");
                let b64 = null;
                if (art && typeof art.base64EncodedStringWithOptions === "function") {
                    b64 = ObjC.unwrap(art.base64EncodedStringWithOptions(0));
                }
                JSON.stringify({
                    title: t ? ObjC.unwrap(t) : "",
                    artist: a ? ObjC.unwrap(a) : "",
                    album: al ? ObjC.unwrap(al) : "",
                    rate: r ? ObjC.unwrap(r) : 0,
                    art: b64
                });
            }
            """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return (nil, nil) }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return (nil, nil)
            }
            let title =
                (json["title"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !title.isEmpty else { return (nil, nil) }

            let artist =
                (json["artist"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let album =
                (json["album"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let rate = (json["rate"] as? Double) ?? 0
            let artData: Data? = (json["art"] as? String).flatMap { Data(base64Encoded: $0) }

            let subtitle = artist.isEmpty ? album : artist
            let state = NowPlayingState(
                app: .system,
                title: title,
                artist: subtitle,
                isPlaying: rate > 0.01,
                artworkURL: nil
            )
            return (state, artData)
        } catch {
            return (nil, nil)
        }
    }
}
