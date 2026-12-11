import AppKit
import Combine
import SwiftUI

struct MediaTrack: Equatable {
    var name: String
    var artist: String
    var artworkURL: URL?
    var position: Double
    var duration: Double
    var isPlaying: Bool
    /// Oynatıcının kendi ses seviyesi (0-100).
    var volume: Int

    /// Son bilinen konumdan `elapsed` saniye sonraki konum.
    func position(after elapsed: Double) -> Double {
        guard isPlaying else { return position }
        let moved = position + max(0, elapsed)
        return duration > 0 ? min(duration, moved) : moved
    }
}

/// AppleScript'le yönetilen bir müzik uygulaması. Alt sınıflar uygulamaya özgü farkları verir.
@MainActor
class PlayerController: ObservableObject {
    /// AppleScript'teki uygulama adı; kartta da gösterilir.
    let appName: String
    let bundleID: String
    /// Uygulamanın yedek vurgu rengi (kapak yoksa).
    let tint: Color

    @Published private(set) var track: MediaTrack?
    /// Oynatıcıdan en son alınan durum ve zamanı; çubuk bundan yerelde ilerletilir.
    private var anchor: (track: MediaTrack, date: Date)?
    @Published private(set) var isRunning = false
    @Published private(set) var permissionDenied = false
    /// Kullanıcı ilerleme çubuğunu sürüklerken gösterilen konum (0-1).
    @Published var scrubFraction: Double?

    private var inFlight = false
    /// Şarkı geçişlerinde Spotify kısa süre "şarkı yok" diyebilir; kartın kaybolmaması için ardışık hatalar sayılır.
    private var failures = 0
    private var volumeInFlight = false
    private var pendingVolume: Int?

