import SwiftUI
import CoreGraphics

struct ContentView: View {
    @StateObject private var visionManager = CameraPipelineManager()
    @StateObject private var mjpegServer = MjpegServer()
    @StateObject private var wsServer = TelemetryWebSocketServer()
    
    @State private var isRunning = false
    @State private var showSettings = false
    @State private var showControlsOverlay = true
    
    var body: some View {
        ZStack {
            // Dark Background
            Color.black.ignoresSafeArea()
            
            // Fullscreen AR Camera Feed with Wireframe Overlay
            ARSceneViewWrapper(sceneView: visionManager.sceneView)
                .ignoresSafeArea()
                .overlay(
                    // Fingertip + Board Corner Tracking Graphics Layer
                    GeometryReader { imageGeo in
                        ZStack {
                            if let payload = visionManager.latestPayload {
                                // Draw Fingertip Dot
                                if payload.fingertip.conf > 0.15 {
                                    let fx = payload.fingertip.x * imageGeo.size.width
                                    let fy = payload.fingertip.y * imageGeo.size.height
                                    
                                    // Outer glowing circle
                                    Circle()
                                        .stroke(Color.orange, lineWidth: 2)
                                        .frame(width: 26, height: 26)
                                        .scaleEffect(1.0 + CGFloat(0.15 * sin(CACurrentMediaTime() * 12)))
                                        .position(x: fx, y: fy)
                                        .shadow(color: .orange, radius: 6)
                                    
                                    // Inner target core
                                    Circle()
                                        .fill(Color.orange)
                                        .frame(width: 10, height: 10)
                                        .position(x: fx, y: fy)
                                        .shadow(color: .orange, radius: 4)
                                }
                                
                                // Draw Board Corner Markers when detected
                                if payload.boardDetected {
                                    ForEach(0..<payload.board.corners.count, id: \.self) { i in
                                        let corner = payload.board.corners[i]
                                        let cx = corner.x * imageGeo.size.width
                                        let cy = corner.y * imageGeo.size.height
                                        
                                        Circle()
                                            .fill(Color.cyan)
                                            .frame(width: 8, height: 8)
                                            .position(x: cx, y: cy)
                                            .shadow(color: .cyan, radius: 4)
                                    }
                                    
                                    // Draw connecting lines between the 4 corners
                                    if payload.board.corners.count == 4 {
                                        BoardOutlinePath(
                                            corners: payload.board.corners,
                                            viewSize: imageGeo.size
                                        )
                                        .stroke(Color.cyan.opacity(0.6), lineWidth: 1.5)
                                        .shadow(color: .cyan, radius: 3)
                                    }
                                }
                            }
                        }
                    }
                )
            
            // Floating Glassmorphic Overlay Console
            VStack {
                HStack {
                    // Title Bar
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AuraLab Lens Node")
                            .font(.system(.headline, design: .rounded))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                        
                        HStack(spacing: 6) {
                            Text("IP: \(NetworkInfo.currentLANAddress() ?? "Offline")")
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundColor(.cyan.opacity(0.8))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.55))
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.12), lineWidth: 1))
                    
                    Spacer()
                    
                    // Board Detection Status Pill
                    HStack(spacing: 6) {
                        Circle()
                            .fill(visionManager.boardDetected ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                            .shadow(color: visionManager.boardDetected ? .green : .orange, radius: 4)
                        
                        Text(visionManager.trackingStateDescription)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(.white.opacity(0.9))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.55))
                    .cornerRadius(12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(
                                visionManager.boardDetected ? Color.green.opacity(0.4) : Color.orange.opacity(0.3),
                                lineWidth: 1
                            )
                    )
                    
                    Spacer()
                    
