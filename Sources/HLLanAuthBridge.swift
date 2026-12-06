import CoreImage
import CoreImage.CIFilterBuiltins
import Darwin
import Foundation
import Network
import UIKit

/// Lightweight local LAN HTTP server so the user can send their hentaila.com session cookie
/// from their phone/PC browser (via QR code) without typing on the Apple TV remote.
@MainActor
final class HLLanAuthBridge: ObservableObject {
    @Published private(set) var bridgeURLString: String?
    @Published private(set) var isRunning = false
    @Published private(set) var lastStatus: String?

    private var listener: NWListener?
    private var onCookieSubmitted: ((String) async -> Result<HLUserProfile, Error>)?
    private let candidatePorts: [UInt16] = [8787, 8788, 8789, 0]

    func start(onCookieSubmitted: @escaping (String) async -> Result<HLUserProfile, Error>) {
        stop()
        self.onCookieSubmitted = onCookieSubmitted

        guard let ip = Self.localIPv4Address() else {
            lastStatus = "No se detectó una IP local Wi-Fi/Ethernet en este Apple TV."
            return
        }

        startListener(ip: ip, portIndex: 0)
    }

    private func startListener(ip: String, portIndex: Int) {
        guard portIndex < candidatePorts.count else {
            lastStatus = "No se pudo abrir un puerto local disponible en el Apple TV."
            return
        }

        let desiredPort = candidatePorts[portIndex]
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let nwPort: NWEndpoint.Port = desiredPort == 0 ? .any : (NWEndpoint.Port(rawValue: desiredPort) ?? .any)
            let listener = try NWListener(using: params, on: nwPort)
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        let activePort = listener.port?.rawValue ?? desiredPort
                        self.isRunning = true
                        self.bridgeURLString = "http://\(ip):\(activePort)"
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
                            self.lastStatus = "No se pudo iniciar el enlace local: \(err.localizedDescription)"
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
                lastStatus = "Error al abrir el puerto local: \(error.localizedDescription)"
            }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        bridgeURLString = nil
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
                self.processHTTPRequest(method: parsed.method, body: parsed.body, on: connection)
                return
            }

            if isComplete || error != nil || accumulated.count >= 131_072 {
                if let fallback = String(data: accumulated, encoding: .utf8), !fallback.isEmpty {
                    let parts = fallback.components(separatedBy: "\r\n\r\n")
                    let method = parts.first?.hasPrefix("POST ") == true ? "POST" : "GET"
                    let body = parts.dropFirst().joined(separator: "\r\n\r\n")
                    self.processHTTPRequest(method: method, body: body, on: connection)
                } else {
                    connection.cancel()
                }
                return
            }

            self.receiveHTTPRequest(on: connection, buffer: accumulated)
        }
    }

    nonisolated private static func parseCompleteHTTPRequest(from data: Data) -> (method: String, body: String)? {
        let separator = Data("\r\n\r\n".utf8)
        guard let sepRange = data.range(of: separator) else { return nil }
        let headerData = data[..<sepRange.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else { return nil }

        let lines = headerString.components(separatedBy: "\r\n")
        let method = lines.first?.split(separator: " ").first.map(String.init) ?? "GET"
        let bodyData = data[sepRange.upperBound...]

        if method != "POST" {
            return (method, String(data: bodyData, encoding: .utf8) ?? "")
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
        return (method, bodyText)
    }

    nonisolated private func processHTTPRequest(method: String, body: String, on connection: NWConnection) {
        if method == "POST" {
            let cookie = Self.extractFormValue(named: "cookie", from: body)
            guard !cookie.isEmpty else {
                let html = Self.responsePage(
                    title: "Cookie vacía",
                    message: "No se recibió ninguna cookie. Pega tu cookie de sesión de hentaila.com e intenta de nuevo.",
                    isSuccess: false
                )
                self.sendHTTP(html, on: connection)
                return
            }

            Task { @MainActor in
                guard let callback = self.onCookieSubmitted else {
                    self.sendHTTP(
                        Self.responsePage(
                            title: "Puente cerrado",
                            message: "La pantalla de Cuenta en el Apple TV se cerró antes de validar.",
                            isSuccess: false
                        ),
                        on: connection
                    )
                    return
                }
                let result = await callback(cookie)
                switch result {
                case .success(let profile):
                    let html = Self.responsePage(
                        title: "¡Cuenta vinculada!",
                        message: "Sesión iniciada en el Apple TV como \(profile.username). Ya puedes cerrar esta pestaña.",
                        isSuccess: true
                    )
                    self.sendHTTP(html, on: connection)
                case .failure(let error):
                    let html = Self.responsePage(
                        title: "No se pudo validar la sesión",
                        message: error.localizedDescription,
                        isSuccess: false
                    )
                    self.sendHTTP(html, on: connection)
                }
            }
        } else {
            let html = Self.formPage()
            self.sendHTTP(html, on: connection)
        }
    }

    nonisolated private func sendHTTP(_ html: String, on connection: NWConnection) {
        let body = Data(html.utf8)
        let header = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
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

    nonisolated private static func formPage() -> String {
        """
        <!doctype html>
        <html lang="es">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1" />
          <title>Iniciar sesión · HentaiLA Apple TV</title>
          <style>
            body { font-family: -apple-system, system-ui, sans-serif; background: #0b0b12; color: #fff; padding: 24px; max-width: 560px; margin: auto; }
            h1 { font-size: 22px; margin-bottom: 8px; }
            .card { background: #141422; border: 1px solid #26263a; border-radius: 14px; padding: 16px; margin: 14px 0; }
            p, li { color: #c4c4d4; line-height: 1.5; font-size: 14px; }
            ol { padding-left: 18px; margin: 8px 0 0; }
            a.link-btn { display: block; text-align: center; text-decoration: none; padding: 12px; border-radius: 10px; background: #26263d; color: #fff; font-weight: 600; margin-bottom: 12px; }
            textarea { width: 100%; min-height: 115px; border-radius: 12px; border: 1px solid #35354f; background: #0f0f1a; color: #fff; padding: 12px; font-size: 14px; box-sizing: border-box; font-family: ui-monospace, monospace; }
            .row { display: flex; gap: 10px; margin-top: 12px; }
            button { flex: 1; padding: 14px; border: 0; border-radius: 12px; background: #e11d48; color: #fff; font-size: 16px; font-weight: 700; cursor: pointer; }
            button.secondary { flex: 0 0 auto; background: #252538; font-size: 14px; padding: 14px 16px; }
            code { background: #1d1d2d; padding: 2px 6px; border-radius: 6px; }
          </style>
        </head>
        <body>
          <h1>Vincular HentaiLA en Apple TV</h1>
          <div class="card">
            <a class="link-btn" href="https://hentaila.com/hub" target="_blank" rel="noopener">1. Abrir hentaila.com para iniciar sesión</a>
            <ol>
              <li>Inicia sesión en <b>hentaila.com</b> (con correo, Google o Discord).</li>
              <li>Copia tu cookie de sesión (<code>auth_session=...</code>, cabecera <code>Cookie:</code> o JSON de Cookie-Editor).</li>
              <li>Pégala abajo y pulsa <b>Conectar Apple TV</b>.</li>
            </ol>
          </div>
          <form method="POST">
            <textarea id="cookieField" name="cookie" placeholder="auth_session=... o JSON de Cookie-Editor" required></textarea>
            <div class="row">
              <button type="button" class="secondary" onclick="pasteClipboard()">Pegar</button>
              <button type="submit">Conectar Apple TV</button>
            </div>
          </form>
          <script>
            async function pasteClipboard() {
              try {
                const txt = await navigator.clipboard.readText();
                if (txt) document.getElementById('cookieField').value = txt;
              } catch (e) {}
            }
          </script>
        </body>
        </html>
        """
    }

    nonisolated private static func responsePage(title: String, message: String, isSuccess: Bool) -> String {
        let accent = isSuccess ? "#22c55e" : "#f97316"
        let retryLink = isSuccess ? "" : "<p style='margin-top:20px'><a href='/' style='color:#fff;background:#e11d48;padding:12px 20px;border-radius:10px;text-decoration:none;font-weight:700;'>Intentar de nuevo</a></p>"
        return """
        <!doctype html>
        <html lang="es">
        <head><meta charset="utf-8" /><meta name="viewport" content="width=device-width, initial-scale=1" /></head>
        <body style="font-family:-apple-system,sans-serif;background:#0b0b12;color:#fff;padding:32px;text-align:center;max-width:480px;margin:auto;">
          <h2 style="color:\(accent);">\(title)</h2>
          <p style="color:#c4c4d4;line-height:1.5;">\(message)</p>
          \(retryLink)
        </body>
        </html>
        """
    }
}
