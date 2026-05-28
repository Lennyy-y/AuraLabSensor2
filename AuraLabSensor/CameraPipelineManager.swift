import Foundation
import ARKit
import SceneKit
import Vision
import SwiftUI
import Combine
import CoreImage

/// ARKit-powered spatial sensor pipeline with LiDAR object detection,
/// 3D wireframe overlay, and high-frequency fingertip tracking.
///
/// Replaces the AVFoundation-only pipeline with:
/// - ARWorldTrackingConfiguration for Raspberry Pi board detection via .arobject
/// - SceneKit wireframe overlay of the detected board via .obj mesh
/// - VNDetectHumanHandPoseRequest for index fingertip extraction
/// - MJPEG video + WebSocket telemetry streaming (unchanged network layer)
final class CameraPipelineManager: NSObject, ObservableObject {
    
    // MARK: - Published UI State
    
    @Published var latestPayload: TelemetryPayload?
    @Published var currentFrame: CGImage?
    @Published var actualFPS: Double = 0.0
    @Published var trackingStateDescription: String = "Not Running"
    @Published var boardDetected: Bool = false
    
    // MARK: - Server Callbacks
    
    var onTelemetry: ((TelemetryPayload) -> Void)?
    var onFrame: ((Data, Int64) -> Void)?
    
    // MARK: - ARKit Scene View
    
    /// The AR scene view that renders the live camera feed with the wireframe overlay.
    /// Displayed directly in SwiftUI via ARSceneViewWrapper.
    let sceneView: ARSCNView = {
        let view = ARSCNView(frame: .zero)
        view.automaticallyUpdatesLighting = true
        view.rendersCameraGrain = false
        view.showsStatistics = false
        return view
    }()
    
    // MARK: - Internal State
    
    private var wireframeNode: SCNNode?
    private var currentObjectAnchor: ARObjectAnchor?
    private var isSessionRunning = false
    
    // MARK: - Frame Counting & Throttling
    
    private var frameCounter: Int64 = 0
    private var lastProcessedTime: CFTimeInterval = 0
    private var fpsLastCalcTime: CFTimeInterval = 0
    private var fpsCounter: Int = 0
    
    // MARK: - Core Image (for MJPEG compression)
    
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let rgbColorSpace = CGColorSpaceCreateDeviceRGB()
    
    // MARK: - Vision Request (Hand Pose Only)
    
