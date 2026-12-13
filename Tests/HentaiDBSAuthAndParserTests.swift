import CryptoKit
import XCTest
@testable import HentaiDBS

private final class HDBSMockURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (resp, data) = try handler(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class HentaiDBSAuthAndParserTests: XCTestCase {
    override func tearDown() {
        HDBSMockURLProtocol.handler = nil
        super.tearDown()
    }

    func testLoginSubmitsEmailAndCSRFToken() async throws {
        let client = HDBSClient(protocolClasses: [HDBSMockURLProtocol.self])
        var capturedBody = ""

        HDBSMockURLProtocol.handler = { req in
            let url = req.url!
            if req.httpMethod == "GET" && url.path == "/login" {
                let html = """
                <form method="POST" action="https://hentaidbs.com/login">
                    <input type="hidden" name="_token" value="hdbs_csrf_123">
                    <input type="email" name="email" required>
                    <input type="password" name="password" required>
                </form>
                """
                let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Set-Cookie": "hentaidbs_session=pre_1; Path=/; HttpOnly"])!
                return (resp, Data(html.utf8))
            }

            if req.httpMethod == "POST" && url.path == "/login" {
                if let stream = req.httpBodyStream {
                    stream.open()
                    var buf = [UInt8](repeating: 0, count: 4096)
                    let n = stream.read(&buf, maxLength: buf.count)
                    stream.close()
                    if n > 0 { capturedBody = String(decoding: buf.prefix(n), as: UTF8.self) }
                } else if let body = req.httpBody {
                    capturedBody = String(data: body, encoding: .utf8) ?? ""
                }
                let resp = HTTPURLResponse(url: URL(string: "https://hentaidbs.com/")!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Set-Cookie": "hentaidbs_session=auth_ok_2; Path=/; HttpOnly"])!
                let html = #"<html><body><a aria-label="Perfil de BlueSummers"></a></body></html>"#
                return (resp, Data(html.utf8))
            }

            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let profile = try await client.login(email: "user@example.com", password: "pw")
        XCTAssertTrue(capturedBody.contains("_token=hdbs_csrf_123"))
        XCTAssertTrue(capturedBody.contains("email=user%40example.com"))
        XCTAssertTrue(profile.cookieHeader.contains("auth_ok_2"))
        XCTAssertEqual(profile.displayName, "BlueSummers")
    }

    func testParsesCatalogSeriesCardsAndEpisodeServers() async {
        let client = HDBSClient()
        let catHTML = """
        <div class="catalog-results">
        <a href="https://hentaidbs.com/series/overflow" class="title-card group block">
            <div><img src="https://cdn.hentaila.com/covers/536.jpg" alt="Overflow"></div>
            <h3>Overflow</h3>
            <p>2020</p>
        </a>
        </div>
        """
        let cards = await client.parseTitleCards(in: catHTML, isJAV: false)
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(cards[0].title, "Overflow")
        XCTAssertEqual(cards[0].badgeLabel, "2020")

        let epHTML = """
        <h1>Bleach H · Episodio 1</h1>
        <a href="https://hentaidbs.com/series/bleach-h">Volver</a>
        <a href="https://hentaidbs.com/ver/bleach-h-episodio-2" class="vn-button"><svg></svg> Siguiente</a>
        <button type="button" class="language-option" data-language="Español Latino" data-server-name="Principal" data-server="https://bysetayico.com/e/swel8zet6rwg" data-direct-video="false"></button>
        <button type="button" class="language-option" data-language="Español Latino" data-server-name="VIP" data-server="https://cdn.dotanborito.net/play/b301becddefe2cb5f7b7a6c49c95ee3b" data-direct-video="false"></button>
        """
        let ctx = await client.parseEpisodeContext(
            html: epHTML,
            episodeURL: URL(string: "https://hentaidbs.com/ver/bleach-h-episodio-1")!,
            knownSeriesPoster: nil,
            knownSeriesTitle: "Bleach H"
        )
        XCTAssertEqual(ctx.servers.count, 2)
        XCTAssertEqual(ctx.servers[0].serverName, "Principal")
        XCTAssertEqual(ctx.servers[1].serverName, "VIP")
        XCTAssertEqual(ctx.nextEpisodeURL?.absoluteString, "https://hentaidbs.com/ver/bleach-h-episodio-2")
        XCTAssertEqual(ctx.nextEpisodeTitle, "Bleach H · Episodio 2")
    }

    func testDecryptsByseAESGCMPlaybackJSON() async throws {
        let client = HDBSClient()
        let key1 = Data(repeating: 0x21, count: 16)
        let key2 = Data(repeating: 0x42, count: 16)
        let nonce = try AES.GCM.Nonce(data: Data(repeating: 0x55, count: 12))
        let innerJSON = #"{"sources":[{"height":1080,"url":"https://edge1.r66nv9ed.com/hls2/test.m3u8"}]}"#
        let sealed = try AES.GCM.seal(Data(innerJSON.utf8), using: SymmetricKey(data: key1 + key2), nonce: nonce)

        func b64u(_ data: Data) -> String {
            data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }

        var parts = Array(repeating: b64u(Data(repeating: 0xAA, count: 16)), count: 30)
        parts[13] = b64u(key1)
        parts[16] = b64u(key2)

        let env: [String: Any] = [
            "playback": [
                "algorithm": "AES-256-GCM",
                "iv": b64u(Data(nonce)),
                "payload": b64u(sealed.ciphertext + sealed.tag),
                "key_parts": parts,
                "version": "14"
            ]
        ]
        let raw = try JSONSerialization.data(withJSONObject: env)
        let out = try await client.decryptBysePlaybackJSON(from: raw)
        XCTAssertEqual(out.absoluteString, "https://edge1.r66nv9ed.com/hls2/test.m3u8")
    }
}
