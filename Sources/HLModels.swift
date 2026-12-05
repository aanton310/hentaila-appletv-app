import Foundation

enum HLEndpoints {
    static let baseURL = URL(string: "https://hentaila.com")!
    static let cdnBase = "https://cdn.hentaila.com"

    static func coverURL(mediaId: Int) -> URL? {
        URL(string: "\(cdnBase)/covers/\(mediaId).jpg")
    }

    static func backdropURL(mediaId: Int) -> URL? {
        URL(string: "\(cdnBase)/backdrops/\(mediaId).jpg")
    }

    static func screenshotURL(mediaId: Int, episodeNumber: Int) -> URL? {
        URL(string: "\(cdnBase)/screenshots/\(mediaId)/\(episodeNumber).jpg")
    }

    static func mediaURL(slug: String) -> URL? {
        URL(string: "https://hentaila.com/media/\(slug)")
    }

    static func episodeURL(slug: String, number: Int) -> URL? {
        URL(string: "https://hentaila.com/media/\(slug)/\(number)")
    }
}

struct HLGenre: Identifiable, Hashable, Codable {
    let id: Int
    let name: String
    let slug: String
}

struct HLMediaCard: Identifiable, Hashable, Codable {
    let id: Int
    let slug: String
    let title: String
    let synopsis: String
    let category: String
    let statusCode: Int
    let startDate: String
    let posterURL: URL?
    let backdropURL: URL?

    var statusLabel: String {
        switch statusCode {
        case 1: return "En emisión"
        case 2: return "Finalizado"
        default: return category.isEmpty ? "OVA" : category
        }
    }
}

struct HLEpisodeCard: Identifiable, Hashable {
    let id: Int
    let mediaId: Int
    let slug: String
    let seriesTitle: String
    let episodeNumber: Int
    let thumbnailURL: URL?
    let posterURL: URL?
}

struct HLHomeFeed {
    let featured: [HLMediaCard]
    let latestEpisodes: [HLEpisodeCard]
    let latestMedia: [HLMediaCard]
}

struct HLCatalogPage {
    let items: [HLMediaCard]
    let genres: [HLGenre]
    let currentPage: Int
    let totalPages: Int
    let totalRecords: Int

    var hasNextPage: Bool {
        currentPage < totalPages
    }
}

struct HLEpisodeEntry: Identifiable, Hashable {
    let id: Int
    let number: Int
    let thumbnailURL: URL?
}

struct HLMediaDetail: Identifiable {
    let id: Int
    let slug: String
    let title: String
    let japaneseTitle: String
    let synopsis: String
    let category: String
    let statusCode: Int
    let startDate: String
    let genres: [HLGenre]
    let posterURL: URL?
    let backdropURL: URL?
    let episodes: [HLEpisodeEntry]

    var statusLabel: String {
        switch statusCode {
        case 1: return "En emisión"
        case 2: return "Finalizado"
        default: return "Disponible"
        }
    }

    var summaryCard: HLMediaCard {
        HLMediaCard(
            id: id,
            slug: slug,
            title: title,
            synopsis: synopsis,
            category: category,
            statusCode: statusCode,
            startDate: startDate,
            posterURL: posterURL,
            backdropURL: backdropURL
        )
    }
}

struct HLEmbedSource: Identifiable, Hashable {
    let id = UUID()
    let variant: String
    let server: String
    let embedURL: URL

    var priorityRank: Int {
        switch server.lowercased() {
        case "streamwish": return 0
        case "vidhide": return 1
        case "yourupload": return 2
        case "voe": return 3
        case "mp4upload": return 4
        case "vip": return 5
        default: return 10
        }
    }

    var isNativelySupported: Bool {
        let lower = server.lowercased()
        return ["streamwish", "vidhide", "yourupload", "voe", "mp4upload", "vip"].contains(lower)
    }
}

struct HLEpisodeContext {
    let mediaId: Int
    let slug: String
    let seriesTitle: String
    let episodeNumber: Int
    let posterURL: URL?
    let thumbnailURL: URL?
    let embeds: [HLEmbedSource]
}

struct HLPlayableStream: Identifiable {
    let id = UUID()
    let streamURL: URL
    let headers: [String: String]
    let serverName: String
    let title: String
    let subtitle: String
}

struct HLNavTarget: Hashable {
    let slug: String
    let seedCard: HLMediaCard?

    func hash(into hasher: inout Hasher) {
        hasher.combine(slug)
    }

    static func == (lhs: HLNavTarget, rhs: HLNavTarget) -> Bool {
        lhs.slug == rhs.slug
    }
}

struct HLFavoriteEntry: Identifiable, Codable, Hashable {
    let id: Int
    let slug: String
    let title: String
    let category: String
    let posterURLString: String
    let addedAt: Date

    var posterURL: URL? { URL(string: posterURLString) }
}

struct HLHistoryEntry: Identifiable, Codable, Hashable {
    var id: String { "\(slug)#\(episodeNumber)" }
    let mediaId: Int
    let slug: String
    let seriesTitle: String
    let episodeNumber: Int
    let posterURLString: String
    let thumbnailURLString: String
    let watchedAt: Date

    var posterURL: URL? { URL(string: posterURLString) }
    var thumbnailURL: URL? { URL(string: thumbnailURLString) }
}
