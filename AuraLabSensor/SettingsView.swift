import SwiftUI
import Combine

struct SettingsView: View {
    @ObservedObject private var settings = Settings.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                // Background Styling matching Dashboard
                Color(red: 0.06, green: 0.08, blue: 0.12)
                    .ignoresSafeArea()

                Form {
                    Section {
                        HStack {
                            Image(systemName: "wifi.router.fill")
                                .foregroundColor(.blue)
                            Stepper("MJPEG port: \(settings.mjpegPort)",
                                    value: $settings.mjpegPort, in: 1024...65535)
                        }
                        
                        HStack {
                            Image(systemName: "network")
                                .foregroundColor(.purple)
                            Stepper("WebSocket port: \(settings.wsPort)",
                                    value: $settings.wsPort, in: 1024...65535)
                        }
                    } header: {
                        Text("Server Network Configuration")
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .listRowBackground(Color.white.opacity(0.04))
                    .foregroundColor(.white)

                    Section {
                        HStack {
                            Image(systemName: "gauge.with.needle.fill")
                                .foregroundColor(.orange)
                            Stepper("Target FPS: \(settings.targetFPS) Hz",
                                    value: $settings.targetFPS, in: 10...60, step: 5)
                        }
                        
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "photo.fill")
                                    .foregroundColor(.green)
                                Text("JPEG quality: \(Int(settings.jpegQuality * 100))%")
                            }
                            Slider(value: $settings.jpegQuality, in: 0.15...0.95)
                                .tint(.green)
                        }
                        .padding(.vertical, 4)

                        Toggle(isOn: $settings.useFullHD) {
                            HStack {
                                Image(systemName: "arrow.up.right.and.arrow.down.left.rectangle")
                                    .foregroundColor(.cyan)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Prefer Full HD (1080p)")
                                    Text("Fallback to 720p if unsupported").font(.caption2).foregroundColor(.white.opacity(0.4))
                                }
                            }
                        }
                        .tint(.cyan)
                    } header: {
                        Text("Capture & Stream Quality")
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .listRowBackground(Color.white.opacity(0.04))
                    .foregroundColor(.white)


                    Section {
                        Text(NetworkInfo.allInterfacesDescription())
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(.cyan)
                            .textSelection(.enabled)
                            .lineSpacing(4)
                    } header: {
                        Text("Device Network Routing Interfaces")
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .listRowBackground(Color.white.opacity(0.02))
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Parameters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(.blue)
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}

// MARK: - Network Diagnostic Utility

enum NetworkInfo {
    /// Returns the active LAN IP interface address or placeholder
    static func currentLANAddress() -> String? {
        let addrs = allIPv4Addresses()
        if let r = addrs.first(where: { !$0.address.hasPrefix("169.254.") }) { return r.address }
        return addrs.first?.address
    }

    /// List of all current interface mappings
    static func allInterfacesDescription() -> String {
        let addrs = allIPv4Addresses()
        if addrs.isEmpty { return "no IPv4 interfaces detected" }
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
