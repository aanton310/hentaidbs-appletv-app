import SwiftUI

struct HDBSDetailView: View {
    let seedCard: HDBSMediaCard

    @ObservedObject private var favorites = HDBSFavoritesStore.shared
    @ObservedObject private var history = HDBSHistoryStore.shared

    @State private var detail: HDBSSeriesDetail?
    @State private var currentURL: URL
    @State private var isLoading = true
    @State private var errorMessage: String?

    @State private var isResolvingStream = false
    @State private var activeStream: HDBSPlayableStream?
    @State private var streamError: String?
    @FocusState private var isPrimaryButtonFocused: Bool

    private let episodeColumns = [
        GridItem(.adaptive(minimum: 340, maximum: 400), spacing: 30)
    ]

    init(seedCard: HDBSMediaCard) {
        self.seedCard = seedCard
        self._currentURL = State(initialValue: seedCard.url)
    }

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    headerBanner
                        .padding(.horizontal, 60)

                    if let streamError {
                        Text(streamError)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 60)
                    }

                    if isLoading && detail == nil {
                        HStack(spacing: 14) {
                            ProgressView()
                            Text("Cargando contenido…")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 60)
                    } else if let errorMessage, detail == nil {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(errorMessage).foregroundStyle(.orange)
                            Button("Reintentar") { Task { await loadDetail() } }
                                .buttonStyle(.borderedProminent)
                        }
                        .padding(.horizontal, 60)
                    } else if let detail {
                        if !detail.seasons.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(detail.seasons) { season in
                                        Button(season.title) {
                                            currentURL = season.url
                                            Task { await loadDetail() }
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(season.isSelected ? Color.accentColor : Color.white.opacity(0.14))
                                    }
                                }
                                .padding(.horizontal, 60)
                            }
                            .scrollClipDisabled()
                            .focusSection()
                        }

                        if !detail.directServers.isEmpty {
                            directJAVSection(detail)
                        } else if !detail.episodes.isEmpty {
                            episodesSection(detail)
                        } else {
                            Text("No se encontraron episodios disponibles todavía.")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 60)
                        }
                    }
                }
                .padding(.top, 46)
                .padding(.bottom, 90)
            }
            .scrollClipDisabled()

            if isResolvingStream {
                ZStack {
                    Color.black.opacity(0.76).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Extrayendo video sin anuncios…")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .padding(40)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
        }
        .task {
            await loadDetail()
        }
        .fullScreenCover(item: $activeStream) { stream in
            HDBSFullScreenPlayerView(stream: stream, episodeList: detail?.episodes ?? [])
        }
        .onChange(of: activeStream == nil) { _, isNil in
            if isNil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    isPrimaryButtonFocused = true
                }
            }
        }
    }

    private func resumeEpisode(in detail: HDBSSeriesDetail?) -> HDBSEpisodeItem? {
        guard let detail else { return nil }
        if let entry = history.items.first(where: { $0.seriesURL == detail.url }) {
            if let match = detail.episodes.first(where: { $0.url == entry.episodeURL }) {
                return match
            }
        }
        return detail.episodes.first(where: { history.isWatched(episodeURL: $0.url) })
    }

    private var headerBanner: some View {
        let poster = detail?.posterURL ?? seedCard.posterURL
        let title = detail?.title ?? seedCard.title
        let isFav = favorites.contains(url: seedCard.url)

        return HStack(alignment: .top, spacing: 36) {
            HDBSRemoteImage(url: poster, fallbackURL: detail?.coverURL) {
                ZStack {
                    Color(red: 0.08, green: 0.16, blue: 0.16)
                    Image(systemName: "film")
                        .font(.system(size: 46))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .frame(width: 260, height: 375)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            }

            VStack(alignment: .leading, spacing: 14) {
                Text(title)
                    .font(.largeTitle.weight(.bold))
                    .lineLimit(2)

                HStack(spacing: 10) {
                    if let status = detail?.status, !status.isEmpty {
                        pill(status, color: Color.accentColor, fg: .black)
                    }
                    if seedCard.isJAV || detail?.isJAV == true {
                        pill("JAV", color: Color.accentColor.opacity(0.9), fg: .black)
                    }
                    if let epCount = detail?.episodeCountText, !epCount.isEmpty {
                        pill(epCount, color: .white.opacity(0.16), fg: .white)
                    }
                }

                if let genres = detail?.genres, !genres.isEmpty {
                    Text(genres.joined(separator: " · "))
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }

                if let synopsis = detail?.synopsis {
                    Text(synopsis)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(5)
                        .frame(maxWidth: 860, alignment: .leading)
                }

                HStack(spacing: 16) {
                    if let resumeEp = resumeEpisode(in: detail) {
                        Button {
                            Task { await playEpisode(resumeEp) }
                        } label: {
                            Label("Continuar \(resumeEp.numberLabel)", systemImage: "play.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .focused($isPrimaryButtonFocused)
                    }

                    if let first = detail?.episodes.first {
                        Button {
                            Task { await playEpisode(first) }
                        } label: {
                            Label("Ver \(first.numberLabel)", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(resumeEpisode(in: detail) == nil ? Color.accentColor : Color.white.opacity(0.18))
                        .focused($isPrimaryButtonFocused, equals: resumeEpisode(in: detail) == nil)
                    }

                    Button {
                        favorites.toggle(detail?.toCard() ?? seedCard)
                    } label: {
                        Label(isFav ? "En Favoritos" : "Guardar Favorito", systemImage: isFav ? "heart.fill" : "heart")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.top, 6)
            }
            Spacer()
        }
        .focusSection()
    }

    private func directJAVSection(_ detail: HDBSSeriesDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Servidores disponibles")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 60)

            HStack(spacing: 16) {
                ForEach(detail.directServers.filter(\.isNativelySupported)) { srv in
                    Button {
                        Task { await playDirectServer(srv, detail: detail) }
                    } label: {
                        Label("\(srv.serverName) (\(srv.language))", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("detail_episode_button")
                }
            }
            .padding(.horizontal, 60)
        }
    }

    private func episodesSection(_ detail: HDBSSeriesDetail) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Episodios (\(detail.episodes.count))")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 60)

            LazyVGrid(columns: episodeColumns, spacing: 30) {
                ForEach(detail.episodes) { ep in
                    let watched = history.isWatched(episodeURL: ep.url)
                    Button {
                        Task { await playEpisode(ep) }
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            ZStack(alignment: .bottomLeading) {
                                HDBSRemoteImage(url: ep.thumbnailURL, fallbackURL: detail.posterURL) {
                                    Color(red: 0.08, green: 0.16, blue: 0.16)
                                }
                                .frame(width: 340, height: 192)
                                .clipped()

                                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)

                                HStack {
                                    Text(ep.numberLabel)
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(.black.opacity(0.82), in: Capsule())
                                        .foregroundStyle(.white)
                                    Spacer()
                                    if watched {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.green)
                                    }
                                }
                                .padding(12)
                            }
                            .frame(width: 340, height: 192)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                            Text(ep.title)
                                .font(.headline.weight(.semibold))
                                .lineLimit(1)
                                .frame(width: 340, alignment: .leading)
                        }
                    }
                    .buttonStyle(.card)
                    .accessibilityIdentifier("detail_episode_button")
                }
            }
            .padding(.horizontal, 60)
        }
    }

    private func pill(_ text: String, color: Color, fg: Color) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(color, in: Capsule())
            .foregroundStyle(fg)
    }

    private func loadDetail() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            detail = try await HDBSClient.shared.fetchSeriesDetail(url: currentURL, isJAV: seedCard.isJAV)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func playEpisode(_ ep: HDBSEpisodeItem) async {
        isResolvingStream = true
        streamError = nil
        defer { isResolvingStream = false }
        let thumb = ep.thumbnailURL ?? detail?.posterURL ?? seedCard.posterURL
        let seriesTitle = detail?.title ?? seedCard.title
        do {
            let ctx = try await HDBSClient.shared.fetchEpisodeContext(
                episodeURL: ep.url,
                knownSeriesPoster: thumb,
                knownSeriesTitle: seriesTitle
            )
            var stream = try await HDBSClient.shared.resolveStream(from: ctx, preferredServerId: nil)
            stream.episodeURL = ep.url
            stream.seriesURL = detail?.url ?? seedCard.url
            stream.thumbnailURL = thumb
            if let htmlNextURL = ctx.nextEpisodeURL {
                stream.nextEpisode = HDBSNextEpisodeInfo(
                    episodeTitle: ctx.nextEpisodeTitle ?? "Siguiente episodio",
                    episodeURL: htmlNextURL,
                    seriesTitle: seriesTitle,
                    seriesURL: detail?.url ?? seedCard.url,
                    thumbnailURL: thumb
                )
            } else if let list = detail?.episodes {
                stream.nextEpisode = HDBSFullScreenPlayerView.resolveNextFromList(
                    currentEpisodeURL: ep.url,
                    in: list,
                    seriesTitle: seriesTitle,
                    seriesURL: detail?.url ?? seedCard.url,
                    thumbnailURL: thumb
                )
            }
            history.record(
                episodeTitle: "\(seriesTitle) · \(ep.numberLabel)",
                episodeURL: ep.url,
                seriesTitle: seriesTitle,
                seriesURL: detail?.url ?? seedCard.url,
                thumbnailURL: thumb
            )
            activeStream = stream
        } catch {
            streamError = error.localizedDescription
        }
    }

    private func playDirectServer(_ srv: HDBSServerOption, detail: HDBSSeriesDetail) async {
        isResolvingStream = true
        streamError = nil
        defer { isResolvingStream = false }
        let ctx = HDBSEpisodePlaybackContext(
            episodeTitle: detail.title,
            episodeURL: detail.url,
            seriesTitle: detail.title,
            seriesURL: detail.url,
            thumbnailURL: detail.posterURL ?? seedCard.posterURL,
            servers: detail.directServers,
            nextEpisodeURL: nil,
            nextEpisodeTitle: nil
        )
        do {
            let stream = try await HDBSClient.shared.resolveStream(from: ctx, preferredServerId: srv.id)
            history.record(
                episodeTitle: detail.title,
                episodeURL: detail.url,
                seriesTitle: detail.title,
                seriesURL: detail.url,
                thumbnailURL: detail.posterURL ?? seedCard.posterURL
            )
            activeStream = stream
        } catch {
            streamError = error.localizedDescription
        }
    }
}