                    // Toggle controls drawer
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            showControlsOverlay.toggle()
                        }
                    } label: {
                        Image(systemName: showControlsOverlay ? "eye.fill" : "eye.slash.fill")
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.55))
                            .clipShape(Circle())
                            .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                
                Spacer()
                
                if showControlsOverlay {
                    // Floating Control Drawer (Glassmorphic)
                    VStack(spacing: 16) {
                        // Diagnostic Row
                        HStack(spacing: 16) {
                            StatTag(icon: "wifi", value: "MJPEG: :\(Settings.shared.mjpegPort)", isGlowing: mjpegServer.connectedClients > 0)
                            StatTag(icon: "personalhotspot", value: "WS: \(wsServer.connectedClients)", isGlowing: wsServer.connectedClients > 0)
                            StatTag(icon: "gauge.with.needle.fill", value: String(format: "%.1f FPS", visionManager.actualFPS), isGlowing: isRunning)
                            StatTag(icon: "cpu", value: visionManager.boardDetected ? "Board ✓" : "No Board", isGlowing: visionManager.boardDetected)
                        }
                        
                        Divider().background(Color.white.opacity(0.15))
                        
                        HStack(spacing: 12) {
                            // Manual Shutdown / Boot Toggle
                            Button {
                                if isRunning {
                                    stopServices()
                                } else {
                                    startServices()
                                }
                            } label: {
                                Text(isRunning ? "STOP STREAMERS" : "BOOT STREAMERS")
                                    .font(.system(.caption, design: .monospaced))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                                    .background(isRunning ? Color.red.opacity(0.8) : Color.blue.opacity(0.8))
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(.white.opacity(0.2), lineWidth: 1))
                            }
                            
                            // Settings Button
                            Button {
                                showSettings.toggle()
                            } label: {
                                Image(systemName: "gearshape.fill")
                                    .foregroundColor(.white)
                                    .frame(width: 40, height: 40)
                                    .background(.white.opacity(0.1))
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 1))
                            }
                        }
                    }
                    .padding(16)
                    .background(.black.opacity(0.65))
                    .cornerRadius(24)
                    .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.15), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .onAppear {
            // Autostart servers on application launch
            startServices()
        }
        .onDisappear {
            stopServices()
        }
    }
    
    // MARK: - Server Control Management
    
    private func startServices() {
        guard !isRunning else { return }
        
        let config = Settings.shared
        
        // Link CV and Frame Pipelines
        visionManager.onTelemetry = { payload in
            wsServer.publish(payload)
        }
        visionManager.onFrame = { jpegData, frameId in
            mjpegServer.publish(jpegBytes: jpegData, frameId: frameId)
        }
        
        // Boot Network ports
        mjpegServer.start(port: UInt16(config.mjpegPort))
        wsServer.start(port: UInt16(config.wsPort))
        
        // Start ARKit pipeline
        visionManager.start()
        
        isRunning = true
    }
    
    private func stopServices() {
        guard isRunning else { return }
        visionManager.stop()
        mjpegServer.stop()
        wsServer.stop()
        isRunning = false
    }
}

// MARK: - Board Outline Path

/// Draws a closed quadrilateral connecting the 4 projected board corners.
struct BoardOutlinePath: Shape {
    let corners: [TelemetryPayload.Corner]
    let viewSize: CGSize
    
    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard corners.count == 4 else { return path }
        
        let points = corners.map { corner in
            CGPoint(x: corner.x * viewSize.width, y: corner.y * viewSize.height)
        }
        
        path.move(to: points[0])
        for i in 1..<points.count {
            path.addLine(to: points[i])
        }
        path.closeSubpath()
        
        return path
    }
}

// MARK: - Glassmorphic Pill Stat tag

struct StatTag: View {
    let icon: String
    let value: String
    var isGlowing: Bool
    
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(.caption2))
                .foregroundColor(isGlowing ? .green : .white.opacity(0.6))
            
            Text(value)
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.white.opacity(0.8))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.white.opacity(0.06))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isGlowing ? Color.green.opacity(0.4) : Color.white.opacity(0.1), lineWidth: 1)
        )
    }
}
