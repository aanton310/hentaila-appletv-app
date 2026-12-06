import CoreImage
import CoreImage.CIFilterBuiltins
import Darwin
import Foundation
import Network
import UIKit

/// Local Wi-Fi Bonjour + HTTP pairing receiver so HentaiLA Link (iOS) or the PC/Mac
/// companion can transfer an authenticated HentaiLA web session automatically without
/// the user ever copying or pasting cookies or JSON.
@MainActor
final class HLLanAuthBridge: ObservableObject {
    @Published private(set) var bridgeURLString: String?
    @Published private(set) var qrPayloadString: String?
    @Published private(set) var isRunning = false
    @Published private(set) var lastStatus: String?

    private var listener: NWListener?
    private var onSessionReceived: ((String) async -> Result<HLUserProfile, Error>)?
    private let candidatePorts: [UInt16] = [8787, 8788, 8789, 0]

    func start(onSessionReceived: @escaping (String) async -> Result<HLUserProfile, Error>) {
        stop()
        self.onSessionReceived = onSessionReceived

        guard let ip = Self.localIPv4Address() else {
            lastStatus = "No se detectó una conexión Wi-Fi/Ethernet activa en este Apple TV."
            return
        }

        startListener(ip: ip, portIndex: 0)
    }

    private func startListener(ip: String, portIndex: Int) {
        guard portIndex < candidatePorts.count else {
            lastStatus = "No se pudo abrir un puerto local en el Apple TV."
            return
        }

        let desiredPort = candidatePorts[portIndex]
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let nwPort: NWEndpoint.Port = desiredPort == 0 ? .any : (NWEndpoint.Port(rawValue: desiredPort) ?? .any)
            let listener = try NWListener(using: params, on: nwPort)
            listener.service = NWListener.Service(name: "HentaiLA Apple TV", type: "_hentaila-auth._tcp")
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        let activePort = listener.port?.rawValue ?? desiredPort
                        let baseURL = "http://\(ip):\(activePort)"
                        self.isRunning = true
                        self.bridgeURLString = baseURL
                        self.qrPayloadString = baseURL
                        self.lastStatus = nil
                    case .failed(let err):
                        listener.cancel()
                        if self.listener === listener {
                            self.listener = nil
                        }
                        if portIndex + 1 < self.candidatePorts.count {
                            self.startListener(ip: ip, portIndex: portIndex + 1)
                        } else {
                            self.isRunning = false
                            self.bridgeURLString = nil
                            self.qrPayloadString = nil
                            self.lastStatus = "Error de red local: \(err.localizedDescription)"
                        }
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            listener.start(queue: .global(qos: .userInitiated))
            self.listener = listener
        } catch {
            if portIndex + 1 < candidatePorts.count {
                startListener(ip: ip, portIndex: portIndex + 1)
            } else {
                lastStatus = "Error al abrir el servicio local: \(error.localizedDescription)"
            }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        bridgeURLString = nil
        qrPayloadString = nil
    }

