import CoreMedia
import Vision
import SwiftUI
import Combine

struct TelemetrySnapshot: Encodable {
    var t: Double
    var frame_id: Int64
    var img_w: Int
    var img_h: Int
    var fingertip: Fingertip
    var board: Board

    struct Fingertip: Encodable { var x: Double; var y: Double; var conf: Double }
    struct Corner: Encodable { var x: Double; var y: Double }
    struct Board: Encodable { var corners: [Corner] }

    func with(frameId: Int64) -> TelemetrySnapshot {
        var c = self
        c.frame_id = frameId
        return c
    }

    static func empty(t: Double, w: Int, h: Int) -> TelemetrySnapshot {
        let zeroCorner = Corner(x: 0, y: 0)
        return TelemetrySnapshot(
            t: t, frame_id: 0, img_w: w, img_h: h,
            fingertip: Fingertip(x: 0, y: 0, conf: 0),
            board: Board(corners: [zeroCorner, zeroCorner, zeroCorner, zeroCorner])
        )
    }
}

final class VisionPipeline: ObservableObject {
    private let handRequest: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 1
        return r
    }()
    private let rectanglesRequest: VNDetectRectanglesRequest = {
        let r = VNDetectRectanglesRequest()
        r.maximumObservations = 1
        r.minimumAspectRatio = 0.3
        r.maximumAspectRatio = 1.0
        r.minimumSize = 0.15
        r.quadratureTolerance = 25
        return r
    }()

    func process(sampleBuffer: CMSampleBuffer, completion: @escaping (TelemetrySnapshot) -> Void) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        // Buffer is already landscape-right thanks to AVCaptureConnection orientation.
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try handler.perform([self.handRequest, self.rectanglesRequest])
            } catch {
                NSLog("[AuraLab] Vision error: \(error)")
                return
            }

            var snap = TelemetrySnapshot.empty(t: Date().timeIntervalSince1970, w: w, h: h)

            if let hand = (self.handRequest.results ?? []).first {
                if let tip = try? hand.recognizedPoint(.indexTip), tip.confidence > 0.2 {
                    // Vision normalized coords: origin bottom-left, y up. Convert to pixel TL-origin.
                    let px = Double(tip.location.x) * Double(w)
                    let py = (1.0 - Double(tip.location.y)) * Double(h)
                    snap.fingertip = .init(x: px, y: py, conf: Double(tip.confidence))
                }
            }

            if let rect = (self.rectanglesRequest.results ?? []).first {
                // VNRectangleObservation corners are in normalized bottom-left origin.
                let tl = Self.toPx(rect.topLeft,     w: w, h: h)
                let tr = Self.toPx(rect.topRight,    w: w, h: h)
                let br = Self.toPx(rect.bottomRight, w: w, h: h)
                let bl = Self.toPx(rect.bottomLeft,  w: w, h: h)
                snap.board.corners = [tl, tr, br, bl]
            }

            DispatchQueue.main.async { completion(snap) }
        }
    }

    private static func toPx(_ p: CGPoint, w: Int, h: Int) -> TelemetrySnapshot.Corner {
        return .init(x: Double(p.x) * Double(w), y: (1.0 - Double(p.y)) * Double(h))
    }
}
