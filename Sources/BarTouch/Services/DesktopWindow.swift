import AppKit
import AVFoundation

/// Bir ekranı kaplayan, masaüstü seviyesinde (simgelerin altında) duran ve
/// fare olaylarını yok sayan pencere.
final class DesktopWindow: NSWindow {
    let player: AVPlayer

    init(screen: NSScreen, player: AVPlayer) {
        self.player = player
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        isOpaque = true
        hasShadow = false
        backgroundColor = .black
        isReleasedWhenClosed = false

        // Katman barındıran görünüm: AVPlayerLayer'ı doğrudan görünümün katmanı yapar.
        let playerLayer = AVPlayerLayer(player: player)
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = NSColor.black.cgColor
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.layer = playerLayer
        view.wantsLayer = true
        contentView = view

        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
