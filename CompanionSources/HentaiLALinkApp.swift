import AVFoundation
import Network
import SwiftUI
import UIKit
import WebKit

@main
struct HentaiLALinkApp: App {
    var body: some Scene {
        WindowGroup {
            CompanionRootView()
                .preferredColorScheme(.dark)
        }
    }
}

enum PairingTarget: Identifiable, Hashable {
    case bonjour(name: String, endpoint: NWEndpoint)
    case directURL(URL)

    var id: String {
        switch self {
        case .bonjour(let name, let endpoint):
            return "bonjour:\(name):\(endpoint.debugDescription)"
        case .directURL(let url):
            return "url:\(url.absoluteString)"
        }
    }

    var displayTitle: String {
        switch self {
        case .bonjour(let name, _):
            return name
        case .directURL(let url):
            return url.host ?? url.absoluteString
        }
    }
}

@MainActor
final class AppleTVDiscoveryStore: ObservableObject {
    @Published private(set) var discoveredTVs: [PairingTarget] = []
    @Published private(set) var statusText = "Buscando tu Apple TV en el Wi-Fi…"

    private var browser: NWBrowser?

    func start() {
        stop()
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: "_hentaila-auth._tcp", domain: nil), using: params)
        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .ready:
                    self.statusText = self.discoveredTVs.isEmpty
                        ? "Buscando Apple TV (abre Iniciar sesión en la TV)…"
                        : "Apple TV encontrado en tu Wi-Fi."
                case .failed(let err):
                    self.statusText = "Error de red local: \(err.localizedDescription)"
                default:
                    break
                }
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor in
                guard let self else { return }
                var list: [PairingTarget] = []
                for result in results {
                    if case .service(let name, _, _, _) = result.endpoint {
                        list.append(.bonjour(name: name, endpoint: result.endpoint))
                    }
                }
                self.discoveredTVs = list
                if !list.isEmpty {
                    self.statusText = "Apple TV detectado en tu Wi-Fi."
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }
}

struct CompanionRootView: View {
    @StateObject private var discovery = AppleTVDiscoveryStore()

    @State private var selectedTarget: PairingTarget?
    @State private var manualURLText = ""
    @State private var showQRScanner = false
    @State private var showWebLogin = false
    @State private var pairedUsername: String?
    @State private var statusBanner: String?
    @State private var errorBanner: String?

