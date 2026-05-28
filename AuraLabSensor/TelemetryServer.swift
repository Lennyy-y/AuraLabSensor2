import Foundation
import Telegraph
import SwiftUI
import Combine

final class TelemetryServer: ObservableObject {
    private var server: Server?
    private var sockets: [WebSocket] = []
    private let socketsLock = NSLock()
    @Published var connectedClients: Int = 0

    func start(port: UInt16) {
        stop()
        let s = Server()
        s.webSocketConfig.pingInterval = 10
        s.webSocketDelegate = WSBridge(owner: self)
        do {
            try s.start(port: Endpoint.Port(port))
            self.server = s
            NSLog("[AuraLab] Telemetry WS up on :\(port)")
        } catch {
            NSLog("[AuraLab] Telemetry start failed: \(error)")
        }
    }

    func stop() {
        socketsLock.lock(); sockets.removeAll(); socketsLock.unlock()
        DispatchQueue.main.async { self.connectedClients = 0 }
        server?.stop(immediately: true)
        server = nil
    }

    func publish(_ snapshot: TelemetrySnapshot) {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(snapshot),
              let text = String(data: data, encoding: .utf8) else { return }
        socketsLock.lock(); let snap = sockets; socketsLock.unlock()
        for ws in snap { ws.send(text: text) }
    }

    fileprivate func add(_ ws: WebSocket) {
        socketsLock.lock(); sockets.append(ws); let n = sockets.count; socketsLock.unlock()
        DispatchQueue.main.async { self.connectedClients = n }
    }

    fileprivate func remove(_ ws: WebSocket) {
        socketsLock.lock()
        sockets.removeAll { ($0 as AnyObject) === (ws as AnyObject) }
        let n = sockets.count
        socketsLock.unlock()
        DispatchQueue.main.async { self.connectedClients = n }
    }
}

private final class WSBridge: ServerWebSocketDelegate {
    weak var owner: TelemetryServer?
    init(owner: TelemetryServer) { self.owner = owner }

    func server(_ server: Server, webSocketDidConnect webSocket: WebSocket, handshake: HTTPRequest) {
        owner?.add(webSocket)
    }
    func server(_ server: Server, webSocketDidDisconnect webSocket: WebSocket, error: Error?) {
        owner?.remove(webSocket)
    }
    func server(_ server: Server, webSocket: WebSocket, didReceiveMessage message: WebSocketMessage) {}
    func server(_ server: Server, webSocket: WebSocket, didSendMessage message: WebSocketMessage) {}
}
