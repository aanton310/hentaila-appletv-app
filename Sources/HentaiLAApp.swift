import SwiftUI

enum HLTab: Hashable {
    case home
    case catalog
    case favorites
    case history
    case search
    case account
}

struct HLSheetTarget: Identifiable {
    let id = UUID()
    let context: HLEpisodeContext
}

@main
struct HentaiLATVApp: App {
    var body: some Scene {
        WindowGroup {
            HLRootTabContainer()
        }
    }
}

struct HLRootTabContainer: View {
    @ObservedObject private var session = HLSessionStore.shared

    @State private var selectedTab: HLTab = .home
    @State private var navigationPath: [HLNavTarget] = []
    @State private var sheetTarget: HLSheetTarget?
    @State private var pendingStreamAfterSheet: HLPlayableStream?
    @State private var activeStream: HLPlayableStream?
    @State private var isResolvingStream = false
    @State private var playbackError: String?

    var body: some View {
        NavigationStack(path: $navigationPath) {
            TabView(selection: $selectedTab) {
                HLHomeView(
                    onOpenMedia: openMediaCard,
                    onPlayEpisode: { slug, number in
                        loadAndPlayEpisode(slug: slug, episodeNumber: number, showPicker: false)
                    }
                )
                .tag(HLTab.home)
                .tabItem {
                    Label("Inicio", systemImage: "house.fill")
                }

                HLCatalogView(
                    onOpenMedia: openMediaCard
                )
                .tag(HLTab.catalog)
                .tabItem {
                    Label("Catálogo", systemImage: "square.grid.2x2.fill")
                }

                HLFavoritesView(
                    onOpenMedia: openMediaCard,
                    onExploreCatalog: { selectedTab = .catalog },
                    onGoHome: { selectedTab = .home },
                    onGoAccount: { selectedTab = .account }
                )
                .tag(HLTab.favorites)
                .tabItem {
                    Label("Favoritos", systemImage: "heart.fill")
                }

                HLHistoryView(
                    onOpenSlug: openMediaSlug,
                    onPlayEpisode: { slug, number in
                        loadAndPlayEpisode(slug: slug, episodeNumber: number, showPicker: false)
                    },
                    onGoHome: { selectedTab = .home }
                )
                .tag(HLTab.history)
                .tabItem {
                    Label("Historial", systemImage: "clock.arrow.circlepath")
                }

                HLSearchView(
                    onOpenMedia: openMediaCard
                )
                .tag(HLTab.search)
                .tabItem {
                    Label("Buscar", systemImage: "magnifyingglass")
                }

                HLAccountView()
                    .tag(HLTab.account)
                    .tabItem {
                        Label(
                            session.profile?.username ?? "Iniciar sesión",
                            systemImage: session.isSignedIn ? "person.crop.circle.fill" : "person.crop.circle.badge.plus"
                        )
                    }
            }
            .navigationDestination(for: HLNavTarget.self) { target in
                HLMediaDetailView(
                    slug: target.slug,
                    seedCard: target.seedCard,
                    onPlayContext: presentOrAutoPlay,
                    onLoadAndPlayEpisode: loadAndPlayEpisode
                )
            }
        }
        .overlay {
            if isResolvingStream {
                HLBusyOverlay(message: "Conectando reproducción sin anuncios…")
            }
        }
        .sheet(item: $sheetTarget, onDismiss: {
            if let stream = pendingStreamAfterSheet {
                pendingStreamAfterSheet = nil
                activeStream = stream
            }
        }) { target in
            HLSourcePickerSheet(
                context: target.context,
                onPlayStream: { stream in
                    pendingStreamAfterSheet = stream
                    sheetTarget = nil
                }
            )
        }
        .fullScreenCover(item: $activeStream) { stream in
            HLFullScreenPlayerView(stream: stream)
        }
        .alert("No se pudo reproducir", isPresented: Binding(
            get: { playbackError != nil },
            set: { if !$0 { playbackError = nil } }
        )) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(playbackError ?? "")
        }
        .task {
            await session.refreshSessionAndSync()
        }
    }

    private func openMediaCard(_ card: HLMediaCard) {
        navigationPath.append(HLNavTarget(slug: card.slug, seedCard: card))
    }

    private func openMediaSlug(_ slug: String) {
        navigationPath.append(HLNavTarget(slug: slug, seedCard: nil))
    }

    private func presentOrAutoPlay(_ context: HLEpisodeContext, showPicker: Bool) {
        if showPicker {
            sheetTarget = HLSheetTarget(context: context)
            return
        }
        isResolvingStream = true
        Task {
            do {
                let stream = try await HLClient.shared.resolveBestPlayableStream(for: context)
                HLHistoryStore.shared.record(
                    mediaId: context.mediaId,
                    slug: context.slug,
                    seriesTitle: context.seriesTitle,
                    episodeNumber: context.episodeNumber,
                    posterURL: context.posterURL,
                    thumbnailURL: context.thumbnailURL
                )
                isResolvingStream = false
                activeStream = stream
            } catch {
                isResolvingStream = false
                playbackError = error.localizedDescription
            }
        }
    }

    private func loadAndPlayEpisode(slug: String, episodeNumber: Int, showPicker: Bool) {
        isResolvingStream = true
        Task {
            do {
                let context = try await HLClient.shared.fetchEpisodeContext(slug: slug, episodeNumber: episodeNumber)
                isResolvingStream = false
                presentOrAutoPlay(context, showPicker: showPicker)
            } catch {
                isResolvingStream = false
                playbackError = error.localizedDescription
            }
        }
    }
}
