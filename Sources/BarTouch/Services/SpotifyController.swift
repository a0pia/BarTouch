import AppKit

struct SpotifyTrack: Equatable {
    var name: String
    var artist: String
    var artworkURL: URL?
    var position: Double
    var duration: Double
    var isPlaying: Bool
    /// Spotify'ın kendi ses seviyesi (0-100).
    var volume: Int

    /// Son bilinen konumdan `elapsed` saniye sonraki konum.
    func position(after elapsed: Double) -> Double {
        guard isPlaying else { return position }
        let moved = position + max(0, elapsed)
        return duration > 0 ? min(duration, moved) : moved
    }
}

@MainActor
final class SpotifyController: ObservableObject {
    static let shared = SpotifyController()
    private static let bundleID = "com.spotify.client"

    @Published private(set) var track: SpotifyTrack?
    /// Spotify'dan en son alınan durum ve zamanı; çubuk bundan yerelde ilerletilir.
    private var anchor: (track: SpotifyTrack, date: Date)?
    @Published private(set) var isRunning = false
    @Published private(set) var permissionDenied = false
    /// Kullanıcı ilerleme çubuğunu sürüklerken gösterilen konum (0-1).
    @Published var scrubFraction: Double?

    private var inFlight = false
    /// Şarkı geçişlerinde Spotify kısa süre "şarkı yok" diyebilir; kartın kaybolmaması için ardışık hatalar sayılır.
    private var failures = 0
    private var volumeInFlight = false
    private var pendingVolume: Int?

    private init() {
        // Spotify şarkı/oynatma durumu değiştiğinde bunu yayınlar; anında güncelleme sağlar.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil, queue: .main
        ) { note in
            nonisolated(unsafe) let info = note.userInfo
            MainActor.assumeIsolated { SpotifyController.shared.playbackChanged(info) }
        }
        // Açılış ve kapanış yoklama yerine çalışma alanı bildirimleriyle izlenir.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == "com.spotify.client" else { return }
                let launched = note.name == NSWorkspace.didLaunchApplicationNotification
                MainActor.assumeIsolated { SpotifyController.shared.appChanged(running: launched) }
            }
        }
    }

    private func appChanged(running: Bool) {
        isRunning = running
        if running { refresh() } else { publish(nil) }
    }

    /// Bildirimin içeriği şarkıyı AppleScript'siz günceller; betik yalnızca kapak ve ses için gerekir.
    private func playbackChanged(_ info: [AnyHashable: Any]?) {
        guard let info else { refresh(); return }
        let new = Self.track(from: info, previous: track)
        isRunning = new != nil || isRunning
        publish(new)
        if new != nil, new?.artworkURL == nil { refresh() }
    }

    static func track(from info: [AnyHashable: Any], previous: SpotifyTrack?) -> SpotifyTrack? {
        guard let state = info["Player State"] as? String, state != "Stopped",
              let name = info["Name"] as? String, !name.isEmpty else { return nil }
        let artist = info["Artist"] as? String ?? ""
        let same = previous?.name == name && previous?.artist == artist
        return SpotifyTrack(name: name, artist: artist,
                            artworkURL: same ? previous?.artworkURL : nil,
                            position: (info["Playback Position"] as? NSNumber)?.doubleValue ?? 0,
                            duration: ((info["Duration"] as? NSNumber)?.doubleValue ?? 0) / 1000,
                            isPlaying: state == "Playing",
                            volume: previous?.volume ?? 50)
    }

    private func publish(_ new: SpotifyTrack?) {
        anchor = new.map { ($0, Date()) }
        if new != track { track = new }
    }

    /// Panel açıkken ilerleme çubuğu betik çalıştırmadan ilerler.
    func advance() {
        guard let anchor, anchor.track.isPlaying else { return }
        track?.position = anchor.track.position(after: Date().timeIntervalSince(anchor.date))
    }

    func refresh() {
        isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
        guard isRunning else { publish(nil); return }
        guard !inFlight else { return }
        inFlight = true

        AppleScript.run(Self.wrap("""
            set t to current track
            return {player state as string, name of t, artist of t, artwork url of t, player position, duration of t, sound volume}
        """)) { [weak self] result in
            guard let self else { return }
            self.inFlight = false
            switch result {
            case .success(let d):
                self.permissionDenied = false
                // Boş liste: betik çalışana kadar Spotify kapanmış.
                if d.numberOfItems == 0 { self.publish(nil); return }
                guard let name = d.item(1)?.stringValue, !name.isEmpty else { self.markFailure(); return }
                self.failures = 0
                self.publish(SpotifyTrack(
                    name: name,
                    artist: d.item(2)?.stringValue ?? "",
                    artworkURL: d.item(3)?.stringValue.flatMap(URL.init(string:)),
                    position: d.item(4)?.doubleValue ?? 0,
                    duration: (d.item(5)?.doubleValue ?? 0) / 1000,
                    isPlaying: d.item(0)?.stringValue == "playing",
                    volume: self.pendingVolume ?? Int(d.item(6)?.int32Value ?? 0)))
            case .failure(let e):
                self.permissionDenied = e.code == -1743
                self.markFailure()
            }
        }
    }

    private func markFailure() {
        failures += 1
        if failures >= 3 || permissionDenied { publish(nil) }
    }

    func playPause() {
        command("playpause")
        var toggled = track
        toggled?.isPlaying.toggle()
        publish(toggled)
    }
    func next() { command("next track") }
    func previous() { command("previous track") }

    func seek(toFraction f: Double) {
        guard let duration = track?.duration, duration > 0 else { return }
        let target = max(0, min(1, f)) * duration
        var moved = track
        moved?.position = target
        publish(moved)
        command("set player position to \(target)")
    }

    func setVolume(_ v: Int) {
        let value = max(0, min(100, v))
        track?.volume = value
        pendingVolume = value
        sendPendingVolume()
    }

    /// Kaydırıcı sürüklenirken komutları biriktirmeden yalnızca en son değeri gönderir.
    private func sendPendingVolume() {
        guard !volumeInFlight, let value = pendingVolume else { return }
        volumeInFlight = true
        AppleScript.run(Self.wrap("set sound volume to \(value)")) { [weak self] _ in
            guard let self else { return }
            self.volumeInFlight = false
            if self.pendingVolume == value { self.pendingVolume = nil } else { self.sendPendingVolume() }
        }
    }

    func launch() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    /// Betiği yalnızca Spotify açıkken çalıştırır; aksi halde `tell` Spotify'ı yeniden açar.
    /// Zaman aşımı, yanıt vermeyen Spotify'ın diğer betikleri dakikalarca bekletmesini önler.
    static func wrap(_ body: String) -> String {
        """
        if application "Spotify" is running then
            with timeout of 3 seconds
                tell application "Spotify"
                    \(body)
                end tell
            end timeout
        end if
        return {}
        """
    }

    private func command(_ cmd: String) {
        AppleScript.run(Self.wrap(cmd)) { [weak self] _ in self?.refresh() }
    }
}
