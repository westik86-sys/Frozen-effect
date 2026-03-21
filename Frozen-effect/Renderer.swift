import MetalKit
import simd

final class Renderer: NSObject, MTKViewDelegate {
    private struct Vertex {
        var position: SIMD2<Float>
        var uv: SIMD2<Float>
    }

    private struct HeatUniforms {
        var brushRadius: Float
        var brushStrength: Float
        var diffusion: Float
        var decay: Float
        var stampCount: UInt32
        var aspectRatio: Float
        var _padding: SIMD2<Float> = .zero
    }

    private struct FragmentUniforms {
        var frostTint: SIMD3<Float>
        var frostAlpha: Float
        var noiseScale: Float
        var crystalScale: Float
        var crystalStrength: Float
        var edgeIntensity: Float
        var edgeSoftness: Float
        var shimmerStrength: Float
        var revealStart: Float
        var revealEnd: Float
        var _padding: SIMD3<Float> = .zero
    }

    private let quadVertices: [Vertex] = [
        Vertex(position: [-1, -1], uv: [0, 1]),
        Vertex(position: [1, -1], uv: [1, 1]),
        Vertex(position: [-1, 1], uv: [0, 0]),
        Vertex(position: [1, 1], uv: [1, 0]),
    ]

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let renderPipelineState: MTLRenderPipelineState
    private let heatPipelineState: MTLComputePipelineState
    private let vertexBuffer: MTLBuffer

    private var maskTextures: [MTLTexture] = []
    private var activeMaskIndex = 0
    private var textureSize = MTLSize(width: 1, height: 1, depth: 1)

    private let maxBrushPoints = 24
    private var pendingBrushPoints: [SIMD2<Float>] = []
    private var lastTouchPoint: SIMD2<Float>?
    private var touchIsActive = false

    private var brushRadius: Float = 0.07
    private var brushStrength: Float = 0.18
    private var diffusion: Float = 0.14
    private var decay: Float = 0.992
    private var revealStart: Float = 0.12
    private var revealEnd: Float = 0.70
    private var frostTint = SIMD3<Float>(0.86, 0.93, 0.985)
    private var frostAlpha: Float = 0.72
    private var noiseScale: Float = 4.2
    private var crystalScale: Float = 28.0
    private var crystalStrength: Float = 0.07
    private var edgeIntensity: Float = 0.22
    private var edgeSoftness: Float = 0.11
    private var shimmerStrength: Float = 0.035

    init?(metalView: MTKView) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let commandQueue = device.makeCommandQueue(),
              let defaultLibrary = device.makeDefaultLibrary(),
              let vertexFunction = defaultLibrary.makeFunction(name: "overlayVertex"),
              let fragmentFunction = defaultLibrary.makeFunction(name: "overlayFragment"),
              let heatFunction = defaultLibrary.makeFunction(name: "updateHeatMask") else {
            return nil
        }

        self.device = device
        self.commandQueue = commandQueue

        metalView.device = device
        metalView.delegate = nil

        guard let vertexBuffer = device.makeBuffer(
            bytes: quadVertices,
            length: MemoryLayout<Vertex>.stride * quadVertices.count
        ) else {
            return nil
        }
        self.vertexBuffer = vertexBuffer

        let renderDescriptor = MTLRenderPipelineDescriptor()
        renderDescriptor.vertexFunction = vertexFunction
        renderDescriptor.fragmentFunction = fragmentFunction
        renderDescriptor.colorAttachments[0].pixelFormat = metalView.colorPixelFormat
        renderDescriptor.colorAttachments[0].isBlendingEnabled = true
        renderDescriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        renderDescriptor.colorAttachments[0].sourceAlphaBlendFactor = .sourceAlpha
        renderDescriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        renderDescriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha

        do {
            renderPipelineState = try device.makeRenderPipelineState(descriptor: renderDescriptor)
            heatPipelineState = try device.makeComputePipelineState(function: heatFunction)
        } catch {
            return nil
        }

        super.init()

