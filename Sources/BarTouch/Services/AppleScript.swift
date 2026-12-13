import Foundation

struct ScriptError: Error {
    let code: Int
    let message: String
}

/// AppleScript'leri ana iş parçacığını bloklamadan tek bir seri kuyrukta çalıştırır.
enum AppleScript {
    private static let queue = DispatchQueue(label: "BarTouch.AppleScript", qos: .userInitiated)

    /// Derlenmiş betikler; yalnızca `queue` üzerinde okunup yazılır.
    nonisolated(unsafe) private static var compiled: [String: NSAppleScript] = [:]

    private static func script(for source: String) -> NSAppleScript? {
        if let cached = compiled[source] { return cached }
        // Ses ve sarma komutları her değerde yeni metin üretir; önbellek sınırlı tutulur.
        if compiled.count >= 32 { compiled.removeAll() }
        let script = NSAppleScript(source: source)
        compiled[source] = script
        return script
    }

    static func run(_ source: String,
                    completion: (@MainActor @Sendable (Result<NSAppleEventDescriptor, ScriptError>) -> Void)? = nil) {
        queue.async {
            var error: NSDictionary?
            let output = script(for: source)?.executeAndReturnError(&error)
            let result: Result<NSAppleEventDescriptor, ScriptError>
            if let output, error == nil {
                result = .success(output)
            } else {
                // Hata metni şarkı adı vb. içerebilir; yalnızca kod herkese açık yazılır.
                Log.system.error("AppleScript hatası \(error?[NSAppleScript.errorNumber] as? Int ?? -1, privacy: .public): \(error?[NSAppleScript.errorMessage] as? String ?? "")")
                result = .failure(ScriptError(
                    code: error?[NSAppleScript.errorNumber] as? Int ?? -1,
                    message: error?[NSAppleScript.errorMessage] as? String ?? L("Bilinmeyen hata", "Unknown error")))
            }
            guard let completion else { return }
            // Sonuç bu kuyrukta bir daha kullanılmaz; ana aktöre devredilir.
            nonisolated(unsafe) let handedOver = result
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(handedOver) } }
        }
    }
}

extension NSAppleEventDescriptor {
    /// AppleScript listeleri 1'den başlar; burada 0'dan başlayan erişim sağlanır.
    func item(_ i: Int) -> NSAppleEventDescriptor? {
        i < numberOfItems ? atIndex(i + 1) : nil
    }
}

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let s = Int(seconds)
    return s >= 3600
        ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
        : String(format: "%d:%02d", s / 60, s % 60)
}
