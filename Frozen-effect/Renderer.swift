import MetalKit
import simd
import UIKit

struct ShaderSettings: Equatable {
    var frostTint: SIMD3<Float>
    var frostAlpha: Float
    var baseFrozenOpacity: Float
    var rimIntensity: Float
    var noiseScale: Float
    var crystalScale: Float
    var crystalStrength: Float
    var edgeIntensity: Float
    var edgeSoftness: Float
    var shimmerStrength: Float
    var revealStart: Float
    var revealEnd: Float
    var edgeRoughness: Float
    var residualFrostAmount: Float
    var thawVariationAmount: Float
    var brushRadius: Float
    var brushStrength: Float
    var heatDiffusion: Float
    var heatDecay: Float
    var holdHeatStrength: Float
    var initialTouchStrength: Float
    var repeatedPassStrength: Float
    var fastSwipeStrength: Float
}

enum ShaderPreset: String, CaseIterable, Identifiable {
    case thinIce = "Thin Ice"
    case denseFrost = "Dense Frost"
    case glassFrost = "Glass Frost"
    case referenceFrost = "Reference Frost"

    var id: String { rawValue }

    var settings: ShaderSettings {
        switch self {
        case .thinIce:
            return ShaderSettings(
                frostTint: SIMD3<Float>(0.88, 0.95, 0.99),
                frostAlpha: 0.56,
                baseFrozenOpacity: 0.24,
                rimIntensity: 0.10,
                noiseScale: 3.9,
                crystalScale: 24.0,
                crystalStrength: 0.05,
                edgeIntensity: 0.16,
                edgeSoftness: 0.09,
                shimmerStrength: 0.02,
                revealStart: 0.12,
                revealEnd: 0.66,
                edgeRoughness: 0.18,
                residualFrostAmount: 0.04,
                thawVariationAmount: 0.06,
                brushRadius: 0.055,
                brushStrength: 0.10,
                heatDiffusion: 0.12,
                heatDecay: 0.996,
                holdHeatStrength: 0.18,
                initialTouchStrength: 0.08,
                repeatedPassStrength: 0.11,
                fastSwipeStrength: 0.035
            )
        case .denseFrost:
            return ShaderSettings(
                frostTint: SIMD3<Float>(0.84, 0.91, 0.975),
                frostAlpha: 0.82,
                baseFrozenOpacity: 0.42,
                rimIntensity: 0.09,
                noiseScale: 4.7,
                crystalScale: 31.0,
                crystalStrength: 0.09,
                edgeIntensity: 0.24,
                edgeSoftness: 0.13,
                shimmerStrength: 0.015,
                revealStart: 0.14,
                revealEnd: 0.74,
                edgeRoughness: 0.26,
                residualFrostAmount: 0.10,
                thawVariationAmount: 0.10,
                brushRadius: 0.058,
                brushStrength: 0.11,
                heatDiffusion: 0.13,
                heatDecay: 0.996,
                holdHeatStrength: 0.20,
                initialTouchStrength: 0.09,
                repeatedPassStrength: 0.12,
                fastSwipeStrength: 0.04
            )
        case .glassFrost:
            return ShaderSettings(
                frostTint: SIMD3<Float>(0.86, 0.93, 0.985),
                frostAlpha: 1.12,
                baseFrozenOpacity: 0.58,
                rimIntensity: 0.07,
                noiseScale: 4.2,
                crystalScale: 28.0,
                crystalStrength: 0.07,
                edgeIntensity: 0.22,
                edgeSoftness: 0.11,
                shimmerStrength: 0.012,
                revealStart: 0.12,
                revealEnd: 0.70,
                edgeRoughness: 0.22,
                residualFrostAmount: 0.07,
                thawVariationAmount: 0.08,
                brushRadius: 0.055,
                brushStrength: 0.10,
                heatDiffusion: 0.12,
                heatDecay: 0.996,
                holdHeatStrength: 0.18,
                initialTouchStrength: 0.08,
                repeatedPassStrength: 0.11,
                fastSwipeStrength: 0.035
            )
        case .referenceFrost:
            return ShaderSettings(
                frostTint: SIMD3<Float>(0.86, 0.93, 0.985),
                frostAlpha: 1.18,
                baseFrozenOpacity: 0.76,
                rimIntensity: 0.035,
                noiseScale: 3.2,
                crystalScale: 34.0,
                crystalStrength: 0.11,
                edgeIntensity: 0.22,
                edgeSoftness: 0.085,
                shimmerStrength: 0.004,
                revealStart: 0.11,
                revealEnd: 0.64,
                edgeRoughness: 0.30,
                residualFrostAmount: 0.05,
                thawVariationAmount: 0.055,
                brushRadius: 0.052,
                brushStrength: 0.095,
                heatDiffusion: 0.11,
                heatDecay: 0.997,
                holdHeatStrength: 0.20,
                initialTouchStrength: 0.07,
                repeatedPassStrength: 0.11,
                fastSwipeStrength: 0.028
            )
        }
    }
}

