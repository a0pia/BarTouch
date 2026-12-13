import CoreAudio
import Foundation
import Testing
@testable import BarTouch

struct MixerTests {
    @Test func helperProcessesBelongToTheirMainApp() {
        let helper = "/Applications/Brave Browser.app/Contents/Frameworks/Brave Browser Framework.framework/Versions/1/Helpers/Brave Browser Helper.app/Contents/MacOS/Brave Browser Helper"
        #expect(AudioMixer.appBundlePath(forExecutable: helper) == "/Applications/Brave Browser.app")
        #expect(AudioMixer.appBundlePath(forExecutable: "/Applications/Spotify.app/Contents/MacOS/Spotify") == "/Applications/Spotify.app")
        #expect(AudioMixer.appBundlePath(forExecutable: "/usr/sbin/coreaudiod") == nil)
    }

    @Test func renderAppliesGainAndSpreadsChannels() throws {
        guard #available(macOS 14.2, *) else { return }
        // Giriş: tek tampon, 2 kanal, 2 kare (L,R,L,R). Çıkış: iki ayrı tek kanallı tampon (L ve R) ve fazladan kare.
        var input: [Float] = [1, -1, 0.5, -0.5]
        var left = [Float](repeating: 9, count: 3), right = [Float](repeating: 9, count: 3)
        let inList = AudioBufferList.allocate(maximumBuffers: 1)
        let outList = AudioBufferList.allocate(maximumBuffers: 2)
        defer { free(inList.unsafeMutablePointer); free(outList.unsafeMutablePointer) }
        input.withUnsafeMutableBytes { inBytes in
            left.withUnsafeMutableBytes { l in
                right.withUnsafeMutableBytes { r in
                    inList[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(inBytes.count), mData: inBytes.baseAddress)
                    outList[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(l.count), mData: l.baseAddress)
                    outList[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(r.count), mData: r.baseAddress)
                    AppAudioTap.render(input: UnsafePointer(inList.unsafeMutablePointer), output: outList.unsafeMutablePointer, gain: 0.5)
                }
            }
        }
        #expect(left == [0.5, 0.25, 0])
        #expect(right == [-0.5, -0.25, 0])
    }

    @MainActor
    @Test func levelsArePersistedPerApp() throws {
        let defaults = try #require(UserDefaults(suiteName: "MixerTests-\(UUID().uuidString)"))
        let mixer = AudioMixer(defaults: defaults)
        #expect(mixer.level(of: "com.brave.Browser") == 1)
        mixer.setLevel(0.3, for: "com.brave.Browser")
        mixer.toggleMute("com.spotify.client")
        let reloaded = AudioMixer(defaults: defaults)
        #expect(abs(reloaded.level(of: "com.brave.Browser") - 0.3) < 0.0001)
        #expect(reloaded.isMuted("com.spotify.client"))
        #expect(!reloaded.isMuted("com.brave.Browser"))
    }
}

@MainActor
struct StopwatchTests {
    @Test func countsOnlyWhileRunningAndRecordsLaps() throws {
        let defaults = try #require(UserDefaults(suiteName: "StopwatchTests-\(UUID().uuidString)"))
        let sw = Stopwatch(defaults: defaults)
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)
        sw.toggle(at: t0)
        sw.lap(at: t0.addingTimeInterval(10))
        sw.lap(at: t0.addingTimeInterval(25))
        sw.toggle(at: t0.addingTimeInterval(30))
        #expect(sw.elapsed(at: t0.addingTimeInterval(100)) == 30)
        #expect(sw.lapDurations == [10, 15])
        // Kaldığı yerden sürer (uygulama yeniden açılınca da).
        let reloaded = Stopwatch(defaults: defaults)
        #expect(reloaded.elapsed() == 30)
        reloaded.reset()
        #expect(!reloaded.isActive)
        #expect(reloaded.laps.isEmpty)
    }

    @Test(arguments: [(0.0, true, "00:00.00"), (83.456, true, "01:23.45"), (3723.5, false, "1:02:03")])
    func formats(seconds: Double, hundredths: Bool, expected: String) {
        #expect(Stopwatch.format(seconds, hundredths: hundredths) == expected)
    }
}
