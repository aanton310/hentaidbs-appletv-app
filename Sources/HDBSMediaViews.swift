import AVFoundation
import AVKit
import SwiftUI
import UIKit

actor HDBSImageLoader {
    static let shared = HDBSImageLoader()

    private let cache = NSCache<NSURL, UIImage>()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]
    private let session: URLSession

    private init() {
        cache.countLimit = 350
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.urlCache = URLCache(memoryCapacity: 64 * 1024 * 1024, diskCapacity: 256 * 1024 * 1024)
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            "Referer": "https://hentaidbs.com/",
            "Origin": "https://hentaidbs.com",
            "Accept": "image/avif,image/webp,image/apng,image/*,*/*;q=0.8"
        ]
        self.session = URLSession(configuration: cfg)
    }

    func cachedImage(for urls: [URL]) -> (URL, UIImage)? {
        for url in urls {
            if let hit = cache.object(forKey: url as NSURL) { return (url, hit) }
        }
        return nil
    }

    func image(for urls: [URL]) async -> (URL, UIImage)? {
        for url in urls {
            if let hit = cache.object(forKey: url as NSURL) { return (url, hit) }
            if let loaded = await fetchSingle(url: url) { return (url, loaded) }
        }
        return nil
    }

    private func fetchSingle(url: URL) async -> UIImage? {
        if let existing = inFlight[url] { return await existing.value }

        let task = Task<UIImage?, Never> {
            let referer = (url.host ?? "").contains("hentaila.com") ? "https://hentaila.com/" : "https://hentaidbs.com/"
            var req = URLRequest(url: url)
            req.setValue(referer, forHTTPHeaderField: "Referer")
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let uiImage = UIImage(data: data) else {
                return nil
            }
            return uiImage
        }

        inFlight[url] = task
        let loaded = await task.value
        inFlight[url] = nil
        if let loaded { cache.setObject(loaded, forKey: url as NSURL) }
        return loaded
    }
}

struct HDBSRemoteImage<Placeholder: View>: View {
    let url: URL?
    let fallbackURL: URL?
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var image: UIImage?
    @State private var loadedURL: URL?

    init(
        url: URL?,
        fallbackURL: URL? = nil,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.url = url
        self.fallbackURL = fallbackURL
        self.placeholder = placeholder
    }

    private var candidateURLs: [URL] {
        var list: [URL] = []
        if let url { list.append(url) }
        if let fallbackURL, !list.contains(fallbackURL) { list.append(fallbackURL) }
        return list
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: "\(url?.absoluteString ?? "")|\(fallbackURL?.absoluteString ?? "")") {
            let candidates = candidateURLs
            guard !candidates.isEmpty else {
                image = nil
                loadedURL = nil
                return
            }
            if let loadedURL, candidates.contains(loadedURL), image != nil { return }
            if let (hitURL, hitImg) = await HDBSImageLoader.shared.cachedImage(for: candidates) {
                image = hitImg
                loadedURL = hitURL
                return
            }
            image = nil
            if let (fetchedURL, fetchedImg) = await HDBSImageLoader.shared.image(for: candidates) {
                guard !Task.isCancelled else { return }
                image = fetchedImg
                loadedURL = fetchedURL
            }
        }
    }
}

struct HDBSMediaTile: View {
    let card: HDBSMediaCard
    var isFavorite: Bool = false
    var isWatched: Bool = false
    var width: CGFloat = 250
    var height: CGFloat = 355

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                HDBSRemoteImage(url: card.posterURL, fallbackURL: card.fallbackPosterURL) {
                    ZStack {
                        LinearGradient(
                            colors: [Color(red: 0.08, green: 0.16, blue: 0.16), Color(red: 0.05, green: 0.07, blue: 0.09)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 38))
                            .foregroundStyle(Color.accentColor.opacity(0.6))
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)

                VStack {
                    HStack {
                        if let badge = card.badgeLabel, !badge.isEmpty {
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(badge == "JAV" ? Color.accentColor : Color.black.opacity(0.78), in: Capsule())
                                .foregroundStyle(badge == "JAV" ? .black : .white)
                        }
                        Spacer()
                        if isFavorite {
                            Image(systemName: "heart.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                                .padding(6)
                                .background(.black.opacity(0.65), in: Circle())
                        }
                        if isWatched {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                                .padding(6)
                                .background(.black.opacity(0.65), in: Circle())
                        }
                    }
                    Spacer()
                }
                .padding(12)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            }

            Text(card.title)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, height: 50, alignment: .topLeading)
                .foregroundStyle(.primary)
        }
    }
}

