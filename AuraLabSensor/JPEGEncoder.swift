import AVFoundation
import CoreImage
import UIKit

enum JPEGEncoder {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    static func encode(sampleBuffer: CMSampleBuffer, quality: Double) -> Data? {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return nil }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        let uiImage = UIImage(cgImage: cgImage)
        return uiImage.jpegData(compressionQuality: CGFloat(max(0.1, min(1.0, quality))))
    }
}
