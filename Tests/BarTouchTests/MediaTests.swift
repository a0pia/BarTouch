import Foundation
import Testing
@testable import BarTouch

@MainActor
struct MusicTests {
    func track(playing: Bool) -> MediaTrack {
        MediaTrack(name: "S", artist: "A", artworkURL: nil, position: 0, duration: 10, isPlaying: playing, volume: 50)
    }

    @Test func readsMusicNotifications() {
        let info: [AnyHashable: Any] = ["Player State": "Paused", "Name": "S", "Artist": "A", "Total Time": 180_000]
        let track = MusicController.track(from: info, previous: nil)
        #expect(track?.duration == 180)
        #expect(track?.isPlaying == false)
    }

    @Test(arguments: [
        // (spotify çalıyor?, music çalıyor?, şu anki, beklenen); nil: şarkı yok
        (Bool?.some(true), Bool?.some(false), 1, 0),
        (Bool?.some(false), Bool?.some(true), 0, 1),
        (Bool?.some(false), Bool?.some(false), 1, 1),
        (Bool?.none, Bool?.some(false), 0, 1),
        (Bool?.none, Bool?.none, 1, 1),
    ])
    func showsWhicheverIsPlaying(spotify: Bool?, music: Bool?, current: Int, expected: Int) {
        let tracks = [spotify.map(track), music.map(track)]
        #expect(MediaCenter.choose(tracks: tracks, current: current) == expected)
    }
}