    init(appName: String, bundleID: String, tint: Color, notification: String) {
        self.appName = appName
        self.bundleID = bundleID
        self.tint = tint
        // Şarkı/oynatma durumu değiştiğinde yayınlanır; anında güncelleme sağlar.
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name(notification), object: nil, queue: .main) { [weak self] note in
            nonisolated(unsafe) let info = note.userInfo
            MainActor.assumeIsolated { self?.playbackChanged(info) }
        }
        // Açılış ve kapanış yoklama yerine çalışma alanı bildirimleriyle izlenir.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                let launched = note.name == NSWorkspace.didLaunchApplicationNotification
                MainActor.assumeIsolated {
                    guard let self, app == self.bundleID else { return }
                    self.appChanged(running: launched)
                }
            }
        }
    }

    // MARK: - Alt sınıfların verdikleri

    /// Betiğin döndürdüğü şarkı süresi bu sayıya bölününce saniye olur.
    var durationUnit: Double { 1 }
    var statusBody: String {
        """
        set t to current track
        return {player state as string, name of t, artist of t, "", player position, duration of t, sound volume}
        """
    }
    func parse(_ info: [AnyHashable: Any], previous: MediaTrack?) -> MediaTrack? {
        Self.track(from: info, previous: previous)
    }
    /// Kapak adresi betikten gelmiyorsa ayrıca yüklenir.
    func loadArtwork(for track: MediaTrack) {}

    func setArtwork(_ url: URL, name: String, artist: String) {
        guard var current = track, current.name == name, current.artist == artist else { return }
        current.artworkURL = url
        publish(current)
    }

    private func appChanged(running: Bool) {
        isRunning = running
        if running { refresh() } else { publish(nil) }
    }

    /// Bildirimin içeriği şarkıyı AppleScript'siz günceller; betik yalnızca kapak ve ses için gerekir.
    private func playbackChanged(_ info: [AnyHashable: Any]?) {
        guard let info else { refresh(); return }
        let new = parse(info, previous: track)
        isRunning = new != nil || isRunning
        publish(new)
        if new != nil, new?.artworkURL == nil { refresh() }
    }

    class func track(from info: [AnyHashable: Any], previous: MediaTrack?) -> MediaTrack? {
        guard let state = info["Player State"] as? String, state != "Stopped",
              let name = info["Name"] as? String, !name.isEmpty else { return nil }
        let artist = info["Artist"] as? String ?? ""
        let same = previous?.name == name && previous?.artist == artist
        return MediaTrack(name: name, artist: artist,
                            artworkURL: same ? previous?.artworkURL : nil,
                            position: (info["Playback Position"] as? NSNumber)?.doubleValue ?? 0,
                            duration: ((info["Duration"] ?? info["Total Time"]) as? NSNumber).map { $0.doubleValue / 1000 } ?? 0,
                            isPlaying: state == "Playing",
                            volume: previous?.volume ?? 50)
    }

    private func publish(_ new: MediaTrack?) {
        anchor = new.map { ($0, Date()) }
        if new != track { track = new }
    }

    /// Panel açıkken ilerleme çubuğu betik çalıştırmadan ilerler.
    func advance() {
        guard let anchor, anchor.track.isPlaying else { return }
        track?.position = anchor.track.position(after: Date().timeIntervalSince(anchor.date))
    }

    func refresh() {
        isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        guard isRunning else { publish(nil); return }
        guard !inFlight else { return }
        inFlight = true

        AppleScript.run(wrap(statusBody)) { [weak self] result in
            guard let self else { return }
            self.inFlight = false
            switch result {
            case .success(let d):
                self.permissionDenied = false
                // Boş liste: betik çalışana kadar oynatıcı kapanmış.
                if d.numberOfItems == 0 { self.publish(nil); return }
                guard let name = d.item(1)?.stringValue, !name.isEmpty else { self.markFailure(); return }
                self.failures = 0
                let previous = self.track
                let same = previous?.name == name && previous?.artist == d.item(2)?.stringValue
                self.publish(MediaTrack(
                    name: name,
                    artist: d.item(2)?.stringValue ?? "",
                    artworkURL: d.item(3)?.stringValue.flatMap { $0.isEmpty ? nil : URL(string: $0) } ?? (same ? previous?.artworkURL : nil),
                    position: d.item(4)?.doubleValue ?? 0,
                    duration: (d.item(5)?.doubleValue ?? 0) / self.durationUnit,
                    isPlaying: d.item(0)?.stringValue == "playing",
                    volume: self.pendingVolume ?? Int(d.item(6)?.int32Value ?? 0)))
                if let track = self.track, track.artworkURL == nil { self.loadArtwork(for: track) }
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
        AppleScript.run(wrap("set sound volume to \(value)")) { [weak self] _ in
            guard let self else { return }
            self.volumeInFlight = false
            if self.pendingVolume == value { self.pendingVolume = nil } else { self.sendPendingVolume() }
        }
    }

    func launch() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    /// Betiği yalnızca Spotify açıkken çalıştırır; aksi halde `tell` Spotify'ı yeniden açar.
    /// Zaman aşımı, yanıt vermeyen Spotify'ın diğer betikleri dakikalarca bekletmesini önler.
    private func wrap(_ body: String) -> String {
        """
        if application "\(appName)" is running then
            with timeout of 3 seconds
                tell application "\(appName)"
                    \(body)
                end tell
            end timeout
        end if
        return {}
        """
    }

    private func command(_ cmd: String) {
        AppleScript.run(wrap(cmd)) { [weak self] _ in self?.refresh() }
    }
}

final class SpotifyController: PlayerController {
    static let shared = SpotifyController()

    private init() {
        super.init(appName: "Spotify", bundleID: "com.spotify.client",
                   tint: Color(red: 0.12, green: 0.84, blue: 0.38),
                   notification: "com.spotify.client.PlaybackStateChanged")
    }

    override var durationUnit: Double { 1000 }
    override var statusBody: String {
        """
        set t to current track
        return {player state as string, name of t, artist of t, artwork url of t, player position, duration of t, sound volume}
        """
    }
}

final class MusicController: PlayerController {
    static let shared = MusicController()

    private init() {
        super.init(appName: "Music", bundleID: "com.apple.Music",
                   tint: Color(red: 0.98, green: 0.26, blue: 0.4),
                   notification: "com.apple.Music.playerInfo")
    }

    /// Music kapağın adresini vermez; verisi geçici bir dosyaya yazılıp adresi kullanılır.
    override func loadArtwork(for track: MediaTrack) {
        let name = track.name, artist = track.artist
        let source = """
        if application "Music" is running then
            tell application "Music" to return raw data of artwork 1 of current track
        end if
        """
        AppleScript.run(source) { [weak self] result in
            guard case .success(let descriptor) = result, !descriptor.data.isEmpty else { return }
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("BarTouch-art-\(UInt(bitPattern: "\(name)\n\(artist)".hashValue))")
            guard (try? descriptor.data.write(to: file, options: .atomic)) != nil else { return }
            self?.setArtwork(file, name: name, artist: artist)
        }
    }
}

/// Hangi oynatıcının gösterileceğine karar verir: çalan hangisiyse o.
@MainActor
final class MediaCenter: ObservableObject {
    static let shared = MediaCenter()

    let players: [PlayerController] = [SpotifyController.shared, MusicController.shared]
    @Published private(set) var current = 0
    var active: PlayerController { players[current] }
    /// Gösterilen oynatıcının şarkısı (kapalı çentikteki şerit için).
    @Published private(set) var track: MediaTrack?
    private var subscriptions: Set<AnyCancellable> = []

    private init() {
        players[0].$track.combineLatest(players[1].$track)
            .sink { [weak self] first, second in
                guard let self else { return }
                let tracks = [first, second]
                let next = Self.choose(tracks: tracks, current: self.current)
                if next != self.current { self.current = next }
                self.track = tracks[next]
            }
            .store(in: &subscriptions)
    }

    /// Şu anki çalıyorsa o kalır; yoksa çalan, o da yoksa şarkısı olan seçilir.
    nonisolated static func choose(tracks: [MediaTrack?], current: Int) -> Int {
        if tracks[current]?.isPlaying == true { return current }
        if let playing = tracks.firstIndex(where: { $0?.isPlaying == true }) { return playing }
        if tracks[current] != nil { return current }
        return tracks.firstIndex(where: { $0 != nil }) ?? current
    }

    func refresh() { players.forEach { $0.refresh() } }
}
