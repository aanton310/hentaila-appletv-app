import SwiftUI

struct HLAccountView: View {
    @ObservedObject private var session = HLSessionStore.shared
    @StateObject private var lanBridge = HLLanAuthBridge()

    @State private var isPairing = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            HLAmbientBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    HStack(spacing: 16) {
                        Text("Cuenta de HentaiLA")
                            .font(.title2.weight(.bold))
                        Spacer()
                    }
                    .padding(.horizontal, 60)

                    if let profile = session.profile {
                        signedInCard(profile)
                            .padding(.horizontal, 60)
                    } else {
                        signInCards
                            .padding(.horizontal, 60)
                    }
                }
                .padding(.top, 56)
                .padding(.bottom, 80)
            }
            .scrollClipDisabled()
        }
        .onAppear {
            startBridgeIfNeeded()
        }
        .onChange(of: session.isSignedIn) { _, signedIn in
            if signedIn {
                lanBridge.stop()
            } else {
                startBridgeIfNeeded()
            }
        }
        .onDisappear {
            lanBridge.stop()
        }
    }

    private func startBridgeIfNeeded() {
        guard !session.isSignedIn else { return }
        lanBridge.start { receivedSession in
            await completePairing(with: receivedSession)
        }
    }

    private func signedInCard(_ profile: HLUserProfile) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 20) {
                AsyncImage(url: profile.avatarURL) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        ZStack {
                            Color.accentColor.opacity(0.25)
                            Image(systemName: "person.crop.circle.fill")
                                .font(.system(size: 46))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .frame(width: 96, height: 96)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 6) {
                    Text(profile.username)
                        .font(.title2.weight(.bold))
                    if !profile.email.isEmpty {
                        Text(profile.email)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Label("Sesión activa en hentaila.com", systemImage: "checkmark.seal.fill")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.green)
                }

                Spacer()
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.callout)
                    .foregroundStyle(.green)
            }

            if let activeError = errorMessage ?? session.lastSyncError {
                Text(activeError)
                    .font(.callout)
                    .foregroundStyle(.orange)
            }

            HStack(spacing: 18) {
                Button {
                    Task {
                        errorMessage = nil
                        let syncedCount = await session.syncRemoteFavorites()
                        if let syncErr = session.lastSyncError {
                            errorMessage = syncErr
                        } else {
                            statusMessage = "Favoritos sincronizados (\(syncedCount) remotos · \(HLFavoritesStore.shared.items.count) en total)."
                        }
                    }
                } label: {
                    if session.isSyncing {
                        ProgressView()
                    } else {
                        Label("Sincronizar favoritos", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(session.isSyncing)

                Button {
                    Task {
                        errorMessage = nil
                        await session.refreshSessionAndSync()
                        if session.isSignedIn {
                            statusMessage = "Sesión verificada correctamente en hentaila.com."
                        }
                    }
                } label: {
                    Label("Verificar sesión", systemImage: "checkmark.shield")
                }
                .buttonStyle(.bordered)
                .disabled(session.isSyncing)

                Button(role: .destructive) {
                    session.signOut()
                    statusMessage = nil
                    errorMessage = nil
                } label: {
                    Label("Cerrar sesión", systemImage: "rectangle.portrait.and.arrow.right")
                }
                .buttonStyle(.bordered)
            }
            .focusSection()
        }
        .padding(32)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var signInCards: some View {
        VStack(alignment: .leading, spacing: 28) {
            if let activeError = errorMessage ?? session.lastSyncError {
                Text(activeError)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.orange)
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.green)
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            HStack(alignment: .top, spacing: 36) {
                VStack(spacing: 16) {
                    if let qrPayload = lanBridge.qrPayloadString,
                       let qr = HLLanAuthBridge.qrImage(for: qrPayload) {
                        Image(uiImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 240, height: 240)
                            .padding(16)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(.white.opacity(0.08))
                            .frame(width: 272, height: 272)
                            .overlay {
                                ProgressView()
                            }
                    }

                    if let urlStr = lanBridge.bridgeURLString {
                        Text(urlStr)
                            .font(.callout.weight(.bold))
                            .foregroundStyle(Color.accentColor)
                    }
                }

                VStack(alignment: .leading, spacing: 20) {
                    Label("Inicia sesión sin escribir contraseñas en el TV", systemImage: "iphone.and.arrow.forward")
                        .font(.title3.weight(.bold))

                    Text("hentaila.com protege el acceso con verificación Cloudflare Turnstile (y Google/Discord), por lo que el inicio de sesión se completa automáticamente desde tu iPhone o computadora sin copiar ningún código ni texto raro.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 12) {
                        Label("Opción 1 · iPhone / iPad (HentaiLA Link)", systemImage: "1.circle.fill")
                            .font(.headline)
                        Text("Abre la app HentaiLA Link en la misma red Wi-Fi, selecciona «HentaiLA Apple TV» (o escanea el QR) e inicia sesión normalmente en hentaila.com. Tu TV se conectará solo.")
                            .font(.callout)
                            .foregroundStyle(.secondary)

                        Label("Opción 2 · PC Windows / Mac", systemImage: "2.circle.fill")
                            .font(.headline)
                            .padding(.top, 6)
                        Text("Ejecuta Conectar-HentaiLA en tu computadora, inicia sesión con correo, Google o Discord en la ventana que se abre y el vínculo con tu Apple TV será automático.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 16) {
                        if isPairing {
                            ProgressView()
                            Text("Verificando sesión recibida…")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        } else if lanBridge.isRunning {
                            ProgressView()
                                .scaleEffect(0.85)
                            Text("Esperando conexión desde tu iPhone o PC…")
                                .font(.callout)
                                .foregroundStyle(.green)
                        }

                        Spacer()

                        Button {
                            startBridgeIfNeeded()
                        } label: {
                            Label("Reiniciar enlace Wi-Fi", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.top, 8)
                    .focusSection()

                    if let bridgeStatus = lanBridge.lastStatus {
                        Text(bridgeStatus)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .padding(32)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func completePairing(with rawSession: String) async -> Result<HLUserProfile, Error> {
        isPairing = true
        errorMessage = nil
        statusMessage = nil
        defer { isPairing = false }
        do {
            let result = try await HLClient.shared.validateSessionCookie(rawSession)
            session.setAuthenticatedSession(cookieHeader: result.cookieHeader, profile: result.profile)
            await session.syncRemoteFavorites()
            lanBridge.stop()
            statusMessage = "Sesión conectada automáticamente como \(result.profile.username)."
            return .success(result.profile)
        } catch {
            errorMessage = error.localizedDescription
            return .failure(error)
        }
    }
}
