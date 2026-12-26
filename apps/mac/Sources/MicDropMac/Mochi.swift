import CoreGraphics
import Foundation
import Metal
import QuartzCore

/// How far Mochi leans: its top goes ahead with the pointer, and it swings back when the pointer stops.
struct Swing {
    static let most = 0.6
    private(set) var angle = 0.0
    private var speed = 0.0

    /// `across`: how fast the pointer goes to the right, in points a second.
    mutating func step(_ across: Double, _ dt: Double) {
        let target = max(-Self.most, min(Self.most, 0.0005 * across))
        for _ in 0..<4 { // small steps, so it is the same on a slow and a fast screen
            speed += ((target - angle) * 210 - speed * 15) * dt / 4
            angle += speed * dt / 4
        }
    }
}

/// The mic drop: a small hop, down to the floor, two bounces, and then it lies there. Times in seconds, lengths in sizes of Mochi.
struct Fall {
    static let deepest = 3.45
    private static let pull = 42.0, hop = 2.6, lying = -0.783
    /// How far below it the floor is.
    let floor: Double
    let landing: Double, bounce: Double, end: Double
    private let hit: Double, small: Double

    init(floor: Double = Fall.deepest) {
        self.floor = max(0, min(Self.deepest, floor))
        hit = (Self.hop * Self.hop + 2 * Self.pull * self.floor).squareRoot()
        landing = (Self.hop + hit) / Self.pull
        bounce = 2 * 0.36 * hit / Self.pull
        small = 2 * 0.36 * 0.34 * hit / Self.pull
        end = landing + 0.88
    }

    func at(_ t: Double) -> (place: CGPoint, lean: Double, squash: Double) {
        func flat(_ time: Double, _ much: Double, _ long: Double) -> Double { much * min(1, hit / 17) * exp(-pow((t - time - 0.012) / long, 2)) }
        let squash = 1 - flat(landing, 0.24, 0.040) - flat(landing + bounce, 0.10, 0.035), x = 0.25 * min(1, t / landing)
        if t < landing { let e = t / landing; return (CGPoint(x: x, y: Self.hop * t - Self.pull / 2 * t * t), Self.lying * (0.25 * e + 0.75 * e * e), squash) }
        let a = t - landing, b = a - bounce
        func high(_ t: Double, _ long: Double) -> Double { Self.pull / 2 * t * (long - t) }
        if a < bounce { return (CGPoint(x: x, y: high(a, bounce) - floor), Self.lying - 0.30 * sin(.pi * a / bounce), squash) }
        if b < small { return (CGPoint(x: x, y: high(b, small) - floor), Self.lying - 0.08 * sin(.pi * b / small), squash) }
        return (CGPoint(x: x, y: -floor), Self.lying, squash)
    }
}

/// One moment of Mochi. The same fields in the same order as `Look` in the drawing code below.
struct MochiLook {
    var middle = SIMD2<Float>()         // in pixels, from the top left
    var unit: Float = 26                // its size: half its width, in pixels
    var time: Float = 0                 // seconds, for breathing and blinking
    var lean: Float = 0
    var awake: Float = 1                // 0 asleep, 1 it listens
    var eyes = SIMD2<Float>()           // where it looks, -1...1
    var phase: Float = 0                // of the waveform
    var gone: Float = 0                 // seconds since it was done; before that 0
    var opacity: Float = 1
    var samples: Float = 3              // a side, for each pixel
    var squash: Float = 1               // flatter when it lands
}

