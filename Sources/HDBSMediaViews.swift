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
    let onPlaybackError: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPlaybackError: onPlaybackError) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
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

        let player = AVPlayer(playerItem: item)
        context.coordinator.observe(item: item)
        controller.player = player
        controller.showsPlaybackControls = true
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.invalidate()
        uiViewController.player?.pause()
        uiViewController.player = nil
    }

    final class Coordinator: NSObject {
        private let onPlaybackError: (String) -> Void
        private var statusObs: NSKeyValueObservation?
        private var didNotifyError = false

        init(onPlaybackError: @escaping (String) -> Void) { self.onPlaybackError = onPlaybackError }

        func observe(item: AVPlayerItem) {
            statusObs = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
                guard let self, !self.didNotifyError else { return }
                if observed.status == .failed {
                    self.didNotifyError = true
                    let msg = observed.error?.localizedDescription ?? "No se pudo cargar el video."
                    DispatchQueue.main.async { self.onPlaybackError(msg) }
                }
            }
        }

        func invalidate() { statusObs?.invalidate(); statusObs = nil }
    }
}

struct HDBSFullScreenPlayerView: View {
    let stream: HDBSPlayableStream
    @Environment(\.dismiss) private var dismiss
    @State private var playerError: String?

    var body: some View {
        ZStack {
            HDBSNativePlayerController(stream: stream) { err in
                playerError = err
            }
            .ignoresSafeArea()

            if let playerError {
                ZStack {
                    Color.black.opacity(0.88).ignoresSafeArea()
                    VStack(spacing: 20) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 52))
                            .foregroundStyle(.orange)
                        Text("No se pudo reproducir este servidor")
                            .font(.title3.weight(.bold))
                        Text(playerError)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 640)
                        Button("Cerrar reproductor") { dismiss() }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(36)
                }
            }
        }
    }
}
