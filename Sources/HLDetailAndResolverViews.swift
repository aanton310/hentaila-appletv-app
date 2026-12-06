import SwiftUI

struct HLMediaDetailView: View {
    let slug: String
    let seedCard: HLMediaCard?
    let onPlayContext: (HLEpisodeContext, Bool) -> Void
    let onLoadAndPlayEpisode: (String, Int, Bool) -> Void

    @ObservedObject private var favorites = HLFavoritesStore.shared
    @ObservedObject private var history = HLHistoryStore.shared

    @State private var detail: HLMediaDetail?
    @State private var firstEpisodeContext: HLEpisodeContext?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading && detail == nil && seedCard == nil {
                VStack(spacing: 18) {
                    ProgressView().scaleEffect(1.4)
                    Text("Cargando ficha…")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, detail == nil && seedCard == nil {
                VStack(spacing: 18) {
                    Text(errorMessage).font(.headline)
                    Button("Reintentar") { Task { await loadDetail() } }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 36) {
                        headerSection
                        episodesSection
                    }
                    .padding(.horizontal, 60)
                    .padding(.vertical, 52)
                }
                .scrollClipDisabled()
            }
        }
        .background {
            let backdropURL = detail?.backdropURL ?? detail?.posterURL ?? seedCard?.backdropURL ?? seedCard?.posterURL
            GeometryReader { geo in
                ZStack {
                    Color.black
                    if let backdropURL {
                        AsyncImage(url: backdropURL) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            }
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .opacity(0.28)
                        .blur(radius: 18)
                    }
                    LinearGradient(
                        colors: [.black.opacity(0.55), .black.opacity(0.88), .black],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .ignoresSafeArea()
        }
        .task(id: slug) {
            await loadDetail()
        }
    }

    private var headerSection: some View {
        let activeId = detail?.id ?? seedCard?.id ?? 0
        let activeTitle = detail?.title ?? seedCard?.title ?? slug
        let activePoster = detail?.posterURL ?? seedCard?.posterURL
        let activeCategory = detail?.category ?? seedCard?.category ?? "OVA"
        let activeStatus = detail?.statusLabel ?? seedCard?.statusLabel ?? ""
        let activeDate = detail?.startDate ?? seedCard?.startDate ?? ""
        let activeSynopsis = detail?.synopsis ?? seedCard?.synopsis ?? ""
        let favCard = detail?.summaryCard ?? seedCard
        let isFav = activeId > 0 && favorites.contains(id: activeId)

        return HStack(alignment: .top, spacing: 44) {
            AsyncImage(url: activePoster) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFill()
                default:
                    RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.08))
                }
            }
            .frame(width: 300, height: 430)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(radius: 18)

            VStack(alignment: .leading, spacing: 18) {
                Text(activeTitle)
                    .font(.title.weight(.bold))
                    .lineLimit(2)

                if let jp = detail?.japaneseTitle, !jp.isEmpty {
                    Text(jp)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 12) {
                    if !activeCategory.isEmpty {
                        tagPill(activeCategory, color: Color.accentColor)
                    }
                    if !activeStatus.isEmpty {
                        tagPill(activeStatus, color: .white.opacity(0.16))
                    }
                    if !activeDate.isEmpty {
                        tagPill(String(activeDate.prefix(4)), color: .white.opacity(0.16))
                    }
                    if let eps = detail?.episodes, !eps.isEmpty {
                        tagPill("\(eps.count) episodios", color: .white.opacity(0.16))
                    }
                }

                if let genres = detail?.genres, !genres.isEmpty {
                    Text(genres.map(\.name).joined(separator: " · "))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                if !activeSynopsis.isEmpty {
                    Text(activeSynopsis)
                        .font(.body)
                        .foregroundStyle(.primary.opacity(0.92))
                        .lineLimit(6)
                }

                HStack(spacing: 18) {
                    if let firstEp = detail?.episodes.first {
                        Button {
                            if let ctx = firstEpisodeContext {
                                onPlayContext(ctx, false)
                            } else {
                                onLoadAndPlayEpisode(slug, firstEp.number, false)
                            }
                        } label: {
                            Label(
                                detail?.episodes.count == 1 ? "Reproducir ahora" : "Reproducir Ep. \(firstEp.number)",
                                systemImage: "play.fill"
                            )
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            if let ctx = firstEpisodeContext {
                                onPlayContext(ctx, true)
                            } else {
                                onLoadAndPlayEpisode(slug, firstEp.number, true)
                            }
                        } label: {
                            Label("Servidores", systemImage: "server.rack")
                        }
                        .buttonStyle(.bordered)
                    }

                    if let favCard {
                        Button {
                            favorites.toggle(favCard)
                        } label: {
                            Label(
                                isFav ? "En Favoritos" : "Me gusta",
                                systemImage: isFav ? "heart.fill" : "heart"
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isFav ? Color.accentColor : .white.opacity(0.16))
                    }
                }
                .padding(.top, 8)
                .focusSection()
            }

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var episodesSection: some View {
        let episodes = detail?.episodes ?? []
        if isLoading && detail == nil {
            HStack(spacing: 16) {
                ProgressView()
                Text("Cargando episodios…")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 12)
        } else if let errorMessage, episodes.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("No se pudieron cargar los episodios: \(errorMessage)")
                    .font(.headline)
                    .foregroundStyle(.orange)
                Button("Reintentar carga") {
                    Task { await loadDetail() }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.top, 12)
        } else if episodes.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("No hay episodios disponibles todavía para este título.")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Button("Recargar episodios") {
                    Task { await loadDetail() }
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 12)
        } else {
            VStack(alignment: .leading, spacing: 18) {
                Text("Episodios (\(episodes.count))")
                    .font(.title3.weight(.bold))

                LazyVStack(spacing: 14) {
                    ForEach(episodes) { ep in
                        let watched = history.isWatched(slug: detail?.slug ?? slug, episodeNumber: ep.number)
                        HStack(spacing: 14) {
                            Button {
                                onLoadAndPlayEpisode(detail?.slug ?? slug, ep.number, false)
                            } label: {
                                HStack(spacing: 20) {
                                    AsyncImage(url: ep.thumbnailURL ?? detail?.posterURL) { phase in
                                        switch phase {
                                        case .success(let img):
                                            img.resizable().scaledToFill()
                                        default:
                                            ZStack {
                                                Color.white.opacity(0.08)
                                                Image(systemName: "play.rectangle")
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    .frame(width: 200, height: 112)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("\(detail?.title ?? slug)")
                                            .font(.callout.weight(.semibold))
                                            .lineLimit(1)
                                            .foregroundStyle(.secondary)

                                        Text("Episodio \(ep.number)")
                                            .font(.headline.weight(.bold))
                                            .foregroundStyle(.primary)

                                        Text(watched ? "Visto · Toca para volver a ver" : "Disponible sin anuncios")
                                            .font(.caption)
                                            .foregroundStyle(watched ? .green : .secondary)
                                    }

                                    Spacer()

                                    Image(systemName: watched ? "checkmark.circle.fill" : "play.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(watched ? Color.green : Color.accentColor)
                                }
                                .padding(14)
                            }
                            .buttonStyle(.card)

                            Button {
                                onLoadAndPlayEpisode(detail?.slug ?? slug, ep.number, true)
                            } label: {
                                Image(systemName: "server.rack")
                                    .padding(.horizontal, 10)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
    }

    private func tagPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(color, in: Capsule())
    }

    private func loadDetail() async {
        if detail?.slug != slug {
            detail = nil
            firstEpisodeContext = nil
        }
        isLoading = true
        errorMessage = nil
        do {
            let loaded = try await HLClient.shared.fetchMediaDetail(slug: slug)
            detail = loaded
            if let first = loaded.episodes.first {
                firstEpisodeContext = try? await HLClient.shared.fetchEpisodeContext(
                    slug: loaded.slug,
                    episodeNumber: first.number
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct HLSourcePickerSheet: View {
    let context: HLEpisodeContext
    let onPlayStream: (HLPlayableStream) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var resolvingSourceID: UUID?
    @State private var localError: String?

    private var supportedSources: [HLEmbedSource] {
        context.embeds.filter(\.isNativelySupported)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(context.seriesTitle)
                            .font(.title2.weight(.bold))
                        Text("Episodio \(context.episodeNumber) · Elige servidor directo sin publicidad")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    if let localError {
                        Text(localError)
                            .font(.callout)
                            .foregroundStyle(.red)
                    }

                    if supportedSources.isEmpty {
                        Text("No hay servidores nativos compatibles disponibles para este episodio.")
                            .foregroundStyle(.secondary)
                    } else {
                        LazyVStack(spacing: 14) {
                            ForEach(supportedSources) { src in
                                Button {
                                    Task { await resolveAndPlay(src) }
                                } label: {
                                    HStack(spacing: 16) {
                                        Image(systemName: "play.tv.fill")
                                            .font(.title3)
                                            .foregroundStyle(Color.accentColor)

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(src.server)
                                                .font(.headline)
                                            Text("\(src.variant) · \(src.embedURL.host ?? "")")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }

                                        Spacer()

                                        if resolvingSourceID == src.id {
                                            ProgressView()
                                        } else {
                                            Image(systemName: "chevron.right")
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .padding(18)
                                }
                                .buttonStyle(.card)
                                .disabled(resolvingSourceID != nil)
                            }
                        }
                    }
                }
                .padding(50)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
    }

    private func resolveAndPlay(_ source: HLEmbedSource) async {
        resolvingSourceID = source.id
        localError = nil
        do {
            let stream = try await HLClient.shared.resolveEmbed(source, context: context)
            HLHistoryStore.shared.record(
                mediaId: context.mediaId,
                slug: context.slug,
                seriesTitle: context.seriesTitle,
                episodeNumber: context.episodeNumber,
                posterURL: context.posterURL,
                thumbnailURL: context.thumbnailURL
            )
            resolvingSourceID = nil
            onPlayStream(stream)
        } catch {
            resolvingSourceID = nil
            localError = "[\(source.server)] \(error.localizedDescription)"
        }
    }
}