    private let handRequest: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 1
        return r
    }()
    
    // MARK: - Lifecycle
    
    override init() {
        super.init()
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        sceneView.session.delegate = self
        sceneView.delegate = self
        loadWireframeModel()
    }
    
    func start() {
        guard !isSessionRunning else { return }
        
        DispatchQueue.main.async {
            self.trackingStateDescription = "Loading AR Resources..."
        }
        
        // Load scanned reference objects from the asset catalog
        guard let referenceObjects = ARReferenceObject.referenceObjects(
            inGroupNamed: "AR Resources", bundle: nil
        ) else {
            DispatchQueue.main.async {
                self.trackingStateDescription = "Failed to load AR objects"
            }
            NSLog("[AuraLab] FATAL: Could not load AR reference objects from 'AR Resources' group.")
            return
        }
        
        NSLog("[AuraLab] ✅ Loaded \(referenceObjects.count) AR reference object(s).")
        
        // Configure world tracking with object detection
        let config = ARWorldTrackingConfiguration()
        config.detectionObjects = referenceObjects
        config.isAutoFocusEnabled = true
        
        // Enable LiDAR scene depth if available (iPad Pro)
        if type(of: config).supportsFrameSemantics(.sceneDepth) {
            config.frameSemantics.insert(.sceneDepth)
            NSLog("[AuraLab] ✅ LiDAR scene depth enabled.")
        }
        
        sceneView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
        isSessionRunning = true
        
        fpsLastCalcTime = CACurrentMediaTime()
        fpsCounter = 0
        lastProcessedTime = 0
        
        DispatchQueue.main.async {
            self.trackingStateDescription = "Scanning for board..."
        }
    }
    
    func stop() {
        guard isSessionRunning else { return }
        sceneView.session.pause()
        isSessionRunning = false
        currentObjectAnchor = nil
        
        DispatchQueue.main.async {
            self.trackingStateDescription = "Stopped"
            self.actualFPS = 0.0
            self.boardDetected = false
            self.currentFrame = nil
        }
    }
    
    // MARK: - Wireframe Model Loading
    
    /// Loads the Raspberry Pi .obj mesh from the app bundle and prepares
    /// a wireframe-material node that will be cloned onto each detected anchor.
    private func loadWireframeModel() {
        guard let url = Bundle.main.url(forResource: "Raspberry Pi", withExtension: "obj") else {
            NSLog("[AuraLab] ⚠️ Could not find 'Raspberry Pi.obj' in bundle.")
            return
        }
        
        do {
            let scene = try SCNScene(url: url, options: [
                .flattenScene: true as NSNumber
            ])
            
            let container = SCNNode()
            
            // Glowing cyan wireframe material
            let wireframeMaterial = SCNMaterial()
            wireframeMaterial.fillMode = .lines
            wireframeMaterial.diffuse.contents = UIColor.cyan
            wireframeMaterial.emission.contents = UIColor(red: 0.0, green: 0.95, blue: 1.0, alpha: 0.9)
            wireframeMaterial.isDoubleSided = true
            wireframeMaterial.lightingModel = .constant
            wireframeMaterial.transparency = 0.85
            
            for child in scene.rootNode.childNodes {
                let clone = child.clone()
                clone.geometry = child.geometry?.copy() as? SCNGeometry
                clone.geometry?.materials = [wireframeMaterial]
                container.addChildNode(clone)
            }
            
            wireframeNode = container
            NSLog("[AuraLab] ✅ Wireframe model loaded (\(scene.rootNode.childNodes.count) mesh nodes).")
        } catch {
            NSLog("[AuraLab] ⚠️ Failed to load wireframe model: \(error)")
        }
    }
    
    // MARK: - Orientation Helpers
    
    private func currentCGOrientation() -> CGImagePropertyOrientation {
        switch UIDevice.current.orientation {
        case .portrait:            return .right
        case .portraitUpsideDown:   return .left
        case .landscapeLeft:       return .down
        case .landscapeRight:      return .up
        default:                   return .right
        }
    }
}

// MARK: - ARSessionDelegate

extension CameraPipelineManager: ARSessionDelegate {
    
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        // --- FPS Throttle ---
        let now = CACurrentMediaTime()
        let interval = 1.0 / Double(Settings.shared.targetFPS)
        guard now - lastProcessedTime >= interval - 0.003 else { return }
        lastProcessedTime = now
        
        frameCounter &+= 1
        let currentFrameId = frameCounter
        
        // --- FPS Counting ---
        fpsCounter += 1
        let elapsed = now - fpsLastCalcTime
        if elapsed >= 1.0 {
            let computedFPS = Double(fpsCounter) / elapsed
            fpsCounter = 0
            fpsLastCalcTime = now
            DispatchQueue.main.async {
                self.actualFPS = computedFPS
            }
        }
        
        // --- Camera Image Processing ---
        let pixelBuffer = frame.capturedImage
        let cgOrientation = currentCGOrientation()
        let rawCiImage = CIImage(cvPixelBuffer: pixelBuffer)
        let orientedImage = rawCiImage.oriented(cgOrientation)
        let orientedExtent = orientedImage.extent
        let w = Int(orientedExtent.width)
        let h = Int(orientedExtent.height)
        
        // Publish oriented frame (for debugging / fallback preview)
        if let cgImg = ciContext.createCGImage(orientedImage, from: orientedExtent) {
            DispatchQueue.main.async {
                self.currentFrame = cgImg
            }
        }
        
