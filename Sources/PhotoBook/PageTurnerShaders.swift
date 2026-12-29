import Metal
import simd

/// What the graphics chip needs to draw a book. The shaders are compiled from the text below when the app starts, because there is no
/// Metal compiler on the command line. Lengths are points, x to the right, y down, z towards the eye; the open pages lie at z = 0, where
/// one point is one point on screen.
final class TurnerKit: @unchecked Sendable {
    let device: MTLDevice, queue: MTLCommandQueue
    let backdrop, shadow, box, page, picture: MTLRenderPipelineState
    let solid, flat: MTLDepthStencilState
    let grid, cube, gridIndex, flatIndex: MTLBuffer
    static let cells = 110

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw LibraryError(errorDescription: "This Mac has no Metal.") }
        self.device = device; self.queue = queue
        let library = try device.makeLibrary(source: turnerShaders, options: nil)
        func pipeline(_ name: String, samples: Int = 4, blends: Bool = false) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: name + "Vertex"); d.fragmentFunction = library.makeFunction(name: name + "Colour")
            d.rasterSampleCount = samples
            let c = d.colorAttachments[0]!
            c.pixelFormat = .bgra8Unorm
            if samples > 1 { d.depthAttachmentPixelFormat = .depth32Float }
            if blends {
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor: d)
        }
        backdrop = try pipeline("backdrop"); shadow = try pipeline("shadow", blends: true); box = try pipeline("box"); page = try pipeline("page")
        picture = try pipeline("picture", samples: 1, blends: true)
        func depth(_ compare: MTLCompareFunction, writes: Bool) -> MTLDepthStencilState {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = compare; d.isDepthWriteEnabled = writes
            return device.makeDepthStencilState(descriptor: d)!
        }
        solid = depth(.lessEqual, writes: true); flat = depth(.always, writes: false)

        let n = Self.cells
        var points: [SIMD2<Float>] = [], index: [UInt16] = [], faces: [SIMD3<Float>] = []
        for j in 0...n { for i in 0...n { points.append([Float(i) / Float(n), Float(j) / Float(n)]) } }
        for j in 0..<n { for i in 0..<n { let a = UInt16(j * (n + 1) + i), c = a + UInt16(n + 1); index += [a, c, a + 1, a + 1, c, c + 1] } }
        for axis in 0..<3 { for side in [Float(0), 1] { for (u, v) in [(0, 0), (1, 0), (1, 1), (0, 0), (1, 1), (0, 1)] as [(Float, Float)] {
            var p = SIMD3<Float>(), normal = SIMD3<Float>()
            p[axis] = side; p[(axis + 1) % 3] = u; p[(axis + 2) % 3] = v; normal[axis] = side * 2 - 1
            faces += [p, normal]
        } } }
        grid = device.makeBuffer(bytes: points, length: points.count * 8)!
        gridIndex = device.makeBuffer(bytes: index, length: index.count * 2)!
        let corner = UInt16(n * (n + 1)), across = UInt16(n)
        flatIndex = device.makeBuffer(bytes: [0, corner, across, across, corner, corner + across], length: 12)!
        cube = device.makeBuffer(bytes: faces, length: faces.count * 16)!
    }

    // These lie in memory exactly as the shaders read them.
    struct World {
        var matrix = matrix_identity_float4x4
        /// Half the window, and the middle of the open book from the window's middle.
        var view = SIMD4<Float>()
        /// How far away the eye is, a page's width, 1 for dark, a page's height.
        var more = SIMD4<Float>()
    }
    struct Paper {
        var matrix = matrix_identity_float4x4
        /// Direction x and y, distance and radius of the bend; a radius of 0 is flat.
        var bend = SIMD4<Float>(1, 0, 0, 0)
        /// 1 or -1 for the side it starts on, 1 when flat paper shows its own side only, order before and after the turn.
        var info = SIMD4<Float>()
        /// Light, and 1 for a page whose spine is at its right edge.
        var look = SIMD4<Float>(1, 0, 0, 0)
    }
    struct Shades { var count = SIMD4<Float>(), bends = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>()), sides = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>()) }
    struct Box {
        var matrix = matrix_identity_float4x4
        var low = SIMD4<Float>(), high = SIMD4<Float>(), colour = SIMD4<Float>()
        /// What it is (0 plain, 1 cover, 2 pages, 3 spine), how much wider it is at the bottom, how far down its outer end hangs, number of sheets.
        var info = SIMD4<Float>()
        /// Where its picture starts and ends across, where the groove is, and how much light falls on it (0 shows the bare picture).
        var picture = SIMD4<Float>(0, 1, 0, 0)
    }
    struct Shadow { var box = SIMD4<Float>(), info = SIMD4<Float>() }
    struct Picture { var rect = SIMD4<Float>(), part = SIMD4<Float>(), size = SIMD4<Float>(), colour = SIMD4<Float>() }
}

