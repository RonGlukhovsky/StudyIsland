import Foundation
import Network

/// A tiny HTTP server that only listens on 127.0.0.1 (this Mac only, never the network).
///
/// The hook script sends:   POST /event/<HookName>   with Claude Code's JSON as the body.
/// We read the request, call `handler(path, body)`, and answer "ok"
/// (or whatever text the handler returns; 404 if it returns nil = unknown path).
final class HookServer {
    typealias Handler = (_ path: String, _ body: Data) -> String?

    private let port: UInt16
    private let handler: Handler

    /// For requests that are answered LATER (e.g. /approve waits for your click).
    /// Return true if you took the request; call `respond` once with the answer.
    var deferredHandler: ((_ path: String, _ body: Data, _ respond: @escaping (String) -> Void) -> Bool)?
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "StudyIsland.HookServer")

    init(port: UInt16, handler: @escaping Handler) {
        self.port = port
        self.handler = handler
    }

    func start() {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        // Bind to the loopback address only, so nothing outside this Mac can connect.
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback),
                                                 port: NWEndpoint.Port(rawValue: port)!)
        do {
            let listener = try NWListener(using: params)
            listener.newConnectionHandler = { [weak self] connection in
                self?.serve(connection)
            }
            listener.stateUpdateHandler = { state in
                if case .failed(let error) = state {
                    NSLog("StudyIsland: server failed: \(error)")
                }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            NSLog("StudyIsland: could not start server: \(error)")
        }
    }

    // MARK: - One connection = one request

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    /// Keep reading until we have the full request (headers + body), then answer.
    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }

            if let request = HTTPRequest(buffer) {
                if request.method == "POST",
                   self.deferredHandler?(request.path, request.body, { answer in
                       self.queue.async { self.reply(connection, status: "200 OK", text: answer) }
                   }) == true {
                    // Answered later by the deferred handler; keep the connection open.
                } else if request.method == "POST", let answer = self.handler(request.path, request.body) {
                    self.reply(connection, status: "200 OK", text: answer)
                } else {
                    self.reply(connection, status: "404 Not Found", text: "not found")
                }
            } else if isComplete || error != nil || buffer.count > 1_000_000 {
                connection.cancel()   // incomplete or too large: give up quietly
            } else {
                self.receive(on: connection, buffer: buffer)
            }
        }
    }

    private func reply(_ connection: NWConnection, status: String, text: String) {
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/plain\r\nContent-Length: \(text.utf8.count)\r\nConnection: close\r\n\r\n\(text)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

/// Minimal HTTP request parser. Returns nil until the whole request has arrived.
private struct HTTPRequest {
    let method: String
    let path: String
    let body: Data

    init?(_ data: Data) {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerEnd = data.range(of: separator),
              let head = String(data: data[..<headerEnd.lowerBound], encoding: .utf8)
        else { return nil }

        let lines = head.components(separatedBy: "\r\n")
        let requestLine = lines[0].split(separator: " ")
        guard requestLine.count >= 2 else { return nil }

        // Content-Length tells us how many body bytes to expect.
        var length = 0
        for line in lines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1)
            if parts.count == 2, parts[0].lowercased() == "content-length" {
                length = Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }

        let bodyStart = headerEnd.upperBound
        guard data.count - bodyStart >= length else { return nil }   // body not complete yet

        method = String(requestLine[0])
        path = String(requestLine[1])
        body = data.subdata(in: bodyStart..<(bodyStart + length))
    }
}
