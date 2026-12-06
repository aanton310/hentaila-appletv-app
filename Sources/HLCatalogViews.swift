import SwiftUI

enum HLCatalogOrder: String, CaseIterable, Identifiable {
    case latest = "Recientes"
    case popular = "Populares"
    case `default` = "Por defecto"

    var id: String { rawValue }

    var orderParam: String? {
        switch self {
        case .latest: return "latest"
        case .popular: return "popular"
        case .default: return nil
        }
    }
}

enum HLCatalogStatus: String, CaseIterable, Identifiable {
    case all = "Todos"
    case airing = "En emisión"
    case finished = "Finalizados"

    var id: String { rawValue }

    var statusParam: String? {
        switch self {
        case .all: return nil
        case .airing: return "emision"
        case .finished: return "finalizado"
        }
    }
}

struct HLCatalogView: View {
    let onOpenMedia: (HLMediaCard) -> Void

    @State private var searchQuery = ""
    @State private var order: HLCatalogOrder = .latest
    @State private var status: HLCatalogStatus = .all
    @State private var uncensoredOnly = false
    @State private var selectedGenre: HLGenre? = nil
    @State private var availableGenres: [HLGenre] = []
    @State private var items: [HLMediaCard] = []
    @State private var totalRecords = 0
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var activeTask: Task<Void, Never>?

    private let columns = [
        GridItem(.adaptive(minimum: 215, maximum: 255), spacing: 36)
    ]

    var body: some View {
        ZStack {
            HLAmbientBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 18) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Catálogo de HentaiLA")
                                .font(.title2.weight(.bold))
                            if totalRecords > 0 {
                                Text("\(totalRecords) títulos disponibles")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        TextField("Filtrar o buscar por nombre…", text: $searchQuery)
                            .autocorrectionDisabled(true)
                            .submitLabel(.search)
                            .frame(maxWidth: 480)
                            .onSubmit {
                                triggerReload(immediate: true)
                            }
                            .onChange(of: searchQuery) { _, newValue in
                                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                if trimmed.isEmpty || trimmed.count >= 2 {
                                    triggerReload(immediate: false)
                                }
                            }

                        Button {
                            triggerReload(immediate: true)
                        } label: {
                            Label("Buscar", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(.borderedProminent)

                        if !searchQuery.isEmpty || selectedGenre != nil || status != .all || uncensoredOnly || order != .latest {
                            Button("Restablecer") {
                                searchQuery = ""
                                order = .latest
                                status = .all
                                uncensoredOnly = false
                                selectedGenre = nil
                                triggerReload(immediate: true)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.horizontal, 60)
                    .focusSection()

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(HLCatalogOrder.allCases) { item in
                                Button(item.rawValue) {
                                    order = item
                                    triggerReload(immediate: true)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(order == item ? Color.accentColor : Color.white.opacity(0.16))
                            }

                            Divider()
                                .frame(height: 28)
                                .padding(.horizontal, 4)

                            ForEach(HLCatalogStatus.allCases) { item in
                                Button(item.rawValue) {
                                    status = item
                                    triggerReload(immediate: true)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(status == item ? Color.accentColor : Color.white.opacity(0.16))
                            }

                            Divider()
                                .frame(height: 28)
                                .padding(.horizontal, 4)

                            Button {
                                uncensoredOnly.toggle()
                                triggerReload(immediate: true)
                            } label: {
                                Label("Sin censura", systemImage: uncensoredOnly ? "checkmark.circle.fill" : "circle")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(uncensoredOnly ? Color.accentColor : Color.white.opacity(0.16))
                        }
                        .padding(.horizontal, 60)
                        .padding(.vertical, 8)
                    }
                    .scrollClipDisabled()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focusSection()

                    if !availableGenres.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                Button("Todos los géneros") {
                                    selectedGenre = nil
                                    triggerReload(immediate: true)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(selectedGenre == nil ? Color.accentColor : Color.white.opacity(0.12))

                                ForEach(availableGenres) { genre in
                                    Button(genre.name) {
                                        selectedGenre = genre
                                        triggerReload(immediate: true)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(selectedGenre?.id == genre.id ? Color.accentColor : Color.white.opacity(0.12))
                                }
                            }
                            .padding(.horizontal, 60)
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
                            Text(errorMessage)
                                .font(.headline)
                                .foregroundStyle(.orange)
                            Button("Reintentar") { triggerReload(immediate: true) }
                                .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 100)
                    } else if items.isEmpty {
                        Text("No se encontraron títulos con los filtros seleccionados.")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 60)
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
                        .padding(.horizontal, 60)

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
                .padding(.bottom, 90)
            }
            .scrollClipDisabled()
        }
        .task {
            if items.isEmpty {
                await reload()
            }
        }
    }

    private func triggerReload(immediate: Bool) {
        activeTask?.cancel()
        activeTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled else { return }
            }
            await reload()
        }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        page = 1
        items = []
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let res: HLCatalogPage
            if trimmed.isEmpty {
                res = try await HLClient.shared.fetchCatalog(
                    page: 1,
                    genreSlug: selectedGenre?.slug,
                    status: status.statusParam,
                    order: order.orderParam,
                    uncensoredOnly: uncensoredOnly
                )
            } else {
                res = try await HLClient.shared.searchCatalog(
                    query: trimmed,
                    page: 1,
                    genreSlug: selectedGenre?.slug,
                    status: status.statusParam,
                    order: order.orderParam,
                    uncensoredOnly: uncensoredOnly
                )
            }
            guard !Task.isCancelled else { return }
            items = res.items
            totalRecords = res.totalRecords
            if !res.genres.isEmpty {
                availableGenres = res.genres
            }
            hasMore = res.hasNextPage
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
        if !Task.isCancelled {
            isLoading = false
        }
    }

