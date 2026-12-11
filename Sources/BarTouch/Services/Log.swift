import os

/// Birleşik günlüğe yazar: `log show --predicate 'subsystem == "com.a0pia.BarTouch"'`.
enum Log {
    private static let subsystem = "com.a0pia.BarTouch"
    static let spotify = Logger(subsystem: subsystem, category: "spotify")
    static let calendar = Logger(subsystem: subsystem, category: "calendar")
    static let clipboard = Logger(subsystem: subsystem, category: "clipboard")
    static let wallpaper = Logger(subsystem: subsystem, category: "wallpaper")
    static let audio = Logger(subsystem: subsystem, category: "audio")
    static let system = Logger(subsystem: subsystem, category: "system")
}
