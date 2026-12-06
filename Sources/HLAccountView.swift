import SwiftUI

struct HLAccountView: View {
    @ObservedObject private var session = HLSessionStore.shared
    @StateObject private var lanBridge = HLLanAuthBridge()

    @State private var email = ""
    @State private var password = ""
    @State private var cookieInput = ""
    @State private var isSubmitting = false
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
        .onDisappear {
            lanBridge.stop()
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

            HStack(spacing: 18) {
                Button {
                    Task {
                        await session.syncRemoteFavorites()
                        statusMessage = "Favoritos sincronizados (\(HLFavoritesStore.shared.items.count) en total)."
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
            if let errorMessage {
                Text(errorMessage)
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

            VStack(alignment: .leading, spacing: 18) {
                Label("Método recomendado: Vincular desde tu iPhone / PC", systemImage: "qrcode")
                    .font(.headline)

                Text("hentaila.com bloquea el login directo en Apple TV con un CAPTCHA web. Escanea este QR con tu teléfono (en la misma red Wi-Fi) para enviar tu cookie de sesión de hentaila.com sin escribir con el control remoto.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                HStack(alignment: .top, spacing: 28) {
                    if let urlStr = lanBridge.bridgeURLString,
                       let qr = HLLanAuthBridge.qrImage(for: urlStr) {
                        Image(uiImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 190, height: 190)
                            .padding(12)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        if let urlStr = lanBridge.bridgeURLString {
                            Text("Abre en tu navegador:")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(urlStr)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                        } else {
                            Button {
                                lanBridge.start { receivedCookie in
                                    cookieInput = receivedCookie
                                    Task { await signInCookie() }
                                }
                            } label: {
                                Label("Generar QR / Enlace local", systemImage: "qrcode.viewfinder")
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        if let bridgeStatus = lanBridge.lastStatus {
                            Text(bridgeStatus)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }

                        TextField("O pega tu cookie aquí (ej. auth_session=…)", text: $cookieInput)
                            .autocorrectionDisabled(true)

                        Button {
                            Task { await signInCookie() }
                        } label: {
                            if isSubmitting {
                                ProgressView()
                            } else {
                                Label("Vincular cookie de sesión", systemImage: "link.circle.fill")
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isSubmitting || cookieInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .padding(28)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .focusSection()

            VStack(alignment: .leading, spacing: 16) {
                Text("Conectar con correo y contraseña")
                    .font(.headline)

                Text("Nota: Si hentaila.com solicita verificación CAPTCHA en tu red, usa el método de QR / Cookie de arriba. Tus Favoritos e Historial locales funcionan sin iniciar sesión.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField("Correo electrónico", text: $email)
                    .textContentType(.emailAddress)
                    .autocorrectionDisabled(true)

                SecureField("Contraseña", text: $password)
                    .textContentType(.password)

                Button {
                    Task { await signInCredentials() }
                } label: {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Label("Iniciar sesión", systemImage: "person.badge.key.fill")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSubmitting || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
            }
            .padding(28)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .focusSection()
        }
    }

    private func signInCredentials() async {
        isSubmitting = true
        errorMessage = nil
        statusMessage = nil
        do {
            let result = try await HLClient.shared.signInWithCredentials(email: email, password: password)
            session.setAuthenticatedSession(cookieHeader: result.cookieHeader, profile: result.profile)
            await session.syncRemoteFavorites()
            password = ""
            lanBridge.stop()
            statusMessage = "Sesión iniciada como \(result.profile.username)."
        } catch {
            errorMessage = error.localizedDescription
        }
        isSubmitting = false
    }

    private func signInCookie() async {
        isSubmitting = true
        errorMessage = nil
        statusMessage = nil
        do {
            let result = try await HLClient.shared.validateSessionCookie(cookieInput)
            session.setAuthenticatedSession(cookieHeader: result.cookieHeader, profile: result.profile)
            await session.syncRemoteFavorites()
            cookieInput = ""
            lanBridge.stop()
            statusMessage = "Sesión vinculada como \(result.profile.username)."
        } catch {
            errorMessage = error.localizedDescription
        }
        isSubmitting = false
    }
}