    private func loadMore() async {
        guard !isLoading, hasMore else { return }
        isLoading = true
        let nextPage = page + 1
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let res: HLCatalogPage
            if trimmed.isEmpty {
                res = try await HLClient.shared.fetchCatalog(
                    page: nextPage,
                    genreSlug: selectedGenre?.slug,
                    status: status.statusParam,
                    order: order.orderParam,
                    uncensoredOnly: uncensoredOnly
                )
            } else {
                res = try await HLClient.shared.searchCatalog(
                    query: trimmed,
                    page: nextPage,
                    genreSlug: selectedGenre?.slug,
                    status: status.statusParam,
                    order: order.orderParam,
                    uncensoredOnly: uncensoredOnly
                )
            }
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
    @State private var order: HLCatalogOrder = .default
    @State private var status: HLCatalogStatus = .all
    @State private var uncensoredOnly = false
    @State private var selectedGenre: HLGenre? = nil
    @State private var availableGenres: [HLGenre] = []
    @State private var suggestions: [HLMediaCard] = []
    @State private var results: [HLMediaCard] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var isSearching = false
    @State private var didSearch = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?

    private let columns = [
        GridItem(.adaptive(minimum: 215, maximum: 255), spacing: 36)
    ]

    private var hasActiveFilters: Bool {
        selectedGenre != nil || status != .all || order != .default || uncensoredOnly
    }

    private var canSearch: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasActiveFilters
    }