    static func qrImage(for text: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    nonisolated private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: .global(qos: .userInitiated))
        receiveHTTPRequest(on: connection, buffer: Data())
    }

    nonisolated private func receiveHTTPRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] chunk, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let chunk, !chunk.isEmpty {
                accumulated.append(chunk)
            }

            if let parsed = Self.parseCompleteHTTPRequest(from: accumulated) {
                self.processHTTPRequest(method: parsed.method, path: parsed.path, body: parsed.body, on: connection)
                return
            }

            if isComplete || error != nil || accumulated.count >= 131_072 {
                if let fallback = String(data: accumulated, encoding: .utf8), !fallback.isEmpty {
                    let parts = fallback.components(separatedBy: "\r\n\r\n")
                    let firstLine = parts.first?.components(separatedBy: "\r\n").first ?? "GET / HTTP/1.1"
                    let tokens = firstLine.split(separator: " ")
                    let method = tokens.first.map(String.init) ?? "GET"
                    let path = tokens.count > 1 ? String(tokens[1]) : "/"
                    let body = parts.dropFirst().joined(separator: "\r\n\r\n")
                    self.processHTTPRequest(method: method, path: path, body: body, on: connection)
                } else {
                    connection.cancel()
                }
                return
            }

            self.receiveHTTPRequest(on: connection, buffer: accumulated)
        }
    }

    nonisolated private static func parseCompleteHTTPRequest(from data: Data) -> (method: String, path: String, body: String)? {
        let separator = Data("\r\n\r\n".utf8)
        guard let sepRange = data.range(of: separator) else { return nil }
        let headerData = data[..<sepRange.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else { return nil }

        let lines = headerString.components(separatedBy: "\r\n")
        let requestParts = (lines.first ?? "GET /").split(separator: " ")
        let method = requestParts.first.map(String.init) ?? "GET"
        let path = requestParts.count > 1 ? String(requestParts[1]) : "/"
        let bodyData = data[sepRange.upperBound...]

        if method != "POST" {
            return (method, path, String(data: bodyData, encoding: .utf8) ?? "")
        }

        var contentLength = 0
        for line in lines.dropFirst() {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let rawLen = lower.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                contentLength = Int(rawLen) ?? 0
                break
            }
        }

        guard bodyData.count >= contentLength else {
            return nil
        }

        let slicedBody = bodyData.prefix(contentLength > 0 ? contentLength : bodyData.count)
        let bodyText = String(data: slicedBody, encoding: .utf8) ?? String(decoding: slicedBody, as: UTF8.self)
        return (method, path, bodyText)
    }

    nonisolated private func processHTTPRequest(method: String, path: String, body: String, on connection: NWConnection) {
        if method == "GET" && path.hasPrefix("/api/info") {
            let payload = #"{"app":"HentaiLATV","ready":true}"#
            sendResponse(payload, contentType: "application/json; charset=utf-8", status: "200 OK", on: connection)
            return
        }

        if method == "POST" {
            let token = Self.extractSessionPayload(from: body)
            guard !token.isEmpty else {
                if path.hasPrefix("/api/pair") {
                    sendJSON(["ok": false, "error": "Sesión vacía."], status: "400 Bad Request", on: connection)
                } else {
                    sendResponse(Self.infoPage(), contentType: "text/html; charset=utf-8", status: "400 Bad Request", on: connection)
                }
                return
            }

            Task { @MainActor in
                guard let callback = self.onSessionReceived else {
                    self.sendJSON(["ok": false, "error": "La pantalla de inicio de sesión se cerró en el Apple TV."], status: "409 Conflict", on: connection)
                    return
                }
                let result = await callback(token)
                switch result {
                case .success(let profile):
                    self.sendJSON(["ok": true, "username": profile.username], status: "200 OK", on: connection)
                case .failure(let error):
                    self.sendJSON(["ok": false, "error": error.localizedDescription], status: "401 Unauthorized", on: connection)
                }
            }
            return
        }

        sendResponse(Self.infoPage(), contentType: "text/html; charset=utf-8", status: "200 OK", on: connection)
    }

    nonisolated private func sendJSON(_ object: [String: Any], status: String, on connection: NWConnection) {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        let text = String(data: data, encoding: .utf8) ?? "{}"
        sendResponse(text, contentType: "application/json; charset=utf-8", status: status, on: connection)
    }

    nonisolated private func sendResponse(_ text: String, contentType: String, status: String, on connection: NWConnection) {
        let body = Data(text.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    nonisolated private static func extractSessionPayload(from body: String) -> String {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"),
           let data = trimmed.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let session = json["session"] as? String, !session.isEmpty {
                return session
            }
            if let cookie = json["cookie"] as? String, !cookie.isEmpty {
                return cookie
            }
        }
        return extractFormValue(named: "session", from: body).isEmpty
            ? extractFormValue(named: "cookie", from: body)
            : extractFormValue(named: "session", from: body)
    }

    nonisolated private static func extractFormValue(named key: String, from body: String) -> String {
        for pair in body.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            if parts.count == 2, String(parts[0]) == key {
                let raw = String(parts[1]).replacingOccurrences(of: "+", with: " ")
                return raw.removingPercentEncoding?.trimmingCharacters(in: .whitespacesAndNewlines) ?? raw
            }
        }
        return ""
    }

    private static func localIPv4Address() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        interface.ifa_addr,
                        socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        socklen_t(0),
                        NI_NUMERICHOST
                    )
                    address = String(cString: hostname)
                    if name == "en0" { break }
                }
            }
        }
        return address
    }

    nonisolated private static func infoPage() -> String {
        """
        <!doctype html>
        <html lang="es">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1" />
          <title>HentaiLA Apple TV · Listo para vincular</title>
          <style>
            body { font-family: -apple-system, system-ui, sans-serif; background: #0b0b12; color: #fff; padding: 28px; max-width: 540px; margin: auto; line-height: 1.55; }
            .card { background: #141422; border: 1px solid #26263a; border-radius: 16px; padding: 20px; margin-top: 16px; }
            h1 { font-size: 22px; margin: 0 0 8px; }
            h2 { font-size: 16px; margin: 0 0 8px; color: #fb7185; }
            p { color: #c9c9d8; font-size: 14px; margin: 8px 0; }
            code { background: #1e1e30; padding: 2px 6px; border-radius: 6px; }
          </style>
        </head>
        <body>
          <h1>HentaiLA Apple TV listo</h1>
          <div class="card">
            <h2>Cómo iniciar sesión sin cookies ni JSON</h2>
            <p><b>En iPhone / iPad:</b> Abre la app <b>HentaiLA Link</b> en la misma red Wi-Fi, toca tu Apple TV (o escanea el código QR) e inicia sesión normalmente en hentaila.com.</p>
            <p><b>En PC Windows / Mac:</b> Ejecuta <code>Conectar-HentaiLA</code> en tu computadora, inicia sesión en la ventana de hentaila.com y el vínculo con tu Apple TV se completará automáticamente.</p>
          </div>
        </body>
        </html>
        """
    }
}
