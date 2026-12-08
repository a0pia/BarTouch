import Foundation

/// Kalıcı kullanıcı tercihleri (UserDefaults).
enum Settings {
    private static let defaults = UserDefaults.standard

    static var videoPath: String? {
        get { defaults.string(forKey: "videoPath") }
        set { defaults.set(newValue, forKey: "videoPath") }
    }

    static var userPaused: Bool {
        get { defaults.bool(forKey: "userPaused") }
        set { defaults.set(newValue, forKey: "userPaused") }
    }

    /// Varsayılan olarak açık: pildeyken video oynatmak şarjı hızla tüketir.
    static var pauseOnBattery: Bool {
        get { defaults.object(forKey: "pauseOnBattery") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "pauseOnBattery") }
    }
}
