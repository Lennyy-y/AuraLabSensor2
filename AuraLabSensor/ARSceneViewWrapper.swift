import SwiftUI
import ARKit

/// UIViewRepresentable wrapper that displays the CameraPipelineManager's ARSCNView
/// in the SwiftUI view hierarchy, showing the live AR camera feed with the
/// wireframe overlay rendered in real-time by SceneKit.
struct ARSceneViewWrapper: UIViewRepresentable {
    let sceneView: ARSCNView
    
    func makeUIView(context: Context) -> ARSCNView {
        sceneView.isUserInteractionEnabled = true
        return sceneView
    }
    
    func updateUIView(_ uiView: ARSCNView, context: Context) {
        // No dynamic updates needed — ARSCNView manages its own rendering loop
    }
}
