import SwiftUI
import Combine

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

    private init() {
        mjpegPort   = (defaults.object(forKey: "mjpegPort")   as? Int)    ?? 8080
        wsPort      = (defaults.object(forKey: "wsPort")      as? Int)    ?? 8081
        jpegQuality = (defaults.object(forKey: "jpegQuality") as? Double) ?? 0.6
    }
}

struct SettingsView: View {
    @ObservedObject private var settings = Settings.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Server ports") {
                    Stepper("MJPEG port: \(settings.mjpegPort)",
                            value: $settings.mjpegPort, in: 1024...65535)
                    Stepper("WebSocket port: \(settings.wsPort)",
                            value: $settings.wsPort, in: 1024...65535)
                }
                Section("Encoding") {
                    VStack(alignment: .leading) {
                        Text("JPEG quality: \(String(format: "%.2f", settings.jpegQuality))")
                        Slider(value: $settings.jpegQuality, in: 0.3...0.95)
                    }
                }
                Section("Network — all IPv4 interfaces") {
                    Text(NetworkInfo.allInterfacesDescription())
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

enum NetworkInfo {
    /// Returns a short string suitable for the title overlay: the best LAN IPv4 we found,
    /// or "—" if none. Picks a non-loopback, non-link-local Wi-Fi/USB address first; if
    /// only link-local is available (e.g. USB-tethered to a Mac with no LAN), returns that.
    static func currentLANAddress() -> String? {
        let addrs = allIPv4Addresses()
        if let r = addrs.first(where: { !$0.address.hasPrefix("169.254.") }) { return r.address }
        return addrs.first?.address
    }

    /// Multi-line "iface: ip" list of every IPv4 address on the device. Useful in the
    /// Settings screen when the user is trying to figure out which one Unity should hit.
    static func allInterfacesDescription() -> String {
        let addrs = allIPv4Addresses()
        if addrs.isEmpty { return "no IPv4 interfaces found" }
        return addrs.map { "\($0.iface): \($0.address)" }.joined(separator: "\n")
    }

    private struct Interface { let iface: String; let address: String }

    private static func allIPv4Addresses() -> [Interface] {
        var results: [Interface] = []
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else { return results }
        defer { freeifaddrs(ifaddrPtr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let cur = ptr {
            let interface = cur.pointee
            let name = String(cString: interface.ifa_name)
            if name != "lo0", let sa = interface.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let gni = getnameinfo(sa, socklen_t(sa.pointee.sa_len),
                                      &hostname, socklen_t(hostname.count),
                                      nil, 0, NI_NUMERICHOST)
                if gni == 0 {
                    let ip = String(cString: hostname)
                    if !ip.isEmpty { results.append(.init(iface: name, address: ip)) }
                }
            }
            ptr = interface.ifa_next
        }
        return results
    }
}