struct HDBSNativePlayerController: UIViewControllerRepresentable {
    let stream: HDBSPlayableStream
    let nextEpisodeTitle: String?
    let onSelectNextEpisode: (() -> Void)?
    let onPlaybackFinished: (() -> Void)?
    let onPlaybackError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onSelectNextEpisode: onSelectNextEpisode,
            onPlaybackFinished: onPlaybackFinished,
            onPlaybackError: onPlaybackError
        )
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.showsPlaybackControls = true
        load(stream: stream, nextTitle: nextEpisodeTitle, into: controller, coordinator: context.coordinator, autoplay: true)
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        context.coordinator.onSelectNextEpisode = onSelectNextEpisode
        context.coordinator.onPlaybackFinished = onPlaybackFinished
        if context.coordinator.currentStreamID != stream.id {
            load(stream: stream, nextTitle: nextEpisodeTitle, into: uiViewController, coordinator: context.coordinator, autoplay: true)
        } else {
            updateTransportItems(on: uiViewController, nextTitle: nextEpisodeTitle, coordinator: context.coordinator)
        }
    }

    private func load(
        stream: HDBSPlayableStream,
        nextTitle: String?,
        into controller: AVPlayerViewController,
        coordinator: Coordinator,
        autoplay: Bool
    ) {
        coordinator.currentStreamID = stream.id
        coordinator.invalidate()

        let options: [String: Any] = stream.headers.isEmpty ? [:] : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
        let asset = AVURLAsset(url: stream.streamURL, options: options)
        let item = AVPlayerItem(asset: asset)

        let titleMeta = AVMutableMetadataItem()
        titleMeta.identifier = .commonIdentifierTitle
        titleMeta.value = stream.title as NSString
        let subMeta = AVMutableMetadataItem()
        subMeta.identifier = .commonIdentifierDescription
        subMeta.value = stream.subtitle as NSString
        item.externalMetadata = [titleMeta, subMeta]

        let player = controller.player ?? AVPlayer()
        player.replaceCurrentItem(with: item)
        coordinator.observe(item: item)
        if controller.player == nil {
            controller.player = player
        }
        updateTransportItems(on: controller, nextTitle: nextTitle, coordinator: coordinator)
        if autoplay {
            player.play()
        }
    }

    private func updateTransportItems(
        on controller: AVPlayerViewController,
        nextTitle: String?,
        coordinator: Coordinator
    ) {
        if let nextTitle {
            let action = UIAction(
                title: "Siguiente episodio",
                subtitle: nextTitle,
                image: UIImage(systemName: "forward.end.fill")
            ) { _ in
                DispatchQueue.main.async {
                    coordinator.onSelectNextEpisode?()
                }
            }
            controller.transportBarCustomMenuItems = [action]
        } else {
            controller.transportBarCustomMenuItems = []
        }
    }

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.invalidate()
        uiViewController.player?.pause()
        uiViewController.player = nil
    }

    final class Coordinator: NSObject {
        var currentStreamID: String = ""
        var onSelectNextEpisode: (() -> Void)?
        var onPlaybackFinished: (() -> Void)?
        private let onPlaybackError: (String) -> Void
        private var statusObs: NSKeyValueObservation?
        private var endObs: NSObjectProtocol?
        private var didNotifyError = false

        init(
            onSelectNextEpisode: (() -> Void)?,
            onPlaybackFinished: (() -> Void)?,
            onPlaybackError: @escaping (String) -> Void
        ) {
            self.onSelectNextEpisode = onSelectNextEpisode
            self.onPlaybackFinished = onPlaybackFinished
            self.onPlaybackError = onPlaybackError
        }

        func observe(item: AVPlayerItem) {
            didNotifyError = false
            statusObs = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
                guard let self, !self.didNotifyError else { return }
                if observed.status == .failed {
                    self.didNotifyError = true
                    let msg = observed.error?.localizedDescription ?? "No se pudo cargar el video."
                    DispatchQueue.main.async { self.onPlaybackError(msg) }
                }
            }
            endObs = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                self?.onPlaybackFinished?()
            }
        }

        func invalidate() {
            statusObs?.invalidate()
            statusObs = nil
            if let endObs {
                NotificationCenter.default.removeObserver(endObs)
                self.endObs = nil
            }
        }
    }
}

struct HDBSFullScreenPlayerView: View {
    let initialStream: HDBSPlayableStream
    var episodeList: [HDBSEpisodeItem] = []

    @Environment(\.dismiss) private var dismiss
    @State private var currentStream: HDBSPlayableStream
    @State private var isLoadingNext = false
    @State private var showUpNextOverlay = false
    @State private var playerError: String?

    init(stream: HDBSPlayableStream, episodeList: [HDBSEpisodeItem] = []) {
        self.initialStream = stream
        self.episodeList = episodeList
        self._currentStream = State(initialValue: stream)
    }

    private var activeNextEpisode: HDBSNextEpisodeInfo? {
        if let direct = currentStream.nextEpisode {
            return direct
        }
        guard let currentURL = currentStream.episodeURL, !episodeList.isEmpty else { return nil }
        return Self.resolveNextFromList(
            currentEpisodeURL: currentURL,
            in: episodeList,
            seriesTitle: currentStream.title,
            seriesURL: currentStream.seriesURL,
            thumbnailURL: currentStream.thumbnailURL
        )
    }

