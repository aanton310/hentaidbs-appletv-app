import Foundation

struct HDBSMediaCard: Identifiable, Hashable, Codable {
    let id: String
    let slug: String
    let title: String
    let url: URL
    let posterURL: URL?
    let fallbackPosterURL: URL?
    let badgeLabel: String?
    let subtitleLabel: String?
    let isJAV: Bool
    let isEpisodeItem: Bool

    init(
        slug: String,
        title: String,
        url: URL,
        posterURL: URL?,
        fallbackPosterURL: URL? = nil,
        badgeLabel: String? = nil,
        subtitleLabel: String? = nil,
        isJAV: Bool = false,
        isEpisodeItem: Bool = false
    ) {
        self.id = url.absoluteString
        self.slug = slug
        self.title = title
        self.url = url
        self.posterURL = posterURL
        self.fallbackPosterURL = fallbackPosterURL
        self.badgeLabel = badgeLabel
        self.subtitleLabel = subtitleLabel
        self.isJAV = isJAV
        self.isEpisodeItem = isEpisodeItem
    }
}

struct HDBSBannerSlide: Identifiable, Hashable {
    let id: String
    let slug: String
    let title: String
    let synopsis: String
    let url: URL
    let backdropURL: URL?
    let fallbackBackdropURL: URL?
}

struct HDBSGenreOption: Identifiable, Hashable {
    let id: String
    let slug: String
    let name: String
}

struct HDBSSeasonOption: Identifiable, Hashable {
    let id: String
    let title: String
    let url: URL
    let isSelected: Bool
}

struct HDBSEpisodeItem: Identifiable, Hashable, Codable {
    let id: String
    let numberLabel: String
    let title: String
    let url: URL
    let thumbnailURL: URL?
}

struct HDBSServerOption: Identifiable, Hashable {
    let id: String
    let language: String
    let serverName: String
    let serverURL: URL
    let isDirectVideo: Bool

    var isNativelySupported: Bool {
        if isDirectVideo { return true }
        let host = (serverURL.host ?? "").lowercased()
        let name = serverName.lowercased()
        if host.contains("byse") || serverURL.path.hasPrefix("/e/") || host.contains("dotanborito") || name == "vip" || host.contains("voe") || host.contains("ghbrisk") || name.contains("streamwish") || host.contains("ryderjet") || name.contains("vidhide") || host.contains("yourupload") || host.contains("mp4upload") {
            return true
        }
        return !host.contains("mega.nz")
    }
}

struct HDBSSeriesDetail: Hashable {
    let slug: String
    let title: String
    let url: URL
    let posterURL: URL?
    let coverURL: URL?
    let status: String?
    let synopsis: String
    let episodeCountText: String?
    let genres: [String]
    let seasons: [HDBSSeasonOption]
    let episodes: [HDBSEpisodeItem]
    let directServers: [HDBSServerOption]
    let isJAV: Bool

    func toCard() -> HDBSMediaCard {
        HDBSMediaCard(
            slug: slug,
            title: title,
            url: url,
            posterURL: posterURL ?? coverURL,
            fallbackPosterURL: coverURL,
            badgeLabel: isJAV ? "JAV" : status,
            isJAV: isJAV,
            isEpisodeItem: false
        )
    }
}

struct HDBSEpisodePlaybackContext: Hashable {
    let episodeTitle: String
    let episodeURL: URL
    let seriesTitle: String
    let seriesURL: URL?
    let thumbnailURL: URL?
    let servers: [HDBSServerOption]
    let nextEpisodeURL: URL?
    let nextEpisodeTitle: String?
}

struct HDBSNextEpisodeInfo: Hashable {
    let episodeTitle: String
    let episodeURL: URL
    let seriesTitle: String
    let seriesURL: URL?
    let thumbnailURL: URL?
}

struct HDBSPlayableStream: Identifiable, Hashable {
    let id: String
    let streamURL: URL
    let headers: [String: String]
    let serverName: String
    let title: String
    let subtitle: String
    var episodeURL: URL?
    var seriesURL: URL?
    var thumbnailURL: URL?
    var nextEpisode: HDBSNextEpisodeInfo?

    init(
        streamURL: URL,
        headers: [String: String],
        serverName: String,
        title: String,
        subtitle: String,
        episodeURL: URL? = nil,
        seriesURL: URL? = nil,
        thumbnailURL: URL? = nil,
        nextEpisode: HDBSNextEpisodeInfo? = nil
    ) {
        self.id = "\(streamURL.absoluteString)|\(subtitle)"
        self.streamURL = streamURL
        self.headers = headers
        self.serverName = serverName
        self.title = title
        self.subtitle = subtitle
        self.episodeURL = episodeURL
        self.seriesURL = seriesURL
        self.thumbnailURL = thumbnailURL
        self.nextEpisode = nextEpisode
    }
}

struct HDBSUserProfile: Codable, Hashable {
    let displayName: String
    let email: String
    let cookieHeader: String
    let lastVerifiedAt: Date
}

struct HDBSWatchHistoryItem: Identifiable, Hashable, Codable {
    let id: String
    let episodeTitle: String
    let episodeURL: URL
    let seriesTitle: String
    let seriesURL: URL?
    let thumbnailURL: URL?
    let watchedAt: Date
}

enum HDBSAppDestination: Hashable {
    case media(HDBSMediaCard)
    case watchEpisode(HDBSEpisodeWatchRequest)
}

struct HDBSEpisodeWatchRequest: Hashable {
    let episodeTitle: String
    let episodeURL: URL
    let seriesTitle: String
    let seriesURL: URL?
    let thumbnailURL: URL?
}
