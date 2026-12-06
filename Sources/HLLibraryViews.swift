import SwiftUI

struct HLFavoritesView: View {
    let onOpenMedia: (HLMediaCard) -> Void
    let onExploreCatalog: () -> Void
    let onGoHome: () -> Void
    let onGoAccount: () -> Void

    @ObservedObject private var favorites = HLFavoritesStore.shared
    @ObservedObject private var session = HLSessionStore.shared

    private let columns = [
        GridItem(.adaptive(minimum: 210, maximum: 250), spacing: 36)
    ]

    var body: some View {
        ZStack {
            HLAmbientBackground()

            ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Favoritos (\(favorites.items.count))")
                            .font(.title2.weight(.bold))
                        if let profile = session.profile {
                            Text("Sincronizado con @\(profile.username)")
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                    }

                    Spacer()

                    if session.isSignedIn {
                        Button {
                            Task { _ = await session.syncRemoteFavorites() }
                        } label: {
                            if session.isSyncing {
                                ProgressView()
                            } else {
                                Label("Sincronizar", systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(session.isSyncing)
                    } else {
                        Button {
                            onGoAccount()
                        } label: {
                            Label("Iniciar sesión", systemImage: "person.crop.circle.badge.plus")
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    Button {
                        onExploreCatalog()
                    } label: {
                        Label("Ir al Catálogo", systemImage: "square.grid.2x2")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 60)
                .focusSection()

                if favorites.items.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "heart.slash")
                            .font(.system(size: 60))
                            .foregroundStyle(.secondary)
                        Text("Aún no tienes favoritos guardados")
                            .font(.title3.weight(.semibold))
                        Text("Abre cualquier título y presiona «Me gusta» para añadirlo aquí, o inicia sesión para traer tus listas de hentaila.com.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 680)

                        HStack(spacing: 18) {
                            if !session.isSignedIn {
                                Button {
                                    onGoAccount()
                                } label: {
                                    Label("Iniciar sesión", systemImage: "person.crop.circle.badge.plus")
                                }
                                .buttonStyle(.borderedProminent)
                            }

                            Button {
                                onExploreCatalog()
                            } label: {
                                Label("Explorar catálogo", systemImage: "square.grid.2x2.fill")
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                onGoHome()
                            } label: {
                                Label("Volver a Inicio", systemImage: "house.fill")
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.top, 10)
                        .focusSection()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 90)
                } else {
                    LazyVGrid(columns: columns, spacing: 44) {
                        ForEach(favorites.items) { fav in
                            let card = HLMediaCard(
                                id: fav.id,
                                slug: fav.slug,
                                title: fav.title,
                                synopsis: "",
                                category: fav.category,
                                statusCode: 0,
                                startDate: "",
                                posterURL: fav.posterURL,
                                backdropURL: HLEndpoints.backdropURL(mediaId: fav.id)
                            )
                            Button {
                                onOpenMedia(card)
                            } label: {
                                HLPosterTile(card: card)
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.horizontal, 60)
                }
            }
            .padding(.top, 56)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        }
    }
}

struct HLHistoryView: View {
    let onOpenSlug: (String) -> Void
    let onPlayEpisode: (String, Int) -> Void
    let onGoHome: () -> Void

    @ObservedObject private var history = HLHistoryStore.shared
    @State private var confirmClear = false

    private let formatter: RelativeDateTimeFormatter = {
        let df = RelativeDateTimeFormatter()
        df.locale = Locale(identifier: "es")
        df.unitsStyle = .short
        return df
    }()

    var body: some View {
        ZStack {
            HLAmbientBackground()

            ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 16) {
                    Text("Historial (\(history.entries.count))")
                        .font(.title2.weight(.bold))

                    Spacer()

                    if !history.entries.isEmpty {
                        Button(role: .destructive) {
                            confirmClear = true
                        } label: {
                            Label("Limpiar todo", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                    } else {
                        Button {
                            onGoHome()
                        } label: {
                            Label("Volver a Inicio", systemImage: "house.fill")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal, 60)
                .focusSection()

                if history.entries.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 60))
                            .foregroundStyle(.secondary)
                        Text("Tu historial está vacío")
                            .font(.title3.weight(.semibold))
                        Text("Los episodios que reproduzcas aparecerán aquí para reanudarlos al instante.")
                            .font(.callout)
                            .foregroundStyle(.secondary)

                        Button {
                            onGoHome()
                        } label: {
                            Label("Ir a Inicio", systemImage: "house.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 10)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 90)
                } else {
                    LazyVStack(spacing: 18) {
                        ForEach(history.entries) { entry in
                            historyRow(entry)
                        }
                    }
                    .padding(.horizontal, 60)
                }
            }
            .padding(.top, 56)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        }
        .alert("¿Limpiar historial?", isPresented: $confirmClear) {
            Button("Cancelar", role: .cancel) {}
            Button("Limpiar", role: .destructive) {
                history.clearAll()
            }
        } message: {
            Text("Se borrarán los episodios guardados en este Apple TV.")
        }
    }

    private func historyRow(_ entry: HLHistoryEntry) -> some View {
        HStack(spacing: 18) {
            Button {
                onPlayEpisode(entry.slug, entry.episodeNumber)
            } label: {
                HStack(spacing: 20) {
                    AsyncImage(url: entry.thumbnailURL ?? entry.posterURL) { phase in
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
                    .frame(width: 192, height: 108)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 5) {
                        Text(entry.seriesTitle)
                            .font(.headline)
                            .lineLimit(1)
                        Text("Episodio \(entry.episodeNumber)")
                            .font(.callout)
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                        Text("Visto \(formatter.localizedString(for: entry.watchedAt, relativeTo: Date()))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                }
                .padding(14)
            }
            .buttonStyle(.card)

            Button {
                onOpenSlug(entry.slug)
            } label: {
                Label("Ficha", systemImage: "info.circle")
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.bordered)

            Button(role: .destructive) {
                history.remove(entry)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.bordered)
        }
    }
}
