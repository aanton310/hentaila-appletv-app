import SwiftUI

struct HLHomeView: View {
    let onOpenMedia: (HLMediaCard) -> Void
    let onPlayEpisode: (String, Int) -> Void

    @ObservedObject private var history = HLHistoryStore.shared

    @State private var featured: [HLMediaCard] = []
    @State private var latestEpisodes: [HLEpisodeCard] = []
    @State private var latestMedia: [HLMediaCard] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 40) {
                if isLoading && featured.isEmpty && latestEpisodes.isEmpty {
                    VStack(spacing: 22) {
                        Image("HentaiLALogo")
                            .resizable()
                            .scaledToFit()
                            .frame(height: 62)
                        ProgressView().scaleEffect(1.4)
                        Text("Cargando HentaiLA sin publicidad…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 140)
                } else if let errorMessage, featured.isEmpty && latestEpisodes.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 54))
                            .foregroundStyle(Color.accentColor)
                        Text(errorMessage)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                        Button("Reintentar") {
                            Task { await loadHome() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 120)
                } else {
                    if !featured.isEmpty {
                        featuredShelf
                    }

                    if !history.entries.isEmpty {
                        continueWatchingShelf
                    }

                    if !latestEpisodes.isEmpty {
                        episodesShelf
                    }

                    if !latestMedia.isEmpty {
                        recentSeriesShelf
                    }

                    Text("Conectado a hentaila.com · Streaming directo sin anuncios")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 60)
                }
            }
            .padding(.top, 56)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        .task {
            if latestEpisodes.isEmpty && featured.isEmpty {
                await loadHome()
            }
        }
    }

    private var featuredShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Destacados")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 60)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 30) {
                    ForEach(featured) { card in
                        Button {
                            onOpenMedia(card)
                        } label: {
                            HLHeroCard(card: card)
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 22)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }

    private var continueWatchingShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Continuar viendo")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 60)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 28) {
                    ForEach(history.entries.prefix(12)) { entry in
                        let epCard = HLEpisodeCard(
                            id: entry.mediaId * 1000 + entry.episodeNumber,
                            mediaId: entry.mediaId,
                            slug: entry.slug,
                            seriesTitle: entry.seriesTitle,
                            episodeNumber: entry.episodeNumber,
                            thumbnailURL: entry.thumbnailURL,
                            posterURL: entry.posterURL
                        )
                        Button {
                            onPlayEpisode(entry.slug, entry.episodeNumber)
                        } label: {
                            HLEpisodeTile(episode: epCard, watched: true)
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 22)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }

    private var episodesShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Últimos episodios")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 60)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 28) {
                    ForEach(latestEpisodes) { ep in
                        Button {
                            onPlayEpisode(ep.slug, ep.episodeNumber)
                        } label: {
                            HLEpisodeTile(
                                episode: ep,
                                watched: history.isWatched(slug: ep.slug, episodeNumber: ep.episodeNumber)
                            )
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 22)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }

    private var recentSeriesShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Agregados recientemente")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 60)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 28) {
                    ForEach(latestMedia) { card in
                        Button {
                            onOpenMedia(card)
                        } label: {
                            HLPosterTile(card: card)
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 22)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }

    private func loadHome() async {
        isLoading = true
        errorMessage = nil
        do {
            let feed = try await HLClient.shared.fetchHome()
            featured = feed.featured
            latestEpisodes = feed.latestEpisodes
            latestMedia = feed.latestMedia
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