/// Draws Mochi on the graphics chip.
final class MochiPainter: @unchecked Sendable {
    /// nil when this Mac or iPhone can't draw it. The arrow stays then.
    static let shared = MochiPainter()
    /// How loud it was: this many values, from now to `WaveMotion.memory` ago.
    static let levels = 32

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try device.makeLibrary(source: Self.code, options: nil)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "corner")
            d.fragmentFunction = library.makeFunction(name: "mochi")
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device.makeRenderPipelineState(descriptor: d)
        } catch { NSLog("MicDrop can't draw Mochi: \(error)"); return nil }
        self.device = device; self.queue = queue
    }

    func paint(_ look: MochiLook, _ levels: [Float], into texture: MTLTexture) -> MTLCommandBuffer? {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0) // not in shared/design: see-through
        pass.colorAttachments[0].storeAction = .store
        guard levels.count == Self.levels, let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var look = look
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&look, length: MemoryLayout<MochiLook>.stride, index: 0)
        encoder.setFragmentBytes(levels, length: levels.count * MemoryLayout<Float>.stride, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        return buffer
    }

    // Colours are in sRGB and already multiplied by their opacity. y goes up, and 1 is half of Mochi's width.
    private static let code = """
    #include <metal_stdlib>
    using namespace metal;
    struct Look { float2 middle; float unit, time, lean, awake; float2 eyes; float phase, gone, opacity, samples, squash; };
    constant float tilt = 0.6; // of the handle
    constant float memory = \(WaveMotion.memory);

    static float heard(constant float* v, float ago) { float x = clamp(ago / memory, 0.0, 1.0) * \(levels - 1); int i = min(int(x), \(levels - 2)); return mix(v[i], v[i + 1], x - i); }
    static float soft(constant float* v, float ago) { float s = 0, a = 0; for (int i = -4; i <= 4; i++) { float w = exp(-i * i * 0.14); s += w * heard(v, ago + i * 0.05); a += w; } return s / a; }
    static float2 turned(float2 p, float a) { float c = cos(a), s = sin(a); return float2(c * p.x - s * p.y, s * p.x + c * p.y); }
    static float4 over(float4 a, float4 b) { return a + b * (1 - a.a); }

    // The collar goes round the handle, so its edges are bent
    static float4 collar(float2 w, float u) {
        float x = clamp(w.x / 0.59, -1.0, 1.0); w.y += 0.11 * sqrt(1 - x * x) - 0.05;
        float2 q = abs(float2(w.x, w.y + 0.98)) - float2(0.54, 0.07); float d = min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - 0.05, inside = smoothstep(u * 0.8, -u * 0.8, d), up = (w.y + 0.98) / 0.12;
        float3 c = float3(1.0, 0.52, 0.58) * (0.98 - 0.22 * x * x) + 0.45 * exp(-pow((x + 0.45) * 4.0, 2.0)); c *= 1 - 0.30 * smoothstep(0.1, -1.0, up); c += 0.18 * exp(-pow((up + 0.35) * 4.0, 2.0)) * (1 - x * x);
        return float4(saturate(c) * inside, inside);
    }

    // The handle: pearl white, with five lights that climb with the voice. `head`: how far it is from the body, which shades it
    static float4 handle(float2 w, constant Look& k, constant float* v, float u, float head) {
        if (abs(w.x) > 0.75 || w.y > -0.3 || w.y < -3.2) return 0;
        float up = w.y + 3.05, wide = mix(0.46, 0.36, saturate((-0.8 - w.y) / 2.25)); if (up < 0.34) wide *= up <= 0 ? 0 : pow(max(0.0, 1 - pow(1 - up / 0.34, 2.5)), 0.4);
        float inside = wide <= 0 ? 0 : smoothstep(-u * 0.8, u * 0.8, wide - abs(w.x)), x = clamp(w.x / max(wide, 1e-3), -1.0, 1.0);
        float3 c = float3(0.985, 0.965, 0.97) * (1 - float3(0.13, 0.25, 0.21) * pow(abs(x), 3.0)) - float3(0.02, 0.07, 0.05) * (x * 0.5 + 0.5); c += 0.10 * exp(-pow((x + 0.55) * 5.0, 2.0)); c *= 1 - float3(0.06, 0.24, 0.21) * smoothstep(0.55, 0.0, head);
        float cap = smoothstep(-2.72 - u, -2.72 + u, w.y + 0.07 * sqrt(1 - x * x)); c = mix(float3(1.0, 0.50, 0.56) * (1 - 0.22 * pow(abs(x), 3.0)) + 0.30 * exp(-pow((x + 0.50) * 5.0, 2.0)), c, cap);
        for (int i = 0; i < 5; i++) {
            float n = i / 4.0, on = smoothstep(n * 0.78 + 0.03, n * 0.78 + 0.15, heard(v, 0.02 * i)) * k.awake, l = length((w - float2(0, 0.285 * i - 2.46)) / float2(0.96, 1));
            float3 lamp = n < 0.5 ? mix(float3(1.0, 0.70, 0.22), float3(1.0, 0.45, 0.28), n * 2) : mix(float3(1.0, 0.45, 0.28), float3(0.98, 0.22, 0.48), n * 2 - 1);
            c = mix(c, lamp, 0.42 * on * exp(-max(l - 0.08, 0.0) * 9.0)); c = mix(c, mix(float3(0.86, 0.79, 0.82), lamp, on), smoothstep(u * 0.8, -u * 0.8, l - 0.113)); c = mix(c, float3(1), 0.45 * on * smoothstep(0.085, 0.0, l));
        }
        return over(collar(w, u), float4(saturate(c) * inside, inside));
    }

    static float4 draw(float2 p, constant Look& k, constant float* v) {
        p.y = (p.y + 0.95) / k.squash - 0.95; p.x *= sqrt(k.squash);
        float t = k.time, u = 1 / k.unit, hum = heard(v, 0) * k.awake; bool done = k.gone > 0;
        // The body: a soft ball that breathes, and grows taller with the voice
        float2 w = turned(p, k.lean - tilt), q = turned(p, k.lean - tilt * 0.85); // the handle, and the head, which goes with it
        float tall = 0.90 + 0.10 * hum + 0.018 * sin(t * 2.6), wide = 1.06 - 0.055 * hum - 0.012 * sin(t * 2.6);
        float2 b = float2(q.x / wide, (q.y + 0.04) / tall); b.x /= 1 + 0.09 * smoothstep(0.75, -0.75, b.y);
        float r = pow(pow(abs(b.x), 2.35) + pow(abs(b.y), 2.35), 1 / 2.35), d = (r - 1) * tall;
        // Behind it: its shadow, and the voice as a warm light that goes outwards
        float2 low = turned(p - float2(0.05, -0.20), k.lean - tilt); float below = saturate(-low.y / 2.7), far = length(low + float2(0, 2.7 * below)) - mix(0.92, 0.34, below);
        float4 o = float4(0.20, 0.02, 0.05, 1) * 0.24 * exp(-pow(max(far + 0.06, 0.0) * 3.6, 1.3));
        float I = k.awake * soft(v, max(d, 0.0) * 0.35) * 0.42 * exp(-max(d, 0.0) * 1.7);
        o = over(handle(w, k, v, u, d), over(float4(float3(1.0, 0.52, 0.42) * I, I * 0.7), o));
        float inside = smoothstep(u * 0.8, -u * 0.8, d); if (inside <= 0) return o;
        float light = saturate(0.5 + 0.5 * dot(float2(-0.42, 0.90), b));
        float3 c = mix(float3(0.97, 0.34, 0.47), float3(1.0, 0.66, 0.50), smoothstep(0.05, 0.75, light)); c = mix(c, float3(1.0, 0.83, 0.66), smoothstep(0.70, 1.05, light) * 0.8);
        c += 0.20 * pow(saturate(r), 9.0) * float3(1.0, 0.75, 0.7);
        float2 shine = turned(b - float2(-0.42, 0.58), -0.55) / float2(0.27, 0.12); c = mix(c, float3(1), 0.55 * smoothstep(1.0, 0.1, length(shine)));

        float2 face = q - float2(0.13 * k.eyes.x + 0.03 * sin(t * 0.9), 0.02 + 0.03 * hum + 0.08 * k.eyes.y);
        float3 dark = float3(0.24, 0.06, 0.13);
        // Asleep until it listens; then it blinks now and then; done, it closes its eyes happily
        float closed = max(1 - k.awake, smoothstep(0.075, 0.0, abs(fract(t * 0.30) - 0.5) * 3.3)), asleep = smoothstep(0.75, 0.35, k.awake);
        for (int side = -1; side <= 1; side += 2) {
            float2 cheek = (face - float2(side * 0.60, -0.10)) / float2(0.17, 0.12); c = mix(c, float3(0.99, 0.30, 0.42), 0.50 * exp(-dot(cheek, cheek) * 1.1));
            float2 e = face - float2(side * 0.36, 0.20);
            if (done) { float arc = abs(length(e - float2(0, -0.07)) - 0.13) - 0.035; c = mix(c, dark, e.y > -0.05 ? smoothstep(u * 0.7, -u * 0.7, arc) : 0); continue; }
            float open = mix(0.165 + 0.02 * hum, 0.028, closed), width = mix(0.105, 0.125, closed);
            c = mix(c, dark, smoothstep(u * 0.9, -u * 0.9, (length(e / float2(width, open)) - 1) * min(width, open)) * (1 - asleep));
            float lid = abs(length(e - float2(0, 0.07)) - 0.13) - 0.030; c = mix(c, dark, (e.y < 0.05 ? smoothstep(u * 0.7, -u * 0.7, lid) : 0) * asleep);
            c = mix(c, float3(1), smoothstep(u * 0.8, -u * 0.8, length(e - float2(-0.035, 0.065)) - 0.036) * (1 - closed));
        }
        // Its mouth: a smile that turns into the waveform, and the waveform rides on the smile
        float speak = done ? 0 : smoothstep(0.05, 0.24, soft(v, 0.05)) * k.awake, y = face.y + 0.27, happy = 0.62 * face.x * face.x - 0.085;
        float smile = 0.95 * face.x * face.x - 0.035, slant = sqrt(1 + 3.6 * face.x * face.x);
        c = mix(c, dark, smoothstep(0.036 + u, 0.036 - u, abs(y - smile) / slant) * smoothstep(0.20 + u, 0.20 - u, abs(face.x)) * (1 - speak));
        y -= happy * speak;
        float s = face.x / 1.16 + 0.5;
        if (s > 0 && s < 1 && speak > 0) {
            float away = abs(s - 0.5) * 2, high = 0.235 * pow(1 - away * away, 1.5) * (0.10 + 0.90 * pow(heard(v, away * 0.18), 0.75)), turn = (s - 0.5) * 6.2831853;
            const float4 ribbons[3] = { float4(1.7, 0.72, 0.4, 0.95), float4(2.2, -0.9, 2.3, 0.80), float4(1.9, 1.1, 4.1, 0.88) }; const float twist[3] = { 1.5, 1.2, 0.9 }; // waves, speed, start, size
            for (int i = 0; i < 3; i++) {
                float a = turn * ribbons[i].x + k.phase * ribbons[i].y + ribbons[i].z, y1 = high * ribbons[i].w * sin(a), y2 = high * ribbons[i].w * 0.45 * sin(a + twist[i]);
                c = mix(c, float3(0.62, 0.04, 0.28), 0.36 * speak * smoothstep(-u, u, y - min(y1, y2)) * smoothstep(-u, u, max(y1, y2) - y) * smoothstep(0.0, 2 * u, abs(y1 - y2)));
            }
            float a = turn * 2 + k.phase, y0 = high * 0.72 * sin(a), slope = high * 0.72 * cos(a) * 2 * 6.2831853 / 1.16;
            c = mix(c, float3(1, 0.97, 0.93), speak * smoothstep(0.030 + u, 0.030 - u, abs(y - y0) / sqrt(1 + slope * slope)) * smoothstep(1.0, 0.86, away));
        }
        return over(float4(saturate(c) * inside, inside), o);
    }

    struct Corner { float4 at [[position]]; };
    vertex Corner corner(uint i [[vertex_id]]) { return { float4(float2(i & 1, i >> 1) * 2 - 1, 0, 1) }; }
    fragment float4 mochi(Corner in [[stage_in]], constant Look& k [[buffer(0)]], constant float* v [[buffer(1)]]) {
        int n = max(int(k.samples), 1); float4 sum = 0;
        for (int i = 0; i < n * n; i++) { float2 at = in.at.xy + (float2(i % n, i / n) + 0.5) / n - 0.5 - k.middle; sum += clamp(draw(float2(at.x, -at.y) / k.unit, k, v), 0.0, 1.0); }
        sum /= n * n;
        float2 g = fract(in.at.xy * float2(0.1234, 0.5621)); g += dot(g, g + 45.32); // a little grain, or the light shows rings
        return max(sum + (fract(g.x * g.y) - 0.5) / 255 * step(0.004, sum.a), 0.0) * k.opacity;
    }
    """
}

