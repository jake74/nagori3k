import Foundation
import Network

/// The web server a game's page is loaded from, for this app only: it listens
/// on 127.0.0.1. A page needs one for the headers that shared memory asks for;
/// a custom URL scheme would do too, but there the clock is too coarse
/// (core/docs/wasm-port.md).
///
/// It knows the paths it is given and no others: a request is looked up in a
/// table and never becomes part of a file name.
final class GameServer {
    enum Content { case file(URL), data(Data) }
    typealias Site = [String: Content]

    private let listener: NWListener
    var port: UInt16 { listener.port?.rawValue ?? 0 }

    /// Port 0: any that is free. Both calls come on the main thread.
    init(port: UInt16, site: Site, ready: @escaping () -> Void, failed: @escaping (String) -> Void) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port) ?? .any)
        parameters.allowLocalEndpointReuse = true
        listener = try NWListener(using: parameters)
        let queue = DispatchQueue(label: "server", attributes: .concurrent)
        listener.stateUpdateHandler = { [listener] state in
            switch state {
            case .ready: DispatchQueue.main.async(execute: ready)
            case .waiting(let e), .failed(let e): listener.cancel(); DispatchQueue.main.async { failed("\(e)") }
            default: break
            }
        }
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            Self.receive(connection, Data(), site)
        }
        listener.start(queue: queue)
    }

    func close() { listener.cancel() }

    private static func receive(_ connection: NWConnection, _ sofar: Data, _ site: Site) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, done, error in
            let all = sofar + (data ?? Data())
            guard let end = all.range(of: Data("\r\n\r\n".utf8)) else {
                if done || error != nil || all.count > 65536 { connection.cancel() } else { receive(connection, all, site) }
                return
            }
            let answer = reply(String(decoding: all[..<end.lowerBound], as: UTF8.self), site)
            connection.send(content: answer, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    /// The most sent at once. The page's own files are smaller, and the core asks
    /// for a disc image in pieces: the whole of one is never in memory.
    private static let most: UInt64 = 16 * 1024 * 1024

    private static func reply(_ request: String, _ site: Site) -> Data {
        let lines = request.components(separatedBy: "\r\n")
        let words = lines[0].split(separator: " ").map(String.init)
        guard words.count > 1, ["GET", "HEAD"].contains(words[0]), let content = site[words[1]] else { return head("404 Not Found", 0, []) }

        let file: FileHandle?, size: UInt64
        switch content {
        case .data(let data): file = nil; size = UInt64(data.count)
        case .file(let url):
            guard let handle = try? FileHandle(forReadingFrom: url), let end = try? handle.seekToEnd() else { return head("404 Not Found", 0, []) }
            file = handle; size = end
        }
        defer { try? file?.close() }

        let types = ["js": "text/javascript", "wasm": "application/wasm", "json": "application/json"]
        let type = "Content-Type: " + (words[1] == "/" ? "text/html" : types[(words[1] as NSString).pathExtension] ?? "application/octet-stream")
        if words[0] == "HEAD" { return head("200 OK", size, [type]) }

        var from: UInt64 = 0, count = size, status = "200 OK", headers = [type]
        if let range = lines.first(where: { $0.lowercased().hasPrefix("range: bytes=") })?.dropFirst(13).split(separator: "-"), let first = range.first.flatMap({ UInt64($0) }) {
            guard first < size else { return head("416 Range Not Satisfiable", 0, []) }
            let last = min(range.count > 1 ? UInt64(range[1]) ?? size - 1 : size - 1, size - 1)
            guard last >= first else { return head("416 Range Not Satisfiable", 0, []) }
            from = first; count = min(last - first + 1, most); status = "206 Partial Content"
            headers.append("Content-Range: bytes \(from)-\(from + count - 1)/\(size)")
        }
        guard count <= most else { return head("416 Range Not Satisfiable", 0, []) }
        let body: Data
        switch content {
        case .data(let data): body = data.dropFirst(Int(from)).prefix(Int(count))
        case .file:
            guard (try? file?.seek(toOffset: from)) != nil, let read = try? file?.read(upToCount: Int(count)) else { return head("500 Internal Server Error", 0, []) }
            body = read
        }
        return head(status, UInt64(body.count), headers) + body
    }

    private static func head(_ status: String, _ length: UInt64, _ headers: [String]) -> Data {
        // The two Cross-Origin policies are what makes shared memory available to the page.
        let always = ["Content-Length: \(length)", "Connection: close", "Cache-Control: no-store", "Accept-Ranges: bytes",
                      "Cross-Origin-Opener-Policy: same-origin", "Cross-Origin-Embedder-Policy: require-corp", "Cross-Origin-Resource-Policy: same-origin"]
        return Data((["HTTP/1.1 " + status] + always + headers).joined(separator: "\r\n").appending("\r\n\r\n").utf8)
    }
}
