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
    private var onCookieReceived: ((String) -> Void)?

    func start(onCookieReceived: @escaping (String) -> Void) {
        stop()
        self.onCookieReceived = onCookieReceived

        guard let ip = Self.localIPv4Address() else {
            lastStatus = "No se detectó una IP local Wi-Fi/Ethernet."
            return
        }

        do {
            let params = NWParameters.tcp
            let listener = try NWListener(using: params, on: 8787)
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.bridgeURLString = "http://\(ip):8787"
                        self.lastStatus = nil
                    case .failed(let err):
                        self.isRunning = false
                        self.bridgeURLString = nil
                        self.lastStatus = "No se pudo iniciar el enlace local: \(err.localizedDescription)"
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
            lastStatus = "Error al abrir el puerto local: \(error.localizedDescription)"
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
        connection.receive(minimumIncompleteLength: 1, maximumLength: 32768) { [weak self] data, _, _, _ in
            guard let self, let data, let request = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }

            if request.hasPrefix("POST ") {
                let body = request.components(separatedBy: "\r\n\r\n").dropFirst().joined(separator: "\r\n\r\n")
                let cookie = Self.extractFormValue(named: "cookie", from: body)
                if !cookie.isEmpty {
                    Task { @MainActor in
                        self.onCookieReceived?(cookie)
                    }
                    let html = Self.responsePage(message: "Cookie enviada al Apple TV. Ya puedes cerrar esta pestaña.")
                    self.sendHTTP(html, on: connection)
                } else {
                    let html = Self.responsePage(message: "La cookie estaba vacía. Intenta de nuevo.")
                    self.sendHTTP(html, on: connection)
                }
            } else {
                let html = Self.formPage()
                self.sendHTTP(html, on: connection)
            }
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
          <title>Vincular HentaiLA Apple TV</title>
          <style>
            body { font-family: -apple-system, system-ui, sans-serif; background: #0b0b12; color: #fff; padding: 24px; max-width: 540px; margin: auto; }
            h1 { font-size: 22px; margin-bottom: 8px; }
            p { color: #b7b7c8; line-height: 1.5; font-size: 14px; }
            textarea { width: 100%; min-height: 110px; border-radius: 12px; border: 1px solid #333; background: #161622; color: #fff; padding: 12px; font-size: 14px; box-sizing: border-box; }
            button { width: 100%; margin-top: 14px; padding: 14px; border: 0; border-radius: 12px; background: #e11d48; color: #fff; font-size: 16px; font-weight: 700; cursor: pointer; }
            code { background: #1d1d2d; padding: 2px 6px; border-radius: 6px; }
          </style>
        </head>
        <body>
          <h1>Vincular HentaiLA en Apple TV</h1>
          <p>1. Inicia sesión en <b>hentaila.com</b> desde tu navegador.<br>2. Copia tu cookie de sesión (por ejemplo <code>auth_session=...</code> o el valor del token) y pégala aquí.</p>
          <form method="POST">
            <textarea name="cookie" placeholder="auth_session=..." required></textarea>
            <button type="submit">Enviar al Apple TV</button>
          </form>
        </body>
        </html>
        """
    }

    nonisolated private static func responsePage(message: String) -> String {
        """
        <!doctype html>
        <html lang="es">
        <head><meta charset="utf-8" /><meta name="viewport" content="width=device-width, initial-scale=1" /></head>
        <body style="font-family:-apple-system,sans-serif;background:#0b0b12;color:#fff;padding:32px;text-align:center;">
          <h2>\(message)</h2>
        </body>
        </html>
        """
    }
}
