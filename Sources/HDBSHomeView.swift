import SwiftUI

struct HDBSHomeView: View {
    let onOpenMedia: (HDBSMediaCard) -> Void
    let onWatchEpisode: (HDBSEpisodeWatchRequest) -> Void

    @ObservedObject private var favorites = HDBSFavoritesStore.shared
    @ObservedObject private var history = HDBSHistoryStore.shared

    @State private var heroes: [HDBSBannerSlide] = []
    @State private var latestEpisodes: [HDBSMediaCard] = []
    @State private var javs: [HDBSMediaCard] = []
    @State private var recentSeries: [HDBSMediaCard] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                HStack(spacing: 14) {
                    Text("HentaiDBS")
                        .font(.title2.weight(.bold))
                    Text("hentaidbs.com")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08), in: Capsule())
                    Spacer()
                    Button {
                        Task { await loadHome(force: true) }
                    } label: {
                        Label("Actualizar", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 60)

                if isLoading && heroes.isEmpty && latestEpisodes.isEmpty {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Cargando estrenos de HentaiDBS…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 110)
                } else if let errorMessage, heroes.isEmpty && latestEpisodes.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 52))
                            .foregroundStyle(.orange)
                        Text(errorMessage)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 680)
                        Button("Reintentar") { Task { await loadHome(force: true) } }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                } else {
                    if !heroes.isEmpty {
                        heroShelf
                    }
                    if !history.items.isEmpty {
                        continueWatchingShelf
                    }
                    if !latestEpisodes.isEmpty {
                        mediaShelf(title: "Últimos episodios", cards: latestEpisodes)
                    }
                    if !javs.isEmpty {
                        mediaShelf(title: "JAVS", cards: javs)
                    }
                    if !recentSeries.isEmpty {
                        mediaShelf(title: "Hentai · Recientemente Agregados", cards: recentSeries)
                    }
                }
            }
            .padding(.top, 52)
            .padding(.bottom, 90)
        }
        .scrollClipDisabled()
        .task {
            if heroes.isEmpty && latestEpisodes.isEmpty {
                await loadHome(force: false)
            }
        }
    }

    private var heroShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Destacados")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 60)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 34) {
                    ForEach(heroes) { slide in
                        Button {
                            onOpenMedia(HDBSMediaCard(
                                slug: slide.slug,
                                title: slide.title,
                                url: slide.url,
                                posterURL: slide.backdropURL,
                                fallbackPosterURL: slide.fallbackBackdropURL,
                                isJAV: false,
                                isEpisodeItem: false
                            ))
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                HDBSRemoteImage(url: slide.backdropURL, fallbackURL: slide.fallbackBackdropURL) {
                                    LinearGradient(
                                        colors: [Color(red: 0.06, green: 0.18, blue: 0.18), Color(red: 0.04, green: 0.06, blue: 0.08)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                }
                                .frame(width: 920, height: 400)
                                .clipped()

                                LinearGradient(
                                    colors: [.clear, .black.opacity(0.45), .black.opacity(0.92)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )

                                VStack(alignment: .leading, spacing: 10) {
                                    Text(slide.title)
                                        .font(.title2.weight(.heavy))
                                        .lineLimit(1)
                                        .foregroundStyle(.white)

                                    if !slide.synopsis.isEmpty {
                                        Text(slide.synopsis)
                                            .font(.callout)
                                            .lineLimit(2)
                                            .foregroundStyle(.white.opacity(0.84))
                                            .frame(maxWidth: 780, alignment: .leading)
                                    }
                                }
                                .padding(28)
                            }
                            .frame(width: 920, height: 400)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(.card)
                        .accessibilityIdentifier("hero_slide_card")
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 16)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }

    private var continueWatchingShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Continuar viendo")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 60)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 30) {
                    ForEach(history.items.prefix(15)) { entry in
                        Button {
                            openContinueWatchingEntry(entry)
                        } label: {
                            let card = HDBSMediaCard(
                                slug: entry.episodeURL.lastPathComponent,
                                title: entry.episodeTitle,
                                url: entry.episodeURL,
                                posterURL: entry.thumbnailURL,
                                badgeLabel: "HISTORIAL",
                                isEpisodeItem: true
                            )
                            HDBSMediaTile(card: card, isFavorite: false, isWatched: true, width: 250, height: 350)
                        }
                        .buttonStyle(.card)
                        .contextMenu {
                            Button(role: .destructive) {
                                history.remove(entry)
                            } label: {
                                Label("Quitar de Continuar viendo", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 18)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }

    private func mediaShelf(title: String, cards: [HDBSMediaCard]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.title3.weight(.bold))
                .padding(.horizontal, 60)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 30) {
                    ForEach(cards) { card in
                        let isFav = favorites.contains(url: card.url)
                        Button {
                            handleCardTap(card)
                        } label: {
                            HDBSMediaTile(
                                card: card,
                                isFavorite: isFav,
                                isWatched: card.isEpisodeItem && history.isWatched(episodeURL: card.url),
                                width: 250,
                                height: 350
                            )
                        }
                        .buttonStyle(.card)
                        .accessibilityIdentifier("home_media_card")
                        .contextMenu {
                            if !card.isEpisodeItem {
                                Button {
                                    favorites.toggle(card)
                                } label: {
                                    Label(isFav ? "Quitar de Favoritos" : "Añadir a Favoritos", systemImage: isFav ? "heart.slash" : "heart.fill")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 18)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }

    private func openContinueWatchingEntry(_ entry: HDBSWatchHistoryItem) {
        if let seriesURL = entry.seriesURL {
            onOpenMedia(HDBSMediaCard(
                slug: seriesURL.lastPathComponent,
                title: entry.seriesTitle,
                url: seriesURL,
                posterURL: entry.thumbnailURL,
                isEpisodeItem: false
            ))
            return
        }
        Task {
            if let ctx = try? await HDBSClient.shared.fetchEpisodeContext(
                episodeURL: entry.episodeURL,
                knownSeriesPoster: entry.thumbnailURL,
                knownSeriesTitle: entry.seriesTitle
            ), let seriesURL = ctx.seriesURL {
                onOpenMedia(HDBSMediaCard(
                    slug: seriesURL.lastPathComponent,
                    title: ctx.seriesTitle,
                    url: seriesURL,
                    posterURL: ctx.thumbnailURL ?? entry.thumbnailURL,
                    isEpisodeItem: false
                ))
            } else {
                onWatchEpisode(HDBSEpisodeWatchRequest(
                    episodeTitle: entry.episodeTitle,
                    episodeURL: entry.episodeURL,
                    seriesTitle: entry.seriesTitle,
                    seriesURL: entry.seriesURL,
                    thumbnailURL: entry.thumbnailURL
                ))
            }
        }
    }

    private func handleCardTap(_ card: HDBSMediaCard) {
        if card.isEpisodeItem {
            Task {
                if let ctx = try? await HDBSClient.shared.fetchEpisodeContext(
                    episodeURL: card.url,
                    knownSeriesPoster: card.posterURL,
                    knownSeriesTitle: card.title
                ), let seriesURL = ctx.seriesURL {
                    onOpenMedia(HDBSMediaCard(
                        slug: seriesURL.lastPathComponent,
                        title: ctx.seriesTitle,
                        url: seriesURL,
                        posterURL: ctx.thumbnailURL ?? card.posterURL,
                        fallbackPosterURL: card.fallbackPosterURL,
                        badgeLabel: nil,
                        subtitleLabel: card.subtitleLabel,
                        isJAV: card.isJAV,
                        isEpisodeItem: false
                    ))
                } else {
                    onWatchEpisode(HDBSEpisodeWatchRequest(
                        episodeTitle: "\(card.title) · \(card.badgeLabel ?? "Episodio")",
                        episodeURL: card.url,
                        seriesTitle: card.title,
                        seriesURL: nil,
                        thumbnailURL: card.posterURL
                    ))
                }
            }
        } else {
            onOpenMedia(card)
        }
    }

    private func loadHome(force: Bool) async {
        if isLoading && !force { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let payload = try await HDBSClient.shared.fetchHome()
            heroes = payload.heroes
            latestEpisodes = payload.latestEpisodes
            javs = payload.javs
            recentSeries = payload.recentSeries
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
