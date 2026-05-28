import Foundation
import Network
import Combine

/// Native WebSocket server that broadcasts high-frequency telemetry JSON payloads to connected clients.
/// Perfectly conforms to the Unity TelemetryClient expectations.
final class TelemetryWebSocketServer: ObservableObject {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "AuraLab.telemetry.server", qos: .userInteractive)
    private var connections: [UUID: NWConnection] = [:]
    private let lock = NSLock()

    @Published var connectedClients: Int = 0

    func start(port: UInt16) {
        stop()

        do {
            let options = NWProtocolWebSocket.Options()
            options.autoReplyPing = true

            let parameters = NWParameters.tcp
            parameters.defaultProtocolStack.applicationProtocols.append(options)

            if let ipOptions = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
                ipOptions.version = .any
            }

            let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port)!)
            self.listener = listener

            listener.newConnectionHandler = { [weak self] connection in
                self?.handleNewConnection(connection)
            }

            listener.stateUpdateHandler = { (state: NWListener.State) in
                switch state {
                case .ready:
                    NSLog("[AuraLab] WebSocket Server listening on port \(port)")
                case .failed(let error):
                    NSLog("[AuraLab] WebSocket Server failed: \(error)")
                default:
                    break
                }
            }

            listener.start(queue: queue)
        } catch {
            NSLog("[AuraLab] Failed to start WebSocket Server: \(error)")
        }
    }

    func stop() {
        lock.lock()
        listener?.cancel()
        listener = nil

        for conn in connections.values {
            conn.cancel()
        }
        connections.removeAll()
        lock.unlock()

        DispatchQueue.main.async {
            self.connectedClients = 0
        }
    }

    private func handleNewConnection(_ connection: NWConnection) {
        let id = UUID()
        lock.lock()
        connections[id] = connection
        let count = connections.count
        lock.unlock()

        DispatchQueue.main.async {
            self.connectedClients = count
        }

        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.removeConnection(id)
            default:
                break
            }
        }

        connection.start(queue: queue)
        receiveMessages(id: id, connection: connection)
    }

    private func receiveMessages(id: UUID, connection: NWConnection) {
        connection.receiveMessage { [weak self] _, _, isComplete, error in
            guard let self = self else { return }
            if error != nil || isComplete {
                self.removeConnection(id)
            } else {
                self.receiveMessages(id: id, connection: connection)
            }
        }
    }

    private func removeConnection(_ id: UUID) {
        lock.lock()
        if let conn = connections.removeValue(forKey: id) {
            conn.cancel()
        }
        let count = connections.count
        lock.unlock()

        DispatchQueue.main.async {
            self.connectedClients = count
        }
    }

    func publish(_ payload: TelemetryPayload) {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(payload) else { return }

        lock.lock()
        let activeConns = connections
        lock.unlock()

        guard !activeConns.isEmpty else { return }

        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "telemetry", metadata: [metadata])

        for id in activeConns.keys {
            guard let conn = activeConns[id] else { continue }
            conn.send(content: data, contentContext: context, isComplete: true, completion: .contentProcessed({ [weak self] error in
                if error != nil {
                    self?.removeConnection(id)
                }
            }))
        }
    }
}