        // Compress oriented frame for MJPEG streaming
        if let onFrameCallback = onFrame {
            let options: [CIImageRepresentationOption: Any] = [
                kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: Settings.shared.jpegQuality as NSNumber
            ]
            if let jpegBytes = ciContext.jpegRepresentation(of: orientedImage, colorSpace: rgbColorSpace, options: options) {
                onFrameCallback(jpegBytes, currentFrameId)
            }
        }
        
        // --- Hand Tracking ---
        let handHandler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: cgOrientation, options: [:])
        do {
            try handHandler.perform([handRequest])
        } catch {
            NSLog("[AuraLab] Hand tracking failure: \(error)")
        }
        
        // --- Build Telemetry Payload ---
        var payload = TelemetryPayload.empty(t: Date().timeIntervalSince1970, w: w, h: h)
        payload.frame_id = currentFrameId
        
        // Hand tracking extraction — index fingertip
        if let handResult = (handRequest.results ?? []).first {
            if let joint = try? handResult.recognizedPoint(.indexTip), joint.confidence > 0.25 {
                payload.fingertip = .init(
                    x: Double(joint.location.x),
                    y: 1.0 - Double(joint.location.y),
                    conf: Double(joint.confidence)
                )
            }
        }
        
        // Board detection — extract 6-DOF transform + project corners to 2D
        if let anchor = currentObjectAnchor {
            payload.boardDetected = true
            
            // 4×4 column-major world transform for Unity consumption
            let t = anchor.transform
            payload.boardTransform = [
                Double(t.columns.0.x), Double(t.columns.0.y), Double(t.columns.0.z), Double(t.columns.0.w),
                Double(t.columns.1.x), Double(t.columns.1.y), Double(t.columns.1.z), Double(t.columns.1.w),
                Double(t.columns.2.x), Double(t.columns.2.y), Double(t.columns.2.z), Double(t.columns.2.w),
                Double(t.columns.3.x), Double(t.columns.3.y), Double(t.columns.3.z), Double(t.columns.3.w)
            ]
            
            // Project the 4 top-face bounding-box corners into normalized 2D screen coords
            let extent3D = anchor.referenceObject.extent
            let center3D = anchor.referenceObject.center
            let halfW = extent3D.x / 2
            let halfD = extent3D.z / 2
            let topY = center3D.y + (extent3D.y / 2)
            
            let localCorners: [simd_float3] = [
                simd_float3(center3D.x - halfW, topY, center3D.z - halfD),
                simd_float3(center3D.x + halfW, topY, center3D.z - halfD),
                simd_float3(center3D.x + halfW, topY, center3D.z + halfD),
                simd_float3(center3D.x - halfW, topY, center3D.z + halfD),
            ]
            
            let viewportSize = sceneView.bounds.size
            if viewportSize.width > 0 && viewportSize.height > 0 {
                var corners: [TelemetryPayload.Corner] = []
                for localPt in localCorners {
                    let worldPt4 = anchor.transform * simd_float4(localPt, 1.0)
                    let worldPt3 = simd_float3(worldPt4.x, worldPt4.y, worldPt4.z)
                    let projected = frame.camera.projectPoint(
                        worldPt3,
                        orientation: .landscapeRight,
                        viewportSize: viewportSize
                    )
                    let normX = Double(projected.x / viewportSize.width)
                    let normY = Double(projected.y / viewportSize.height)
                    corners.append(TelemetryPayload.Corner(x: normX, y: normY))
                }
                payload.board.corners = corners
            }
        }
        
        // Broadcast
        onTelemetry?(payload)
        
        DispatchQueue.main.async {
            self.latestPayload = payload
        }
    }
    
    func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        let desc: String
        switch camera.trackingState {
        case .notAvailable:
            desc = "AR Not Available"
        case .limited(let reason):
            switch reason {
            case .initializing:
                desc = "Initializing..."
            case .relocalizing:
                desc = "Relocalizing..."
            case .excessiveMotion:
                desc = "Slow Down"
            case .insufficientFeatures:
                desc = "More Light Needed"
            @unknown default:
                desc = "Limited Tracking"
            }
        case .normal:
            desc = boardDetected ? "Board Detected ✓" : "Scanning for board..."
        }
        
        DispatchQueue.main.async {
            self.trackingStateDescription = desc
        }
    }
    
    func session(_ session: ARSession, didFailWithError error: Error) {
        NSLog("[AuraLab] AR Session error: \(error)")
        DispatchQueue.main.async {
            self.trackingStateDescription = "AR Error"
        }
    }
    
    func sessionWasInterrupted(_ session: ARSession) {
        DispatchQueue.main.async {
            self.trackingStateDescription = "Session Interrupted"
        }
    }
    
    func sessionInterruptionEnded(_ session: ARSession) {
        DispatchQueue.main.async {
            self.trackingStateDescription = self.boardDetected ? "Board Detected ✓" : "Scanning for board..."
        }
    }
}

