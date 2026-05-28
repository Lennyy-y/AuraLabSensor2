import Foundation
import Combine

/// High-level application settings and pipeline preferences.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let defaults = UserDefaults.standard

    @Published var mjpegPort: Int {
        didSet { defaults.set(mjpegPort, forKey: "mjpegPort") }
    }
    @Published var wsPort: Int {
        didSet { defaults.set(wsPort, forKey: "wsPort") }
    }
    @Published var jpegQuality: Double {
        didSet { defaults.set(jpegQuality, forKey: "jpegQuality") }
    }
    @Published var targetFPS: Int {
        didSet { defaults.set(targetFPS, forKey: "targetFPS") }
    }
    @Published var useFullHD: Bool {
        didSet { defaults.set(useFullHD, forKey: "useFullHD") }
    }

    // MARK: - Camera Control

    /// Seconds to wait before locking exposure/focus/WB after camera boot. Default 1.5.
    @Published var autoLockDelay: Double {
        didSet { defaults.set(autoLockDelay, forKey: "autoLockDelay") }
    }

    private init() {
        mjpegPort      = (defaults.object(forKey: "mjpegPort")      as? Int)    ?? 8080
        wsPort         = (defaults.object(forKey: "wsPort")         as? Int)    ?? 8081
        jpegQuality    = (defaults.object(forKey: "jpegQuality")    as? Double) ?? 0.60
        targetFPS      = (defaults.object(forKey: "targetFPS")      as? Int)    ?? 30
        useFullHD      = (defaults.object(forKey: "useFullHD")      as? Bool)   ?? false
        autoLockDelay  = (defaults.object(forKey: "autoLockDelay")  as? Double) ?? 1.5
    }
}

/// The exact Telemetry data contract structure matching TelemetryPayload.cs in Unity.
struct TelemetryPayload: Codable {
    var t: Double
    var frame_id: Int64
    var img_w: Int
    var img_h: Int
    var fingertip: Fingertip
    var board: Board
    var boardDetected: Bool
    var boardTransform: [Double]

    struct Fingertip: Codable {
        var x: Double
        var y: Double
        var conf: Double
    }

    struct Corner: Codable {
        var x: Double
        var y: Double
    }

    struct Board: Codable {
        var corners: [Corner]
    }

    /// Factory method for an empty payload.
    static func empty(t: Double, w: Int, h: Int) -> TelemetryPayload {
        return TelemetryPayload(
            t: t,
            frame_id: 0,
            img_w: w,
            img_h: h,
            fingertip: Fingertip(x: 0.0, y: 0.0, conf: 0.0),
            board: Board(corners: []),
            boardDetected: false,
            boardTransform: []
        )
    }
}
