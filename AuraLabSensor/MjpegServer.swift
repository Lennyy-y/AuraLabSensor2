import Foundation
import Network
import Combine

/// Native TCP socket server that serves a true multipart/x-mixed-replace MJPEG video stream.
/// Unity's MjpegStreamReader can stream this continuously with minimal latency.
final class MjpegServer: ObservableObject {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "AuraLab.mjpeg.server", qos: .userInteractive)
    private var connections: [UUID: NWConnection] = [:]
    private var readyConnections: Set<UUID> = []
    private let lock = NSLock()

    @Published var connectedClients: Int = 0
    @Published var framesPublished: Int64 = 0

    private let boundary = "--boundary"

    func start(port: UInt16) {
        stop()

        do {
            let parameters = NWParameters.tcp
            // Allow address reuse to prevent address-in-use errors during quick restarts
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
                    NSLog("[AuraLab] MJPEG Server listening on port \(port)")
                case .failed(let error):
                    NSLog("[AuraLab] MJPEG Server failed: \(error)")
                default:
                    break
                }
            }

            listener.start(queue: queue)
        } catch {
            NSLog("[AuraLab] Failed to start MJPEG Server: \(error)")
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
        readyConnections.removeAll()
        lock.unlock()

        DispatchQueue.main.async {
            self.connectedClients = 0
        }
    }

    private func handleNewConnection(_ connection: NWConnection) {
        let id = UUID()
        lock.lock()
        connections[id] = connection
        lock.unlock()

        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.removeConnection(id)
            default:
                break
            }
        }

        connection.start(queue: queue)
        readRequest(id: id, connection: connection)
    }

    private func readRequest(id: UUID, connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let error = error {
                NSLog("[AuraLab] MJPEG connection read error: \(error)")
                self.removeConnection(id)
                return
            }

            if let data = data, !data.isEmpty, let requestStr = String(data: data, encoding: .utf8) {
                if requestStr.hasPrefix("GET") {
                    self.sendHTTPHeader(id: id, connection: connection)
                } else {
                    self.removeConnection(id)
                }
            } else if isComplete {
                self.removeConnection(id)
            } else {
                self.readRequest(id: id, connection: connection)
            }
        }
    }

    private func sendHTTPHeader(id: UUID, connection: NWConnection) {
        let header = """
        HTTP/1.1 200 OK\r
        Content-Type: multipart/x-mixed-replace; boundary=\(boundary)\r
        Cache-Control: no-cache, no-store, must-revalidate\r
        Connection: keep-alive\r
        Pragma: no-cache\r
        Expires: 0\r
        \r
        
        """

        guard let headerData = header.data(using: .utf8) else {
            removeConnection(id)
            return
        }

        connection.send(content: headerData, completion: .contentProcessed({ [weak self] error in
            guard let self = self else { return }
            if let error = error {
                NSLog("[AuraLab] Failed to send MJPEG header: \(error)")
                self.removeConnection(id)
                return
            }

            self.lock.lock()
            self.readyConnections.insert(id)
            let count = self.readyConnections.count
            self.lock.unlock()

            DispatchQueue.main.async {
                self.connectedClients = count
            }

            self.monitorDisconnection(id: id, connection: connection)
        }))
    }

    private func monitorDisconnection(id: UUID, connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] _, _, isComplete, error in
            guard let self = self else { return }
            if error != nil || isComplete {
                self.removeConnection(id)
            } else {
                self.monitorDisconnection(id: id, connection: connection)
            }
        }
    }

    private func removeConnection(_ id: UUID) {
        lock.lock()
        if let conn = connections.removeValue(forKey: id) {
            conn.cancel()
        }
        let wasReady = readyConnections.remove(id) != nil
        let count = readyConnections.count
        lock.unlock()

        if wasReady {
            DispatchQueue.main.async {
                self.connectedClients = count
            }
        }
    }

    func publish(jpegBytes: Data, frameId: Int64) {
        lock.lock()
        let active = readyConnections
        let conns = connections
        lock.unlock()

        guard !active.isEmpty else { return }

        var frameData = Data()
        let frameHeader = "\r\n\(boundary)\r\nContent-Type: image/jpeg\r\nContent-Length: \(jpegBytes.count)\r\n\r\n"
        if let headerBytes = frameHeader.data(using: .utf8) {
            frameData.append(headerBytes)
            frameData.append(jpegBytes)
            frameData.append("\r\n".data(using: .utf8)!)
        } else {
            return
        }

        for id in active {
            guard let conn = conns[id] else { continue }
            conn.send(content: frameData, completion: .contentProcessed({ [weak self] error in
                if error != nil {
                    self?.removeConnection(id)
                }
            }))
        }

        if frameId % 30 == 0 {
            DispatchQueue.main.async {
                self.framesPublished = frameId
            }
        }
    }
}
