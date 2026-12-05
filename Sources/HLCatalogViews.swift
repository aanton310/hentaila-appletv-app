import SwiftUI

enum HLCatalogMode: String, CaseIterable, Identifiable {
    case recent = "Recientes"
    case popular = "Populares"
    case airing = "En emisión"
    case finished = "Finalizados"
    case uncensored = "Sin censura"

    var id: String { rawValue }

    var statusParam: Int? {
        switch self {
        case .airing: return 1
        case .finished: return 2
        default: return nil
        }
    }

    var orderParam: String? {
        switch self {
        case .popular: return "popular"
        case .recent: return "latest"
        default: return nil
        }
    }

    var uncensoredOnly: Bool {
        self == .uncensored
    }
}

struct HLCatalogView: View {
    let onOpenMedia: (HLMediaCard) -> Void

    @State private var mode: HLCatalogMode = .recent
    @State private var selectedGenre: HLGenre? = nil
    @State private var availableGenres: [HLGenre] = []
    @State private var items: [HLMediaCard] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.adaptive(minimum: 210, maximum: 250), spacing: 36)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(HLCatalogMode.allCases) { item in
                            Button(item.rawValue) {
                                mode = item
                                Task { await reload() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(mode == item ? Color.accentColor : Color.white.opacity(0.16))
                        }
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 10)
                }
                .scrollClipDisabled()
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()

                if !availableGenres.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            Button("Todos los géneros") {
                                selectedGenre = nil
                                Task { await reload() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(selectedGenre == nil ? Color.accentColor : Color.white.opacity(0.12))

                            ForEach(availableGenres) { genre in
                                Button(genre.name) {
                                    selectedGenre = genre
                                    Task { await reload() }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(selectedGenre?.id == genre.id ? Color.accentColor : Color.white.opacity(0.12))
                            }
                        }
                        .padding(.horizontal, 40)
                        .padding(.vertical, 8)
                    }
                    .scrollClipDisabled()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focusSection()
                }

                if isLoading && items.isEmpty {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Cargando catálogo…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 100)
                } else if let errorMessage, items.isEmpty {
                    VStack(spacing: 16) {
                        Text(errorMessage).font(.headline)
                        Button("Reintentar") { Task { await reload() } }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 100)
                } else if items.isEmpty {
                    Text("No se encontraron títulos con los filtros seleccionados.")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 40)
                        .padding(.top, 60)
                } else {
                    LazyVGrid(columns: columns, spacing: 44) {
                        ForEach(items) { card in
                            Button {
                                onOpenMedia(card)
                            } label: {
                                HLPosterTile(card: card)
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.horizontal, 40)

                    if hasMore {
                        HStack {
                            Spacer()
                            Button {
                                Task { await loadMore() }
                            } label: {
                                if isLoading {
                                    ProgressView()
                                } else {
                                    Label("Cargar más (Pág. \(page + 1))", systemImage: "plus.circle")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isLoading)
                            Spacer()
                        }
                        .padding(.top, 18)
                    }
                }
            }
            .padding(.top, 56)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        .task {
            if items.isEmpty {
                await reload()
            }
        }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        page = 1
        items = []
        do {
            let res = try await HLClient.shared.fetchCatalog(
                page: 1,
                genreSlug: selectedGenre?.slug,
                status: mode.statusParam,
                order: mode.orderParam,
                uncensoredOnly: mode.uncensoredOnly
            )
            items = res.items
            if !res.genres.isEmpty {
                availableGenres = res.genres
            }
            hasMore = res.hasNextPage
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoading, hasMore else { return }
        isLoading = true
        let nextPage = page + 1
        do {
            let res = try await HLClient.shared.fetchCatalog(
                page: nextPage,
                genreSlug: selectedGenre?.slug,
                status: mode.statusParam,
                order: mode.orderParam,
                uncensoredOnly: mode.uncensoredOnly
            )
            let existing = Set(items.map(\.id))
            items.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            page = nextPage
            hasMore = res.hasNextPage
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct HLSearchView: View {
    let onOpenMedia: (HLMediaCard) -> Void

    @State private var query = ""
    @State private var results: [HLMediaCard] = []
    @State private var isSearching = false
    @State private var didSearch = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.adaptive(minimum: 210, maximum: 250), spacing: 36)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 18) {
                    TextField("Buscar en HentaiLA…", text: $query)
                        .autocorrectionDisabled(true)
                        .onSubmit {
                            Task { await performSearch() }
                        }

                    Button {
                        Task { await performSearch() }
                    } label: {
                        Label("Buscar", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isSearching || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 40)
                .focusSection()

                if isSearching {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Buscando en HentaiLA…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 90)
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.headline)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 40)
                } else if didSearch && results.isEmpty {
                    Text("No se encontraron resultados para «\(query)».")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 40)
                        .padding(.top, 50)
                } else if results.isEmpty {
                    Text("Escribe o dicta el título y presiona «Buscar».")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 40)
                        .padding(.top, 50)
                } else {
                    LazyVGrid(columns: columns, spacing: 44) {
                        ForEach(results) { card in
                            Button {
                                onOpenMedia(card)
                            } label: {
                                HLPosterTile(card: card)
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.horizontal, 40)
                }
            }
            .padding(.top, 56)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
    }

    private func performSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        didSearch = true
        errorMessage = nil
        do {
            let res = try await HLClient.shared.fetchCatalog(page: 1, search: trimmed)
            results = res.items
        } catch {
            errorMessage = error.localizedDescription
        }
        isSearching = false
    }
}
