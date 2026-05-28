import SwiftUI
import AVFoundation

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    var orientation: AVCaptureVideoOrientation

    class VideoPreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var videoPreviewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> VideoPreviewView {
        let view = VideoPreviewView()
        view.backgroundColor = .black
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        applyRotation(view)
        return view
    }

    func updateUIView(_ uiView: VideoPreviewView, context: Context) {
        uiView.videoPreviewLayer.session = session
        // Connection isn't always available at makeUIView time; re-apply each update.
        applyRotation(uiView)
    }

    private func applyRotation(_ view: VideoPreviewView) {
        guard let conn = view.videoPreviewLayer.connection else { return }
        CameraController.apply(orientation: orientation, to: conn)
    }
}
