import Foundation
import Network

struct HTTPRequestRecord {
    let method: String
    let path: String
    let cookieHeader: String
    let userAgent: String
    let date: Date
}

final class LocalHTTPServer {
    enum ServerError: Error {
        case listenerDidCancel
        case portUnavailable
    }

    private let queue = DispatchQueue(label: "PublicAPICookieLossRepro.LocalHTTPServer")
    private let serverCookieHeader = "server-cookie=ServerCookieValue; Path=/; Max-Age=86400; SameSite=Lax"
    private var listener: NWListener?
    private var didReportReady = false

    var onRequest: ((HTTPRequestRecord) -> Void)?
    private(set) var baseURL: URL?

    func start(completion: @escaping (Result<URL, Error>) -> Void) {
        do {
            let listener = try NWListener(using: .tcp, on: .any)
            self.listener = listener

            listener.newConnectionHandler = { [weak self] connection in
                self?.receiveRequest(on: connection, bufferedData: Data())
            }

            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    guard !self.didReportReady else { return }
                    self.didReportReady = true
                    guard let port = listener.port else {
                        completion(.failure(ServerError.portUnavailable))
                        return
                    }
                    let url = URL(string: "http://127.0.0.1:\(port.rawValue)")!
                    self.baseURL = url
                    completion(.success(url))
                case .failed(let error):
                    completion(.failure(error))
                case .cancelled:
                    completion(.failure(ServerError.listenerDidCancel))
                default:
                    break
                }
            }

            listener.start(queue: queue)
        } catch {
            completion(.failure(error))
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func receiveRequest(on connection: NWConnection, bufferedData: Data) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, _, error in
            guard let self else {
                connection.cancel()
                return
            }

            if let error {
                self.sendResponse(status: "500 Internal Server Error", contentType: "text/plain", body: "receive error: \(error)", on: connection)
                return
            }

            var requestData = bufferedData
            if let data {
                requestData.append(data)
            }

            if requestData.range(of: Data("\r\n\r\n".utf8)) == nil && requestData.count < 64 * 1024 {
                self.receiveRequest(on: connection, bufferedData: requestData)
                return
            }

            self.handle(requestData, on: connection)
        }
    }

    private func handle(_ requestData: Data, on connection: NWConnection) {
        guard let requestText = String(data: requestData, encoding: .utf8) else {
            sendResponse(status: "400 Bad Request", contentType: "text/plain", body: "invalid request", on: connection)
            return
        }

        let parsed = parseRequest(requestText)
        let record = HTTPRequestRecord(method: parsed.method, path: parsed.path, cookieHeader: parsed.headers["cookie"] ?? "", userAgent: parsed.headers["user-agent"] ?? "", date: Date())
        DispatchQueue.main.async { [onRequest] in
            onRequest?(record)
        }

        if parsed.path.hasPrefix("/fetch") {
            let body = "path=\(record.path)\ncookie=\(record.cookieHeader.isEmpty ? "(none)" : record.cookieHeader)\n"
            sendResponse(status: "200 OK", contentType: "text/plain; charset=utf-8", body: body, on: connection)
            return
        }

        if parsed.path.hasPrefix("/favicon.ico") {
            sendResponse(status: "204 No Content", contentType: "text/plain", body: "", on: connection)
            return
        }

        let escapedCookie = htmlEscape(record.cookieHeader.isEmpty ? "(none)" : record.cookieHeader)
        let body = """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        body { font: -apple-system-body; margin: 18px; }
        pre { white-space: pre-wrap; overflow-wrap: anywhere; padding: 12px; background: #f2f2f7; border-radius: 8px; }
        button { font: -apple-system-body; padding: 10px 14px; }
        </style>
        </head>
        <body>
        <h2>Top-level request cookie</h2>
        <pre id="topLevelCookie">\(escapedCookie)</pre>
        <button onclick="probeFetch()">Fetch probe</button>
        <pre id="fetchCookie">(not run)</pre>
        <script>
        async function probeFetch() {
            const response = await fetch('/fetch?from=page&ts=' + Date.now(), { cache: 'no-store' });
            document.getElementById('fetchCookie').textContent = await response.text();
        }
        </script>
        </body>
        </html>
        """
        sendResponse(status: "200 OK", contentType: "text/html; charset=utf-8", body: body, on: connection)
    }

    private func parseRequest(_ requestText: String) -> (method: String, path: String, headers: [String: String]) {
        let lines = requestText.components(separatedBy: "\r\n")
        let requestLineParts = lines.first?.split(separator: " ", maxSplits: 2).map(String.init) ?? []
        let method = requestLineParts.first ?? "GET"
        let path = requestLineParts.dropFirst().first ?? "/"
        var headers = [String: String]()

        for line in lines.dropFirst() {
            if line.isEmpty {
                break
            }
            guard let colon = line.firstIndex(of: ":") else {
                continue
            }
            let name = line[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            headers[name] = value
        }

        return (method, path, headers)
    }

    private func sendResponse(status: String, contentType: String, body: String, on connection: NWConnection) {
        let bodyData = Data(body.utf8)
        let response = """
        HTTP/1.1 \(status)\r
        Content-Type: \(contentType)\r
        Content-Length: \(bodyData.count)\r
        Cache-Control: no-store\r
        Set-Cookie: \(serverCookieHeader)\r
        Connection: close\r
        \r

        """
        var responseData = Data(response.utf8)
        responseData.append(bodyData)
        connection.send(content: responseData, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func htmlEscape(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}