struct HDBSEpisodePlayerEntryView: View {
    let request: HDBSEpisodeWatchRequest
    let onOpenSeries: (HDBSMediaCard) -> Void

    @ObservedObject private var history = HDBSHistoryStore.shared

    @State private var context: HDBSEpisodePlaybackContext?
    @State private var isLoading = true
    @State private var isResolving = false
    @State private var activeStream: HDBSPlayableStream?
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let context {
                        HStack(alignment: .top, spacing: 34) {
                            HDBSRemoteImage(url: context.thumbnailURL ?? request.thumbnailURL) {
                                ZStack {
                                    Color(red: 0.08, green: 0.16, blue: 0.16)
                                    Image(systemName: "play.tv").font(.system(size: 46))
                                }
                            }
                            .frame(width: 250, height: 355)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                            VStack(alignment: .leading, spacing: 14) {
                                Text(context.seriesTitle)
                                    .font(.headline)
                                    .foregroundStyle(Color.accentColor)
                                Text(context.episodeTitle)
                                    .font(.largeTitle.weight(.bold))

                                Text("Selecciona un servidor para reproducir sin anuncios:")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 14) {
                                        ForEach(context.servers.filter(\.isNativelySupported)) { srv in
                                            Button {
                                                Task { await playServer(srv.id) }
                                            } label: {
                                                Label(srv.serverName, systemImage: "play.fill")
                                            }
                                            .buttonStyle(.borderedProminent)
                                        }
                                    }
                                    .padding(.vertical, 6)
                                }
                                .scrollClipDisabled()

                                if let seriesURL = context.seriesURL {
                                    Button {
                                        onOpenSeries(HDBSMediaCard(
                                            slug: seriesURL.lastPathComponent,
                                            title: context.seriesTitle,
                                            url: seriesURL,
                                            posterURL: context.thumbnailURL ?? request.thumbnailURL,
                                            isJAV: false,
                                            isEpisodeItem: false
                                        ))
                                    } label: {
                                        Label("Ver todos los episodios", systemImage: "list.bullet")
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 60)
                    } else if isLoading {
                        VStack(spacing: 16) {
                            ProgressView().scaleEffect(1.4)
                            Text("Cargando opciones del episodio…")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 110)
                    } else if let errorMessage {
                        VStack(spacing: 16) {
                            Text(errorMessage).font(.headline).foregroundStyle(.orange)
                            Button("Reintentar") { Task { await loadAndAutoPlay() } }
                                .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 100)
                    }
                }
                .padding(.top, 52)
                .padding(.bottom, 90)
            }

            if isResolving {
                ZStack {
                    Color.black.opacity(0.75).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Conectando con el servidor…")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .padding(40)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
        }
        .task {
            await loadAndAutoPlay()
        }
        .fullScreenCover(item: $activeStream) { stream in
            HDBSFullScreenPlayerView(stream: stream, episodeList: [])
        }
    }

    private func loadAndAutoPlay() async {
        isLoading = true
        errorMessage = nil
        do {
            let ctx = try await HDBSClient.shared.fetchEpisodeContext(
                episodeURL: request.episodeURL,
                knownSeriesPoster: request.thumbnailURL,
                knownSeriesTitle: request.seriesTitle
            )
            context = ctx
            isLoading = false
            await playServer(nil)
        } catch {
            isLoading = false
            errorMessage = error.localizedDescription
        }
    }

    private func playServer(_ id: String?) async {
        guard let ctx = context else { return }
        isResolving = true
        errorMessage = nil
        defer { isResolving = false }
        do {
            var stream = try await HDBSClient.shared.resolveStream(from: ctx, preferredServerId: id)
            stream.episodeURL = request.episodeURL
            stream.seriesURL = ctx.seriesURL ?? request.seriesURL
            stream.thumbnailURL = ctx.thumbnailURL ?? request.thumbnailURL
            if let htmlNextURL = ctx.nextEpisodeURL {
                stream.nextEpisode = HDBSNextEpisodeInfo(
                    episodeTitle: ctx.nextEpisodeTitle ?? "Siguiente episodio",
                    episodeURL: htmlNextURL,
                    seriesTitle: ctx.seriesTitle,
                    seriesURL: ctx.seriesURL ?? request.seriesURL,
                    thumbnailURL: ctx.thumbnailURL ?? request.thumbnailURL
                )
            }
            history.record(
                episodeTitle: request.episodeTitle,
                episodeURL: request.episodeURL,
                seriesTitle: ctx.seriesTitle,
                seriesURL: ctx.seriesURL ?? request.seriesURL,
                thumbnailURL: ctx.thumbnailURL ?? request.thumbnailURL
            )
            activeStream = stream
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
