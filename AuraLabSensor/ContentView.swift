import SwiftUI
import AVFoundation

struct ContentView: View {
    @StateObject private var camera = CameraController()
    @StateObject private var mjpeg = MjpegServer()
    @StateObject private var telemetry = TelemetryServer()
    @StateObject private var vision = VisionPipeline()
    @State private var serversRunning = false
    @State private var showSettings = false

    var body: some View {
        ZStack {
            CameraPreview(session: camera.session, orientation: camera.videoOrientation)
                .ignoresSafeArea()

            VStack {
                Spacer()
                HStack(spacing: 12) {
                    Button(serversRunning ? "Stop" : "Start") {
                        if serversRunning { stop() } else { start() }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(serversRunning ? .red : .green)
                    .foregroundColor(.white)
                    .clipShape(Capsule())

                    Button {
                        // Toggle orientation manually
                        if camera.videoOrientation == .portrait {
                            camera.videoOrientation = .landscapeRight
                        } else {
                            camera.videoOrientation = .portrait
                        }
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundColor(.white)
                            .padding(10)
                            .background(.black.opacity(0.5))
                            .clipShape(Circle())
                    }

                    Button {
                        showSettings.toggle()
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundColor(.white)
                            .padding(10)
                            .background(.black.opacity(0.5))
                            .clipShape(Circle())
                    }
                }
                .padding(.bottom, 32)
            }

            VStack {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("AuraLab Sensor").font(.headline).foregroundColor(.white)
                        Text("IP: \(NetworkInfo.currentLANAddress() ?? "—")")
                            .font(.caption).foregroundColor(.white)
                        Text("MJPEG: :\(Settings.shared.mjpegPort)  WS: :\(Settings.shared.wsPort)")
                            .font(.caption).foregroundColor(.white)
                        Text("WS clients: \(telemetry.connectedClients)")
                            .font(.caption).foregroundColor(.white)
                    }
                    .padding(10)
                    .background(.black.opacity(0.5))
                    .cornerRadius(10)
                    .padding(.leading, 16)
                    .padding(.top, 16)
                    Spacer()
                }
                Spacer()
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .onAppear { camera.start() }
        .onDisappear { stop(); camera.stop() }
    }

    private func start() {
        let s = Settings.shared
        camera.onFrame = { sampleBuffer, frameId in
            // Vision: extract fingertip + rectangle
            vision.process(sampleBuffer: sampleBuffer) { snapshot in
                let stamped = snapshot.with(frameId: frameId)
                telemetry.publish(stamped)
            }
            // MJPEG: JPEG-encode and broadcast
            if let jpeg = JPEGEncoder.encode(sampleBuffer: sampleBuffer, quality: s.jpegQuality) {
                mjpeg.publish(jpegBytes: jpeg, frameId: frameId)
            }
        }
        mjpeg.start(port: UInt16(s.mjpegPort))
        telemetry.start(port: UInt16(s.wsPort))
        serversRunning = true
    }

    private func stop() {
        camera.onFrame = nil
        mjpeg.stop()
        telemetry.stop()
        serversRunning = false
    }
}