final class Renderer: NSObject, MTKViewDelegate {
    private enum SourceImage {
        static let assetName = "BaseScreenshot"
        static let iceDetailAssetName = "IceDetail"
        static let iceDetailHeightAssetName = "IceDetailHeight"
        static let iceDetailRoughnessAssetName = "IceDetailRoughness"
        static let iceDetailNormalAssetName = "IceDetailNormalGL"
        static let iceDetailAOAssetName = "IceDetailAO"
        static let iceDetailColorAssetName = "IceDetailColor"
    }

    // Tuning guide:
    // - Switch `defaultPreset` to compare the overall look quickly.
    // - Match a reference by adjusting frost alpha, texture scale, and edge timing first.
    // - Then refine reveal timing with start/end, and boundary character with edge roughness.
    // - Use residual amount, rim intensity, and shimmer strength only for final polish.
    private static let defaultPreset: ShaderPreset = .glassFrost

    private struct Vertex {
        var position: SIMD2<Float>
        var uv: SIMD2<Float>
    }

    private struct BrushStamp {
        var position: SIMD2<Float>
        var strength: Float
        var _padding: Float = 0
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
        var rimIntensity: Float
        var baseFrozenOpacity: Float
        var noiseScale: Float
        var crystalScale: Float
        var crystalStrength: Float
        var edgeIntensity: Float
        var edgeSoftness: Float
        var shimmerStrength: Float
        var revealStart: Float
        var revealEnd: Float
        var edgeRoughness: Float
        var residualFrostAmount: Float
        var thawVariationAmount: Float
        var _padding: Float = 0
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
    private let textureLoader: MTKTextureLoader

    private var maskTextures: [MTLTexture] = []
    private var activeMaskIndex = 0
    private var textureSize = MTLSize(width: 1, height: 1, depth: 1)
    private var sourceTexture: MTLTexture?
    private var iceDetailTexture: MTLTexture?
    private var iceDetailHeightTexture: MTLTexture?
    private var iceDetailRoughnessTexture: MTLTexture?
    private var iceDetailNormalTexture: MTLTexture?
    private var iceDetailAOTexture: MTLTexture?
    private var iceDetailColorTexture: MTLTexture?
    private var currentSourceImageIdentifier: ObjectIdentifier?
    private var isUsingDefaultSourceTexture = false

    private let maxBrushStamps = 32
    private var pendingBrushStamps: [BrushStamp] = []
    private var lastTouchPoint: SIMD2<Float>?
    private var touchIsActive = false

    private var shaderSettings: ShaderSettings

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
        self.textureLoader = MTKTextureLoader(device: device)
        self.shaderSettings = Self.defaultPreset.settings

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

        updateSourceImage(nil)
        iceDetailTexture = Self.makeNamedTexture(SourceImage.iceDetailAssetName, with: textureLoader)
        iceDetailHeightTexture = Self.makeNamedTexture(SourceImage.iceDetailHeightAssetName, with: textureLoader)
        iceDetailRoughnessTexture = Self.makeNamedTexture(SourceImage.iceDetailRoughnessAssetName, with: textureLoader)
        iceDetailNormalTexture = Self.makeNamedTexture(SourceImage.iceDetailNormalAssetName, with: textureLoader)
        iceDetailAOTexture = Self.makeNamedTexture(SourceImage.iceDetailAOAssetName, with: textureLoader)
        iceDetailColorTexture = Self.makeNamedTexture(SourceImage.iceDetailColorAssetName, with: textureLoader)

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

    func updateSettings(_ settings: ShaderSettings) {
        shaderSettings = settings
    }

