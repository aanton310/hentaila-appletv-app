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
           let decoded = try? JSONDecoder().decode(HLUserProfile.self, from: data) {
            self.profile = decoded
        }
    }

    func setAuthenticatedSession(cookieHeader: String, profile: HLUserProfile) {
        UserDefaults.standard.set(cookieHeader, forKey: cookieKey)
        if let encoded = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(encoded, forKey: profileKey)
        }
        self.profile = profile
    }

    func signOut() {
        UserDefaults.standard.removeObject(forKey: cookieKey)
        UserDefaults.standard.removeObject(forKey: profileKey)
        self.profile = nil
    }

    func syncRemoteFavorites() async {
        guard isSignedIn, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        if let remoteFavorites = try? await HLClient.shared.fetchRemoteFavorites() {
            HLFavoritesStore.shared.mergeRemote(remoteFavorites)
        }
    }
}