    var body: some View {
        NavigationStack {
            List {
                if let pairedUsername {
                    Section {
                        HStack(spacing: 14) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.title2)
                                .foregroundStyle(.green)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Apple TV conectado")
                                    .font(.headline)
                                Text("Sesión iniciada como \(pairedUsername)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }

                if let statusBanner {
                    Section {
                        Text(statusBanner)
                            .foregroundStyle(.green)
                    }
                }

                if let errorBanner {
                    Section {
                        Text(errorBanner)
                            .foregroundStyle(.orange)
                    }
                }

                Section("1. Elige tu Apple TV") {
                    if discovery.discoveredTVs.isEmpty {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(discovery.statusText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(discovery.discoveredTVs) { tv in
                            Button {
                                selectedTarget = tv
                                showWebLogin = true
                            } label: {
                                HStack {
                                    Image(systemName: "appletv.fill")
                                        .foregroundStyle(.pink)
                                    VStack(alignment: .leading) {
                                        Text(tv.displayTitle)
                                            .font(.headline)
                                        Text("Detectado automáticamente por Wi-Fi")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    Button {
                        showQRScanner = true
                    } label: {
                        Label("Escanear código QR del Apple TV", systemImage: "qrcode.viewfinder")
                    }
                }

                Section("Conexión directa por dirección del TV") {
                    HStack {
                        TextField("http://192.168.1.50:8787", text: $manualURLText)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)

                        Button("Conectar") {
                            if let url = normalizeLocalURL(manualURLText) {
                                selectedTarget = .directURL(url)
                                showWebLogin = true
                            } else {
                                errorBanner = "Ingresa la dirección mostrada debajo del QR en tu Apple TV."
                            }
                        }
                        .disabled(manualURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle("HentaiLA Link")
            .onAppear { discovery.start() }
            .onDisappear { discovery.stop() }
            .sheet(isPresented: $showQRScanner) {
                QRScannerView { scanned in
                    showQRScanner = false
                    if let url = normalizeLocalURL(scanned) {
                        selectedTarget = .directURL(url)
                        showWebLogin = true
                    } else {
                        errorBanner = "El QR escaneado no corresponde al enlace local del Apple TV."
                    }
                }
            }
            .sheet(isPresented: $showWebLogin) {
                if let target = selectedTarget {
                    CompanionWebLoginSheet(
                        target: target,
                        onSuccess: { username in
                            pairedUsername = username
                            errorBanner = nil
                            statusBanner = "Sesión enviada correctamente a \(target.displayTitle)."
                            showWebLogin = false
                        },
                        onFailure: { message in
                            errorBanner = message
                        }
                    )
                }
            }
        }
    }

    private func normalizeLocalURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let prefixed = (trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://")) ? trimmed : "http://\(trimmed)"
        return URL(string: prefixed)
    }
}

struct CompanionWebLoginSheet: View {
    let target: PairingTarget
    let onSuccess: (String) -> Void
    let onFailure: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var bridgeCoordinator = CompanionWebCoordinator()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    if bridgeCoordinator.isSyncingToTV {
                        ProgressView()
                    } else {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(.pink)
                    }
                    Text(bridgeCoordinator.statusLabel)
                        .font(.footnote.weight(.medium))
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(uiColor: .secondarySystemBackground))

                HentaiLAWebViewRepresentable(coordinator: bridgeCoordinator)
            }
            .navigationTitle("Iniciar sesión en HentaiLA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cerrar") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reiniciar") {
                        Task { await bridgeCoordinator.resetWebSession() }
                    }
                }
            }
            .onAppear {
                bridgeCoordinator.configure(target: target, onSuccess: onSuccess, onFailure: onFailure)
            }
            .onDisappear {
                bridgeCoordinator.stopPolling()
            }
            .sheet(item: $bridgeCoordinator.popupWebView) { wrapper in
                NavigationStack {
                    PopupWebViewContainer(webView: wrapper.webView)
                        .navigationTitle("Autenticación")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Listo") {
                                    bridgeCoordinator.popupWebView = nil
                                }
                            }
                        }
                }
            }
        }
    }
}

struct PopupWebViewWrapper: Identifiable {
    let id = UUID()
    let webView: WKWebView
}

struct PopupWebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct HentaiLAWebViewRepresentable: UIViewRepresentable {
    @ObservedObject var coordinator: CompanionWebCoordinator

    func makeCoordinator() -> CompanionWebCoordinator { coordinator }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true

        let webView = WKWebView(frame: .zero, configuration: cfg)
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        context.coordinator.attach(webView: webView)

        if let url = URL(string: "https://hentaila.com/hub") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@MainActor
final class CompanionWebCoordinator: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published var statusLabel = "Inicia sesión en hentaila.com (Correo, Google o Discord)…"
    @Published var isSyncingToTV = false
    @Published var popupWebView: PopupWebViewWrapper?

    private weak var webView: WKWebView?
    private var target: PairingTarget?
    private var onSuccess: ((String) -> Void)?
    private var onFailure: ((String) -> Void)?
    private var pollTask: Task<Void, Never>?
    private var alreadyPaired = false

    func configure(target: PairingTarget, onSuccess: @escaping (String) -> Void, onFailure: @escaping (String) -> Void) {
        self.target = target
        self.onSuccess = onSuccess
        self.onFailure = onFailure
        startPolling()
    }

