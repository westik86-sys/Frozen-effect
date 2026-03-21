import MetalKit
import SwiftUI
import UIKit

struct FrozenMetalView: UIViewRepresentable {
    let settings: ShaderSettings
    let sourceImage: UIImage?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> TouchTrackingMTKView {
        let metalView = TouchTrackingMTKView(frame: .zero)
        metalView.backgroundColor = .clear
        metalView.isOpaque = false
        metalView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        metalView.colorPixelFormat = .bgra8Unorm
        metalView.framebufferOnly = false
        metalView.enableSetNeedsDisplay = false
        metalView.isPaused = false
        metalView.preferredFramesPerSecond = 60
        metalView.touchDelegate = context.coordinator
        context.coordinator.attach(to: metalView)
        return metalView
    }

    func updateUIView(_ uiView: TouchTrackingMTKView, context: Context) {
        context.coordinator.updateSettings(settings)
        context.coordinator.updateSourceImage(sourceImage)
    }

    final class Coordinator: NSObject, TouchTrackingMTKViewDelegate {
        private var renderer: Renderer?

        func attach(to metalView: MTKView) {
            guard renderer == nil else { return }
            renderer = Renderer(metalView: metalView)
        }

        func updateSettings(_ settings: ShaderSettings) {
            renderer?.updateSettings(settings)
        }

        func updateSourceImage(_ image: UIImage?) {
            renderer?.updateSourceImage(image)
        }

        func touchChanged(point: CGPoint, state: TouchTrackingMTKView.TouchState, in view: UIView) {
            renderer?.updateTouch(point: point, state: state, in: view.bounds.size)
        }
    }
}

protocol TouchTrackingMTKViewDelegate: AnyObject {
    func touchChanged(point: CGPoint, state: TouchTrackingMTKView.TouchState, in view: UIView)
}

final class TouchTrackingMTKView: MTKView {
    enum TouchState {
        case began
        case moved
        case ended
    }

    weak var touchDelegate: TouchTrackingMTKViewDelegate?

    override init(frame: CGRect, device: MTLDevice?) {
        super.init(frame: frame, device: device)
        commonInit()
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        isMultipleTouchEnabled = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        forwardTouch(from: touches, state: .began)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        forwardTouch(from: touches, state: .moved)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        forwardTouch(from: touches, state: .ended)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        forwardTouch(from: touches, state: .ended)
    }

    private func forwardTouch(from touches: Set<UITouch>, state: TouchState) {
        guard let touch = touches.first else { return }
        touchDelegate?.touchChanged(point: touch.location(in: self), state: state, in: self)
    }
}
