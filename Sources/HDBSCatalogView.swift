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

    private let columns = [
        GridItem(.adaptive(minimum: 250, maximum: 290), spacing: 34)
    ]

    var body: some View {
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
                    LazyVGrid(columns: columns, spacing: 42) {
                        ForEach(items) { card in
                            let isFav = favorites.contains(url: card.url)
                            Button {
                                onOpenMedia(card)
                            } label: {
                                HDBSMediaTile(card: card, isFavorite: isFav, width: 250, height: 350)
                            }
                            .buttonStyle(.card)
                            .accessibilityIdentifier("catalog_media_card")
                            .contextMenu {
                                Button {
                                    favorites.toggle(card)
                                } label: {
                                    Label(isFav ? "Quitar de Favoritos" : "Añadir a Favoritos", systemImage: isFav ? "heart.slash" : "heart.fill")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 60)

                    if hasNextPage {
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
            .padding(.top, 52)
            .padding(.bottom, 90)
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
            items.append(contentsOf: res.items.filter { !seen.contains($0.id) })
            hasNextPage = res.hasNextPage
            page = nextPage
        }
    }
}