    func attach(webView: WKWebView) {
        self.webView = webView
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func resetWebSession() async {
        alreadyPaired = false
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: types)
        await store.removeData(ofTypes: types, for: records)
        statusLabel = "Sesión web limpia. Inicia sesión nuevamente…"
        if let url = URL(string: "https://hentaila.com/hub") {
            webView?.load(URLRequest(url: url))
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task {
            while !Task.isCancelled && !alreadyPaired {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled && !alreadyPaired else { break }
                await inspectSessionAndPairIfAuthenticated()
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            await inspectSessionAndPairIfAuthenticated()
        }
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.customUserAgent = webView.customUserAgent
        popup.uiDelegate = self
        popupWebView = PopupWebViewWrapper(webView: popup)
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        if popupWebView?.webView === webView {
            popupWebView = nil
            Task {
                try? await Task.sleep(nanoseconds: 700_000_000)
                await inspectSessionAndPairIfAuthenticated()
            }
        }
    }

    private func inspectSessionAndPairIfAuthenticated() async {
        guard !alreadyPaired, !isSyncingToTV, let webView, let target else { return }

        let allCookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        let siteCookies = allCookies.filter { $0.domain.lowercased().contains("hentaila.com") }
        guard !siteCookies.isEmpty else { return }

        let sessionString = siteCookies
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")

        guard let username = await verifyAuthenticatedUser(sessionHeader: sessionString) else {
            return
        }

        alreadyPaired = true
        isSyncingToTV = true
        statusLabel = "Conectado como \(username). Vinculando Apple TV…"

        do {
            try await sendSessionToAppleTV(sessionHeader: sessionString, target: target)
            isSyncingToTV = false
            onSuccess?(username)
        } catch {
            alreadyPaired = false
            isSyncingToTV = false
            statusLabel = "Error al conectar con el Apple TV: \(error.localizedDescription)"
            onFailure?(error.localizedDescription)
        }
    }

    private func verifyAuthenticatedUser(sessionHeader: String) async -> String? {
        guard let url = URL(string: "https://hentaila.com/hub/__data.json") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(sessionHeader, forHTTPHeaderField: "Cookie")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let nodes = root["nodes"] as? [Any] else {
            return nil
        }

        for node in nodes {
            guard let dict = node as? [String: Any],
                  let type = dict["type"] as? String, type == "data",
                  let pool = dict["data"] as? [Any], !pool.isEmpty,
                  let rootMap = pool[0] as? [String: Any],
                  let userRef = rootMap["user"] as? Int,
                  userRef >= 0 && userRef < pool.count,
                  let userDict = pool[userRef] as? [String: Any] else {
                continue
            }
            if let unameRef = userDict["username"] as? Int,
               unameRef >= 0 && unameRef < pool.count,
               let uname = pool[unameRef] as? String,
               !uname.isEmpty {
                return uname
            }
        }
        return nil
    }

    private func sendSessionToAppleTV(sessionHeader: String, target: PairingTarget) async throws {
        let jsonBody = try JSONSerialization.data(withJSONObject: ["session": sessionHeader])

        switch target {
        case .directURL(let baseURL):
            let endpoint = baseURL.appendingPathComponent("api/pair")
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.timeoutInterval = 10
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = jsonBody
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                let errMsg = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? String
                throw NSError(domain: "HentaiLALink", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: errMsg ?? "El Apple TV rechazó la conexión."
                ])
            }

        case .bonjour(_, let endpoint):
            try await sendOverNWConnection(endpoint: endpoint, jsonBody: jsonBody)
        }
    }

    private func sendOverNWConnection(endpoint: NWEndpoint, jsonBody: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let conn = NWConnection(to: endpoint, using: .tcp)
            var finished = false
            let finish: (Result<Void, Error>) -> Void = { result in
                guard !finished else { return }
                finished = true
                conn.cancel()
                continuation.resume(with: result)
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let header = "POST /api/pair HTTP/1.1\r\nHost: hentaila-appletv.local\r\nContent-Type: application/json\r\nContent-Length: \(jsonBody.count)\r\nConnection: close\r\n\r\n"
                    var packet = Data(header.utf8)
                    packet.append(jsonBody)
                    conn.send(content: packet, completion: .contentProcessed { sendErr in
                        if let sendErr {
                            finish(.failure(sendErr))
                            return
                        }
                        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, _, recvErr in
                            if let recvErr {
                                finish(.failure(recvErr))
                                return
                            }
                            let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                            if text.contains("200 OK") {
                                finish(.success(()))
                            } else {
                                finish(.failure(NSError(domain: "HentaiLALink", code: 2, userInfo: [
                                    NSLocalizedDescriptionKey: "No se pudo completar el vínculo con el Apple TV."
                                ])))
                            }
                        }
                    })
                case .failed(let err):
                    finish(.failure(err))
                default:
                    break
                }
            }

            conn.start(queue: .global(qos: .userInitiated))
        }
    }
}

struct QRScannerView: UIViewControllerRepresentable {
    let onCodeScanned: (String) -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let vc = QRScannerViewController()
        vc.onCodeScanned = onCodeScanned
        return vc
    }

    func updateUIViewController(_ uiViewController: QRScannerViewController, context: Context) {}
}

final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCodeScanned: ((String) -> Void)?
    private var captureSession: AVCaptureSession?
    private var didDeliver = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let session = AVCaptureSession()
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.frame = view.bounds
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)

        captureSession = session
        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        captureSession?.stopRunning()
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !didDeliver,
              let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = obj.stringValue else {
            return
        }
        didDeliver = true
        captureSession?.stopRunning()
        onCodeScanned?(value)
    }
}
