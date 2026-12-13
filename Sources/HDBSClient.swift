import CryptoKit
import Foundation

enum HDBSClientError: LocalizedError {
    case invalidURL
    case networkFailure(String)
    case noPlayableStream
    case authFailure(String)
    case unauthorizedSession

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL no válida."
        case .networkFailure(let detail):
            return detail
        case .noPlayableStream:
            return "No se encontró un servidor compatible para reproducir en Apple TV."
        case .authFailure(let detail):
            return detail
        case .unauthorizedSession:
            return "Tu sesión de HentaiDBS no es válida o expiró."
        }
    }
}

private final class HDBSRedirectCookieDelegate: NSObject, URLSessionTaskDelegate {
    private var jar: [String: String]

    init(initialJar: [String: String] = [:]) {
        self.jar = initialJar
    }

    func mergeCookies(into target: inout [String: String]) {
        for (k, v) in jar { target[k] = v }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if let url = response.url {
            var fields: [String: String] = [:]
            for (k, v) in response.allHeaderFields {
                if let ks = k as? String, let vs = v as? String { fields[ks] = vs }
            }
            for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) {
                jar[cookie.name] = cookie.value
            }
        }
        var redirected = request
        if let host = redirected.url?.host?.lowercased(), host.contains("hentaidbs.com"), !jar.isEmpty {
            redirected.setValue(jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), forHTTPHeaderField: "Cookie")
        }
        completionHandler(redirected)
    }
}

private struct HDBSByseAPIResponse: Decodable {
    struct Playback: Decodable {
        let iv: String
        let payload: String
        let key_parts: [String]
        let version: String
    }
    let playback: Playback?
}

private struct HDBSByseDecryptedPlayback: Decodable {
    struct Source: Decodable {
        let url: String
        let height: Int?
    }
    let sources: [Source]
}

