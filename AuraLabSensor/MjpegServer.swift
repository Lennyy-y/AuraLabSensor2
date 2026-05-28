import Foundation
import Telegraph
import SwiftUI
import Combine

/// HTTP server that exposes /frame.jpg — the latest JPEG frame, one shot per request.
/// Unity polls this at ~30Hz over HTTP keep-alive. Simpler and more robust than
/// multipart streaming via Telegraph (whose streaming response API is version-dependent).
final class MjpegServer: ObservableObject {
    private var server: Server?
    private let frameLock = NSLock()
    private var latestFrame: Data?
    private var latestFrameId: Int64 = 0

    @Published var connectedClients: Int = 0
    @Published var framesPublished: Int64 = 0

    func start(port: UInt16) {
        stop()
        let s = Server()

        s.route(.GET, "/frame.jpg") { [weak self] (req: HTTPRequest) -> HTTPResponse in
            guard let self = self else { return HTTPResponse(.serviceUnavailable) }
            self.frameLock.lock()
            let snap = self.latestFrame
            let fid = self.latestFrameId
            self.frameLock.unlock()
            guard let data = snap else { return HTTPResponse(.noContent) }
            let response = HTTPResponse()
            response.body = data
            response.headers["Content-Type"] = "image/jpeg"
            response.headers["Content-Length"] = String(data.count)
            response.headers["Cache-Control"] = "no-cache, no-store"
            response.headers["X-Frame-Id"] = String(fid)
            return response
        }

        s.route(.GET, "/health") { _ in HTTPResponse(content: "ok") }

        do {
            try s.start(port: Endpoint.Port(port))
            self.server = s
            NSLog("[AuraLab] HTTP frame server up on :\(port) (poll /frame.jpg)")
        } catch {
            NSLog("[AuraLab] MJPEG start failed: \(error)")
        }
    }

    func stop() {
        frameLock.lock(); latestFrame = nil; frameLock.unlock()
        server?.stop(immediately: true)
        server = nil
        DispatchQueue.main.async { self.connectedClients = 0 }
    }

    func publish(jpegBytes: Data, frameId: Int64) {
        frameLock.lock()
        latestFrame = jpegBytes
        latestFrameId = frameId
        frameLock.unlock()
        // Lightweight UI counter; throttle main-thread updates.
        if frameId % 30 == 0 {
            DispatchQueue.main.async { self.framesPublished = frameId }
        }
    }
}
