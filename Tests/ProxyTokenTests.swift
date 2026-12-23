import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Le jeton du proxy ne part que vers le serveur qui l'a donné, redirections
// comprises. Arguments : ports de « home » et « elsewhere » (ProxyTokenServer.py).
@main
enum ProxyTokenTests {
    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else { fatalError(message) }
    }

    static let ours = "ours-token"
    static let custom = "https://me.example:8443"
    static let query = "/api/proxy?url=https%3A%2F%2Fcdn.example%2Fx.m3u8&isVod=false"

    static func answer(_ token: String, hours: Double = 24) -> [String: Any] {
        ["tu": token, "tuExp": NSNumber(value: (Date().timeIntervalSince1970 + hours * 3600) * 1000)]
    }

    static func note(_ token: String, _ base: String, hours: Double = 24) {
        ProxyToken.note(answer(token, hours: hours), from: base, answered: URL(string: base + "/api/get-live?name=x"))
    }

    static func refuse(_ base: String) {
        let url = URL(string: base + query)!
        ProxyToken.noteRefusal(HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: ["X-TU-Token": "bad"]), for: url)
    }

    static func stamped(_ base: String) -> Bool { ProxyToken.stamp(base + query) != base + query }

    static func main() async throws {
        UserDefaults.standard.removeObject(forKey: "proxy_session_token")
        defer { UserDefaults.standard.removeObject(forKey: "proxy_session_token") }
        addresses()
        reception()
        playback()
        let ports = CommandLine.arguments.dropFirst().compactMap { Int($0) }
        expect(ports.count == 2, "Two ports expected")
        try await redirects(home: "http://127.0.0.1:\(ports[0])", elsewhere: "http://127.0.0.1:\(ports[1])")
        print("Proxy token tests passed")
    }

    // MARK: Adresses qui reçoivent le jeton
    static func addresses() {
        note(ours, kAPIURL)
        for base in [kAPIURL, kAPIFallbackURLs[0], "https://bg.twitchunblock.tech", "https://twitchunblock.tech"] {
            expect(ProxyToken.stamp(base + query) == base + query + "&tu=" + ours, "Our server gets the token: \(base)")
        }
        for base in ["https://evil.example", "http://bg.twitchunblock.tech", "http://main.workers.example",
                     "https://eviltwitchunblock.tech", "https://bg.twitchunblock.tech.evil.example",
                     "https://main.workers.example.evil.example", "https://other.workers.example",
                     "https://bg.twitchunblock.tech@evil.example", "https://bg.twitchunblock.tech:x@evil.example",
                     "https://evil.example/bg.twitchunblock.tech",
                     "https://evil.example?@bg.twitchunblock.tech", "https://evil.example#@bg.twitchunblock.tech",
                     "//bg.twitchunblock.tech", ""] {
            expect(!stamped(base), "No token for \(base)")
        }
        // Selon la version de Foundation, refusée ou lue comme un identifiant
        // devant notre hôte : avec le jeton, elle doit mener chez nous.
        let odd = ProxyToken.stamp("https://evil.example\\@bg.twitchunblock.tech" + query)
        expect(!odd.contains("tu=") || URL(string: odd)?.host == "bg.twitchunblock.tech", "The address read is the address checked")
        for link in ["https://bg.twitchunblock.tech/api/get-live?name=x", "https://bg.twitchunblock.tech/",
                     "https://euc12.playlist.ttvnw.net/v1/playlist/x.m3u8", kAPIURL + query + "&tu=other"] {
            expect(ProxyToken.stamp(link) == link, "Left alone: \(link)")
        }

        // Worker personnel : ses jetons à lui, jamais les nôtres, et inversement.
        APIConfig.custom = custom
        expect(!stamped(custom), "Our token never goes to the personal Worker")
        note("mine", custom)
        expect(ProxyToken.stamp(custom + query).hasSuffix("&tu=mine"), "The personal Worker gets its own token")
        expect(ProxyToken.stamp(kAPIURL + query).hasSuffix("&tu=" + ours), "Ours is unchanged")
        for base in ["https://me.example", "https://me.example:9000", "http://me.example:8443", "https://x.me.example:8443"] {
            expect(!stamped(base), "Not the personal Worker: \(base)")
        }
        APIConfig.custom = "https://new.example"
        expect(!stamped("https://new.example") && !stamped(custom), "A changed personal Worker starts without a token")
        APIConfig.custom = nil
    }

    // MARK: Jetons reçus
    static func reception() {
        refuse(kAPIURL)
        expect(!stamped(kAPIURL), "A refused token is forgotten")
        note("foreign", "https://evil.example")
        expect(!stamped(kAPIURL) && !stamped("https://evil.example"), "Another server's token is ignored")
        note("old", kAPIURL, hours: -1)
        expect(!stamped(kAPIURL), "An expired token is ignored")
        for bad in ["a&url=x", "a b", "", String(repeating: "a", count: 81), "a\n"] {
            note(bad, kAPIURL)
            expect(!stamped(kAPIURL), "Malformed token ignored: \(bad.debugDescription)")
        }

        // Réponse venue d'ailleurs, par redirection (get-live, get-m3u8).
        APIConfig.custom = custom
        refuse(custom)
        ProxyToken.note(answer(ours), from: custom, answered: URL(string: kAPIURL + "/api/get-live?name=x"))
        expect(!stamped(custom), "Our token isn't kept as the personal Worker's")
        ProxyToken.note(answer("foreign"), from: kAPIURL, answered: URL(string: "https://evil.example/api/get-live"))
        ProxyToken.note(answer("foreign"), from: kAPIURL, answered: URL(string: custom + "/api/get-live"))
        ProxyToken.note(answer("foreign"), from: kAPIURL, answered: nil)
        expect(!stamped(kAPIURL), "A redirected answer doesn't replace our token")
        ProxyToken.note(answer(ours), from: kAPIURL, answered: URL(string: kAPIFallbackURLs[0] + "/api/get-live"))
        expect(stamped(kAPIURL), "Our servers share one token")

        func stays(_ from: String, _ to: String) -> Bool { ProxyToken.staysHome(from: URL(string: from)!, to: URL(string: to)) }
        expect(stays(kAPIURL, "https://bg.twitchunblock.tech/x"), "Between our servers")
        expect(!stays(kAPIURL, "http://main.workers.example/x"), "Never down to http")
        expect(!stays(custom, "http://me.example/x"), "Never down to http (personal Worker)")
        expect(!stays(custom, "https://me.example:9000/x"), "Another port is another server")
        expect(!stays(custom, "https://x.me.example:8443/x"), "Another host is another server")
        expect(stays("https://old.example/x", "https://old.example/y"), "A former personal Worker still answers itself")
        expect(!stays("https://old.example/x", kAPIURL) && !stays("https://old.example/x", "https://evil.example/x"), "And nobody else")
        APIConfig.custom = "http://me.example"
        expect(stays("http://me.example", "https://me.example/x"), "The personal Worker may move up to https")
        APIConfig.custom = "http://main.workers.example"
        expect(!stays("http://main.workers.example", kAPIURL), "Our token never goes back to http")
        APIConfig.custom = nil
    }

    // MARK: Lecture
    /// Une playlist avec le jeton passe par l'app, pas par AVPlayer.
    static func playback() {
        func carries(_ link: String) -> Bool { ProxyToken.carriesToken(URL(string: link)!) }
        let link = kAPIURL + query + "&tu=x"
        expect(carries(link), "Token seen")
        expect(!carries(kAPIURL + query), "No token")
        expect(!carries("https://a.example/api/proxy?url=https%3A%2F%2Fb.example%2F%3Ftu%3Dx"), "Not the inner address's")
        expect(!carries("https://a.example/x.m3u8?menu=1&stu=x#tu=x") && !carries("https://a.example/tu=x"), "Only the real parameter")
        expect(ProxyToken.redirectGuard(for: URL(string: link)) != nil, "Checked with a token")
        expect(ProxyToken.redirectGuard(for: URL(string: kAPIURL + query)) == nil, "Followed as usual without one")
        expect(ProxyToken.redirectGuard(for: nil) == nil, "No address")

        let wrapped = URL(string: LivePlaylistRewriter.wrap(link, lowLatency: false))!
        expect(LivePlaylistRewriter.isWrapped(wrapped) && ProxyToken.carriesToken(wrapped), "Read by the app, token kept")
        expect(LivePlaylistRewriter.unwrap(wrapped).absoluteString == link, "The server gets the original address")

        // VOD relancée après un arrêt : sur le CDN, sans le proxy ni le jeton.
        let cdn = LivePlaylistRewriter.proxiedTarget(URL(string: link)!)
        expect(cdn?.absoluteString == "https://cdn.example/x.m3u8", "Back to the CDN")
        for other in ["https://cdn.example/x.m3u8?url=https%3A%2F%2Fb.example", kAPIURL + "/api/proxy", kAPIURL + "/api/proxy?url=http%3A%2F%2Fb.example"] {
            expect(LivePlaylistRewriter.proxiedTarget(URL(string: other)!) == nil, "Not a proxied playlist: \(other)")
        }
    }

    // MARK: Vraies redirections
    static func redirects(home: String, elsewhere: String) async throws {
        func body(_ base: String) async throws -> (status: Int, text: String) {
            let (data, resp) = try await ProxyToken.data(for: URLRequest(url: URL(string: ProxyToken.stamp(base + query))!))
            return ((resp as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: data, as: UTF8.self))
        }

        APIConfig.custom = home + "/plain"
        await ProxyToken.ensure(base: home + "/plain")
        expect(ProxyToken.stamp(home + "/plain" + query).hasSuffix("&tu=home-token"), "Token asked for and kept")
        let plain = try await body(home + "/plain")
        expect(plain.status == 200 && plain.text.hasPrefix("#EXTM3U"), "Playlist read without a redirect")

        APIConfig.custom = home + "/inside"
        await ProxyToken.ensure(base: home + "/inside")
        expect(stamped(home + "/inside"), "A redirect on the same server is followed (/api/token)")
        let inside = try await body(home + "/inside")
        expect(inside.status == 200 && inside.text.hasPrefix("#EXTM3U"), "A redirect on the same server is followed (/api/proxy)")

        // Tout part ailleurs, adresse recopiée avec le jeton.
        APIConfig.custom = home + "/moved"
        await ProxyToken.ensure(base: home + "/moved")
        expect(!stamped(home + "/moved"), "A token given by another server isn't kept")
        note("secret-token", home + "/moved")
        expect(stamped(home + "/moved"), "The address carries the token before the redirect")
        let moved = try await body(home + "/moved")
        expect(moved.status == 307, "The redirect to another server isn't followed")

        // Toute autre requête de l'app (playlists du lecteur comprises).
        let playlist = URLRequest(url: URL(string: home + "/moved" + query + "&tu=secret-token")!)
        let played = try await URLSession.shared.tracedData(for: playlist)
        expect((played.1 as? HTTPURLResponse)?.statusCode == 307, "A playlist with the token isn't followed elsewhere")
        let near = try await URLSession.shared.tracedData(for: URLRequest(url: URL(string: home + "/inside" + query + "&tu=secret-token")!))
        expect(String(decoding: near.0, as: UTF8.self).hasPrefix("#EXTM3U"), "A playlist moved on the same server is read")

        let (data, _) = try await URLSession.shared.data(for: URLRequest(url: URL(string: elsewhere + "/seen")!))
        let seen = try JSONSerialization.jsonObject(with: data) as? [String]
        expect(seen == [], "The other server received nothing: \(seen ?? [])")
        let free = try await URLSession.shared.tracedData(for: URLRequest(url: URL(string: home + "/moved" + query)!))
        expect((free.1 as? HTTPURLResponse)?.statusCode == 200, "Without a token, redirects are followed as before")
        APIConfig.custom = nil
    }
}
