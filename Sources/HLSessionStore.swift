import Combine
import Foundation

struct HLUserProfile: Codable, Equatable {
    let username: String
    let email: String
    let avatarURLString: String

    var avatarURL: URL? { URL(string: avatarURLString) }
}

@MainActor
final class HLSessionStore: ObservableObject {
    static let shared = HLSessionStore()

    @Published private(set) var profile: HLUserProfile?
    @Published private(set) var isSyncing = false
    @Published private(set) var lastSyncError: String?
    @Published private(set) var lastSyncedAt: Date?

    private let cookieKey = "hentaila_session_cookie_v1"
    private let profileKey = "hentaila_user_profile_v1"

    var isSignedIn: Bool {
        profile != nil && !(cookieHeader?.isEmpty ?? true)
    }

    var cookieHeader: String? {
        UserDefaults.standard.string(forKey: cookieKey)
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: profileKey),
           let decoded = try? JSONDecoder().decode(HLUserProfile.self, from: data),
           let cookie = UserDefaults.standard.string(forKey: cookieKey),
           !cookie.isEmpty {
            self.profile = decoded
        }
    }

    func setAuthenticatedSession(cookieHeader: String, profile: HLUserProfile) {
        UserDefaults.standard.set(cookieHeader, forKey: cookieKey)
        if let encoded = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(encoded, forKey: profileKey)
        }
        self.profile = profile
        self.lastSyncError = nil
    }

    func signOut() {
        let existingCookie = cookieHeader
        UserDefaults.standard.removeObject(forKey: cookieKey)
        UserDefaults.standard.removeObject(forKey: profileKey)
        self.profile = nil
        self.lastSyncError = nil
        self.lastSyncedAt = nil
        if let existingCookie, !existingCookie.isEmpty {
            Task {
                await HLClient.shared.signOutRemote(cookie: existingCookie)
            }
        }
    }

    func refreshSessionAndSync() async {
        guard let existingCookie = cookieHeader, !existingCookie.isEmpty else { return }
        do {
            let validated = try await HLClient.shared.validateSessionCookie(existingCookie)
            setAuthenticatedSession(cookieHeader: validated.cookieHeader, profile: validated.profile)
            _ = await syncRemoteFavorites()
        } catch HLClientError.unauthorizedSession {
            UserDefaults.standard.removeObject(forKey: cookieKey)
            UserDefaults.standard.removeObject(forKey: profileKey)
            self.profile = nil
            self.lastSyncError = "Tu sesión en hentaila.com expiró. Vuelve a iniciar sesión."
        } catch {
            // Keep cached profile on transient network failures.
        }
    }

    @discardableResult
    func syncRemoteFavorites() async -> Int {
        guard isSignedIn, !isSyncing else { return 0 }
        isSyncing = true
        lastSyncError = nil
        defer { isSyncing = false }
        do {
            let remoteFavorites = try await HLClient.shared.fetchRemoteFavorites()
            HLFavoritesStore.shared.mergeRemote(remoteFavorites)
            lastSyncedAt = Date()
            return remoteFavorites.count
        } catch {
            lastSyncError = error.localizedDescription
            return 0
        }
    }
}
