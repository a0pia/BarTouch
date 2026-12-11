import Foundation
import Testing
@testable import BarTouch

@MainActor
struct SpotifyTests {
    let info: [AnyHashable: Any] = ["Player State": "Playing", "Name": "Song", "Artist": "Band",
                                    "Playback Position": 12.5, "Duration": 200_000]

    @Test func notificationUpdatesTrackWithoutScripting() {
        let track = SpotifyController.track(from: info, previous: nil)
        #expect(track?.name == "Song")
        #expect(track?.artist == "Band")
        #expect(track?.position == 12.5)
        #expect(track?.duration == 200)
        #expect(track?.isPlaying == true)
    }

    @Test func keepsArtworkAndVolumeOnlyForTheSameSong() {
        let previous = SpotifyTrack(name: "Song", artist: "Band", artworkURL: URL(string: "https://x/a.jpg"),
                                    position: 0, duration: 200, isPlaying: false, volume: 70)
        #expect(SpotifyController.track(from: info, previous: previous)?.artworkURL == previous.artworkURL)
        var other = info
        other["Name"] = "Next"
        let changed = SpotifyController.track(from: other, previous: previous)
        #expect(changed?.artworkURL == nil)
        #expect(changed?.volume == 70)
    }

    @Test func stoppedStateHasNoTrack() {
        #expect(SpotifyController.track(from: ["Player State": "Stopped"], previous: nil) == nil)
    }

    @Test func positionAdvancesLocallyOnlyWhilePlaying() {
        var track = SpotifyController.track(from: info, previous: nil)!
        #expect(track.position(after: 3) == 15.5)
        #expect(track.position(after: 999) == 200)
        track.isPlaying = false
        #expect(track.position(after: 3) == 12.5)
    }
}