    static func resolveNextFromList(
        currentEpisodeURL: URL,
        in list: [HDBSEpisodeItem],
        seriesTitle: String,
        seriesURL: URL?,
        thumbnailURL: URL?
    ) -> HDBSNextEpisodeInfo? {
        guard let idx = list.firstIndex(where: { $0.url == currentEpisodeURL }) else { return nil }
        let isDescending = list.count >= 2 && (extractEpNumber(list.first?.numberLabel) ?? 0) > (extractEpNumber(list.last?.numberLabel) ?? 0)
        let nextIdx = isDescending ? (idx - 1) : (idx + 1)
        guard list.indices.contains(nextIdx) else { return nil }
        let nextEp = list[nextIdx]
        return HDBSNextEpisodeInfo(
            episodeTitle: "\(seriesTitle) · \(nextEp.numberLabel)",
            episodeURL: nextEp.url,
            seriesTitle: seriesTitle,
            seriesURL: seriesURL,
            thumbnailURL: nextEp.thumbnailURL ?? thumbnailURL
        )
    }

    private static func extractEpNumber(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let digits = raw.components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted).joined()
        return Double(digits)
    }

    var body: some View {
        ZStack {
            HDBSNativePlayerController(
                stream: currentStream,
                nextEpisodeTitle: activeNextEpisode?.episodeTitle,
                onSelectNextEpisode: {
                    Task { await playNextEpisode() }
                },
                onPlaybackFinished: {
                    if activeNextEpisode != nil {
                        Task { await playNextEpisode() }
                    }
                },
                onPlaybackError: { err in
                    playerError = err
                }
            )
            .ignoresSafeArea()

            if isLoadingNext {
                ZStack {
                    Color.black.opacity(0.75).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Cargando siguiente episodio…")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .padding(40)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }

            if showUpNextOverlay, let nextEp = activeNextEpisode {
                ZStack {
                    Color.black.opacity(0.84).ignoresSafeArea()
                    VStack(spacing: 22) {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(Color.accentColor)
                        Text("Siguiente episodio")
                            .font(.title2.weight(.bold))
                        Text(nextEp.episodeTitle)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 18) {
                            Button {
                                showUpNextOverlay = false
                                Task { await playNextEpisode() }
                            } label: {
                                Label("Reproducir siguiente", systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("player_next_episode_button")

                            Button("Cerrar reproductor") {
                                dismiss()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(42)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            }

            if let errorText = playerError {
                ZStack {
                    Color.black.opacity(0.88).ignoresSafeArea()
                    VStack(spacing: 20) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 52))
                            .foregroundStyle(.orange)
                        Text("No se pudo reproducir este servidor")
                            .font(.title3.weight(.bold))
                        Text(errorText)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 640)
                        HStack(spacing: 16) {
                            if activeNextEpisode != nil {
                                Button("Siguiente episodio") {
                                    playerError = nil
                                    Task { await playNextEpisode() }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            Button("Cerrar reproductor") { dismiss() }
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(36)
                }
            }
        }
        .onExitCommand {
            dismiss()
        }
    }

    private func playNextEpisode() async {
        guard !isLoadingNext, let nextEp = activeNextEpisode else { return }
        isLoadingNext = true
        showUpNextOverlay = false
        playerError = nil
        defer { isLoadingNext = false }
        do {
            let ctx = try await HDBSClient.shared.fetchEpisodeContext(
                episodeURL: nextEp.episodeURL,
                knownSeriesPoster: nextEp.thumbnailURL,
                knownSeriesTitle: nextEp.seriesTitle
            )
            var nextStream = try await HDBSClient.shared.resolveStream(from: ctx, preferredServerId: nil)
            nextStream.episodeURL = nextEp.episodeURL
            nextStream.seriesURL = ctx.seriesURL ?? nextEp.seriesURL
            nextStream.thumbnailURL = ctx.thumbnailURL ?? nextEp.thumbnailURL
            if let htmlNextURL = ctx.nextEpisodeURL {
                nextStream.nextEpisode = HDBSNextEpisodeInfo(
                    episodeTitle: ctx.nextEpisodeTitle ?? "Siguiente episodio",
                    episodeURL: htmlNextURL,
                    seriesTitle: ctx.seriesTitle,
                    seriesURL: ctx.seriesURL ?? nextEp.seriesURL,
                    thumbnailURL: ctx.thumbnailURL ?? nextEp.thumbnailURL
                )
            } else if !episodeList.isEmpty {
                nextStream.nextEpisode = Self.resolveNextFromList(
                    currentEpisodeURL: nextEp.episodeURL,
                    in: episodeList,
                    seriesTitle: ctx.seriesTitle,
                    seriesURL: ctx.seriesURL ?? nextEp.seriesURL,
                    thumbnailURL: ctx.thumbnailURL ?? nextEp.thumbnailURL
                )
            }
            HDBSHistoryStore.shared.record(
                episodeTitle: nextEp.episodeTitle,
                episodeURL: nextEp.episodeURL,
                seriesTitle: ctx.seriesTitle,
                seriesURL: ctx.seriesURL ?? nextEp.seriesURL,
                thumbnailURL: ctx.thumbnailURL ?? nextEp.thumbnailURL
            )
            currentStream = nextStream
        } catch {
            playerError = error.localizedDescription
        }
    }
}