    var body: some View {
        NavigationStack {
            ZStack {
                HLAmbientBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(HLCatalogStatus.allCases) { item in
                                    Button(item.rawValue) {
                                        status = item
                                        triggerSearch(immediate: true)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(status == item ? Color.accentColor : Color.white.opacity(0.16))
                                }

                                Divider()
                                    .frame(height: 28)
                                    .padding(.horizontal, 4)

                                Button {
                                    uncensoredOnly.toggle()
                                    triggerSearch(immediate: true)
                                } label: {
                                    Label("Sin censura", systemImage: uncensoredOnly ? "checkmark.circle.fill" : "circle")
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(uncensoredOnly ? Color.accentColor : Color.white.opacity(0.16))

                                Divider()
                                    .frame(height: 28)
                                    .padding(.horizontal, 4)

                                ForEach(HLCatalogOrder.allCases) { item in
                                    Button(item.rawValue) {
                                        order = item
                                        triggerSearch(immediate: true)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(order == item ? Color.accentColor : Color.white.opacity(0.16))
                                }

                                if hasActiveFilters || !query.isEmpty {
                                    Button("Limpiar filtros") {
                                        searchTask?.cancel()
                                        query = ""
                                        order = .default
                                        status = .all
                                        uncensoredOnly = false
                                        selectedGenre = nil
                                        results = []
                                        didSearch = false
                                        errorMessage = nil
                                        isSearching = false
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                            .padding(.horizontal, 60)
                            .padding(.vertical, 8)
                        }
                        .scrollClipDisabled()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .focusSection()

                        if !availableGenres.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    Button("Todos los géneros") {
                                        selectedGenre = nil
                                        triggerSearch(immediate: true)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(selectedGenre == nil ? Color.accentColor : Color.white.opacity(0.12))

                                    ForEach(availableGenres) { genre in
                                        Button(genre.name) {
                                            selectedGenre = genre
                                            triggerSearch(immediate: true)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(selectedGenre?.id == genre.id ? Color.accentColor : Color.white.opacity(0.12))
                                    }
                                }
                                .padding(.horizontal, 60)
                                .padding(.vertical, 8)
                            }
                            .scrollClipDisabled()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .focusSection()
                        }

                        if isSearching && results.isEmpty {
                            VStack(spacing: 16) {
                                ProgressView().scaleEffect(1.4)
                                Text("Buscando en HentaiLA…")
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 90)
                        } else if let errorMessage, results.isEmpty {
                            Text(errorMessage)
                                .font(.headline)
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 60)
                        } else if didSearch && results.isEmpty {
                            Text("No se encontraron resultados para «\(query.isEmpty ? "los filtros seleccionados" : query)».")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 60)
                                .padding(.top, 50)
                        } else if !didSearch && !suggestions.isEmpty {
                            Text("Sugerencias para ti")
                                .font(.title3.weight(.bold))
                                .padding(.horizontal, 60)

                            LazyVGrid(columns: columns, spacing: 44) {
                                ForEach(suggestions) { card in
                                    Button {
                                        onOpenMedia(card)
                                    } label: {
                                        HLPosterTile(card: card)
                                    }
                                    .buttonStyle(.card)
                                }
                            }
                            .padding(.horizontal, 60)
                        } else if results.isEmpty {
                            Text("Escribe en el buscador superior o selecciona un filtro para explorar.")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 60)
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
                            .padding(.horizontal, 60)

                            if hasMore {
                                HStack {
                                    Spacer()
                                    Button {
                                        Task { await loadMoreResults() }
                                    } label: {
                                        if isSearching {
                                            ProgressView()
                                        } else {
                                            Label("Cargar más (Pág. \(page + 1))", systemImage: "plus.circle")
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(isSearching)
                                    Spacer()
                                }
                                .padding(.top, 18)
                            }
                        }
                    }
                    .padding(.top, 24)
                    .padding(.bottom, 90)
                }
                .scrollClipDisabled()
            }
            .searchable(text: $query, prompt: "Buscar títulos en HentaiLA…")
            .onSubmit(of: .search) {
                triggerSearch(immediate: true)
            }
            .onChange(of: query) { _, newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty && !hasActiveFilters {
                    searchTask?.cancel()
                    results = []
                    didSearch = false
                    errorMessage = nil
                    isSearching = false
                } else if trimmed.count >= 2 || hasActiveFilters {
                    triggerSearch(immediate: false)
                }
            }
        }
        .task {
            if availableGenres.isEmpty || suggestions.isEmpty {
                if let res = try? await HLClient.shared.fetchCatalog(page: 1) {
                    if availableGenres.isEmpty {
                        availableGenres = res.genres
                    }
                    if suggestions.isEmpty {
                        suggestions = res.items
                    }
                }
            }
        }
    }

    private func triggerSearch(immediate: Bool) {
        searchTask?.cancel()
        guard canSearch else {
            results = []
            didSearch = false
            isSearching = false
            return
        }
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled else { return }
            }
            await performSearch()
        }
    }

    private func performSearch() async {
        guard canSearch else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        isSearching = true
        didSearch = true
        errorMessage = nil
        page = 1
        results = []
        do {
            let res = try await HLClient.shared.searchCatalog(
                query: trimmed,
                page: 1,
                genreSlug: selectedGenre?.slug,
                status: status.statusParam,
                order: order.orderParam,
                uncensoredOnly: uncensoredOnly
            )
            guard !Task.isCancelled else { return }
            results = res.items
            if !res.genres.isEmpty {
                availableGenres = res.genres
            }
            hasMore = res.hasNextPage
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
        if !Task.isCancelled {
            isSearching = false
        }
    }

    private func loadMoreResults() async {
        guard !isLoadingMoreGuard, hasMore else { return }
        isSearching = true
        let nextPage = page + 1
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let res = try await HLClient.shared.searchCatalog(
                query: trimmed,
                page: nextPage,
                genreSlug: selectedGenre?.slug,
                status: status.statusParam,
                order: order.orderParam,
                uncensoredOnly: uncensoredOnly
            )
            let existing = Set(results.map(\.id))
            results.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            page = nextPage
            hasMore = res.hasNextPage
        } catch {
            errorMessage = error.localizedDescription
        }
        isSearching = false
    }

    private var isLoadingMoreGuard: Bool { isSearching }
}
