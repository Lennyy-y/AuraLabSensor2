import AVFoundation
import CoreMedia
import SwiftUI
import Combine

final class CameraController: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "AuraLab.camera", qos: .userInitiated)
    private var frameCounter: Int64 = 0
    
    // ADDED: A published property ensures SwiftUI synthesizes the observable conformance correctly
    @Published var isRunning: Bool = false
    @Published var videoOrientation: AVCaptureVideoOrientation = .portrait {
        didSet {
            if let conn = videoOutput.connection(with: .video) {
                CameraController.apply(orientation: videoOrientation, to: conn)
            }
        }
    }

    /// Called for each captured frame on the camera queue.
    /// Buffer is already rotated to landscape-right by the connection settings.
    var onFrame: ((CMSampleBuffer, Int64) -> Void)?

    override init() {
        super.init()
        configure()
        
        NotificationCenter.default.addObserver(self, selector: #selector(deviceOrientationChanged), name: UIDevice.orientationDidChangeNotification, object: nil)
        
        if let initialOrientation = videoOrientation(for: UIDevice.current.orientation) {
            videoOrientation = initialOrientation
        }
    }

    @objc private func deviceOrientationChanged() {
        if let orientation = videoOrientation(for: UIDevice.current.orientation) {
            DispatchQueue.main.async {
                self.videoOrientation = orientation
            }
        }
    }

    private func videoOrientation(for deviceOrientation: UIDeviceOrientation) -> AVCaptureVideoOrientation? {
        switch deviceOrientation {
        case .portrait: return .portrait
        case .portraitUpsideDown: return .portraitUpsideDown
        case .landscapeLeft: return .landscapeRight
        case .landscapeRight: return .landscapeLeft
        default: return nil
        }
    }

    private func configure() {
        session.beginConfiguration()
        session.sessionPreset = .hd1280x720

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else {
            session.commitConfiguration()
            return
        }
        
        if session.canAddInput(input) { session.addInput(input) }

        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }

        if let conn = videoOutput.connection(with: .video) {
            CameraController.apply(orientation: videoOrientation, to: conn)
        }

        // Try to lock 30fps
        do {
            try device.lockForConfiguration()
            let target = CMTime(value: 1, timescale: 30)
            device.activeVideoMinFrameDuration = target
            device.activeVideoMaxFrameDuration = target
            device.unlockForConfiguration()
        } catch {
            // Non-fatal; just log
            NSLog("[AuraLab] could not lock frame rate: \(error)")
        }

        session.commitConfiguration()
    }

    func start() {
        guard !session.isRunning else { return }
        queue.async {
            self.session.startRunning()
            DispatchQueue.main.async { self.isRunning = true }
        }
    }

    func stop() {
        guard session.isRunning else { return }
        queue.async {
            self.session.stopRunning()
            DispatchQueue.main.async { self.isRunning = false }
        }
    }

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        frameCounter &+= 1
        onFrame?(sampleBuffer, frameCounter)
    }

    static func apply(orientation: AVCaptureVideoOrientation, to connection: AVCaptureConnection) {
        if #available(iOS 17.0, *) {
            let angle: CGFloat
            switch orientation {
            case .portrait: angle = 90
            case .portraitUpsideDown: angle = 270
            case .landscapeRight: angle = 0
            case .landscapeLeft: angle = 180
            @unknown default: angle = 90
            }
            if connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
                return
            }
        }
        if connection.isVideoOrientationSupported {
            connection.videoOrientation = orientation
        }
    }
}
