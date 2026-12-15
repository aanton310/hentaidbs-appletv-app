import Foundation

@MainActor
final class HDBSFavoritesStore: ObservableObject {
    static let shared = HDBSFavoritesStore()

    @Published private(set) var items: [HDBSMediaCard] = []

    private let storageKey = "hentaidbs_favorites_v1"

    private init() {
        load()
    }

    func contains(url: URL) -> Bool {
        items.contains { $0.url == url }
    }

    func toggle(_ card: HDBSMediaCard) {
        if let idx = items.firstIndex(where: { $0.url == card.url }) {
            items.remove(at: idx)
        } else {
            items.insert(card, at: 0)
        }
        save()
    }

    func remove(_ card: HDBSMediaCard) {
        items.removeAll { $0.url == card.url }
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([HDBSMediaCard].self, from: data) else {
            items = []
            return
        }
        items = decoded
    }

    private func save() {
        if let encoded = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }
}

@MainActor
final class HDBSHistoryStore: ObservableObject {
    static let shared = HDBSHistoryStore()

    @Published private(set) var items: [HDBSWatchHistoryItem] = []

    private let storageKey = "hentaidbs_history_v1"
    private let maxItems = 40

    private init() {
        load()
    }

    func isWatched(episodeURL: URL) -> Bool {
        items.contains { $0.episodeURL == episodeURL }
    }

    func record(episodeTitle: String, episodeURL: URL, seriesTitle: String, seriesURL: URL?, thumbnailURL: URL?) {
        let existingThumb = items.first(where: { $0.episodeURL == episodeURL || ($0.seriesURL != nil && $0.seriesURL == seriesURL) })?.thumbnailURL
        let entry = HDBSWatchHistoryItem(
            id: episodeURL.absoluteString,
            episodeTitle: episodeTitle,
            episodeURL: episodeURL,
            seriesTitle: seriesTitle,
            seriesURL: seriesURL,
            thumbnailURL: thumbnailURL ?? existingThumb,
            watchedAt: Date()
        )
        items.removeAll { $0.episodeURL == episodeURL }
        items.insert(entry, at: 0)
        if items.count > maxItems {
            items = Array(items.prefix(maxItems))
        }
        save()
    }

    func remove(_ entry: HDBSWatchHistoryItem) {
        items.removeAll { $0.id == entry.id }
        save()
    }

    func clear() {
        items = []
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([HDBSWatchHistoryItem].self, from: data) else {
            items = []
            return
        }
        items = decoded
    }

    private func save() {
        if let encoded = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }
}

@MainActor
final class HDBSSessionStore: ObservableObject {
    static let shared = HDBSSessionStore()

    @Published private(set) var profile: HDBSUserProfile?
    @Published private(set) var isChecking = false
    @Published private(set) var lastError: String?

    private let storageKey = "hentaidbs_user_profile_v1"

    var isSignedIn: Bool { profile != nil }

    private init() {
        load()
    }

    func signIn(email: String, password: String) async throws {
        lastError = nil
        isChecking = true
        defer { isChecking = false }
        let user = try await HDBSClient.shared.login(email: email, password: password)
        profile = user
        save()
    }

    func verifySession() async {
        guard let existing = profile else { return }
        lastError = nil
        isChecking = true
        defer { isChecking = false }
        do {
            profile = try await HDBSClient.shared.verifySession(cookieHeader: existing.cookieHeader, email: existing.email)
            save()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func signOut() {
        profile = nil
        lastError = nil
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(HDBSUserProfile.self, from: data) else {
            profile = nil
            return
        }
        profile = decoded
    }

    private func save() {
        if let profile, let encoded = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }
}
