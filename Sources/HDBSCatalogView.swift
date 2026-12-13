import SwiftUI

struct HDBSCatalogView: View {
    enum Mode: String, CaseIterable {
        case series = "Hentai"
        case javs = "JAVS"
    }

    let onOpenMedia: (HDBSMediaCard) -> Void

    @ObservedObject private var favorites = HDBSFavoritesStore.shared

    @State private var mode: Mode = .series
    @State private var genres: [HDBSGenreOption] = []
    @State private var selectedGenre: String = ""
    @State private var items: [HDBSMediaCard] = []
    @State private var page = 1
    @State private var hasNextPage = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var pendingFocusID: String?
    @FocusState private var focusedItemID: String?

    private let columns = [
        GridItem(.adaptive(minimum: 250, maximum: 290), spacing: 34)
    ]

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 16) {
                    Text(mode == .series ? "Catálogo de Series" : "Catálogo de JAVS")
                        .font(.title2.weight(.bold))

                    Spacer()

                    Picker("Tipo", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 380)
                    .onChange(of: mode) { _, _ in
                        Task { await reload() }
                    }
                }
                .padding(.horizontal, 60)

                if mode == .series && !genres.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(genres.prefix(32)) { g in
                                Button(g.name) {
                                    selectedGenre = g.slug
                                    Task { await reload() }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(selectedGenre == g.slug ? Color.accentColor : Color.white.opacity(0.14))
                            }
                        }
                        .padding(.horizontal, 60)
                        .padding(.vertical, 6)
                    }
                    .scrollClipDisabled()
                    .focusSection()
                }

                if isLoading && items.isEmpty {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Cargando catálogo…").font(.headline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 90)
                } else if let errorMessage, items.isEmpty {
                    VStack(spacing: 16) {
                        Text(errorMessage).font(.headline).foregroundStyle(.orange)
                        Button("Reintentar") { Task { await reload() } }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 90)
                } else if items.isEmpty {
                    Text("No se encontraron títulos.")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 60)
                        .padding(.top, 60)
                } else {
                    let rows = stride(from: 0, to: items.count, by: 5).map {
                        Array(items[$0..<min($0 + 5, items.count)])
                    }
                    LazyVStack(alignment: .leading, spacing: 42) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, rowItems in
                            HStack(spacing: 40) {
                                ForEach(rowItems) { card in
                                    let isFav = favorites.contains(url: card.url)
                                    Button {
                                        onOpenMedia(card)
                                    } label: {
                                        HDBSMediaTile(card: card, isFavorite: isFav, width: 250, height: 350)
                                    }
                                    .buttonStyle(.card)
                                    .id(card.id)
                                    .focused($focusedItemID, equals: card.id)
                                    .accessibilityIdentifier("catalog_media_card")
                                    .contextMenu {
                                        Button {
                                            favorites.toggle(card)
                                        } label: {
                                            Label(isFav ? "Quitar de Favoritos" : "Añadir a Favoritos", systemImage: isFav ? "heart.slash" : "heart.fill")
                                        }
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .padding(.horizontal, 60)

                    if hasNextPage {
                        HStack {
                            Spacer()
                            Button {
                                guard !isLoading else { return }
                                Task { await loadMore() }
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        if isLoading {
                                            ProgressView()
                                        } else {
                                            Image(systemName: "plus.circle")
                                        }
                                    }
                                    .frame(width: 28, height: 28)
                                    Text(isLoading ? "Cargando página \(page + 1)…" : "Cargar más (Pág. \(page + 1))")
                                }
                                .frame(minWidth: 460)
                            }
                            .buttonStyle(.borderedProminent)
                            .id("hdbs_cat_load_more")
                            .focused($focusedItemID, equals: "hdbs_cat_load_more")
                            .accessibilityIdentifier("hdbs_cat_load_more")
                            Spacer()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 18)
                        .focusSection()
                    }
                }
            }
            .padding(.top, 52)
            .padding(.bottom, 90)
        }
        .scrollClipDisabled()
        .onChange(of: pendingFocusID) { _, targetID in
            guard let targetID else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                proxy.scrollTo(targetID, anchor: .center)
                try? await Task.sleep(for: .milliseconds(150))
                focusedItemID = targetID
                try? await Task.sleep(for: .milliseconds(80))
                if focusedItemID != targetID {
                    proxy.scrollTo(targetID, anchor: .center)
                    focusedItemID = targetID
                }
                pendingFocusID = nil
            }
        }
        }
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
        defer { isLoading = false }
        do {
            let res = try await HDBSClient.shared.fetchCatalog(
                genreSlug: selectedGenre,
                page: 1,
                javOnly: mode == .javs
            )
            items = res.items
            if genres.isEmpty && !res.genres.isEmpty {
                genres = res.genres
            }
            hasNextPage = res.hasNextPage
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !isLoading, hasNextPage else { return }
        isLoading = true
        defer { isLoading = false }
        let nextPage = page + 1
        if let res = try? await HDBSClient.shared.fetchCatalog(
            genreSlug: selectedGenre,
            page: nextPage,
            javOnly: mode == .javs
        ), !res.items.isEmpty {
            let seen = Set(items.map(\.id))
            let newItems = res.items.filter { !seen.contains($0.id) }
            items.append(contentsOf: newItems)
            hasNextPage = res.hasNextPage && !newItems.isEmpty
            page = nextPage
            pendingFocusID = newItems.first?.id ?? items.last?.id
        } else {
            hasNextPage = false
            pendingFocusID = items.last?.id
        }
    }
}
