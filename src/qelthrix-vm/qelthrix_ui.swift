import SwiftUI
import MetalKit

#if os(iOS)
typealias PlatformViewRepresentable = UIViewRepresentable
#elseif os(macOS)
typealias PlatformViewRepresentable = NSViewRepresentable
#endif

struct QelthrixCanvasView: PlatformViewRepresentable {
    let engine: UnsafeMutablePointer<QxTimelineEngine>
    
    class Coordinator {
        var renderer: QelthrixMetalRenderer?
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    
    private func configureView(_ mtkView: MTKView, context: Context) {
        mtkView.preferredFramesPerSecond = 60
        mtkView.enableSetNeedsDisplay = false
        mtkView.isPaused = false
        context.coordinator.renderer = QelthrixMetalRenderer(mtkView: mtkView, engine: engine)
    }
    
    #if os(iOS)
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        configureView(view, context: context)
        return view
    }
    func updateUIView(_ uiView: MTKView, context: Context) {}
    #elseif os(macOS)
    func makeNSView(context: Context) -> MTKView {
        let view = MTKView()
        configureView(view, context: context)
        return view
    }
    func updateNSView(_ nsView: MTKView, context: Context) {}
    #endif
}
