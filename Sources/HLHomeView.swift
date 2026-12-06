import SwiftUI

struct HLHomeView: View {
    let onOpenMedia: (HLMediaCard) -> Void
    let onPlayEpisode: (String, Int) -> Void

    @ObservedObject private var history = HLHistoryStore.shared

    @State private var featured: [HLMediaCard] = []
    @State private var selectedHeroIndex = 0
    @State private var latestEpisodes: [HLEpisodeCard] = []
    @State private var latestMedia: [HLMediaCard] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var activeHero: HLMediaCard? {
        guard !featured.isEmpty else { return nil }
        let safeIndex = min(max(0, selectedHeroIndex), featured.count - 1)
        return featured[safeIndex]
    }

    var body: some View {
        ZStack {
            ambientBackground

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 44) {
                    if isLoading && featured.isEmpty && latestEpisodes.isEmpty {
                        VStack(spacing: 22) {
                            Image("HentaiLALogo")
                                .resizable()
                                .scaledToFit()
                                .frame(height: 68)
                            ProgressView().scaleEffect(1.4)
                            Text("Cargando HentaiLA sin publicidad…")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 160)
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
                        if let hero = activeHero {
                            heroSpotlight(hero)
                        }

                        if !history.entries.isEmpty {
                            continueWatchingShelf
                        }

                        if !latestEpisodes.isEmpty {
                            episodesShelf
                        }

                        if !featured.isEmpty {
                            featuredShelf
                        }

                        if !latestMedia.isEmpty {
                            recentSeriesShelf
                        }

                        HStack(spacing: 10) {
                            Image(systemName: "sparkles.tv.fill")
                                .foregroundStyle(Color.accentColor)
                            Text("Conectado a hentaila.com · Streaming directo sin anuncios")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 60)
                        .padding(.top, 6)
                    }
                }
                .padding(.top, 36)
                .padding(.bottom, 90)
            }
            .scrollClipDisabled()
        }
        .task {
            if latestEpisodes.isEmpty && featured.isEmpty {
                await loadHome()
            }
        }
    }

    private var ambientBackground: some View {
        ZStack {
            Color(red: 0.04, green: 0.04, blue: 0.07)

            if let backdropURL = activeHero?.backdropURL ?? activeHero?.posterURL {
                AsyncImage(url: backdropURL) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    }
                }
                .opacity(0.22)
                .blur(radius: 46)
                .animation(.easeInOut(duration: 0.5), value: activeHero?.id)
            }

            LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.18),
                    Color(red: 0.05, green: 0.04, blue: 0.08).opacity(0.88),
                    Color(red: 0.03, green: 0.03, blue: 0.05)
                ],
                startPoint: .topLeading,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }

    private func heroSpotlight(_ hero: HLMediaCard) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: hero.backdropURL ?? hero.posterURL) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.32), Color.black.opacity(0.9)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 500)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.45), .black.opacity(0.96)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                LinearGradient(
                    colors: [.black.opacity(0.86), .black.opacity(0.35), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )

                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        Label("DESTACADO", systemImage: "flame.fill")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.accentColor, in: Capsule())

                        if !hero.category.isEmpty {
                            heroPill(hero.category)
                        }

                        if !hero.startDate.isEmpty {
                            heroPill(String(hero.startDate.prefix(4)))
                        }

                        if hero.statusCode == 1 {
                            Text("En emisión")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.green.opacity(0.85), in: Capsule())
                        }
                    }

                    Text(hero.title)
                        .font(.largeTitle.weight(.heavy))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .frame(maxWidth: 880, alignment: .leading)

                    if !hero.synopsis.isEmpty {
                        Text(hero.synopsis)
                            .font(.body)
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(3)
                            .frame(maxWidth: 780, alignment: .leading)
                    }

                    HStack(spacing: 18) {
                        Button {
                            onPlayEpisode(hero.slug, 1)
                        } label: {
                            Label("Reproducir Ep. 1", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            onOpenMedia(hero)
                        } label: {
                            Label("Ver ficha y episodios", systemImage: "info.circle")
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.top, 4)
                    .focusSection()
                }
                .padding(44)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 1.5)
            }
            .shadow(color: .black.opacity(0.55), radius: 24, y: 14)
            .padding(.horizontal, 60)

            if featured.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(featured.prefix(6).enumerated()), id: \.element.id) { idx, item in
                            Button {
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    selectedHeroIndex = idx
                                }
                            } label: {
                                Text(item.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .frame(maxWidth: 200)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(selectedHeroIndex == idx ? Color.accentColor : Color.white.opacity(0.14))
                        }
                    }
                    .padding(.horizontal, 60)
                    .padding(.vertical, 6)
                }
                .scrollClipDisabled()
                .focusSection()
            }
        }
    }

    private func heroPill(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
    }

    private func sectionHeader(_ title: String, systemImage: String, count: Int? = nil) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color.accentColor)
                .frame(width: 5, height: 26)

            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.accentColor)

            Text(title)
                .font(.title3.weight(.bold))

            if let count {
                Text("\(count)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.10), in: Capsule())
            }
        }
        .padding(.horizontal, 60)
    }

    private var continueWatchingShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Continuar viendo", systemImage: "play.circle.fill")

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
            sectionHeader("Últimos episodios", systemImage: "sparkles", count: latestEpisodes.count)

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

    private var featuredShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Destacados", systemImage: "flame.fill", count: featured.count)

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

    private var recentSeriesShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Agregados recientemente", systemImage: "clock.fill", count: latestMedia.count)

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
            selectedHeroIndex = 0
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