/// Mochi: a small soft friend that is the head of a microphone. Its smile is our waveform. Its position is the middle of the head.
final class MochiLayer: CAMetalLayer, @unchecked Sendable {
    /// Room for its light, and half of its own width.
    static let side: CGFloat = 160, size: CGFloat = 13
    private let work = DispatchQueue(label: "micdrop.mochi", qos: .userInteractive)
    private let free = DispatchSemaphore(value: 1)

    init(room: CGFloat = MochiLayer.side) {
        super.init()
        bounds = CGRect(x: 0, y: 0, width: room, height: room)
        isOpaque = false
        pixelFormat = .bgra8Unorm
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        device = MochiPainter.shared?.device
        sharpness(2)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    func sharpness(_ scale: CGFloat) {
        guard contentsScale != scale || drawableSize.width != bounds.width * scale else { return }
        contentsScale = scale
        drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
    }

    /// `at`: away from the middle, in sizes, y up. `voice`: how loud it was so many seconds ago.
    /// Never waits: the keys come in on the same thread. While the last picture isn't ready, this one is left out.
    func pose(_ pose: MochiLook, size: CGFloat = MochiLayer.size, scale: CGFloat = 1, at: CGPoint = .zero, voice: (Double) -> Double) {
        guard let painter = MochiPainter.shared, free.wait(timeout: .now()) == .success else { return }
        var look = pose
        let pixels = Float(size * contentsScale), half = Float(drawableSize.width / 2)
        look.unit = pixels * Float(scale)
        look.middle = SIMD2(half + Float(at.x) * pixels, half - Float(at.y) * pixels)
        look.samples = contentsScale < 2 ? 4 : contentsScale < 3 ? 3 : 2
        let levels = (0..<MochiPainter.levels).map { Float(max(0, min(1, voice(Double($0) / Double(MochiPainter.levels - 1) * WaveMotion.memory)))) }
        work.async { [self, look] in
            autoreleasepool {
                guard let drawable = nextDrawable(), let buffer = painter.paint(look, levels, into: drawable.texture) else { free.signal(); return }
                buffer.present(drawable)
                buffer.addCompletedHandler { _ in self.free.signal() }
                buffer.commit()
            }
        }
    }
}
