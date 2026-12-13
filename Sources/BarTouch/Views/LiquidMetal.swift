import AppKit
import Metal
import QuartzCore
import SwiftUI

// GPU'da çizilen sıvı efektleri: çentikten sarkan damla ve ses/parlaklık için sıvı seviye çubuğu.
//
// Neden kendi Metal katmanımız? SwiftUI'nin `.colorEffect`/`.layerEffect` shader'ları derleme
// sırasında `metal` derleyicisiyle üretilmiş bir .metallib ister; bu derleyici yalnızca Xcode'la
// gelir. Burada kaynak, ilk kullanımda `MTLDevice.makeLibrary(source:)` ile derlenir, böylece
// Command Line Tools ile derlenen paket de GPU efekti kullanabilir. Metal kullanılamazsa
// SwiftUI yedekleri devreye girer.

// MARK: - Shader kaynağı

private let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct VOut { float4 position [[position]]; float2 uv; };

vertex VOut fx_vertex(uint vid [[vertex_id]]) {
    // Tek üçgenle tüm alanı kaplar.
    float2 p = float2((vid << 1) & 2, vid & 2);
    VOut o;
    o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

static float sdRoundBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

static float sdCapsule(float2 p, float2 a, float2 b, float r) {
    float2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-4), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

// Polinom yumuşak birleşim: iki şekil arasında sıvı köprü oluşturur.
static float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// ---------------------------------------------------------------- Damla

struct DropUniforms {
    float2 size;
    float time;
    float progress;
    float neckWidth;
    float lean;
    float4 glowA;
    float4 glowB;
};

static float dropScene(float2 p, constant DropUniforms &u) {
    float t = u.time;
    float pr = u.progress;
    float cx = u.size.x * 0.5;

    // Çentiğin içinde kalan gövde (üst kenarı görünmez, çentiğin siyahıyla kaynaşır).
    float neck = sdRoundBox(p - float2(cx, 4.0), float2(u.neckWidth * 0.5, 8.0), 6.0);

    // Damla: büyüyerek aşağı iner, sıvı gibi hafifçe titreşir ve fare hızına göre yana yatar.
    float maxR = 10.0;
    float wobble = sin(t * 9.0) * 0.6 * (0.3 + pr);
    float r = 4.0 + (maxR - 4.0) * pr + wobble * 0.35;
    float lowest = u.size.y - 2.0 * maxR - 12.0;
    float y = 6.0 + (lowest - 6.0) * pr + r;
    float x = cx + u.lean * 6.0 * pr;
    float2 d = p - float2(x, y);
    d *= float2(1.0 - wobble * 0.03, 1.0 + wobble * 0.03);
    float drop = length(d) - r;

    // Damla ile gövde arasında incelen küçük damlacık, sıvının uzadığı hissini verir.
    float midY = mix(10.0, y - r, 0.55);
    float bead = length(p - float2(mix(cx, x, 0.5), midY)) - (2.0 + 1.5 * pr);

    float k = 7.0 + 5.0 * pr;
    return smin(smin(neck, bead, k), drop, k);
}

fragment float4 drop_fragment(VOut in [[stage_in]], constant DropUniforms &u [[buffer(0)]]) {
    float2 p = in.uv * u.size;
    float d = dropScene(p, u);

    float e = 0.5;
    float2 n = normalize(float2(dropScene(p + float2(e, 0), u) - dropScene(p - float2(e, 0), u),
                                dropScene(p + float2(0, e), u) - dropScene(p - float2(0, e), u)) + 1e-5);

    float px = fwidth(d) * 0.75 + 1e-4;
    float fill = 1.0 - smoothstep(-px, px, d);

    float swing = 0.5 + 0.5 * sin(u.time * 2.2 + p.x * 0.08);
    float3 glowColor = mix(u.glowA.rgb, u.glowB.rgb, swing);

    // Dış ışıma çentiğin içinde (üst ~9 pt) görünmesin.
    float topMask = smoothstep(7.0, 12.0, p.y);
    float strength = 0.25 + 0.65 * u.progress;
    // Çok ince dış ışıma (kenarı belli etsin, hale oluşturmasın).
    float glow = exp(-max(d, 0.0) / 1.2) * strength * 0.35 * topMask * (1.0 - fill);

    // İç kenarda soldan-üstten gelen ışık çizgisi (cam damla hissi).
    float rim = smoothstep(-2.2, 0.0, d) * fill;
    float light = clamp(dot(n, normalize(float2(-0.6, -0.8))) * 0.5 + 0.5, 0.0, 1.0);
    float3 rimColor = glowColor * rim * light * 0.9 * topMask;

    float3 rgb = rimColor + glowColor * glow;        // önceden çarpılmış (premultiplied) renk
    float alpha = clamp(fill + glow, 0.0, 1.0);
    return float4(rgb, alpha);
}

// ---------------------------------------------------------------- Seviye çubuğu

struct LevelUniforms {
    float2 size;
    float time;
    float level;      // 0…1 (yaylı, ekranda görünen)
    float velocity;   // -1…1 (seviyenin hızı)
    float thickness;  // çubuk kalınlığı (pt)
    float4 colorA;
    float4 colorB;
};

static float levelFill(float2 p, constant LevelUniforms &u, float x0, float x1, float cy) {
    float r = u.thickness * 0.5;
    float front = mix(x0, x1, u.level);
    // Boşken sıvı tamamen kaybolsun.
    float present = smoothstep(0.0, 0.03, u.level);
    float body = sdCapsule(p, float2(x0, cy), float2(front, cy), r * present + 1e-3);

    // Öndeki sıvı başı: hızla şişer, hafifçe dalgalanır, hareket yönünün tersine sarkar.
    float speed = abs(u.velocity);
    float wobble = sin(u.time * 11.0) * 0.08 + sin(u.time * 17.0 + 1.3) * 0.05;
    float headR = r * (1.0 + 0.55 * speed + wobble * (0.4 + speed)) * present;
    float2 head = float2(front - u.velocity * 5.0, cy + sin(u.time * 9.0) * 0.4 * speed);
    float blob = length(p - head) - headR;

    // Hızlı değişimde arkada kalan küçük damlacık.
    float trail = length(p - float2(front - u.velocity * 14.0, cy)) - r * 0.55 * speed * present;

    // Yumuşak birleşim boş çubukta bile küçük bir nokta bırakır; seviye sıfıra inince tamamen gizle.
    return smin(smin(body, blob, 3.0), trail, 4.0) + (1.0 - present) * 12.0;
}

fragment float4 level_fragment(VOut in [[stage_in]], constant LevelUniforms &u [[buffer(0)]]) {
    float2 p = in.uv * u.size;
    float r = u.thickness * 0.5;
    float pad = r + 4.0;
    float x0 = pad, x1 = u.size.x - pad, cy = u.size.y * 0.5;

    float track = sdCapsule(p, float2(x0, cy), float2(x1, cy), r);
    float d = levelFill(p, u, x0, x1, cy);

    float px = fwidth(d) * 0.75 + 1e-4;
    float fill = 1.0 - smoothstep(-px, px, d);
    float trackFill = 1.0 - smoothstep(-px, px, track);

    // Soldan sağa renk geçişi, üstte ince bir parlama çizgisi.
    float tx = clamp((p.x - x0) / max(x1 - x0, 1.0), 0.0, 1.0);
    float3 base = mix(u.colorA.rgb, u.colorB.rgb, tx);
    float highlight = smoothstep(cy - r * 0.2, cy - r, p.y) * 0.35;
    float3 liquid = base + highlight;

    float glow = exp(-max(d, 0.0) / 1.0) * 0.2 * (1.0 - fill) * smoothstep(0.0, 0.03, u.level);

    float trackAlpha = trackFill * 0.16 * (1.0 - fill);
    float3 rgb = liquid * fill + base * glow + float3(1.0) * trackAlpha;
    float alpha = clamp(fill + glow + trackAlpha, 0.0, 1.0);
    return float4(rgb, alpha);
}
"""

// MARK: - Paylaşılan Metal nesneleri

@MainActor
private final class MetalFX {
    static let shared: MetalFX? = MetalFX()

    let device: MTLDevice
    let queue: MTLCommandQueue
    private let library: MTLLibrary
    private var pipelines: [String: MTLRenderPipelineState] = [:]

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        do {
            library = try device.makeLibrary(source: shaderSource, options: nil)
        } catch {
            Log.system.error("Metal shader'ları derlenemedi, SwiftUI yedekleri kullanılacak: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        self.device = device
        self.queue = queue
    }

    func pipeline(_ fragment: String) -> MTLRenderPipelineState? {
        if let cached = pipelines[fragment] { return cached }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "fx_vertex")
        desc.fragmentFunction = library.makeFunction(name: fragment)
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let state = try? device.makeRenderPipelineState(descriptor: desc) else { return nil }
        pipelines[fragment] = state
        return state
    }
}

/// CAMetalLayer üzerine ekranın yenileme hızında (ProMotion'da 120 Hz) çizen temel görünüm.
/// Alt sınıflar `update(dt:)` ve `setUniforms(_:)` ile kendi değerlerini verir.
private class ShaderView: NSView {
    let fx: MetalFX
    let pipeline: MTLRenderPipelineState
    private var link: CADisplayLink?
    let start = CACurrentMediaTime()
    private var lastFrame = CACurrentMediaTime()
    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    init(fx: MetalFX, pipeline: MTLRenderPipelineState) {
        self.fx = fx
        self.pipeline = pipeline
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func makeBackingLayer() -> CALayer {
        let l = CAMetalLayer()
        l.device = fx.device
        l.pixelFormat = .bgra8Unorm
        l.isOpaque = false
        l.framebufferOnly = true
        return l
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        updateDrawableSize()
        let l = displayLink(target: self, selector: #selector(step))
        // ProMotion ekranlarda 120 Hz çiz.
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateDrawableSize()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? 2
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let dt = min(1.0 / 20, max(0, now - lastFrame))
        lastFrame = now
        update(dt: dt)
        draw()
    }

    func update(dt: Double) {}
    func setUniforms(_ encoder: MTLRenderCommandEncoder) {}

    private func draw() {
        guard bounds.width > 0, bounds.height > 0, let drawable = metalLayer.nextDrawable(),
              let buffer = fx.queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        setUniforms(encoder)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

private func simd(_ c: NSColor) -> SIMD4<Float> {
    let c = c.usingColorSpace(.sRGB) ?? c
    return SIMD4(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), 1)
}

/// Bir rengi ve tonu biraz kaydırılmış eşini döndürür.
private func colorPair(_ accent: NSColor?, shift: CGFloat, fallback: (SIMD4<Float>, SIMD4<Float>)) -> (SIMD4<Float>, SIMD4<Float>) {
    guard let accent = accent?.usingColorSpace(.sRGB) else { return fallback }
    var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
    accent.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
    var hue = (h + shift).truncatingRemainder(dividingBy: 1)
    if hue < 0 { hue += 1 }
    let partner = NSColor(hue: hue, saturation: s, brightness: v, alpha: 1)
    return (simd(accent), simd(partner))
}

// MARK: - Sıvı damla

/// Shader'a her karede giden değerler. Düzeni MSL'deki `DropUniforms` ile birebir aynı olmalı.
private struct DropUniforms {
    var size: SIMD2<Float>
    var time: Float
    var progress: Float
    var neckWidth: Float
    var lean: Float
    var glowA: SIMD4<Float>
    var glowB: SIMD4<Float>
}

private final class DropMetalView: ShaderView {
    var duration: Double = 1
    var hoverX: CGFloat = 0
    var reduceMotion = false
    var colors: (SIMD4<Float>, SIMD4<Float>) = (SIMD4(0.2, 0.9, 1, 1), SIMD4(0.7, 0.4, 1, 1))
    private var lean: Float = 0
    private var lastHoverX: CGFloat = 0

    override func update(dt: Double) {
        // Fare hızına göre damlanın yatması; yavaşça sönümlenir.
        let delta = Float(hoverX - lastHoverX)
        lastHoverX = hoverX
        lean = max(-1, min(1, lean * 0.88 + delta * 6))
    }

    override func setUniforms(_ encoder: MTLRenderCommandEncoder) {
        let elapsed = CACurrentMediaTime() - start
        let linear = min(1, elapsed / max(duration, 0.01))
        // Kübik yumuşak giriş-çıkış.
        let eased = linear < 0.5 ? 4 * linear * linear * linear : 1 - pow(-2 * linear + 2, 3) / 2
        var u = DropUniforms(
            size: SIMD2(Float(bounds.width), Float(bounds.height)),
            time: reduceMotion ? 0 : Float(elapsed),
            progress: Float(eased),
            neckWidth: Float(min(bounds.width - 24, 44)),
            lean: reduceMotion ? 0 : lean,
            glowA: colors.0, glowB: colors.1)
        encoder.setFragmentBytes(&u, length: MemoryLayout<DropUniforms>.stride, index: 0)
    }
}

private struct DropRepresentable: NSViewRepresentable {
    let fx: MetalFX
    let pipeline: MTLRenderPipelineState
    let duration: Double
    let hoverX: CGFloat
    let reduceMotion: Bool
    let colors: (SIMD4<Float>, SIMD4<Float>)

    func makeNSView(context: Context) -> DropMetalView {
        let view = DropMetalView(fx: fx, pipeline: pipeline)
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: DropMetalView, context: Context) {
        view.duration = duration
        view.hoverX = hoverX
        view.reduceMotion = reduceMotion
        view.colors = colors
    }
}

/// GPU'da çizilen sıvı damla; Metal yoksa Canvas sürümüne düşer.
struct GPULiquidDrop: View {
    let duration: Double
    /// Farenin çentiğe göre yatay konumu (-1…1); hızından damlanın eğimi hesaplanır.
    var hoverX: CGFloat = 0
    /// Kenar ışığının ana rengi; verilmezse temanın iki parlak tonu kullanılır.
    var accent: NSColor? = nil
    @ObservedObject private var motion = MotionPolicy.shared

    var body: some View {
        if let fx = MetalFX.shared, let pipeline = fx.pipeline("drop_fragment") {
            DropRepresentable(fx: fx, pipeline: pipeline, duration: duration, hoverX: hoverX,
                              reduceMotion: motion.reduceMotion,
                              colors: colorPair(accent, shift: 40.0 / 360,
                                                fallback: (simd(Theme.current.glowNS), simd(Theme.current.secondNS))))
                .allowsHitTesting(false)
        } else {
            LiquidDrop(duration: duration)
        }
    }
}

// MARK: - Sıvı seviye çubuğu

private struct LevelUniforms {
    var size: SIMD2<Float>
    var time: Float
    var level: Float
    var velocity: Float
    var thickness: Float
    var colorA: SIMD4<Float>
    var colorB: SIMD4<Float>
}

private final class LevelMetalView: ShaderView {
    var target: Double = 0
    var reduceMotion = false
    var thickness: Float = 6
    var colors: (SIMD4<Float>, SIMD4<Float>) = (SIMD4(1, 1, 1, 1), SIMD4(1, 1, 1, 1))
    /// Ekranda görünen (yaylı) seviye ve hızı.
    private var shown: Double = -1
    private var velocity: Double = 0

    override func update(dt: Double) {
        if shown < 0 || reduceMotion {
            // İlk karede hedefin biraz gerisinden akarak gelir.
            shown = reduceMotion ? target : target * 0.6
            velocity = 0
            return
        }
        // Hafif taşan yay: k = sertlik, c = sönüm.
        let k = 170.0, c = 17.0
        velocity += (k * (target - shown) - c * velocity) * dt
        shown += velocity * dt
    }

    override func setUniforms(_ encoder: MTLRenderCommandEncoder) {
        let elapsed = CACurrentMediaTime() - start
        var u = LevelUniforms(
            size: SIMD2(Float(bounds.width), Float(bounds.height)),
            time: reduceMotion ? 0 : Float(elapsed),
            level: Float(max(0, min(1.02, shown))),
            velocity: reduceMotion ? 0 : Float(max(-1, min(1, velocity / 3))),
            thickness: thickness,
            colorA: colors.0, colorB: colors.1)
        encoder.setFragmentBytes(&u, length: MemoryLayout<LevelUniforms>.stride, index: 0)
    }
}

private struct LevelRepresentable: NSViewRepresentable {
    let fx: MetalFX
    let pipeline: MTLRenderPipelineState
    let level: Double
    let reduceMotion: Bool
    let colors: (SIMD4<Float>, SIMD4<Float>)

    func makeNSView(context: Context) -> LevelMetalView {
        let view = LevelMetalView(fx: fx, pipeline: pipeline)
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: LevelMetalView, context: Context) {
        view.target = level
        view.reduceMotion = reduceMotion
        view.colors = colors
    }
}

/// Seviye değişince sıvı gibi akan, ucu dalgalanıp şişen çubuk (ses, parlaklık).
/// Metal yoksa düz bir kapsül çizer.
struct LiquidLevelBar: View {
    /// 0…1
    let level: Double
    var tint: NSColor = .white

    @ObservedObject private var motion = MotionPolicy.shared

    var body: some View {
        if let fx = MetalFX.shared, let pipeline = fx.pipeline("level_fragment") {
            LevelRepresentable(fx: fx, pipeline: pipeline, level: level, reduceMotion: motion.reduceMotion,
                               colors: colorPair(tint, shift: -25.0 / 360, fallback: (SIMD4(1, 1, 1, 1), SIMD4(1, 1, 1, 1))))
                .frame(height: 16)
                .allowsHitTesting(false)
        } else {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.16))
                    Capsule().fill(Color(nsColor: tint))
                        .frame(width: max(6, geo.size.width * level))
                        .animation(.liquidSnappy, value: level)
                }
            }
            .frame(height: 6)
            .padding(.horizontal, 7)
            .frame(height: 16)
        }
    }
}
