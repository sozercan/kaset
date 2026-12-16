import Metal
import simd

struct DeepColorUniforms: Equatable {
    var base: SIMD4<Float>
    var mesh: [SIMD4<Float>]
    var size: SIMD2<Float>
    var time: Float
    var settle: Float

    var packed: [SIMD4<Float>] {
        self.mesh + [self.base, SIMD4(self.size.x, self.size.y, self.time, self.settle)]
    }
}

@MainActor
final class DeepColorShader {
    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    private static var loading: Task<DeepColorShader?, Never>?

    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState

    private init(device: any MTLDevice, queue: any MTLCommandQueue, pipeline: any MTLRenderPipelineState) {
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
    }

    static func shared() async -> DeepColorShader? {
        if let loading {
            return await loading.value
        }
        let task = Task { await Self.make() }
        self.loading = task
        return await task.value
    }

    private static func make() async -> DeepColorShader? {
        let integrated = MTLCopyAllDevices().first(where: \.isLowPower)
        guard let device = integrated ?? MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try await device.makeLibrary(source: self.source, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "deepColorVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "deepColorFragment")
            descriptor.colorAttachments[0].pixelFormat = self.pixelFormat
            let pipeline = try await device.makeRenderPipelineState(descriptor: descriptor)
            return DeepColorShader(device: device, queue: queue, pipeline: pipeline)
        } catch {
            DiagnosticsLogger.ui.error("Deep Color Match shader failed to load: \(error.localizedDescription)")
            return nil
        }
    }

    func draw(_ uniforms: DeepColorUniforms, into texture: any MTLTexture, presenting drawable: (any MTLDrawable)? = nil) -> (any MTLCommandBuffer)? {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = self.queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        let packed = uniforms.packed
        encoder.setRenderPipelineState(self.pipeline)
        encoder.setFragmentBytes(packed, length: packed.count * MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        if let drawable {
            buffer.present(drawable)
        }
        buffer.commit()
        return buffer
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Varying { float4 position [[position]]; float2 uv; };

    vertex Varying deepColorVertex(uint id [[vertex_id]]) {
        float2 corner = float2((id << 1) & 2, id & 2);
        Varying out;
        out.position = float4(corner * 2.0 - 1.0, 0.0, 1.0);
        out.uv = float2(corner.x, 1.0 - corner.y);
        return out;
    }

    static float3 displayColor(float3 lab) {
        float l = lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z;
        float m = lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z;
        float s = lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z;
        float3 cone = float3(l * l * l, m * m * m, s * s * s);
        float3 rgb = float3(
            dot(float3(4.0767416621, -3.3077115913, 0.2309699292), cone),
            dot(float3(-1.2684380046, 2.6097574011, -0.3413193965), cone),
            dot(float3(-0.0041960863, -0.7034186147, 1.7076147010), cone));
        rgb = saturate(rgb);
        return select(1.055 * pow(rgb, 1.0 / 2.4) - 0.055, rgb * 12.92, rgb <= 0.0031308);
    }

    static float noise(float2 p) {
        return fract(52.9829189 * fract(dot(p, float2(0.06711056, 0.00583715))));
    }

    fragment float4 deepColorFragment(Varying in [[stage_in]], constant float4 *data [[buffer(0)]]) {
        float4 frame = data[7];
        float t = frame.z;
        float aspect = frame.x / max(frame.y, 1.0);
        float2 scale = aspect > 1.0 ? float2(aspect, 1.0) : float2(1.0, 1.0 / aspect);
        float2 p = in.uv * scale;

        p += 0.16 * float2(sin(p.y * 2.3 + t * 0.31), cos(p.x * 2.1 - t * 0.27));
        p += 0.09 * float2(sin(p.y * 4.1 - t * 0.23 + 1.7), cos(p.x * 3.7 + t * 0.29 + 0.6));
        p += 0.04 * float2(sin(p.y * 7.3 + t * 0.19 + 4.1), cos(p.x * 6.9 - t * 0.21 + 2.4));

        const float2 anchors[6] = {
            float2(0.12, 0.10), float2(0.88, 0.16), float2(0.30, 0.56),
            float2(0.70, 0.62), float2(0.10, 0.94), float2(0.92, 0.92)
        };
        float3 lab = float3(0.0);
        float total = 0.0;
        for (int i = 0; i < 6; i++) {
            float phase = float(i) * 1.9;
            float2 drift = 0.17 * float2(sin(t * (0.17 + 0.021 * i) + phase), cos(t * (0.14 + 0.017 * i) + phase * 1.3));
            float2 delta = p - (anchors[i] + drift) * scale;
            float weight = 1.0 / pow(dot(delta, delta) + 0.03, 2.3);
            lab += data[i].xyz * weight;
            total += weight;
        }
        lab /= total;

        float fold = sin(p.x * 2.6 + p.y * 1.9 + t * 0.11) * cos(p.y * 2.2 - p.x * 1.1 - t * 0.13);
        lab.x *= 1.0 + data[6].w * fold;
        lab = mix(lab, data[6].xyz, frame.w * smoothstep(0.18, 0.95, in.uv.y));

        float dither = (noise(in.position.xy) + noise(in.position.yx + 17.0) - 1.0) / 255.0;
        return float4(displayColor(lab) + dither, 1.0);
    }
    """
}