        metalView.delegate = self
        metalView.framebufferOnly = false
        rebuildMaskTextures(for: metalView.drawableSize)
    }

    func updateTouch(point: CGPoint, state: TouchTrackingMTKView.TouchState, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }

        let normalized = SIMD2<Float>(
            Float(point.x / size.width),
            Float(point.y / size.height)
        )

        switch state {
        case .began:
            appendBrushPoints(from: nil, to: normalized)
            lastTouchPoint = normalized
            touchIsActive = true
        case .moved:
            appendBrushPoints(from: lastTouchPoint, to: normalized)
            lastTouchPoint = normalized
            touchIsActive = true
        case .ended:
            appendBrushPoints(from: lastTouchPoint, to: normalized)
            lastTouchPoint = normalized
            touchIsActive = false
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        rebuildMaskTextures(for: size)
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let renderPassDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              maskTextures.count == 2 else {
            return
        }

        if touchIsActive, let lastTouchPoint {
            pendingBrushPoints.append(lastTouchPoint)
        }

        let sourceTexture = maskTextures[activeMaskIndex]
        let destinationTexture = maskTextures[1 - activeMaskIndex]
        let brushPoints = Array(pendingBrushPoints.suffix(maxBrushPoints))
        let brushPointData = brushPoints.isEmpty ? [SIMD2<Float>(repeating: 0)] : brushPoints

        if let computeEncoder = commandBuffer.makeComputeCommandEncoder() {
            computeEncoder.setComputePipelineState(heatPipelineState)
            computeEncoder.setTexture(sourceTexture, index: 0)
            computeEncoder.setTexture(destinationTexture, index: 1)

            var heatUniforms = HeatUniforms(
                brushRadius: brushRadius,
                brushStrength: brushStrength,
                diffusion: diffusion,
                decay: decay,
                stampCount: UInt32(brushPoints.count),
                aspectRatio: Float(textureSize.width) / Float(max(textureSize.height, 1))
            )

            computeEncoder.setBytes(
                &heatUniforms,
                length: MemoryLayout<HeatUniforms>.stride,
                index: 0
            )

            computeEncoder.setBytes(
                brushPointData,
                length: MemoryLayout<SIMD2<Float>>.stride * brushPointData.count,
                index: 1
            )

            let threadsPerGroup = MTLSize(width: 8, height: 8, depth: 1)
            computeEncoder.dispatchThreads(textureSize, threadsPerThreadgroup: threadsPerGroup)
            computeEncoder.endEncoding()
        }

        renderPassDescriptor.colorAttachments[0].clearColor = view.clearColor

        if let renderEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) {
            renderEncoder.setRenderPipelineState(renderPipelineState)
            renderEncoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
            renderEncoder.setFragmentTexture(destinationTexture, index: 0)

            var fragmentUniforms = FragmentUniforms(
                frostTint: frostTint,
                frostAlpha: frostAlpha,
                noiseScale: noiseScale,
                crystalScale: crystalScale,
                crystalStrength: crystalStrength,
                edgeIntensity: edgeIntensity,
                edgeSoftness: edgeSoftness,
                shimmerStrength: shimmerStrength,
                revealStart: revealStart,
                revealEnd: revealEnd
            )
            renderEncoder.setFragmentBytes(
                &fragmentUniforms,
                length: MemoryLayout<FragmentUniforms>.stride,
                index: 0
            )
            renderEncoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: quadVertices.count)
            renderEncoder.endEncoding()
        }

        commandBuffer.present(drawable)
        commandBuffer.commit()

        activeMaskIndex = 1 - activeMaskIndex
        pendingBrushPoints.removeAll(keepingCapacity: true)
    }

    private func appendBrushPoints(from start: SIMD2<Float>?, to end: SIMD2<Float>) {
        guard let start else {
            pendingBrushPoints.append(end)
            return
        }

        let stepDistance = max(brushRadius * 0.45, 0.01)
        let distance = simd_distance(start, end)
        let sampleCount = max(Int(ceil(distance / stepDistance)), 1)

        for index in 1...sampleCount {
            let progress = Float(index) / Float(sampleCount)
            let sample = simd_mix(start, end, SIMD2<Float>(repeating: progress))
            pendingBrushPoints.append(sample)
        }
    }

    private func rebuildMaskTextures(for drawableSize: CGSize) {
        let width = max(Int(drawableSize.width), 1)
        let height = max(Int(drawableSize.height), 1)

        guard width != textureSize.width || height != textureSize.height || maskTextures.isEmpty else {
            return
        }

        textureSize = MTLSize(width: width, height: height, depth: 1)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .shared

        guard let firstTexture = device.makeTexture(descriptor: descriptor),
              let secondTexture = device.makeTexture(descriptor: descriptor) else {
            return
        }

        maskTextures = [firstTexture, secondTexture]
        activeMaskIndex = 0

        for texture in maskTextures {
            let region = MTLRegionMake2D(0, 0, width, height)
            var zeros = [UInt8](repeating: 0, count: width * height * 4)
            texture.replace(region: region, mipmapLevel: 0, withBytes: &zeros, bytesPerRow: width * 4)
        }
    }
}
