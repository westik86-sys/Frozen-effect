import MetalKit
import simd

final class Renderer: NSObject, MTKViewDelegate {
    private struct Vertex {
        var position: SIMD2<Float>
        var uv: SIMD2<Float>
    }

    private struct BrushUniforms {
        var currentPoint: SIMD2<Float>
        var previousPoint: SIMD2<Float>
        var brushRadius: Float
        var heatStrength: Float
        var dissipation: Float
        var isActive: UInt32
        var aspectRatio: Float
        var _padding: SIMD2<Float> = .zero
    }

    private struct FragmentUniforms {
        var frostTint: SIMD3<Float>
        var baseOpacity: Float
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

    private weak var metalView: MTKView?
    private var maskTextures: [MTLTexture] = []
    private var activeMaskIndex = 0
    private var textureSize = MTLSize(width: 1, height: 1, depth: 1)

    private var currentTouch = SIMD2<Float>(repeating: -1)
    private var previousTouch = SIMD2<Float>(repeating: -1)
    private var touchIsActive = false

    private var brushRadius: Float = 0.075
    private var heatStrength: Float = 0.22
    private var dissipation: Float = 0.985
    private var frostTint = SIMD3<Float>(repeating: 0.96)
    private var baseOpacity: Float = 0.9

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
        self.metalView = metalView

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
            currentTouch = normalized
            previousTouch = normalized
            touchIsActive = true
        case .moved:
            previousTouch = currentTouch
            currentTouch = normalized
            touchIsActive = true
        case .ended:
            previousTouch = currentTouch
            currentTouch = normalized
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

        let sourceTexture = maskTextures[activeMaskIndex]
        let destinationTexture = maskTextures[1 - activeMaskIndex]

        if let computeEncoder = commandBuffer.makeComputeCommandEncoder() {
            computeEncoder.setComputePipelineState(heatPipelineState)
            computeEncoder.setTexture(sourceTexture, index: 0)
            computeEncoder.setTexture(destinationTexture, index: 1)

            var brush = BrushUniforms(
                currentPoint: currentTouch,
                previousPoint: previousTouch,
                brushRadius: brushRadius,
                heatStrength: heatStrength,
                dissipation: dissipation,
                isActive: touchIsActive ? 1 : 0,
                aspectRatio: Float(textureSize.width) / Float(max(textureSize.height, 1))
            )
            computeEncoder.setBytes(&brush, length: MemoryLayout<BrushUniforms>.stride, index: 0)

            let threadWidth = heatPipelineState.threadExecutionWidth
            let threadHeight = max(1, heatPipelineState.maxTotalThreadsPerThreadgroup / threadWidth)
            let threadsPerGroup = MTLSize(width: threadWidth, height: threadHeight, depth: 1)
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
                baseOpacity: baseOpacity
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
        if !touchIsActive {
            previousTouch = currentTouch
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
            pixelFormat: .r8Unorm,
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
            var zeros = [UInt8](repeating: 0, count: width * height)
            texture.replace(region: region, mipmapLevel: 0, withBytes: &zeros, bytesPerRow: width)
        }
    }
}
