import Foundation

enum HLClientError: LocalizedError {
    case invalidURL
    case networkFailure(String)
    case blockedAdDestination
    case noPlayableStream
    case captchaRequired
    case unauthorizedSession

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL inválida."
        case .networkFailure(let detail):
            return detail
        case .blockedAdDestination:
            return "Se bloqueó una redirección publicitaria."
        case .noPlayableStream:
            return "Ningún servidor devolvió un flujo MP4/HLS compatible con Apple TV."
        case .captchaRequired:
            return "hentaila.com protege el acceso directo con Cloudflare Turnstile. Escanea el QR con tu teléfono/PC (o pega tu cookie de sesión) para vincular tu cuenta al instante."
        case .unauthorizedSession:
            return "No se encontró una sesión activa en la cookie proporcionada. Verifica que hayas iniciado sesión en hentaila.com y copia la cookie completa."
        }
    }
}

actor HLClient {
    static let shared = HLClient()

    private let browserUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private let session: URLSession
    private var cachedHomeCards: [HLMediaCard] = []
    private var cachedCatalogCards: [HLMediaCard] = []

    private let adDomainBlocklist: [String] = [
        "adtng.com", "tsyndicate.com", "doubleclick.net", "googlesyndication.com",
        "exoclick.com", "popads.net", "juicyads.com", "trafficjunky.com",
        "adnxs.com", "propellerads.com", "onclickalgo.com", "acscdn.com",
        "bet365", "1xbet", "chaturbate", "stripchat", "bongacams"
    ]

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 18
        cfg.timeoutIntervalForResource = 35
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpShouldSetCookies = false
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            "Accept-Language": "es-ES,es;q=0.9,en;q=0.8"
        ]
        self.session = URLSession(configuration: cfg)
    }

    // MARK: - Home, Catalog, Detail & Episode Loading (Pure SvelteKit JSON)

    func fetchHome() async throws -> HLHomeFeed {
        guard let url = URL(string: "https://hentaila.com/hub/__data.json") else {
            throw HLClientError.invalidURL
        }
        let data = try await getData(url: url, referer: "https://hentaila.com/hub")
        let root = try HLDevalueParser.decodeLastDataNode(from: data)

        let featuredRaw = root["featured"] as? [[String: Any]] ?? []
        let latestMediaRaw = root["latestMedia"] as? [[String: Any]] ?? []
        let latestEpRaw = root["latestEpisodes"] as? [[String: Any]] ?? []

        let featured = featuredRaw.compactMap(parseCard)
        let latestMedia = latestMediaRaw.compactMap(parseCard)
        let latestEpisodes = latestEpRaw.compactMap(parseLatestEpisode)

        cacheCards(featured + latestMedia + latestEpisodes.map {
            HLMediaCard(
                id: $0.mediaId,
                slug: $0.slug,
                title: $0.seriesTitle,
                synopsis: "",
                category: "OVA",
                statusCode: 0,
                startDate: "",
                posterURL: $0.posterURL,
                backdropURL: HLEndpoints.backdropURL(mediaId: $0.mediaId)
            )
        })

        return HLHomeFeed(
            featured: featured,
            latestEpisodes: latestEpisodes,
            latestMedia: latestMedia
        )
    }

    func fetchCatalog(
        page: Int,
        search: String? = nil,
        genreSlug: String? = nil,
        status: String? = nil,
        order: String? = nil,
        uncensoredOnly: Bool = false
    ) async throws -> HLCatalogPage {
        var components = URLComponents(string: "https://hentaila.com/catalogo/__data.json")
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "page", value: String(max(1, page)))
        ]
        if let search = search?.trimmingCharacters(in: .whitespacesAndNewlines), !search.isEmpty {
            queryItems.append(URLQueryItem(name: "search", value: search))
        }
        if let genreSlug = genreSlug?.trimmingCharacters(in: .whitespacesAndNewlines), !genreSlug.isEmpty {
            queryItems.append(URLQueryItem(name: "genre", value: genreSlug))
        }
        if let status = status?.trimmingCharacters(in: .whitespacesAndNewlines), !status.isEmpty {
            queryItems.append(URLQueryItem(name: "status", value: status))
        }
        if let order, !order.isEmpty, order != "default" {
            queryItems.append(URLQueryItem(name: "order", value: order))
        }
        if uncensoredOnly {
            queryItems.append(URLQueryItem(name: "uncensored", value: "true"))
        }
        components?.queryItems = queryItems

        guard let url = components?.url else {
            throw HLClientError.invalidURL
        }

        let data = try await getData(url: url, referer: "https://hentaila.com/catalogo")
        let root = try HLDevalueParser.decodeLastDataNode(from: data)

        let resultsRaw = (root["results"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        var items = resultsRaw.compactMap(parseCard)
        if !items.isEmpty {
            cacheCatalog(items)
        } else if page == 1,
                  let htmlItems = try? await fetchCatalogFromHTML(
                    search: search,
                    genreSlug: genreSlug,
                    status: status,
                    order: order,
                    uncensoredOnly: uncensoredOnly
                  ),
                  !htmlItems.isEmpty {
            items = htmlItems
            cacheCatalog(items)
        }

        var genres: [HLGenre] = []
        if let genresMap = root["genresIdsMap"] as? [String: Any] {
            for (_, val) in genresMap {
                if let gDict = val as? [String: Any],
                   let g = parseGenre(gDict) {
                    genres.append(g)
                }
            }
            genres.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }

        let pagination = root["pagination"] as? [String: Any]
        let currentPage = intValue(pagination?["currentPage"]) ?? page
        let totalPages = intValue(pagination?["totalPages"]) ?? 1
        let totalRecords = intValue(pagination?["totalRecords"]) ?? items.count

        return HLCatalogPage(
            items: items,
            genres: genres,
            currentPage: currentPage,
            totalPages: totalPages,
            totalRecords: totalRecords
        )
    }

    func searchCatalog(
        query: String,
        page: Int = 1,
        genreSlug: String? = nil,
        status: String? = nil,
        order: String? = nil,
        uncensoredOnly: Bool = false
    ) async throws -> HLCatalogPage {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = try await fetchCatalog(
            page: page,
            search: trimmed,
            genreSlug: genreSlug,
            status: status,
            order: order,
            uncensoredOnly: uncensoredOnly
        )
        if !primary.items.isEmpty || page > 1 {
            return primary
        }

        // Normalize punctuation/diacritics and retry if the server returned no match for exact input.
        let normalized = normalizeSearchText(trimmed)
        if !normalized.isEmpty, normalized.caseInsensitiveCompare(trimmed) != .orderedSame {
            let retried = try await fetchCatalog(
                page: 1,
                search: normalized,
                genreSlug: genreSlug,
                status: status,
                order: order,
                uncensoredOnly: uncensoredOnly
            )
            if !retried.items.isEmpty {
                return retried
            }
        }

        // If multi-word query still misses, try the longest significant token and filter locally.
        let tokens = normalized.split(separator: " ").map(String.init).filter { $0.count >= 3 }
        if let longestToken = tokens.max(by: { $0.count < $1.count }),
           longestToken.caseInsensitiveCompare(normalized) != .orderedSame {
            let tokenPage = try await fetchCatalog(
                page: 1,
                search: longestToken,
                genreSlug: genreSlug,
                status: status,
                order: order,
                uncensoredOnly: uncensoredOnly
            )
            let filtered = tokenPage.items.filter { matchesQuery($0.title, query: trimmed) || matchesQuery($0.slug, query: trimmed) }
            if !filtered.isEmpty {
                return HLCatalogPage(
                    items: filtered,
                    genres: tokenPage.genres.isEmpty ? primary.genres : tokenPage.genres,
                    currentPage: 1,
                    totalPages: 1,
                    totalRecords: filtered.count
                )
            }
        }

        // Final fallback: match against cached Home/Catalog items (fetching Home if cache is empty).
        if genreSlug == nil, status == nil, !uncensoredOnly {
            if cachedHomeCards.isEmpty {
                _ = try? await fetchHome()
            }
            var seen = Set<Int>()
            var candidates: [HLMediaCard] = []
            for card in cachedHomeCards + cachedCatalogCards where seen.insert(card.id).inserted {
                candidates.append(card)
            }
            let matched = candidates.filter { matchesQuery($0.title, query: trimmed) || matchesQuery($0.slug, query: trimmed) }
            if !matched.isEmpty {
                return HLCatalogPage(
                    items: matched,
                    genres: primary.genres,
                    currentPage: 1,
                    totalPages: 1,
                    totalRecords: matched.count
                )
            }
        }

        return primary
    }

    private func cacheCards(_ cards: [HLMediaCard]) {
        var seen = Set(cachedHomeCards.map(\.id))
        for c in cards where seen.insert(c.id).inserted {
            cachedHomeCards.append(c)
        }
    }

    private func cacheCatalog(_ cards: [HLMediaCard]) {
        var seen = Set(cachedCatalogCards.map(\.id))
        for c in cards where seen.insert(c.id).inserted {
            cachedCatalogCards.append(c)
        }
    }

    private func fetchCatalogFromHTML(
        search: String?,
        genreSlug: String?,
        status: String?,
        order: String?,
        uncensoredOnly: Bool
    ) async throws -> [HLMediaCard] {
        var components = URLComponents(string: "https://hentaila.com/catalogo")
        var queryItems: [URLQueryItem] = []
        if let search = search?.trimmingCharacters(in: .whitespacesAndNewlines), !search.isEmpty {
            queryItems.append(URLQueryItem(name: "search", value: search))
        }
        if let genreSlug = genreSlug?.trimmingCharacters(in: .whitespacesAndNewlines), !genreSlug.isEmpty {
            queryItems.append(URLQueryItem(name: "genre", value: genreSlug))
        }
        if let status = status?.trimmingCharacters(in: .whitespacesAndNewlines), !status.isEmpty {
            queryItems.append(URLQueryItem(name: "status", value: status))
        }
        if let order, !order.isEmpty, order != "default" {
            queryItems.append(URLQueryItem(name: "order", value: order))
        }
        if uncensoredOnly {
            queryItems.append(URLQueryItem(name: "uncensored", value: "true"))
        }
        if !queryItems.isEmpty {
            components?.queryItems = queryItems
        }
        guard let url = components?.url else { return [] }
        let (html, _) = try await getStringWithFinalURL(url: url, referer: "https://hentaila.com/catalogo")
        let pattern = #"href="/media/([^"/]+)"[^>]*>.*?<img[^>]+src="https://cdn\.hentaila\.com/covers/(\d+)\.jpg"[^>]*alt="([^"]*)""#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        let ns = html as NSString
        var seen = Set<Int>()
        var cards: [HLMediaCard] = []
        for m in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges >= 4 {
            let slug = ns.substring(with: m.range(at: 1))
            guard let id = Int(ns.substring(with: m.range(at: 2))), seen.insert(id).inserted else { continue }
            let title = ns.substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespacesAndNewlines)
            cards.append(
                HLMediaCard(
                    id: id,
                    slug: slug,
                    title: title.isEmpty ? slug : title,
                    synopsis: "",
                    category: "OVA",
                    statusCode: 0,
                    startDate: "",
                    posterURL: HLEndpoints.coverURL(mediaId: id),
                    backdropURL: HLEndpoints.backdropURL(mediaId: id)
                )
            )
        }
        return cards
    }

    private func normalizeSearchText(_ input: String) -> String {
        let folded = input
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
            .folding(options: [.diacriticInsensitive], locale: .current)
        let stripped = folded.replacingOccurrences(
            of: #"[^\p{L}\p{N}\s]"#,
            with: " ",
            options: .regularExpression
        )
        return stripped
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func matchesQuery(_ text: String, query: String) -> Bool {
        let normText = normalizeSearchText(text).lowercased()
        let normQuery = normalizeSearchText(query).lowercased()
        guard !normQuery.isEmpty else { return false }
        if normText.contains(normQuery) { return true }
        let words = normQuery.split(separator: " ").map(String.init)
        return !words.isEmpty && words.allSatisfy { normText.contains($0) }
    }

    func fetchMediaDetail(slug: String) async throws -> HLMediaDetail {
        let cleanSlug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n\t"))
        let safeSlug = cleanSlug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanSlug

        var parsedDetail: HLMediaDetail?
        if let url = URL(string: "https://hentaila.com/media/\(safeSlug)/__data.json") {
            if let data = try? await getData(url: url, referer: "https://hentaila.com/media/\(safeSlug)"),
               let root = try? HLDevalueParser.decodeLastDataNode(from: data),
               let mediaDict = root["media"] as? [String: Any],
               let id = intValue(mediaDict["id"]),
               let title = stringValue(mediaDict["title"]) {
                let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedSlug = stringValue(mediaDict["slug"]) ?? cleanSlug
                let synopsis = stringValue(mediaDict["synopsis"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let categoryDict = mediaDict["category"] as? [String: Any]
                let category = stringValue(categoryDict?["name"]) ?? "OVA"
                let statusCode = intValue(mediaDict["status"]) ?? 0
                let startDate = stringValue(mediaDict["startDate"]) ?? ""

                var jpTitle = ""
                if let aka = mediaDict["aka"] as? [String: Any] {
                    jpTitle = stringValue(aka["ja-jp"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                }

                let genresRaw = (mediaDict["genres"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
                let genres = genresRaw.compactMap(parseGenre)

                let episodesRaw = (mediaDict["episodes"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
                var episodes: [HLEpisodeEntry] = episodesRaw.compactMap { ep in
                    guard let epNum = intValue(ep["number"]) else { return nil }
                    let epId = intValue(ep["id"]) ?? (id * 1000 + epNum)
                    return HLEpisodeEntry(
                        id: epId,
                        number: epNum,
                        thumbnailURL: HLEndpoints.screenshotURL(mediaId: id, episodeNumber: epNum)
                    )
                }
                .sorted { $0.number < $1.number }

                if episodes.isEmpty {
                    episodes = (try? await fetchEpisodesFromHTML(slug: resolvedSlug, mediaId: id)) ?? []
                }

                parsedDetail = HLMediaDetail(
                    id: id,
                    slug: resolvedSlug,
                    title: cleanTitle,
                    japaneseTitle: jpTitle,
                    synopsis: synopsis,
                    category: category,
                    statusCode: statusCode,
                    startDate: startDate,
                    genres: genres,
                    posterURL: HLEndpoints.coverURL(mediaId: id),
                    backdropURL: HLEndpoints.backdropURL(mediaId: id),
                    episodes: episodes
                )
            }
        }

        if let parsedDetail {
            return parsedDetail
        }

        // Full HTML fallback if __data.json endpoint returns unexpected formatting
        return try await fetchMediaDetailFromHTML(slug: cleanSlug)
    }

    private func fetchEpisodesFromHTML(slug: String, mediaId: Int) async throws -> [HLEpisodeEntry] {
        let safeSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        guard let url = URL(string: "https://hentaila.com/media/\(safeSlug)") else {
            throw HLClientError.invalidURL
        }
        let (html, _) = try await getStringWithFinalURL(url: url, referer: "https://hentaila.com/hub")
        let escapedSlug = NSRegularExpression.escapedPattern(for: slug)
        let matches = matchAll(in: html, pattern: #"href="/media/\#(escapedSlug)/(\d+)"#)
        var seen = Set<Int>()
        var episodes: [HLEpisodeEntry] = []
        for rawNum in matches {
            if let num = Int(rawNum), seen.insert(num).inserted {
                episodes.append(
                    HLEpisodeEntry(
                        id: mediaId * 1000 + num,
                        number: num,
                        thumbnailURL: mediaId > 0 ? HLEndpoints.screenshotURL(mediaId: mediaId, episodeNumber: num) : nil
                    )
                )
            }
        }
        return episodes.sorted { $0.number < $1.number }
    }

    private func fetchMediaDetailFromHTML(slug: String) async throws -> HLMediaDetail {
        let safeSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        guard let url = URL(string: "https://hentaila.com/media/\(safeSlug)") else {
            throw HLClientError.invalidURL
        }
        let (html, _) = try await getStringWithFinalURL(url: url, referer: "https://hentaila.com/hub")
        let mediaId = Int(firstCapture(in: html, pattern: #"cdn\.hentaila\.com/(?:covers|backdrops)/(\d+)\.jpg"#) ?? "") ?? 0
        let rawTitle = firstCapture(in: html, pattern: #"<h1[^>]*>(.*?)</h1>"#) ?? slug
        let title = stripHTMLTags(rawTitle).trimmingCharacters(in: .whitespacesAndNewlines)

        let escapedSlug = NSRegularExpression.escapedPattern(for: slug)
        let matches = matchAll(in: html, pattern: #"href="/media/\#(escapedSlug)/(\d+)"#)
        var seen = Set<Int>()
        var episodes: [HLEpisodeEntry] = []
        for rawNum in matches {
            if let num = Int(rawNum), seen.insert(num).inserted {
                episodes.append(
                    HLEpisodeEntry(
                        id: max(1, mediaId) * 1000 + num,
                        number: num,
                        thumbnailURL: mediaId > 0 ? HLEndpoints.screenshotURL(mediaId: mediaId, episodeNumber: num) : nil
                    )
                )
            }
        }
        episodes.sort { $0.number < $1.number }

        guard mediaId > 0 || !episodes.isEmpty else {
            throw HLClientError.networkFailure("No se pudo cargar la ficha ni los episodios desde HentaiLA.")
        }

        return HLMediaDetail(
            id: mediaId,
            slug: slug,
            title: title.isEmpty ? slug : title,
            japaneseTitle: "",
            synopsis: "",
            category: "OVA",
            statusCode: 0,
            startDate: "",
            genres: [],
            posterURL: mediaId > 0 ? HLEndpoints.coverURL(mediaId: mediaId) : nil,
            backdropURL: mediaId > 0 ? HLEndpoints.backdropURL(mediaId: mediaId) : nil,
            episodes: episodes
        )
    }

    private func stripHTMLTags(_ input: String) -> String {
        input.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    func fetchEpisodeContext(slug: String, episodeNumber: Int) async throws -> HLEpisodeContext {
        let safeSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        guard let url = URL(string: "https://hentaila.com/media/\(safeSlug)/\(episodeNumber)/__data.json") else {
            throw HLClientError.invalidURL
        }
        let data = try await getData(url: url, referer: "https://hentaila.com/media/\(safeSlug)/\(episodeNumber)")
        let root = try HLDevalueParser.decodeLastDataNode(from: data)

        let mediaDict = root["media"] as? [String: Any]
        let mediaId = intValue(mediaDict?["id"]) ?? 0
        let title = stringValue(mediaDict?["title"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? slug
        let resolvedSlug = stringValue(mediaDict?["slug"]) ?? slug

        var sources: [HLEmbedSource] = []
        if let embedsDict = root["embeds"] as? [String: Any] {
            let orderedKeys = embedsDict.keys.sorted { lhs, rhs in
                if lhs == "SUB" { return true }
                if rhs == "SUB" { return false }
                return lhs < rhs
            }
            for variant in orderedKeys {
                guard let serverList = embedsDict[variant] as? [[String: Any]] else { continue }
                for item in serverList {
                    guard let server = stringValue(item["server"]),
                          let rawURL = stringValue(item["url"]),
                          let embedURL = URL(string: rawURL),
                          !isBlockedAdURL(embedURL) else {
                        continue
                    }
                    sources.append(HLEmbedSource(variant: variant, server: server, embedURL: embedURL))
                }
            }
        }

        sources.sort { $0.priorityRank < $1.priorityRank }

        return HLEpisodeContext(
            mediaId: mediaId,
            slug: resolvedSlug,
            seriesTitle: title,
            episodeNumber: episodeNumber,
            posterURL: mediaId > 0 ? HLEndpoints.coverURL(mediaId: mediaId) : nil,
            thumbnailURL: mediaId > 0 ? HLEndpoints.screenshotURL(mediaId: mediaId, episodeNumber: episodeNumber) : nil,
            embeds: sources
        )
    }

    // MARK: - Native Stream Extraction (Ad-Free)

    func resolveBestPlayableStream(for context: HLEpisodeContext) async throws -> HLPlayableStream {
        let candidates = context.embeds.filter(\.isNativelySupported)
        var lastError: Error = HLClientError.noPlayableStream

        for source in candidates {
            do {
                return try await resolveEmbed(source, context: context)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    func resolveEmbed(_ source: HLEmbedSource, context: HLEpisodeContext) async throws -> HLPlayableStream {
        let name = source.server.lowercased()
        let title = context.seriesTitle
        let subtitle = "Episodio \(context.episodeNumber) · \(source.server)"

        if name == "streamwish" || name == "vidhide" {
            return try await resolvePackedHLSServer(
                source.embedURL,
                serverName: source.server,
                title: title,
                subtitle: subtitle
            )
        }
        if name == "yourupload" {
            return try await resolveYourUpload(
                source.embedURL,
                title: title,
                subtitle: subtitle
            )
        }
        if name == "mp4upload" {
            return try await resolveMP4Upload(
                source.embedURL,
                title: title,
                subtitle: subtitle
            )
        }
        if name == "voe" {
            return try await resolveVoe(
                source.embedURL,
                title: title,
                subtitle: subtitle
            )
        }
        if name == "vip" {
            return try await resolveVIPDotanborito(
                source.embedURL,
                title: title,
                subtitle: subtitle
            )
        }

        throw HLClientError.noPlayableStream
    }

    private func resolvePackedHLSServer(
        _ embedURL: URL,
        serverName: String,
        title: String,
        subtitle: String
    ) async throws -> HLPlayableStream {
        let (html, finalURL) = try await getStringWithFinalURL(url: embedURL, referer: "https://hentaila.com/")
        let unpacked = extractAndDecodePackedScripts(from: html)
        let searchCorpus = html + "\n" + unpacked

        // Prefer real .m3u8 URLs (hls2 / hls4) over .txt variants (hls3) for Apple TV AVPlayer compatibility.
        let m3u8Candidates = matchAll(
            in: searchCorpus,
            pattern: #"((?:https?:)?//[^"'`\s<>]+\.m3u8[^"'`\s<>]*|/stream/[^"'`\s<>]+\.m3u8[^"'`\s<>]*)"#
        )

        let refererOrigin = originString(for: finalURL) ?? "https://\(finalURL.host ?? "")/"
        let headers = [
            "Referer": refererOrigin,
            "Origin": refererOrigin.trimmingCharacters(in: CharacterSet(charactersIn: "/")),
            "User-Agent": browserUA
        ]

        for rawCandidate in m3u8Candidates {
            let resolved = resolveRelativeMediaURL(rawCandidate, base: finalURL)
            guard let candidateURL = resolved, !isBlockedAdURL(candidateURL) else { continue }
            if await probePlayableHeader(url: candidateURL, referer: refererOrigin) {
                return HLPlayableStream(
                    streamURL: candidateURL,
                    headers: headers,
                    serverName: serverName,
                    title: title,
                    subtitle: subtitle
                )
            }
        }

        if let first = m3u8Candidates.compactMap({ resolveRelativeMediaURL($0, base: finalURL) }).first(where: { !isBlockedAdURL($0) }) {
            return HLPlayableStream(
                streamURL: first,
                headers: headers,
                serverName: serverName,
                title: title,
                subtitle: subtitle
            )
        }

        throw HLClientError.noPlayableStream
    }

    private func resolveYourUpload(_ embedURL: URL, title: String, subtitle: String) async throws -> HLPlayableStream {
        let (html, finalURL) = try await getStringWithFinalURL(url: embedURL, referer: "https://hentaila.com/")
        guard let rawFile = firstCapture(
            in: html,
            pattern: #"file\s*:\s*['"](https?://[^'"]+\.mp4[^'"]*)['"]"#
        ),
        let mp4URL = URL(string: rawFile),
        !isBlockedAdURL(mp4URL) else {
            throw HLClientError.noPlayableStream
        }

        let headers = [
            "Referer": finalURL.absoluteString,
            "User-Agent": browserUA
        ]
        return HLPlayableStream(
            streamURL: mp4URL,
            headers: headers,
            serverName: "YourUpload",
            title: title,
            subtitle: subtitle
        )
    }

    private func resolveMP4Upload(_ embedURL: URL, title: String, subtitle: String) async throws -> HLPlayableStream {
        let (html, finalURL) = try await getStringWithFinalURL(url: embedURL, referer: "https://hentaila.com/")
        let unpacked = extractAndDecodePackedScripts(from: html)
        let corpus = html + "\n" + unpacked

        guard let rawMP4 = firstCapture(
            in: corpus,
            pattern: #"(?:src\s*:\s*|file\s*:\s*|player\.src\()\s*['"](https?://[^'"]+\.mp4[^'"]*)['"]"#
        ),
        let mp4URL = URL(string: rawMP4),
        !isBlockedAdURL(mp4URL) else {
            throw HLClientError.noPlayableStream
        }

        let refererOrigin = originString(for: finalURL) ?? "https://www.mp4upload.com/"
        let headers = [
            "Referer": refererOrigin,
            "User-Agent": browserUA
        ]
        return HLPlayableStream(
            streamURL: mp4URL,
            headers: headers,
            serverName: "MP4Upload",
            title: title,
            subtitle: subtitle
        )
    }

    private func resolveVoe(_ embedURL: URL, title: String, subtitle: String) async throws -> HLPlayableStream {
        var (html, finalURL) = try await getStringWithFinalURL(url: embedURL, referer: "https://hentaila.com/")

        if let redirectRaw = firstCapture(
            in: html,
            pattern: #"window\.location\.href\s*=\s*['"](https?://[^'"]+)['"]"#
        ),
        let redirectURL = URL(string: redirectRaw),
        !isBlockedAdURL(redirectURL) {
            (html, finalURL) = try await getStringWithFinalURL(url: redirectURL, referer: embedURL.absoluteString)
        }

        // Direct base64-encoded HLS / MP4 fields if present in Voe page script
        if let directM3U8 = firstCapture(
            in: html,
            pattern: #"['"](https?://[^'"]+\.m3u8[^'"]*)['"]"#
        ),
        let url = URL(string: directM3U8),
        !isBlockedAdURL(url) {
            return HLPlayableStream(
                streamURL: url,
                headers: ["Referer": finalURL.absoluteString, "User-Agent": browserUA],
                serverName: "Voe",
                title: title,
                subtitle: subtitle
            )
        }

        if let b64Match = firstCapture(in: html, pattern: #"['"]hls['"]\s*:\s*['"]([A-Za-z0-9+/=]{24,})['"]"#),
           let decodedData = Data(base64Encoded: b64Match),
           let decodedStr = String(data: decodedData, encoding: .utf8),
           let url = URL(string: decodedStr),
           !isBlockedAdURL(url) {
            return HLPlayableStream(
                streamURL: url,
                headers: ["Referer": finalURL.absoluteString, "User-Agent": browserUA],
                serverName: "Voe",
                title: title,
                subtitle: subtitle
            )
        }

        throw HLClientError.noPlayableStream
    }

    private func resolveVIPDotanborito(_ embedURL: URL, title: String, subtitle: String) async throws -> HLPlayableStream {
        // Bypass vastUrl ads completely and derive the direct HLS manifest endpoint
        let slug = embedURL.lastPathComponent
        guard slug.count == 32,
              let host = embedURL.host,
              let scheme = embedURL.scheme,
              let m3u8URL = URL(string: "\(scheme)://\(host)/m3u8/\(slug)") else {
            throw HLClientError.noPlayableStream
        }
        let referer = "\(scheme)://\(host)/"
        guard await probePlayableHeader(url: m3u8URL, referer: referer) else {
            throw HLClientError.noPlayableStream
        }
        return HLPlayableStream(
            streamURL: m3u8URL,
            headers: ["Referer": referer, "User-Agent": browserUA],
            serverName: "VIP",
            title: title,
            subtitle: subtitle
        )
    }

    // MARK: - Network & Unpacker Helpers

    private func getData(url: URL, referer: String) async throws -> Data {
        if isBlockedAdURL(url) {
            throw HLClientError.blockedAdDestination
        }
        var request = URLRequest(url: url)
        request.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        request.setValue("application/json, text/html, */*", forHTTPHeaderField: "Accept")
        if url.host?.contains("hentaila.com") == true,
           let cookie = await MainActor.run(body: { HLSessionStore.shared.cookieHeader }),
           !cookie.isEmpty {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw HLClientError.networkFailure("Error HTTP \(http.statusCode) al conectar con HentaiLA.")
        }
        return data
    }

    // MARK: - Account Authentication & Remote Favorites Sync

    func signInWithCredentials(email: String, password: String) async throws -> (cookieHeader: String, profile: HLUserProfile) {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, !password.isEmpty else {
            throw HLClientError.networkFailure("Ingresa tu correo y contraseña de HentaiLA.")
        }
        guard let url = URL(string: "https://hentaila.com/auth?/login") else {
            throw HLClientError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://hentaila.com", forHTTPHeaderField: "Origin")
        req.setValue("https://hentaila.com/hub", forHTTPHeaderField: "Referer")
        req.setValue("true", forHTTPHeaderField: "x-sveltekit-action")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "email", value: trimmedEmail),
            URLQueryItem(name: "password", value: password)
        ]
        req.httpBody = form.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await session.data(for: req)
        let bodyString = String(data: data, encoding: .utf8) ?? ""

        if let http = response as? HTTPURLResponse {
            let headerFields = http.allHeaderFields as? [String: String] ?? [:]
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: url)
            if !cookies.isEmpty {
                let cookieHeader = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                let validated = try await validateSessionCookie(cookieHeader)
                return (validated.cookieHeader, validated.profile)
            }
        }

        let lowerBody = bodyString.lowercased()
        if lowerBody.contains("captcha") || lowerBody.contains("turnstile") || lowerBody.contains("campo requerido") {
            throw HLClientError.captchaRequired
        }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let type = json["type"] as? String {
            if type == "failure" {
                let rawData = (json["data"] as? String ?? "").lowercased()
                if rawData.contains("captcha") || rawData.contains("turnstile") || rawData.contains("campo requerido") {
                    throw HLClientError.captchaRequired
                }
                throw HLClientError.networkFailure("Credenciales inválidas o verificación requerida en hentaila.com.")
            }
            if type == "error",
               let errDict = json["error"] as? [String: Any],
               let message = errDict["message"] as? String, !message.isEmpty {
                throw HLClientError.networkFailure(message)
            }
        }

        throw HLClientError.captchaRequired
    }

    func signOutRemote(cookie: String) async {
        guard !cookie.isEmpty,
              let url = URL(string: "https://hentaila.com/auth?/logout") else {
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://hentaila.com", forHTTPHeaderField: "Origin")
        req.setValue("https://hentaila.com/hub", forHTTPHeaderField: "Referer")
        req.setValue("true", forHTTPHeaderField: "x-sveltekit-action")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        req.httpBody = Data()
        _ = try? await session.data(for: req)
    }

    func validateSessionCookie(_ rawInput: String) async throws -> (cookieHeader: String, profile: HLUserProfile) {
        let candidates = buildCookieCandidates(from: rawInput)
        guard !candidates.isEmpty else {
            throw HLClientError.unauthorizedSession
        }

        for candidate in candidates {
            if let profile = try? await probeSessionCookie(candidate) {
                return (candidate, profile)
            }
        }
        throw HLClientError.unauthorizedSession
    }

    private func buildCookieCandidates(from rawInput: String) -> [String] {
        var cleaned = rawInput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        if cleaned.lowercased().hasPrefix("cookie:") {
            cleaned = String(cleaned.dropFirst("cookie:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !cleaned.isEmpty else { return [] }

        // Support Cookie-Editor / EditThisCookie JSON array or single cookie JSON object
        if cleaned.hasPrefix("[") || cleaned.hasPrefix("{"),
           let jsonData = cleaned.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: jsonData) {
            var pairs: [String] = []
            if let items = json as? [[String: Any]] {
                for item in items {
                    if let name = item["name"] as? String, !name.isEmpty,
                       let value = item["value"] as? String, !value.isEmpty {
                        pairs.append("\(name)=\(value)")
                    }
                }
            } else if let single = json as? [String: Any],
                      let name = single["name"] as? String, !name.isEmpty,
                      let value = single["value"] as? String, !value.isEmpty {
                pairs.append("\(name)=\(value)")
            }
            if !pairs.isEmpty {
                var results = [pairs.joined(separator: "; ")]
                results.append(contentsOf: pairs)
                return results
            }
        }

        if cleaned.contains("=") {
            let ignoredAttributes: Set<String> = [
                "path", "domain", "expires", "max-age", "samesite", "httponly", "secure", "priority", "partitioned"
            ]
            let sanitizedPairs = cleaned
                .split(separator: ";")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { part in
                    guard let eqIdx = part.firstIndex(of: "=") else { return false }
                    let key = String(part[..<eqIdx]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    return !key.isEmpty && !ignoredAttributes.contains(key)
                }

            var results: [String] = []
            if !sanitizedPairs.isEmpty {
                results.append(sanitizedPairs.joined(separator: "; "))
                results.append(contentsOf: sanitizedPairs)
            }
            if !results.contains(cleaned) {
                results.append(cleaned)
            }
            return Array(NSOrderedSet(array: results).compactMap { $0 as? String })
        }

        return [
            "auth_session=\(cleaned)",
            "session=\(cleaned)",
            "hentaila_session=\(cleaned)",
            "lucia_auth_session=\(cleaned)",
            "__session=\(cleaned)",
            "token=\(cleaned)"
        ]
    }

    private func probeSessionCookie(_ cookieHeader: String) async throws -> HLUserProfile {
        let probeEndpoints = [
            ("https://hentaila.com/hub/__data.json", "https://hentaila.com/hub"),
            ("https://hentaila.com/cuenta/__data.json", "https://hentaila.com/cuenta")
        ]

        for (endpoint, referer) in probeEndpoints {
            guard let url = URL(string: endpoint) else { continue }
            var req = URLRequest(url: url)
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue(referer, forHTTPHeaderField: "Referer")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")

            guard let (data, response) = try? await session.data(for: req),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let authNode = HLDevalueParser.decodeAuthNode(from: data),
                  let userDict = authNode["user"] as? [String: Any],
                  let username = stringValue(userDict["username"]), !username.isEmpty else {
                continue
            }

            let email = stringValue(userDict["email"]) ?? ""
            let rawAvatar = stringValue(userDict["avatar"]) ?? ""
            let avatarURLString = normalizeAvatarURL(rawAvatar)
            return HLUserProfile(username: username, email: email, avatarURLString: avatarURLString)
        }

        throw HLClientError.unauthorizedSession
    }

    private func normalizeAvatarURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return trimmed
        }
        if trimmed.hasPrefix("//") {
            return "https:\(trimmed)"
        }
        if trimmed.hasPrefix("/") {
            return "https://hentaila.com\(trimmed)"
        }
        return "\(HLEndpoints.cdnBase)/\(trimmed)"
    }

    func fetchRemoteFavorites() async throws -> [HLMediaCard] {
        guard let url = URL(string: "https://hentaila.com/cuenta/listas/__data.json") else {
            throw HLClientError.invalidURL
        }
        let data = try await getData(url: url, referer: "https://hentaila.com/cuenta/listas")
        let root = try HLDevalueParser.decodeLastDataNode(from: data)

        var entries: [[String: Any]] = []
        for (_, val) in root {
            if let arr = val as? [Any] {
                let dicts = arr.compactMap { $0 as? [String: Any] }
                if !dicts.isEmpty {
                    entries.append(contentsOf: dicts)
                }
            }
        }

        var seenIDs = Set<Int>()
        var results: [HLMediaCard] = []
        for entry in entries {
            let isFav = (entry["favorite"] as? Bool) ?? false
            guard isFav, let mediaDict = entry["media"] as? [String: Any],
                  let card = parseCard(mediaDict),
                  seenIDs.insert(card.id).inserted else {
                continue
            }
            results.append(card)
        }
        return results
    }

    func setRemoteFavorite(mediaId: Int, isFavorite: Bool) async throws {
        guard let url = URL(string: "https://hentaila.com/api/user/library/favorite"),
              let cookie = await MainActor.run(body: { HLSessionStore.shared.cookieHeader }),
              !cookie.isEmpty else {
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://hentaila.com", forHTTPHeaderField: "Origin")
        req.setValue("https://hentaila.com/cuenta/listas", forHTTPHeaderField: "Referer")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "mediaId": mediaId,
            "favorite": isFavorite
        ])
        let (_, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode == 401 {
            throw HLClientError.unauthorizedSession
        }
    }

    private func getStringWithFinalURL(url: URL, referer: String) async throws -> (String, URL) {
        if isBlockedAdURL(url) {
            throw HLClientError.blockedAdDestination
        }
        var request = URLRequest(url: url)
        request.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        let (data, response) = try await session.data(for: request)
        let finalURL = response.url ?? url
        if isBlockedAdURL(finalURL) {
            throw HLClientError.blockedAdDestination
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw HLClientError.networkFailure("El servidor respondió HTTP \(http.statusCode).")
        }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return (text, finalURL)
    }

    private func probePlayableHeader(url: URL, referer: String) async -> Bool {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return false
            }
            if let snippet = String(data: data.prefix(64), encoding: .utf8),
               snippet.contains("#EXTM3U") {
                return true
            }
            let contentType = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
            return contentType.contains("mpegurl") || contentType.contains("video/")
        } catch {
            return false
        }
    }

    private func isBlockedAdURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        let full = url.absoluteString.lowercased()
        return adDomainBlocklist.contains { host.contains($0) || full.contains($0) }
    }

    private func originString(for url: URL) -> String? {
        guard let scheme = url.scheme, let host = url.host else { return nil }
        if let port = url.port {
            return "\(scheme)://\(host):\(port)/"
        }
        return "\(scheme)://\(host)/"
    }

    private func resolveRelativeMediaURL(_ raw: String, base: URL) -> URL? {
        if raw.hasPrefix("//") {
            return URL(string: "\(base.scheme ?? "https"):\(raw)")
        }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return URL(string: raw)
        }
        return URL(string: raw, relativeTo: base)?.absoluteURL
    }

    // Decodes Dean Edwards `eval(function(p,a,c,k,e,d){...}('...',radix,count,'...'.split('|')))`
    private func extractAndDecodePackedScripts(from html: String) -> String {
        let pattern = #"return p\}\('((?:[^'\\]|\\.)*)',(\d+),(\d+),'([^']*)'\.split\('\|'\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return ""
        }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        var decodedChunks: [String] = []

        for m in matches where m.numberOfRanges >= 5 {
            var payload = nsHTML.substring(with: m.range(at: 1))
            payload = payload.replacingOccurrences(of: "\\'", with: "'")
            payload = payload.replacingOccurrences(of: "\\\"", with: "\"")
            payload = payload.replacingOccurrences(of: "\\\\", with: "\\")

            let radix = Int(nsHTML.substring(with: m.range(at: 2))) ?? 36
            let count = Int(nsHTML.substring(with: m.range(at: 3))) ?? 0
            let dict = nsHTML.substring(with: m.range(at: 4)).components(separatedBy: "|")

            var lookup: [String: String] = [:]
            lookup.reserveCapacity(min(count, dict.count))
            for idx in 0..<min(count, dict.count) {
                let word = dict[idx]
                guard !word.isEmpty else { continue }
                let token = String(idx, radix: max(2, min(36, radix)))
                lookup[token] = word
            }

            if let wordRegex = try? NSRegularExpression(pattern: #"\b[0-9a-zA-Z]+\b"#) {
                let nsPayload = payload as NSString
                let wordMatches = wordRegex.matches(in: payload, range: NSRange(location: 0, length: nsPayload.length))
                let result = NSMutableString()
                var lastLocation = 0
                for wm in wordMatches {
                    let prefixLen = wm.range.location - lastLocation
                    if prefixLen > 0 {
                        result.append(nsPayload.substring(with: NSRange(location: lastLocation, length: prefixLen)))
                    }
                    let token = nsPayload.substring(with: wm.range)
                    result.append(lookup[token] ?? token)
                    lastLocation = wm.range.location + wm.range.length
                }
                if lastLocation < nsPayload.length {
                    result.append(nsPayload.substring(from: lastLocation))
                }
                decodedChunks.append(result as String)
            }
        }
        return decodedChunks.joined(separator: "\n")
    }

    private func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 2 else { return nil }
        let r = match.range(at: 1)
        return r.location != NSNotFound ? ns.substring(with: r) : nil
    }

    private func matchAll(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges >= 2 else { return nil }
            let r = m.range(at: 1)
            return r.location != NSNotFound ? ns.substring(with: r) : nil
        }
    }

    // MARK: - Devalue JSON Record Mappers

    private func parseCard(_ dict: [String: Any]) -> HLMediaCard? {
        guard let id = intValue(dict["id"]),
              let slug = stringValue(dict["slug"]),
              let titleRaw = stringValue(dict["title"]) else {
            return nil
        }
        let title = titleRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        let synopsis = stringValue(dict["synopsis"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let categoryDict = dict["category"] as? [String: Any]
        let category = stringValue(categoryDict?["name"]) ?? "OVA"
        let statusCode = intValue(dict["status"]) ?? 0
        let startDate = stringValue(dict["startDate"]) ?? ""

        return HLMediaCard(
            id: id,
            slug: slug,
            title: title,
            synopsis: synopsis,
            category: category,
            statusCode: statusCode,
            startDate: startDate,
            posterURL: HLEndpoints.coverURL(mediaId: id),
            backdropURL: HLEndpoints.backdropURL(mediaId: id)
        )
    }

    private func parseLatestEpisode(_ dict: [String: Any]) -> HLEpisodeCard? {
        guard let epId = intValue(dict["id"]),
              let number = intValue(dict["number"]),
              let media = dict["media"] as? [String: Any],
              let mediaId = intValue(media["id"]),
              let slug = stringValue(media["slug"]),
              let titleRaw = stringValue(media["title"]) else {
            return nil
        }
        let title = titleRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        return HLEpisodeCard(
            id: epId,
            mediaId: mediaId,
            slug: slug,
            seriesTitle: title,
            episodeNumber: number,
            thumbnailURL: HLEndpoints.screenshotURL(mediaId: mediaId, episodeNumber: number),
            posterURL: HLEndpoints.coverURL(mediaId: mediaId)
        )
    }

    private func parseGenre(_ dict: [String: Any]) -> HLGenre? {
        guard let id = intValue(dict["id"]),
              let name = stringValue(dict["name"]),
              let slug = stringValue(dict["slug"]) else {
            return nil
        }
        return HLGenre(id: id, name: name, slug: slug)
    }

    private func intValue(_ raw: Any?) -> Int? {
        guard let raw else { return nil }
        if raw is Bool || raw is NSNull { return nil }
        if let i = raw as? Int { return i }
        if let n = raw as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            return n.intValue
        }
        if let s = raw as? String { return Int(s) }
        return nil
    }

    private func stringValue(_ raw: Any?) -> String? {
        guard let s = raw as? String else { return nil }
        return s
    }
}