private let turnerShaders = """
#include <metal_stdlib>
using namespace metal;
struct World { float4x4 m; float4 view, more; };
struct Paper { float4x4 m; float4 bend, info, look; };
struct Shades { float4 count; float4 bends[8]; float4 sides[8]; };
struct Box { float4x4 m; float4 low, high, colour, info, picture; };
struct Shadow { float4 box, info; };
struct Picture { float4 rect, part, size, colour; };
constexpr sampler smoothly(filter::linear, mip_filter::linear, max_anisotropy(8), address::clamp_to_edge);
constexpr sampler plainly(filter::linear, address::clamp_to_edge);

// `order` puts paper that lies in the same plane on top of each other.
static float4 seen(float3 p, constant World& w, float order) {
    float4 v = w.m * float4(p, 1);
    float q = (w.more.x - v.z) / w.more.x;
    float2 at = v.xy + w.view.zw * q;
    return float4(at.x / w.view.x, -at.y / w.view.y, q * 1.142857 - 0.428571 - order * 0.0003 * q, q);
}

// The colours of the open pages, far out of focus.
struct BackdropOut { float4 position [[position]]; float2 at; };
vertex BackdropOut backdropVertex(uint i [[vertex_id]]) {
    float2 p = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1);
    return { float4(p, 0.9999, 1), float2(p.x + 1, 1 - p.y) / 2 };
}
fragment float4 backdropColour(BackdropOut in [[stage_in]], constant World& w [[buffer(1)]], constant float4* wash [[buffer(2)]]) {
    float2 u = ((in.at - 0.5) * 0.84 + 0.5) * float2(12, 8) - 0.5, f = fract(u), i = floor(u);
    float3 c = 0; float all = 0;
    for (int y = -1; y <= 2; y++) for (int x = -1; x <= 2; x++) {
        float2 d = max(1 - abs(float2(x, y) - f) * 0.5, 0.0);
        d = d * d * (3 - 2 * d);
        int2 at = int2(clamp(i + float2(x, y), float2(0), float2(11, 7)));
        c += wash[at.y * 12 + at.x].rgb * d.x * d.y; all += d.x * d.y;
    }
    c /= all;
    float grey = dot(c, float3(0.3, 0.6, 0.1));
    c = max(mix(float3(grey), c, 1.7), 0.0);
    c = mix(mix(c, float3(1), 0.62), c * 0.3 + float3(0.022, 0.023, 0.028), w.more.z);
    c *= 1 - mix(0.07, 0.4, w.more.z) * smoothstep(0.25, 0.85, length((in.at - 0.5) * float2(1, 0.9)));
    c += (fract(sin(dot(in.position.xy, float2(12.9898, 78.233))) * 43758.5453) - 0.5) / 200;
    return float4(c, 1);
}

struct ShadowOut { float4 position [[position]]; float2 at; };
vertex ShadowOut shadowVertex(uint i [[vertex_id]], constant World& w [[buffer(1)]], constant Shadow& s [[buffer(2)]]) {
    float2 a = float2(i & 1, i >> 1), p = mix(s.box.xy - s.info.x * 2, s.box.zw + s.info.x * 2, a);
    return { seen(float3(p, s.info.z), w, 0), p };
}
fragment float4 shadowColour(ShadowOut in [[stage_in]], constant Shadow& s [[buffer(2)]]) {
    float b = s.info.x;
    float2 d = abs(in.at - (s.box.xy + s.box.zw) / 2) - (s.box.zw - s.box.xy) / 2 + b / 2;
    float far = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - b / 2, k = 1 - smoothstep(-b, b * 1.6, far);
    float a = s.info.y * k * k;
    return float4(float3(0.02, 0.03, 0.06) * a, a);
}

struct BoxOut { float4 position [[position]]; float3 at, normal, face; float2 rim; };
vertex BoxOut boxVertex(uint i [[vertex_id]], const device float3* cube [[buffer(0)]], constant World& w [[buffer(1)]], constant Box& b [[buffer(2)]]) {
    float3 a = cube[i * 2], face = cube[i * 2 + 1], p = mix(b.low.xyz, b.high.xyz, a);
    p.x += b.info.y * (1 - a.z) * a.x;
    p.y += (a.y * 2 - 1) * b.low.w * (1 - a.z);
    p.z -= b.info.z * a.x;
    BoxOut out;
    out.position = seen((b.m * float4(p, 1)).xyz, w, 0);
    out.at = a; out.face = face; out.normal = (w.m * b.m * float4(face, 0)).xyz;
    out.rim = b.high.xy - b.low.xy;
    return out;
}
static float hash(float x) { return fract(sin(x * 91.7) * 4375.5); }
fragment float4 boxColour(BoxOut in [[stage_in]], constant Box& b [[buffer(2)]], texture2d<float> cover [[texture(0)]]) {
    float3 n = normalize(in.normal), light = normalize(float3(-0.38, -0.62, 0.72)), c = b.colour.rgb;
    float bright = max(dot(n, light), 0.0) / 0.72;
    int kind = int(b.info.x);
    if (kind == 1 && in.face.z > 0.5) {
        float x = in.at.x, u = mix(b.picture.x, b.picture.y, x);
        c = b.colour.w > 0 ? cover.sample(smoothly, float2(u, in.at.y)).rgb : c;
        // The groove where the board bends, soft as cloth pressed into it.
        float groove = b.picture.z, real = b.picture.w;
        c *= 1 - real * (0.3 * exp(-pow((x - groove) / 0.0065, 2.0)) + 0.1 * exp(-pow((x - groove) / 0.02, 2.0)));
        c += real * 0.1 * exp(-pow((x - groove - 0.012) / 0.007, 2.0));
        c *= 1 - real * 0.28 * exp(-x / 0.006);
        // Silk paper: a wide, faint sheen that wanders as the book leans.
        float3 half_ = normalize(light + normalize(float3((in.at.xy - 0.5) * float2(-0.7, -0.8), 1.0)));
        float sheen = pow(max(dot(n, half_), 0.0), 22.0);
        c = c * mix(1.0, 0.6 + 0.4 * min(bright, 1.1), real) + float3(1, 0.99, 0.97) * sheen * 0.11 * real;
        float edge = min(min((1 - x) * in.rim.x, in.at.y * in.rim.y), (1 - in.at.y) * in.rim.y);
        c += 0.13 * (1 - smoothstep(0.0, 2.2, edge)) * real;
    } else if (kind == 3 && (in.face.x < -0.5 || in.face.z > 0.5)) {
        c = b.colour.w > 0 ? cover.sample(smoothly, float2(mix(b.picture.x, b.picture.y, in.at.z), in.at.y)).rgb : c;
        float round = (in.at.z - 0.5) * 2;
        c *= (0.62 + 0.42 * min(bright * 1.5, 1.0)) * (1 - 0.22 * pow(abs(round), 5.0));
    } else if (kind == 2) {
        // The edges of the sheets, one line each, dissolving into grey where they are too fine to see.
        float z = in.at.z * b.info.w, f = max(fwidth(z), 0.0001);
        float line = hash(floor(z)) * 0.15 + 0.14 * smoothstep(0.32, 0.5, abs(fract(z) - 0.5));
        c *= 1 - line * (1 - smoothstep(0.35, 1.3, f)) - 0.06 * smoothstep(0.35, 1.3, f);
        c *= (0.84 + 0.16 * min(bright, 1.0)) * (1 - 0.34 * pow(1 - in.at.z, 3.0));
    } else {
        // The cover's paper goes around the edges of the boards.
        if (b.colour.w > 0 && abs(in.face.z) < 0.5) c = cover.sample(smoothly, float2(mix(b.picture.x, b.picture.y, in.at.x), in.at.y)).rgb;
        c *= 0.6 + 0.42 * min(bright, 1.05);
    }
    return float4(c, 1);
}

struct PaperOut { float4 position [[position]]; float2 on, over; float3 normal; float turn; };
vertex PaperOut pageVertex(uint i [[vertex_id]], const device float2* grid [[buffer(0)]], constant World& w [[buffer(1)]], constant Paper& u [[buffer(2)]]) {
    float side = w.more.y, r = u.bend.w, angle = 0, z = 0;
    float2 a = grid[i], p = float2(a.x * side, (a.y - 0.5) * w.more.w), n = u.bend.xy;
    float along = dot(p, n), q = along - u.bend.z, to = along;
    if (r > 0 && q > 0) {
        if (q < M_PI_F * r) { angle = q / r; to = u.bend.z + r * sin(angle); z = r * (1 - cos(angle)); }
        else { angle = M_PI_F; to = u.bend.z - (q - M_PI_F * r); z = 2 * r; }
    }
    p += n * (to - along);
    float dir = u.info.x;
    PaperOut out;
    out.on = a; out.over = float2(p.x * dir, p.y); out.turn = angle;
    out.normal = (w.m * u.m * float4(-sin(angle) * n.x * dir, -sin(angle) * n.y, cos(angle), 0)).xyz;
    out.position = seen((u.m * float4(out.over, z, 1)).xyz, w, mix(u.info.z, u.info.w, angle / M_PI_F));
    return out;
}
// How dark it is under the leaves that are bent over this point of a flat page.
static float shade(float2 p, constant Shades& s, float side, float high) {
    float light = 1;
    for (int i = 0; i < int(s.count.x); i++) {
        float4 b = s.bends[i];
        float r = b.w;
        if (r < 0.5) continue;
        float2 n = b.xy, q = float2(p.x * s.sides[i].x, p.y) - float2(0.1 * s.sides[i].x, 0.5) * r;
        float a = dot(q, n) - b.z, back = a < 0 ? -2 * a + M_PI_F * r : M_PI_F * r - r * asin(clamp(a / r, 0.0, 1.0)) - a;
        float2 m = q + n * back, d = abs(m - float2(side / 2, 0)) - float2(side, high) / 2;
        float far = max(length(max(d, 0.0)) + min(max(d.x, d.y), 0.0), a - r), soft = 8 + r * 1.5;
        light *= 1 - 0.46 * min(1.0, r / (0.035 * side)) * (1 - smoothstep(-soft * 0.55, soft, far));
    }
    return light;
}
// The stage's own fold (`PagePainter.fold`): the page bends down towards the spine.
static float fold(float x) {
    float t = 1 - x / 0.13;
    if (t <= 0) return 0;
    if (t < 0.35) return mix(0.0, 0.012, t / 0.35);
    if (t < 0.7) return mix(0.012, 0.05, (t - 0.35) / 0.35);
    if (t < 0.92) return mix(0.05, 0.12, (t - 0.7) / 0.22);
    return mix(0.12, 0.21, (t - 0.92) / 0.08);
}
fragment float4 pageColour(PaperOut in [[stage_in]], bool isFront [[front_facing]], constant World& w [[buffer(1)]], constant Paper& u [[buffer(2)]],
                           constant Shades& s [[buffer(3)]], texture2d<float> first [[texture(0)]], texture2d<float> second [[texture(1)]]) {
    bool isFlat = u.info.y > 0.5, starts = isFlat || isFront != (u.info.x > 0);
    float x = (u.look.y > 0.5) == starts ? 1 - in.on.x : in.on.x;
    float3 c = starts ? first.sample(smoothly, float2(x, in.on.y)).rgb : second.sample(smoothly, float2(x, in.on.y)).rgb;
    c *= 1 - fold(in.on.x);
    if (in.turn > 0) {
        float3 n = normalize(starts ? in.normal : -in.normal), light = normalize(float3(-0.42, -0.4, 0.82));
        float bright = dot(n, light) / light.z;
        c *= mix(0.56, 1.0, clamp(bright, 0.0, 1.0));
        c += 0.1 * pow(max(dot(n, normalize(light + float3(0, 0, 1))), 0.0), 30.0) * smoothstep(0.05, 0.5, in.turn) * smoothstep(3.1, 2.6, in.turn);
        // The cut edge of thick paper catches the light.
        float edge = min((1 - in.on.x) * w.more.y, min(in.on.y, 1 - in.on.y) * w.more.w);
        c = mix(c, float3(0.95), 0.6 * (1 - smoothstep(0.0, 1.3, edge)) * smoothstep(0.1, 0.6, in.turn));
    }
    // The shadow ends softly where the paper bends up out of it, or a picture to the edges would show a line there.
    if (in.turn < 0.9 && s.count.x > 0) c *= mix(shade(in.over, s, w.more.y, w.more.w), 1.0f, smoothstep(0.0f, 0.9f, in.turn));
    return float4(c * u.look.x, 1);
}

// Puts photos and words on a page just as Core Animation does: linear sampling, soft edges where they do not meet the pixels.
struct PictureOut { float4 position [[position]]; float2 at; };
vertex PictureOut pictureVertex(uint i [[vertex_id]], constant Picture& p [[buffer(1)]]) {
    float2 a = float2(i & 1, i >> 1), at = mix(floor(p.rect.xy), ceil(p.rect.zw), a), clip = at / p.size.xy * 2 - 1;
    return { float4(clip.x, -clip.y, 0, 1), at };
}
fragment float4 pictureColour(PictureOut in [[stage_in]], constant Picture& p [[buffer(1)]], texture2d<float> picture [[texture(0)]]) {
    float2 across = clamp(min(in.at + 0.5, p.rect.zw) - max(in.at - 0.5, p.rect.xy), 0.0, 1.0);
    float2 u = (in.at - p.rect.xy) / (p.rect.zw - p.rect.xy);
    float4 c = p.size.z > 0.5 ? picture.sample(plainly, p.part.xy + u * p.part.zw) : p.colour;
    if (p.size.w > 0.5) c.a = 1;
    return c * across.x * across.y;
}
"""