    func updateSourceImage(_ image: UIImage?) {
        if let image {
            let identifier = ObjectIdentifier(image)
            guard currentSourceImageIdentifier != identifier || isUsingDefaultSourceTexture else { return }
            currentSourceImageIdentifier = identifier
            isUsingDefaultSourceTexture = false
            sourceTexture = Self.makeTexture(from: image, with: textureLoader)
        } else {
            guard !isUsingDefaultSourceTexture || sourceTexture == nil else { return }
            currentSourceImageIdentifier = nil
            isUsingDefaultSourceTexture = true
            sourceTexture = Self.makeDefaultTexture(with: textureLoader)
        }
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let renderPassDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              maskTextures.count == 2,
              let sourceTexture = sourceTexture else {
            return
        }

        if touchIsActive, let lastTouchPoint {
            pendingBrushStamps.append(
                BrushStamp(position: lastTouchPoint, strength: shaderSettings.holdHeatStrength)
            )
        }

        let sourceMaskTexture = maskTextures[activeMaskIndex]
        let destinationMaskTexture = maskTextures[1 - activeMaskIndex]
        let brushStamps = Array(pendingBrushStamps.suffix(maxBrushStamps))
        let brushStampData = brushStamps.isEmpty
            ? [BrushStamp(position: .zero, strength: 0)]
            : brushStamps

        if let computeEncoder = commandBuffer.makeComputeCommandEncoder() {
            computeEncoder.setComputePipelineState(heatPipelineState)
            computeEncoder.setTexture(sourceMaskTexture, index: 0)
            computeEncoder.setTexture(destinationMaskTexture, index: 1)

            var heatUniforms = HeatUniforms(
                brushRadius: shaderSettings.brushRadius,
                brushStrength: shaderSettings.brushStrength,
                diffusion: shaderSettings.heatDiffusion,
                decay: shaderSettings.heatDecay,
                stampCount: UInt32(brushStamps.count),
                aspectRatio: Float(textureSize.width) / Float(max(textureSize.height, 1))
            )

            computeEncoder.setBytes(
                &heatUniforms,
                length: MemoryLayout<HeatUniforms>.stride,
                index: 0
            )

            computeEncoder.setBytes(
                brushStampData,
                length: MemoryLayout<BrushStamp>.stride * brushStampData.count,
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
            renderEncoder.setFragmentTexture(destinationMaskTexture, index: 0)
            renderEncoder.setFragmentTexture(sourceTexture, index: 1)
            renderEncoder.setFragmentTexture(iceDetailTexture ?? sourceTexture, index: 2)
            renderEncoder.setFragmentTexture(iceDetailHeightTexture ?? (iceDetailTexture ?? sourceTexture), index: 3)
            renderEncoder.setFragmentTexture(iceDetailRoughnessTexture ?? (iceDetailTexture ?? sourceTexture), index: 4)
            renderEncoder.setFragmentTexture(iceDetailNormalTexture ?? (iceDetailTexture ?? sourceTexture), index: 5)
            renderEncoder.setFragmentTexture(iceDetailAOTexture ?? (iceDetailTexture ?? sourceTexture), index: 6)
            renderEncoder.setFragmentTexture(iceDetailColorTexture ?? sourceTexture, index: 7)

            var fragmentUniforms = FragmentUniforms(
                frostTint: shaderSettings.frostTint,
                frostAlpha: shaderSettings.frostAlpha,
                rimIntensity: shaderSettings.rimIntensity,
                baseFrozenOpacity: shaderSettings.baseFrozenOpacity,
                noiseScale: shaderSettings.noiseScale,
                crystalScale: shaderSettings.crystalScale,
                crystalStrength: shaderSettings.crystalStrength,
                edgeIntensity: shaderSettings.edgeIntensity,
                edgeSoftness: shaderSettings.edgeSoftness,
                shimmerStrength: shaderSettings.shimmerStrength,
                revealStart: shaderSettings.revealStart,
                revealEnd: shaderSettings.revealEnd,
                edgeRoughness: shaderSettings.edgeRoughness,
                residualFrostAmount: shaderSettings.residualFrostAmount,
                thawVariationAmount: shaderSettings.thawVariationAmount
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
        pendingBrushStamps.removeAll(keepingCapacity: true)
    }

    private func appendBrushPoints(from start: SIMD2<Float>?, to end: SIMD2<Float>) {
        guard let start else {
            pendingBrushStamps.append(
                BrushStamp(position: end, strength: shaderSettings.initialTouchStrength)
            )
            return
        }

        let stepDistance = max(shaderSettings.brushRadius * 0.95, 0.018)
        let distance = simd_distance(start, end)
        let sampleCount = max(Int(ceil(distance / stepDistance)), 1)
        let swipeProgress = normalizedSmoothStep(
            distance,
            edge0: 0.0,
            edge1: shaderSettings.brushRadius * 3.2
        )
        let stampStrength = shaderSettings.repeatedPassStrength
            + (shaderSettings.fastSwipeStrength - shaderSettings.repeatedPassStrength) * swipeProgress

        for index in 1...sampleCount {
            let progress = Float(index) / Float(sampleCount)
            let sample = simd_mix(start, end, SIMD2<Float>(repeating: progress))
            pendingBrushStamps.append(
                BrushStamp(position: sample, strength: stampStrength)
            )
        }
    }

    private func normalizedSmoothStep(_ value: Float, edge0: Float, edge1: Float) -> Float {
        guard edge1 > edge0 else { return 0 }
        let t = simd_clamp((value - edge0) / (edge1 - edge0), 0, 1)
        return t * t * (3 - 2 * t)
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

    private static func makeDefaultTexture(with textureLoader: MTKTextureLoader) -> MTLTexture? {
        makeNamedTexture(SourceImage.assetName, with: textureLoader)
    }

    private static func makeNamedTexture(_ name: String, with textureLoader: MTKTextureLoader) -> MTLTexture? {
        let options: [MTKTextureLoader.Option: Any] = [
            .SRGB: false,
            .origin: MTKTextureLoader.Origin.topLeft.rawValue,
        ]

        if let texture = try? textureLoader.newTexture(
            name: name,
            scaleFactor: 1.0,
            bundle: .main,
            options: options
        ) {
            return texture
        }

        guard let image = UIImage(named: name) else { return nil }
        return makeTexture(from: image, with: textureLoader)
    }

    private static func makeTexture(from image: UIImage, with textureLoader: MTKTextureLoader) -> MTLTexture? {
        guard let cgImage = image.cgImage else { return nil }

        let options: [MTKTextureLoader.Option: Any] = [
            .SRGB: false,
            .origin: MTKTextureLoader.Origin.topLeft.rawValue,
        ]

        return try? textureLoader.newTexture(cgImage: cgImage, options: options)
    }

}