// MARK: - ARSCNViewDelegate

extension CameraPipelineManager: ARSCNViewDelegate {
    
    func renderer(_ renderer: SCNSceneRenderer, didAdd node: SCNNode, for anchor: ARAnchor) {
        guard let objAnchor = anchor as? ARObjectAnchor else { return }
        
        NSLog("[AuraLab] 🎯 Board detected! Reference: \(objAnchor.referenceObject.name ?? "unnamed")")
        
        currentObjectAnchor = objAnchor
        
        // Attach wireframe model overlay, scaled to match the detected object's bounding box
        if let wireframe = wireframeNode?.clone() {
            let modelBBox = wireframe.boundingBox
            let modelSize = simd_float3(
                modelBBox.max.x - modelBBox.min.x,
                modelBBox.max.y - modelBBox.min.y,
                modelBBox.max.z - modelBBox.min.z
            )
            
            let refExtent = objAnchor.referenceObject.extent
            let scaleX = refExtent.x / max(modelSize.x, 0.0001)
            let scaleY = refExtent.y / max(modelSize.y, 0.0001)
            let scaleZ = refExtent.z / max(modelSize.z, 0.0001)
            let uniformScale = min(scaleX, min(scaleY, scaleZ))
            
            wireframe.scale = SCNVector3(uniformScale, uniformScale, uniformScale)
            
            // Center the model on the reference object's center
            let refCenter = objAnchor.referenceObject.center
            let modelCenter = simd_float3(
                (modelBBox.min.x + modelBBox.max.x) / 2,
                (modelBBox.min.y + modelBBox.max.y) / 2,
                (modelBBox.min.z + modelBBox.max.z) / 2
            )
            wireframe.position = SCNVector3(
                refCenter.x - modelCenter.x * uniformScale,
                refCenter.y - modelCenter.y * uniformScale,
                refCenter.z - modelCenter.z * uniformScale
            )
            
            // Subtle pulsing glow animation
            let pulse = SCNAction.sequence([
                SCNAction.fadeOpacity(to: 0.6, duration: 0.8),
                SCNAction.fadeOpacity(to: 1.0, duration: 0.8)
            ])
            wireframe.runAction(SCNAction.repeatForever(pulse))
            
            node.addChildNode(wireframe)
        }
        
        DispatchQueue.main.async {
            self.boardDetected = true
            self.trackingStateDescription = "Board Detected ✓"
        }
    }
    
    func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
        guard let objAnchor = anchor as? ARObjectAnchor else { return }
        currentObjectAnchor = objAnchor
    }
    
    func renderer(_ renderer: SCNSceneRenderer, didRemove node: SCNNode, for anchor: ARAnchor) {
        guard anchor is ARObjectAnchor else { return }
        
        NSLog("[AuraLab] ⚠️ Board anchor removed.")
        currentObjectAnchor = nil
        
        DispatchQueue.main.async {
            self.boardDetected = false
            self.trackingStateDescription = "Board Lost — Scanning..."
        }
    }
}