actor HDBSClient {
    static let shared = HDBSClient()

    private let baseURL = URL(string: "https://hentaidbs.com")!
    private let browserUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private let session: URLSession
    private let protocolClasses: [AnyClass]

    init(protocolClasses: [AnyClass] = []) {
        self.protocolClasses = protocolClasses
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 25
        cfg.timeoutIntervalForResource = 45
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpShouldSetCookies = false
        if !protocolClasses.isEmpty {
            cfg.protocolClasses = protocolClasses + (cfg.protocolClasses ?? [])
        }
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            "Accept-Language": "es-ES,es;q=0.9,en;q=0.8"
        ]
        self.session = URLSession(configuration: cfg)
    }

    // MARK: - Auth (/login Laravel)

    func login(email: String, password: String) async throws -> HDBSUserProfile {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanEmail.isEmpty, !password.isEmpty else {
            throw HDBSClientError.authFailure("Ingresa tu correo electrónico y contraseña.")
        }

        let loginURL = URL(string: "https://hentaidbs.com/login")!
        var cookieJar: [String: String] = [:]

        var getReq = URLRequest(url: loginURL)
        getReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        getReq.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        getReq.setValue(baseURL.absoluteString + "/", forHTTPHeaderField: "Referer")

        let (getData, getResp) = try await session.data(for: getReq)
        guard let httpGet = getResp as? HTTPURLResponse else {
            throw HDBSClientError.authFailure("Sin respuesta de hentaidbs.com.")
        }
        absorbCookies(from: httpGet, for: loginURL, into: &cookieJar)
        let getHTML = String(data: getData, encoding: .utf8) ?? ""
        guard let csrf = extractCSRFToken(from: getHTML), !csrf.isEmpty else {
            throw HDBSClientError.authFailure("No se pudo obtener el token CSRF de HentaiDBS.")
        }

        var postReq = URLRequest(url: loginURL)
        postReq.httpMethod = "POST"
        postReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        postReq.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        postReq.setValue(loginURL.absoluteString, forHTTPHeaderField: "Referer")
        postReq.setValue("https://hentaidbs.com", forHTTPHeaderField: "Origin")
        if !cookieJar.isEmpty {
            postReq.setValue(cookieHeaderString(from: cookieJar), forHTTPHeaderField: "Cookie")
        }
        postReq.httpBody = formEncodedBody([
            ("_token", csrf),
            ("email", cleanEmail),
            ("password", password),
            ("remember", "1")
        ])

        let delegate = HDBSRedirectCookieDelegate(initialJar: cookieJar)
        let authCfg = URLSessionConfiguration.ephemeral
        authCfg.timeoutIntervalForRequest = 30
        authCfg.httpCookieAcceptPolicy = .never
        authCfg.httpShouldSetCookies = false
        if !protocolClasses.isEmpty {
            authCfg.protocolClasses = protocolClasses + (authCfg.protocolClasses ?? [])
        }
        let authSession = URLSession(configuration: authCfg, delegate: delegate, delegateQueue: nil)
        defer { authSession.finishTasksAndInvalidate() }

        let (postData, postResp) = try await authSession.data(for: postReq)
        delegate.mergeCookies(into: &cookieJar)
        if let httpPost = postResp as? HTTPURLResponse {
            absorbCookies(from: httpPost, for: httpPost.url ?? loginURL, into: &cookieJar)
        }

        let finalURL = postResp.url ?? loginURL
        let responseHTML = String(data: postData, encoding: .utf8) ?? ""

        if let errMsg = parseLoginError(from: responseHTML) {
            throw HDBSClientError.authFailure(errMsg)
        }

        let stayedOnLogin = finalURL.path.lowercased().hasPrefix("/login") && responseHTML.contains("name=\"password\"")
        if stayedOnLogin {
            throw HDBSClientError.authFailure("Correo o contraseña incorrectos.")
        }

        let displayName = extractUserDisplayName(from: responseHTML) ?? cleanEmail
        return HDBSUserProfile(
            displayName: displayName,
            email: cleanEmail,
            cookieHeader: cookieHeaderString(from: cookieJar),
            lastVerifiedAt: Date()
        )
    }

    func verifySession(cookieHeader: String, email: String) async throws -> HDBSUserProfile {
        guard !cookieHeader.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HDBSClientError.unauthorizedSession
        }
        let loginURL = URL(string: "https://hentaidbs.com/login")!
        var req = URLRequest(url: loginURL)
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")

        let (data, resp) = try await session.data(for: req)
        let finalURL = resp.url ?? loginURL
        let html = String(data: data, encoding: .utf8) ?? ""
        if finalURL.path.lowercased().hasPrefix("/login") && html.contains("name=\"password\"") {
            throw HDBSClientError.unauthorizedSession
        }
        let name = extractUserDisplayName(from: html) ?? email
        return HDBSUserProfile(
            displayName: name,
            email: email,
            cookieHeader: cookieHeader,
            lastVerifiedAt: Date()
        )
    }

    // MARK: - Home, Catalog, Search, JAV

    func fetchHome() async throws -> (heroes: [HDBSBannerSlide], latestEpisodes: [HDBSMediaCard], javs: [HDBSMediaCard], recentSeries: [HDBSMediaCard]) {
        let html = try await getString(url: baseURL, referer: baseURL.absoluteString)
        return (
            heroes: parseHeroSlides(from: html),
            latestEpisodes: parseLatestEpisodes(from: html),
            javs: parseJAVCards(from: html),
            recentSeries: parseTitleCards(inSectionContaining: "home-recent-grid", html: html, isJAV: false)
        )
    }

    static func normalizeSearchQuery(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func fetchSearch(query: String, page: Int = 1) async throws -> (items: [HDBSMediaCard], hasNextPage: Bool) {
        let clean = Self.normalizeSearchQuery(query)
        guard !clean.isEmpty else { return ([], false) }

        var seriesComps = URLComponents(string: "https://hentaidbs.com/catalogo/series")!
        var qItems = [URLQueryItem(name: "q", value: clean)]
        if page > 1 { qItems.append(URLQueryItem(name: "page", value: "\(page)")) }
        seriesComps.queryItems = qItems

        async let seriesHTML = getString(url: seriesComps.url!, referer: baseURL.absoluteString)

        var javItems: [HDBSMediaCard] = []
        if page == 1, var javComps = URLComponents(string: "https://hentaidbs.com/jav") {
            javComps.queryItems = [URLQueryItem(name: "q", value: clean)]
            if let jURL = javComps.url, let jHTML = try? await getString(url: jURL, referer: baseURL.absoluteString) {
                javItems = parseTitleCards(in: jHTML, isJAV: true)
            }
        }

        let sHTML = try await seriesHTML
        let seriesItems = parseTitleCards(in: sHTML, isJAV: false)
        let merged = mergeUniqueCards(seriesItems + javItems)
        let hasNext = hasNextPage(in: sHTML, currentPage: page)
        return (merged, hasNext)
    }

    func fetchCatalog(genreSlug: String? = nil, page: Int = 1, javOnly: Bool = false) async throws -> (items: [HDBSMediaCard], genres: [HDBSGenreOption], hasNextPage: Bool) {
        let targetString: String
        if javOnly {
            targetString = page > 1 ? "https://hentaidbs.com/jav?page=\(page)" : "https://hentaidbs.com/jav"
        } else if let genreSlug, !genreSlug.isEmpty {
            targetString = page > 1 ? "https://hentaidbs.com/generos/\(genreSlug)?page=\(page)" : "https://hentaidbs.com/generos/\(genreSlug)"
        } else {
            targetString = page > 1 ? "https://hentaidbs.com/catalogo/series?page=\(page)" : "https://hentaidbs.com/catalogo/series"
        }

        guard let url = URL(string: targetString) else { throw HDBSClientError.invalidURL }
        let html = try await getString(url: url, referer: baseURL.absoluteString)
        let items = parseTitleCards(in: html, isJAV: javOnly)
        let genres = parseGenreOptions(from: html)
        return (items, genres, hasNextPage(in: html, currentPage: page))
    }

    // MARK: - Detail & Playback

    func fetchSeriesDetail(url: URL, isJAV: Bool = false) async throws -> HDBSSeriesDetail {
        let html = try await getString(url: url, referer: baseURL.absoluteString)
        return parseSeriesDetail(html: html, url: url, isJAVHint: isJAV)
    }

    func fetchEpisodeContext(
        episodeURL: URL,
        knownSeriesPoster: URL? = nil,
        knownSeriesTitle: String? = nil
    ) async throws -> HDBSEpisodePlaybackContext {
        let html = try await getString(url: episodeURL, referer: baseURL.absoluteString)
        return parseEpisodeContext(
            html: html,
            episodeURL: episodeURL,
            knownSeriesPoster: knownSeriesPoster,
            knownSeriesTitle: knownSeriesTitle
        )
    }

    func resolveStream(
        from context: HDBSEpisodePlaybackContext,
        preferredServerId: String? = nil
    ) async throws -> HDBSPlayableStream {
        var ordered = context.servers.filter(\.isNativelySupported)
        if let preferredServerId,
           let idx = ordered.firstIndex(where: { $0.id == preferredServerId }) {
            let chosen = ordered.remove(at: idx)
            ordered.insert(chosen, at: 0)
        }

        var lastError: Error = HDBSClientError.noPlayableStream
        for opt in ordered {
            do {
                return try await extractStream(from: opt, context: context)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func extractStream(from opt: HDBSServerOption, context: HDBSEpisodePlaybackContext) async throws -> HDBSPlayableStream {
        let subtitle = "\(context.episodeTitle) · \(opt.serverName)"
        if opt.isDirectVideo {
            guard !isBlockedAdURL(opt.serverURL) else { throw HDBSClientError.noPlayableStream }
            return HDBSPlayableStream(
                streamURL: opt.serverURL,
                headers: ["Referer": baseURL.absoluteString + "/", "User-Agent": browserUA],
                serverName: opt.serverName,
                title: context.seriesTitle,
                subtitle: subtitle
            )
        }

        let host = (opt.serverURL.host ?? "").lowercased()
        let name = opt.serverName.lowercased()

        if host.contains("dotanborito") || name == "vip" {
            return try await resolveVIPDotanborito(opt.serverURL, serverName: opt.serverName, title: context.seriesTitle, subtitle: subtitle)
        }
        if host.contains("byse") || opt.serverURL.path.hasPrefix("/e/") && name == "principal" {
            if let s = try? await resolveByse(opt.serverURL, serverName: opt.serverName, title: context.seriesTitle, subtitle: subtitle) {
                return s
            }
        }
        if host.contains("voe") || name.contains("voe") {
            return try await resolveVoe(opt.serverURL, serverName: opt.serverName, title: context.seriesTitle, subtitle: subtitle)
        }
        if host.contains("yourupload") || name.contains("yourupload") {
            return try await resolveYourUpload(opt.serverURL, serverName: opt.serverName, title: context.seriesTitle, subtitle: subtitle)
        }
        if host.contains("mp4upload") || name.contains("mp4upload") {
            return try await resolveMP4Upload(opt.serverURL, serverName: opt.serverName, title: context.seriesTitle, subtitle: subtitle)
        }
        return try await resolvePackedHLS(opt.serverURL, serverName: opt.serverName, title: context.seriesTitle, subtitle: subtitle)
    }

    // MARK: - Stream Extractors (Ad-Free)

    func decryptBysePlaybackJSON(from jsonData: Data) throws -> URL {
        let api = try JSONDecoder().decode(HDBSByseAPIResponse.self, from: jsonData)
        guard let pb = api.playback,
              let ver = Int(pb.version.trimmingCharacters(in: .whitespacesAndNewlines)),
              ver >= 1, ver <= 20,
              ver <= pb.key_parts.count,
              (31 - ver) >= 1, (31 - ver) <= pb.key_parts.count,
              let p1 = decodeBase64URL(pb.key_parts[ver - 1]),
              let p2 = decodeBase64URL(pb.key_parts[(31 - ver) - 1]),
              let ivData = decodeBase64URL(pb.iv),
              let payloadData = decodeBase64URL(pb.payload),
              payloadData.count > 16 else {
            throw HDBSClientError.noPlayableStream
        }
        let key = p1 + p2
        let sealedBox = try AES.GCM.SealedBox(
            nonce: AES.GCM.Nonce(data: ivData),
            ciphertext: payloadData.dropLast(16),
            tag: payloadData.suffix(16)
        )
        let decrypted = try AES.GCM.open(sealedBox, using: SymmetricKey(data: key))
        let playbackObj = try JSONDecoder().decode(HDBSByseDecryptedPlayback.self, from: decrypted)
        for src in playbackObj.sources.sorted(by: { ($0.height ?? 0) > ($1.height ?? 0) }) {
            if let u = URL(string: src.url), !isBlockedAdURL(u) { return u }
        }
        throw HDBSClientError.noPlayableStream
    }

    private func resolveByse(_ embedURL: URL, serverName: String, title: String, subtitle: String) async throws -> HDBSPlayableStream {
        let comps = embedURL.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let eIdx = comps.firstIndex(of: "e"), eIdx + 1 < comps.count,
              let host = embedURL.host,
              let scheme = embedURL.scheme,
              let apiURL = URL(string: "\(scheme)://\(host)/api/videos/\(comps[eIdx + 1])") else {
            throw HDBSClientError.noPlayableStream
        }
        let origin = "\(scheme)://\(host)"
        let data = try await getData(url: apiURL, referer: embedURL.absoluteString)
        let streamURL = try decryptBysePlaybackJSON(from: data)
        return HDBSPlayableStream(
            streamURL: streamURL,
            headers: ["Referer": origin + "/", "Origin": origin, "User-Agent": browserUA],
            serverName: serverName,
            title: title,
            subtitle: subtitle
        )
    }

    private func resolveVIPDotanborito(_ embedURL: URL, serverName: String, title: String, subtitle: String) async throws -> HDBSPlayableStream {
        let slug = embedURL.lastPathComponent
        guard slug.count == 32, let host = embedURL.host, let scheme = embedURL.scheme,
              let m3u8URL = URL(string: "\(scheme)://\(host)/m3u8/\(slug)") else {
            throw HDBSClientError.noPlayableStream
        }
        return HDBSPlayableStream(
            streamURL: m3u8URL,
            headers: ["Referer": "\(scheme)://\(host)/", "User-Agent": browserUA],
            serverName: serverName,
            title: title,
            subtitle: subtitle
        )
    }

    private func resolveVoe(_ embedURL: URL, serverName: String, title: String, subtitle: String) async throws -> HDBSPlayableStream {
        var (html, finalURL) = try await getStringWithFinalURL(url: embedURL, referer: baseURL.absoluteString)
        if let redirRaw = firstCapture(in: html, pattern: #"window\.location\.href\s*=\s*['"](https?://[^'"]+)['"]"#),
           let redirURL = URL(string: redirRaw), !isBlockedAdURL(redirURL) {
            (html, finalURL) = try await getStringWithFinalURL(url: redirURL, referer: embedURL.absoluteString)
        }
        if let m3u8 = firstCapture(in: html, pattern: #"['"](https?://[^'"]+\.m3u8[^'"]*)['"]"#),
           let url = URL(string: m3u8), !isBlockedAdURL(url) {
            return HDBSPlayableStream(streamURL: url, headers: ["Referer": finalURL.absoluteString, "User-Agent": browserUA], serverName: serverName, title: title, subtitle: subtitle)
        }
        if let b64 = firstCapture(in: html, pattern: #"['"]hls['"]\s*:\s*['"]([A-Za-z0-9+/=]{24,})['"]"#),
           let data = Data(base64Encoded: b64),
           let str = String(data: data, encoding: .utf8),
           let url = URL(string: str), !isBlockedAdURL(url) {
            return HDBSPlayableStream(streamURL: url, headers: ["Referer": finalURL.absoluteString, "User-Agent": browserUA], serverName: serverName, title: title, subtitle: subtitle)
        }
        throw HDBSClientError.noPlayableStream
    }

    private func resolveYourUpload(_ embedURL: URL, serverName: String, title: String, subtitle: String) async throws -> HDBSPlayableStream {
        let (html, finalURL) = try await getStringWithFinalURL(url: embedURL, referer: baseURL.absoluteString)
        guard let raw = firstCapture(in: html, pattern: #"file\s*:\s*['"](https?://[^'"]+\.mp4[^'"]*)['"]"#),
              let url = URL(string: raw), !isBlockedAdURL(url) else {
            throw HDBSClientError.noPlayableStream
        }
        return HDBSPlayableStream(streamURL: url, headers: ["Referer": finalURL.absoluteString, "User-Agent": browserUA], serverName: serverName, title: title, subtitle: subtitle)
    }

    private func resolveMP4Upload(_ embedURL: URL, serverName: String, title: String, subtitle: String) async throws -> HDBSPlayableStream {
        let (html, finalURL) = try await getStringWithFinalURL(url: embedURL, referer: baseURL.absoluteString)
        let corpus = html + "\n" + extractAndDecodePackedScripts(from: html)
        guard let raw = firstCapture(in: corpus, pattern: #"(?:src\s*:\s*|file\s*:\s*|player\.src\()\s*['"](https?://[^'"]+\.mp4[^'"]*)['"]"#),
              let url = URL(string: raw), !isBlockedAdURL(url) else {
            throw HDBSClientError.noPlayableStream
        }
        let origin = originString(for: finalURL) ?? "https://www.mp4upload.com/"
        return HDBSPlayableStream(streamURL: url, headers: ["Referer": origin, "User-Agent": browserUA], serverName: serverName, title: title, subtitle: subtitle)
    }

    private func resolvePackedHLS(_ embedURL: URL, serverName: String, title: String, subtitle: String) async throws -> HDBSPlayableStream {
        let (html, finalURL) = try await getStringWithFinalURL(url: embedURL, referer: baseURL.absoluteString)
        let corpus = html + "\n" + extractAndDecodePackedScripts(from: html)
        let candidates = matchAll(in: corpus, pattern: #"((?:https?:)?//[^"'`\s<>]+\.m3u8[^"'`\s<>]*|/stream/[^"'`\s<>]+\.m3u8[^"'`\s<>]*)"#)
        let origin = originString(for: finalURL) ?? baseURL.absoluteString
        let headers = ["Referer": origin, "Origin": origin.trimmingCharacters(in: CharacterSet(charactersIn: "/")), "User-Agent": browserUA]
        for raw in candidates {
            if let u = resolveRelativeURL(raw, base: finalURL), !isBlockedAdURL(u) {
                return HDBSPlayableStream(streamURL: u, headers: headers, serverName: serverName, title: title, subtitle: subtitle)
            }
        }
        throw HDBSClientError.noPlayableStream
    }

    // MARK: - HTML Parsers

    func parseHeroSlides(from html: String) -> [HDBSBannerSlide] {
        guard let section = firstCapture(in: html, pattern: #"<section class="home-slider"[\s\S]*?</section>"#) else {
            return []
        }
        let slides = matchAll(in: section, pattern: #"<article class="home-slide"[\s\S]*?</article>"#)
        var out: [HDBSBannerSlide] = []
        for s in slides {
            guard let rawHref = firstCapture(in: s, pattern: ##"href="([^"]+/series/[^"#]+)""##),
                  let url = resolveSiteURL(rawHref),
                  let rawTitle = firstCapture(in: s, pattern: #"<h2 class="featured-title">([\s\S]*?)</h2>"#) else {
                continue
            }
            let srcImg = firstCapture(in: s, pattern: #"src="([^"]+)""#).flatMap { resolveSiteURL($0) }
            let fallbackImg = firstCapture(in: s, pattern: #"data-image-fallback="([^"]+)""#).flatMap { resolveSiteURL($0) }
            let synopsis = decodeHTML(stripTags(firstCapture(in: s, pattern: #"<p><span data-nosnippet>([\s\S]*?)</span></p>"#) ?? ""))
            out.append(HDBSBannerSlide(
                id: url.absoluteString,
                slug: url.lastPathComponent,
                title: decodeHTML(stripTags(rawTitle)),
                synopsis: synopsis,
                url: url,
                backdropURL: srcImg ?? fallbackImg,
                fallbackBackdropURL: fallbackImg
            ))
        }
        return out
    }

    func parseLatestEpisodes(from html: String) -> [HDBSMediaCard] {
        guard let sec = firstCapture(in: html, pattern: #"<section id="ultimos-episodios"[\s\S]*?</section>"#) else {
            return []
        }
        let anchors = matchAll(in: sec, pattern: #"<a href="[^"]+/ver/[^"]+" class="group home-episode-card"[\s\S]*?</a>"#)
        var out: [HDBSMediaCard] = []
        for a in anchors {
            guard let href = firstCapture(in: a, pattern: #"href="([^"]+)""#),
                  let url = resolveSiteURL(href),
                  let title = firstCapture(in: a, pattern: #"<h3 class="home-episode-title">([\s\S]*?)</h3>"#).map({ decodeHTML(stripTags($0)) }) else {
                continue
            }
            let img = firstCapture(in: a, pattern: #"src="([^"]+)""#).flatMap { resolveSiteURL($0) }
            let epNum = firstCapture(in: a, pattern: #"<span class="home-episode-number">([^<]+)</span>"#).map(decodeHTML)
            out.append(HDBSMediaCard(
                slug: url.lastPathComponent,
                title: title,
                url: url,
                posterURL: img,
                badgeLabel: epNum,
                isJAV: false,
                isEpisodeItem: true
            ))
        }
        return out
    }

    func parseJAVCards(from html: String) -> [HDBSMediaCard] {
        guard let sec = firstCapture(in: html, pattern: #"<section class="jav-carousel-section"[\s\S]*?</section>"#) else {
            return []
        }
        let anchors = matchAll(in: sec, pattern: #"<a href="[^"]+" class="jav-carousel-card"[\s\S]*?</a>"#)
        var out: [HDBSMediaCard] = []
        for a in anchors {
            guard let href = firstCapture(in: a, pattern: #"href="([^"]+)""#),
                  let url = resolveSiteURL(href),
                  let title = firstCapture(in: a, pattern: #"<h3 class="jav-carousel-title">([\s\S]*?)</h3>"#).map({ decodeHTML(stripTags($0)) }) else {
                continue
            }
            let img = firstCapture(in: a, pattern: #"src="([^"]+)""#).flatMap { resolveSiteURL($0) }
            out.append(HDBSMediaCard(
                slug: url.lastPathComponent,
                title: title,
                url: url,
                posterURL: img,
                badgeLabel: "JAV",
                isJAV: true,
                isEpisodeItem: false
            ))
        }
        return out
    }

    func parseTitleCards(inSectionContaining marker: String, html: String, isJAV: Bool) -> [HDBSMediaCard] {
        guard let range = html.range(of: marker) else { return [] }
        let sub = String(html[range.lowerBound...].prefix(25000))
        return parseTitleCards(in: sub, isJAV: isJAV)
    }

    func parseTitleCards(in html: String, isJAV: Bool) -> [HDBSMediaCard] {
        let blocks = matchAll(in: html, pattern: #"<a href="[^"]+" class="title-card[^"]*"[\s\S]*?</a>"#)
        var out: [HDBSMediaCard] = []
        var seen: Set<String> = []
        for b in blocks {
            guard let href = firstCapture(in: b, pattern: #"href="([^"]+)""#),
                  let url = resolveSiteURL(href),
                  !seen.contains(url.absoluteString) else { continue }
            seen.insert(url.absoluteString)
            let rawTitle = firstCapture(in: b, pattern: #"<h3[^>]*>([\s\S]*?)</h3>"#) ?? url.lastPathComponent
            let img = firstCapture(in: b, pattern: #"src="([^"]+)""#).flatMap { resolveSiteURL($0) }
            let year = firstCapture(in: b, pattern: #"<p[^>]*>([^<]+)</p>"#).map(decodeHTML)
            let itemJAV = isJAV || url.path.hasPrefix("/jav/") || rawTitle.localizedCaseInsensitiveContains("JAV")
            out.append(HDBSMediaCard(
                slug: url.lastPathComponent,
                title: decodeHTML(stripTags(rawTitle)),
                url: url,
                posterURL: img,
                badgeLabel: itemJAV ? "JAV" : year,
                isJAV: itemJAV,
                isEpisodeItem: false
            ))
        }
        return out
    }

    func parseGenreOptions(from html: String) -> [HDBSGenreOption] {
        guard let select = firstCapture(in: html, pattern: #"<select id="catalog-genre"[^>]*>([\s\S]*?)</select>"#) else {
            return []
        }
        let opts = matchAll(in: select, pattern: #"<option value="([^"]*)"[^>]*>([^<]+)</option>"#)
        var list: [HDBSGenreOption] = []
        for o in opts {
            if let slug = firstCapture(in: o, pattern: #"value="([^"]*)""#),
               let name = firstCapture(in: o, pattern: #">([^<]+)</option>"#) {
                list.append(HDBSGenreOption(id: slug.isEmpty ? "all" : slug, slug: slug, name: decodeHTML(name)))
            }
        }
        return list
    }

    func parseSeriesDetail(html: String, url: URL, isJAVHint: Bool) -> HDBSSeriesDetail {
        let title = decodeHTML(stripTags(
            firstCapture(in: html, pattern: #"<h1[^>]*>([\s\S]*?)</h1>"#) ?? url.lastPathComponent
        ))
        let isJAV = isJAVHint || url.path.hasPrefix("/jav/")
        let coverImg = firstCapture(in: html, pattern: #"src="([^"]+)"[^>]*class="[^"]*-z-30[^"]*""#).flatMap { resolveSiteURL($0) }
            ?? firstCapture(in: html, pattern: #"<meta property="og:image" content="([^"]+)""#).flatMap { resolveSiteURL($0) }
        let posterImg = firstCapture(in: html, pattern: #"alt="Póster de [^"]*"[^>]*src="([^"]+)""#).flatMap { resolveSiteURL($0) }
            ?? firstCapture(in: html, pattern: #"src="([^"]+)"[^>]*alt="Póster de"#).flatMap { resolveSiteURL($0) }
            ?? coverImg
        let status = firstCapture(in: html, pattern: #"<span class="rounded-md bg-accent-500[^>]*>([^<]+)</span>"#).map(decodeHTML)
        let synopsis = decodeHTML(stripTags(firstCapture(in: html, pattern: #"<span data-nosnippet>([\s\S]*?)</span>"#) ?? ""))
        let epCount = firstCapture(in: html, pattern: #"(\d+\s*Episodios)"#)
        let genres = matchAll(in: html, pattern: #"class="vn-chip"[^>]*>([^<]+)</span>"#).map {
            decodeHTML(firstCapture(in: $0, pattern: #">([^<]+)</span>"#) ?? "")
        }.filter { !$0.isEmpty }

        // Seasons
        let seasonAnchors = matchAll(in: html, pattern: #"<a href="[^"]+\?season=\d+"[^>]*>[\s\S]*?</a>"#)
        var seasons: [HDBSSeasonOption] = []
        for s in seasonAnchors {
            guard let href = firstCapture(in: s, pattern: #"href="([^"]+)""#),
                  let sURL = resolveSiteURL(href) else { continue }
            let lbl = decodeHTML(stripTags(s))
            let selected = s.contains("vn-button") && !s.contains("outline")
            seasons.append(HDBSSeasonOption(id: sURL.absoluteString, title: lbl, url: sURL, isSelected: selected))
        }

        // Episodes
        let epAnchors = matchAll(in: html, pattern: #"<a href="[^"]+/ver/[^"]+" class="vn-episode-card[\s\S]*?</a>"#)
        var episodes: [HDBSEpisodeItem] = []
        for e in epAnchors {
            guard let href = firstCapture(in: e, pattern: #"href="([^"]+)""#),
                  let epURL = resolveSiteURL(href) else { continue }
            let thumb = firstCapture(in: e, pattern: #"src="([^"]+)""#).flatMap { resolveSiteURL($0) }
            let h3 = firstCapture(in: e, pattern: #"<h3[^>]*>([\s\S]*?)</h3>"#).map { decodeHTML(stripTags($0)) } ?? epURL.lastPathComponent
            let badge = firstCapture(in: e, pattern: #"<span class="absolute bottom-2[^>]*>([^<]+)</span>"#).map(decodeHTML) ?? h3
            episodes.append(HDBSEpisodeItem(
                id: epURL.absoluteString,
                numberLabel: badge,
                title: h3,
                url: epURL,
                thumbnailURL: thumb ?? posterImg
            ))
        }

        // Direct player servers (for /jav/ pages that already contain the video player)
        let directServers = parseServerButtons(in: html, base: url)

        return HDBSSeriesDetail(
            slug: url.lastPathComponent,
            title: title,
            url: url,
            posterURL: posterImg,
            coverURL: coverImg,
            status: status,
            synopsis: synopsis.isEmpty ? "Sin sinopsis disponible." : synopsis,
            episodeCountText: epCount,
            genres: genres,
            seasons: seasons,
            episodes: episodes,
            directServers: directServers,
            isJAV: isJAV
        )
    }

    func parseEpisodeContext(
        html: String,
        episodeURL: URL,
        knownSeriesPoster: URL?,
        knownSeriesTitle: String?
    ) -> HDBSEpisodePlaybackContext {
        let epTitle = decodeHTML(stripTags(firstCapture(in: html, pattern: #"<h1[^>]*>([\s\S]*?)</h1>"#) ?? episodeURL.lastPathComponent))
        let seriesHref = firstCapture(in: html, pattern: ##"href="(https://hentaidbs\.com/series/[^"#]+|/series/[^"#]+)""##)
        let seriesURL = seriesHref.flatMap { resolveSiteURL($0) }
        let seriesTitle = knownSeriesTitle ?? epTitle
        let servers = parseServerButtons(in: html, base: episodeURL)
        let poster = knownSeriesPoster ?? firstCapture(in: html, pattern: #"<meta property="og:image" content="([^"]+)""#).flatMap { resolveSiteURL($0) }

        let nextEpisodeURL = firstCapture(
            in: html,
            pattern: ##"<a[^>]*href="([^"]+/ver/[^"#]+)"[^>]*>[\s\S]{0,400}?\bSiguiente\b"##
        ).flatMap { resolveSiteURL($0) }

        let nextEpisodeTitle: String? = nextEpisodeURL.map { nextURL in
            if let num = firstCapture(in: nextURL.lastPathComponent, pattern: #"episodio-([0-9]+)"#) {
                return "\(seriesTitle) · Episodio \(num)"
            }
            return "Siguiente episodio"
        }

        return HDBSEpisodePlaybackContext(
            episodeTitle: epTitle,
            episodeURL: episodeURL,
            seriesTitle: seriesTitle,
            seriesURL: seriesURL,
            thumbnailURL: poster,
            servers: servers,
            nextEpisodeURL: nextEpisodeURL,
            nextEpisodeTitle: nextEpisodeTitle
        )
    }

    func parseServerButtons(in html: String, base: URL) -> [HDBSServerOption] {
        let buttons = matchAll(in: html, pattern: #"<button[^>]*class="language-option"[^>]*>"#)
        var list: [HDBSServerOption] = []
        for (idx, btn) in buttons.enumerated() {
            guard let rawServer = firstCapture(in: btn, pattern: #"data-server="([^"]+)""#),
                  let serverURL = resolveRelativeURL(decodeHTML(rawServer), base: base),
                  !isBlockedAdURL(serverURL) else { continue }
            let lang = decodeHTML(firstCapture(in: btn, pattern: #"data-language="([^"]+)""#) ?? "Subtitulado")
            let name = decodeHTML(firstCapture(in: btn, pattern: #"data-server-name="([^"]+)""#) ?? "Servidor \(idx + 1)")
            let direct = firstCapture(in: btn, pattern: #"data-direct-video="([^"]+)""#) == "true"
            list.append(HDBSServerOption(
                id: "\(idx)-\(serverURL.absoluteString)",
                language: lang,
                serverName: name,
                serverURL: serverURL,
                isDirectVideo: direct
            ))
        }
        return list
    }

    // MARK: - Auth & Network Helpers

    func extractCSRFToken(from html: String) -> String? {
        if let t = firstCapture(in: html, pattern: #"<input[^>]*name="_token"[^>]*value="([^"]+)""#) {
            return t
        }
        return firstCapture(in: html, pattern: #"<meta name="csrf-token" content="([^"]+)""#)
    }

    private func parseLoginError(from html: String) -> String? {
        if html.localizedCaseInsensitiveContains("These credentials do not match") ||
           html.localizedCaseInsensitiveContains("credenciales no coinciden") {
            return "Correo o contraseña incorrectos."
        }
        if let raw = firstCapture(in: html, pattern: #"class="(?:text-red-[0-9]+|alert[^"]*|invalid-feedback)">([\s\S]*?)</(?:p|div|span)>"#) {
            let clean = decodeHTML(stripTags(raw))
            if !clean.isEmpty { return clean }
        }
        return nil
    }

    private func extractUserDisplayName(from html: String) -> String? {
        if let hit = firstCapture(in: html, pattern: #"aria-label="Perfil de ([^"]+)""#) {
            return decodeHTML(hit)
        }
        return nil
    }

    private func getData(url: URL, referer: String) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw HDBSClientError.networkFailure("HTTP \(http.statusCode) al consultar \(url.host ?? "hentaidbs.com")")
        }
        return data
    }

    private func getString(url: URL, referer: String) async throws -> String {
        let data = try await getData(url: url, referer: referer)
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    private func getStringWithFinalURL(url: URL, referer: String) async throws -> (String, URL) {
        var req = URLRequest(url: url)
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw HDBSClientError.networkFailure("HTTP \(http.statusCode)")
        }
        return (String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self), resp.url ?? url)
    }

    private func absorbCookies(from response: HTTPURLResponse, for url: URL, into jar: inout [String: String]) {
        var fields: [String: String] = [:]
        for (k, v) in response.allHeaderFields {
            if let ks = k as? String, let vs = v as? String { fields[ks] = vs }
        }
        for c in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) {
            jar[c.name] = c.value
        }
    }

    private func cookieHeaderString(from jar: [String: String]) -> String {
        jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    private func formEncodedBody(_ pairs: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let s = pairs.map { k, v in
            "\(k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k)=\(v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)"
        }.joined(separator: "&")
        return Data(s.utf8)
    }

    private func mergeUniqueCards(_ list: [HDBSMediaCard]) -> [HDBSMediaCard] {
        var seen: Set<String> = []
        return list.filter { seen.insert($0.id).inserted }
    }

    private func hasNextPage(in html: String, currentPage: Int) -> Bool {
        html.contains("rel=\"next\"") || html.contains("page=\(currentPage + 1)")
    }

    func resolveSiteURL(_ raw: String) -> URL? {
        let decoded = decodeHTML(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !decoded.isEmpty else { return nil }
        if decoded.hasPrefix("//") { return URL(string: "https:" + decoded) }
        if let u = URL(string: decoded), u.scheme != nil { return u }
        return URL(string: decoded, relativeTo: baseURL)?.absoluteURL
    }

    private func resolveRelativeURL(_ raw: String, base: URL) -> URL? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        if cleaned.hasPrefix("//") { return URL(string: "https:" + cleaned) }
        if let u = URL(string: cleaned), u.scheme != nil { return u }
        return URL(string: cleaned, relativeTo: base)?.absoluteURL
    }

    private func originString(for url: URL) -> String? {
        guard let s = url.scheme, let h = url.host else { return nil }
        return "\(s)://\(h)/"
    }

    private func isBlockedAdURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        return ["jads.co", "betteradsystem", "adtng.com", "xiumsczf", "pesezupdbt", "doubleclick"].contains { host.contains($0) }
    }

    private func decodeBase64URL(_ str: String) -> Data? {
        var b64 = str.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: b64)
    }

    private func extractAndDecodePackedScripts(from html: String) -> String {
        let pattern = #"eval\(function\(p,a,c,k,e,[dr]\)\{[\s\S]*?\}\('([\s\S]*?)',\s*(\d+),\s*(\d+),\s*'([^']*)'\.split\('\|'\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "" }
        let ns = html as NSString
        return regex.matches(in: html, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges >= 5 else { return nil }
            let p = ns.substring(with: m.range(at: 1))
                .replacingOccurrences(of: "\\'", with: "'")
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\\\", with: "\\")
            let a = Int(ns.substring(with: m.range(at: 2))) ?? 36
            let k = ns.substring(with: m.range(at: 4)).components(separatedBy: "|")
            return unpackDeanEdwards(payload: p, radix: a, keywords: k)
        }.joined(separator: "\n")
    }

    private func unpackDeanEdwards(payload: String, radix: Int, keywords: [String]) -> String {
        guard let tokenRegex = try? NSRegularExpression(pattern: #"\b[0-9a-zA-Z]+\b"#) else { return payload }
        let ns = payload as NSString
        let matches = tokenRegex.matches(in: payload, range: NSRange(location: 0, length: ns.length))
        var result = ""
        var cursor = 0
        for m in matches {
            let r = m.range
            if r.location > cursor { result += ns.substring(with: NSRange(location: cursor, length: r.location - cursor)) }
            let tok = ns.substring(with: r)
            if let idx = Int(tok, radix: radix), idx < keywords.count, !keywords[idx].isEmpty {
                result += keywords[idx]
            } else {
                result += tok
            }
            cursor = r.location + r.length
        }
        if cursor < ns.length { result += ns.substring(from: cursor) }
        return result
    }

    private func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let idx = match.numberOfRanges > 1 ? 1 : 0
        let r = match.range(at: idx)
        guard r.location != NSNotFound else { return nil }
        return ns.substring(with: r)
    }

    private func matchAll(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    private func stripTags(_ text: String) -> String {
        text.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func decodeHTML(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
