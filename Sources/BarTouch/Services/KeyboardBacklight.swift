import Foundation

/// Klavye arka ışığını macOS'un özel CoreBrightness çerçevesiyle (KeyboardBrightnessClient) yönetir.
@MainActor
final class KeyboardBacklight: ObservableObject {
    static let shared = KeyboardBacklight()

    @Published private(set) var brightness: Float = 0
    @Published private(set) var isAuto = false
    @Published private(set) var isAvailable = false

    private typealias GetFloat = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias SetFloat = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
    private typealias GetBool = @convention(c) (AnyObject, Selector, UInt64) -> Bool
    private typealias SetBool = @convention(c) (AnyObject, Selector, Bool, UInt64) -> Bool

    private let client: NSObject?
    private let keyboardID: UInt64

    private init() {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        let client = (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init()
        let ids = client?.perform(NSSelectorFromString("copyKeyboardBacklightIDs"))?
            .takeRetainedValue() as? [NSNumber]
        self.client = client
        self.keyboardID = ids?.first?.uint64Value ?? 1
        self.isAvailable = client != nil && ids?.isEmpty == false
        refresh()
    }

    func refresh() {
        guard isAvailable else { return }
        brightness = call("brightnessForKeyboard:", as: GetFloat.self) { $0(self.client!, $1, self.keyboardID) } ?? 0
        isAuto = call("isAutoBrightnessEnabledForKeyboard:", as: GetBool.self) { $0(self.client!, $1, self.keyboardID) } ?? false
    }

    func setBrightness(_ value: Float) {
        guard isAvailable else { return }
        let v = max(0, min(1, value))
        brightness = v
        if isAuto { setAuto(false) }
        _ = call("setBrightness:forKeyboard:", as: SetFloat.self) { $0(self.client!, $1, v, self.keyboardID) }
    }

    func setAuto(_ on: Bool) {
        guard isAvailable else { return }
        isAuto = on
        _ = call("enableAutoBrightness:forKeyboard:", as: SetBool.self) { $0(self.client!, $1, on, self.keyboardID) }
    }

    private func call<F, R>(_ name: String, as: F.Type, _ invoke: (F, Selector) -> R) -> R? {
        let sel = NSSelectorFromString(name)
        guard let client, client.responds(to: sel) else { return nil }
        return invoke(unsafeBitCast(client.method(for: sel), to: F.self), sel)
    }
}
