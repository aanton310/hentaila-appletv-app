import Combine
import Foundation

@MainActor
final class HLFavoritesStore: ObservableObject {
    static let shared = HLFavoritesStore()

    @Published private(set) var items: [HLFavoriteEntry] = []
    private let storageKey = "hentaila_tv_favorites_v1"

    private init() {
        load()
    }

    func contains(id: Int) -> Bool {
        items.contains { $0.id == id }
    }

    func toggle(_ card: HLMediaCard) {
        let nowFavorite: Bool
        if items.contains(where: { $0.id == card.id }) {
            items.removeAll { $0.id == card.id }
            nowFavorite = false
        } else {
            items.removeAll { $0.id == card.id }
            let entry = HLFavoriteEntry(
                id: card.id,
                slug: card.slug,
                title: card.title,
                category: card.category,
                posterURLString: card.posterURL?.absoluteString ?? "",
                addedAt: Date()
            )
            items.insert(entry, at: 0)
            nowFavorite = true
        }
        save()

        if HLSessionStore.shared.isSignedIn {
            Task {
                try? await HLClient.shared.setRemoteFavorite(mediaId: card.id, isFavorite: nowFavorite)
            }
        }
    }

    func mergeRemote(_ remote: [HLMediaCard]) {
        guard !remote.isEmpty else { return }
        var seenIDs = Set<Int>()
        var merged: [HLFavoriteEntry] = []
        merged.reserveCapacity(items.count + remote.count)

        for entry in items where seenIDs.insert(entry.id).inserted {
            merged.append(entry)
        }
        for card in remote where seenIDs.insert(card.id).inserted {
            merged.append(
                HLFavoriteEntry(
                    id: card.id,
                    slug: card.slug,
                    title: card.title,
                    category: card.category,
                    posterURLString: card.posterURL?.absoluteString ?? "",
                    addedAt: Date()
                )
            )
        }
        items = merged
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([HLFavoriteEntry].self, from: data) else {
            items = []
            return
        }
        var seen = Set<Int>()
        let deduplicated = decoded.filter { seen.insert($0.id).inserted }
        items = deduplicated
        if deduplicated.count != decoded.count {
            save()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}

@MainActor
final class HLHistoryStore: ObservableObject {
    static let shared = HLHistoryStore()

    @Published private(set) var entries: [HLHistoryEntry] = []
    private let storageKey = "hentaila_tv_history_v1"
    private let maxEntries = 80

    private init() {
        load()
    }

    func isWatched(slug: String, episodeNumber: Int) -> Bool {
        entries.contains { $0.slug == slug && $0.episodeNumber == episodeNumber }
    }

    func record(mediaId: Int, slug: String, seriesTitle: String, episodeNumber: Int, posterURL: URL?, thumbnailURL: URL?) {
        entries.removeAll { $0.slug == slug && $0.episodeNumber == episodeNumber }
        let entry = HLHistoryEntry(
            mediaId: mediaId,
            slug: slug,
            seriesTitle: seriesTitle,
            episodeNumber: episodeNumber,
            posterURLString: posterURL?.absoluteString ?? "",
            thumbnailURLString: thumbnailURL?.absoluteString ?? "",
            watchedAt: Date()
        )
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries = Array(entries.prefix(maxEntries))
        }
        save()
    }

    func remove(_ entry: HLHistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    func clearAll() {
        entries.removeAll()
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([HLHistoryEntry].self, from: data) else {
            entries = []
            return
        }
        var seen = Set<String>()
        let deduplicated = decoded
            .sorted { $0.watchedAt > $1.watchedAt }
            .filter { seen.insert($0.id).inserted }
        entries = Array(deduplicated.prefix(maxEntries))
        if entries.count != decoded.count {
            save()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}
