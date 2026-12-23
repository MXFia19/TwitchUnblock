import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// ═══════════════════════════════════════════════════════════════════════════
//  Jeton de séance du proxy (paramètre « tu »)
//
//  Le Worker et nos relais vidéo le donnent avec leurs réponses de
//  /api/get-live et /api/get-m3u8 (champs `tu` et `tuExp`), ou sur demande
//  (GET /api/token) : valable 24 h, une seule clé pour tous nos serveurs.
//  Les liens qu'ils renvoient le portent déjà, et les playlists qu'ils
//  réécrivent aussi : le lecteur n'a rien à faire. Seules les adresses
//  `/api/proxy?url=…` que l'app fabrique elle-même (proxiedPlaylistURL :
//  VODs à passages coupés) le reçoivent ici. Sans jeton (serveur ancien,
//  fonction coupée, pas de réponse), l'adresse part sans, comme avant.
//  Jamais vers une autre adresse qu'un /api/proxy de nos serveurs ; le
//  Worker personnel (Réglages experts) n'a que ses jetons à lui, jamais les
//  nôtres. Une redirection n'y change rien : ni le jeton envoyé ni le jeton
//  reçu ne passent d'un serveur à un autre (staysHome). Le lecteur d'Apple,
//  lui, suit n'importe quelle redirection sans rien demander : une playlist
//  dont l'adresse porte le jeton est donc lue par l'app
//  (VodUnmuteLoader.asset), jamais par lui. Partagé avec l'Apple TV.
// ═══════════════════════════════════════════════════════════════════════════
enum ProxyToken {
    private static let key = "proxy_session_token"
    /// Portée des Workers officiels et des relais : une seule clé pour tous.
    private static let ours = "ours"

    private static let lock = NSLock()
    /// Sous `lock`. Par portée (« ours », ou l'adresse du Worker personnel) ;
    /// nil : pas encore relus sur l'appareil.
    private static var tokens: [String: (value: String, exp: Date)]?
    /// Sous `lock`. Demandes à /api/token sans résultat, par adresse : pas
    /// d'autre essai avant cette date.
    private static var quietUntil: [String: Date] = [:]
    /// Sous `lock`. Demande en cours, par adresse : une seule à la fois.
    private static var pending: [String: Task<Void, Never>] = [:]

    // MARK: Portée
    /// Portée d'une adresse : « ours » pour nos Workers et relais, l'adresse
    /// du Worker personnel pour lui, nil pour toute autre.
    private static func scopeKey(of url: URL) -> String? {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        if url.scheme == "https", isOurs(host) { return ours }
        if let custom = APIConfig.custom, let c = URL(string: custom), c.scheme == url.scheme,
           c.host?.lowercased() == host, c.port == url.port { return custom }
        return nil
    }

    /// Workers officiels (principal et secours), et tout nom sous
    /// twitchunblock.tech (relais de LiveSourceList).
    private static func isOurs(_ host: String) -> Bool {
        if host == "twitchunblock.tech" || host.hasSuffix(".twitchunblock.tech") { return true }
        return ([kAPIURL] + kAPIFallbackURLs).contains { URL(string: $0)?.host?.lowercased() == host }
    }

    // MARK: Redirections
    /// Une adresse atteinte par redirection depuis `url` partage-t-elle son
    /// jeton ? Nos serveurs entre eux ; un autre (Worker personnel) avec
    /// lui-même seulement, ou s'il passe en https sur le même hôte.
    static func staysHome(from url: URL, to target: URL?) -> Bool {
        guard let target else { return false }
        let from = scopeKey(of: url), to = scopeKey(of: target)
        if from == ours || to == ours { return from == to }
        guard let host = url.host?.lowercased(), target.host?.lowercased() == host else { return false }
        return (target.scheme == url.scheme && target.port == url.port)
            || (target.scheme == "https" && url.scheme == "http")
    }

    /// L'adresse porte-t-elle un jeton (paramètre `tu`) ? Adresses maison
    /// (`tuunmute://`, `tulive://`…) comprises.
    static func carriesToken(_ url: URL) -> Bool {
        guard url.query?.contains("tu=") == true else { return false }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "tu" } == true
    }

    /// Contrôle des redirections pour une adresse qui porte le jeton ; nil
    /// pour les autres, suivies comme d'habitude. Posé sur toutes les
    /// requêtes de l'app par URLSession.tracedData (Logger.swift).
    static func redirectGuard(for url: URL?) -> URLSessionTaskDelegate? {
        guard let url, carriesToken(url) else { return nil }
        return RedirectGuard()
    }

    /// Redirection vers un autre serveur : pas suivie, la réponse 3xx revient
    /// telle quelle. L'adresse de départ peut porter le jeton, et le serveur
    /// la recopier dans la nouvelle.
    private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            guard let from = task.originalRequest?.url, ProxyToken.staysHome(from: from, to: request.url) else {
                return completionHandler(nil)
            }
            completionHandler(request)
        }
    }

    /// Lecture chez un de nos serveurs, redirections contrôlées avec ou sans
    /// jeton dans l'adresse (`stamp`, /api/token).
    static func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await URLSession.shared.tracedData(for: request, delegate: RedirectGuard())
    }

    // MARK: Réception
    /// Jeton d'une réponse JSON de `base` (champs racine `tu` et `tuExp`, en
    /// millisecondes) ; sans eux, ou d'un autre serveur, rien ne change.
    /// `answered` : l'adresse qui a vraiment répondu. Un Worker personnel qui
    /// redirige vers un des nôtres recevait sinon notre jeton comme le sien.
    static func note(_ json: [String: Any], from base: String, answered: URL?) {
        guard let url = URL(string: base), staysHome(from: url, to: answered), let scope = scopeKey(of: url) else { return }
        keep(json, scope: scope)
    }

    /// true si un jeton bien formé et pas expiré a été gardé.
    @discardableResult
    private static func keep(_ json: [String: Any], scope: String) -> Bool {
        guard let value = json["tu"] as? String,
              value.range(of: #"^[A-Za-z0-9._-]{1,80}\z"#, options: .regularExpression) != nil,
              let ms = (json["tuExp"] as? NSNumber)?.doubleValue else { return false }
        let exp = Date(timeIntervalSince1970: ms / 1000)
        guard exp > Date() else { return false }
        lock.lock(); defer { lock.unlock() }
        loadLocked()
        var all = tokens ?? [:]
        guard all[scope]?.value != value else { return true }
        all[scope] = (value, exp)
        tokens = all
        saveLocked()
        return true
    }

    /// Réponse 403 d'un /api/proxy qui refuse le jeton envoyé (`X-TU-Token` :
    /// bad, expired ; clé changée côté serveur) : celui de ce serveur est
    /// oublié, le prochain sera redemandé.
    static func noteRefusal(_ response: URLResponse?, for url: URL) {
        guard let http = response as? HTTPURLResponse, http.statusCode == 403,
              let why = http.value(forHTTPHeaderField: "X-TU-Token"), why == "bad" || why == "expired",
              let scope = scopeKey(of: url) else { return }
        lock.lock(); defer { lock.unlock() }
        loadLocked()
        guard tokens?[scope] != nil else { return }
        tokens?[scope] = nil
        saveLocked()
    }

    // MARK: Adresses
    /// `link` avec `tu=<jeton>` quand c'est une adresse /api/proxy de nos
    /// serveurs (ou du Worker personnel, avec son jeton à lui) qui n'en a pas,
    /// et qu'un jeton valable est connu pour ce serveur ; sinon tel quel.
    static func stamp(_ link: String) -> String {
        guard let comps = URLComponents(string: link), comps.fragment == nil,
              let url = comps.url, url.path.hasSuffix("/api/proxy"),
              !(comps.queryItems ?? []).contains(where: { $0.name == "tu" }),
              let scope = scopeKey(of: url), let token = valid(scope) else { return link }
        // Caractères sûrs (vérifiés à la réception) : rien à encoder.
        return link + (comps.percentEncodedQuery == nil ? "?" : "&") + "tu=" + token
    }

    /// Avant de fabriquer une adresse /api/proxy de `base` : sans jeton encore
    /// valable une heure au moins pour son serveur, GET <base>/api/token, 4 s
    /// au plus. Échec ou 404 (fonction coupée, relais qui n'a pas encore de
    /// clé, serveur ancien) : sans jeton, pas d'autre essai vers cette adresse
    /// avant 10 min.
    static func ensure(base: String) async {
        guard let url = URL(string: base), let scope = scopeKey(of: url),
              valid(scope, margin: 3600) == nil,
              let task = request(base: base, scope: scope) else { return }
        await task.value
    }

    // MARK: Interne
    /// Jeton de cette portée encore valable `margin` secondes au moins ; nil sinon.
    private static func valid(_ scope: String, margin: TimeInterval = 0) -> String? {
        lock.lock(); defer { lock.unlock() }
        loadLocked()
        guard let t = tokens?[scope], t.exp.timeIntervalSinceNow > margin else { return nil }
        return t.value
    }

    /// Demande à /api/token en cours pour `base`, lancée au besoin ; nil si
    /// cette adresse vient d'échouer.
    private static func request(base: String, scope: String) -> Task<Void, Never>? {
        lock.lock(); defer { lock.unlock() }
        if (quietUntil[base] ?? .distantPast) > Date() { return nil }
        if let running = pending[base] { return running }
        let task = Task { await ProxyToken.fetch(base: base, scope: scope) }
        pending[base] = task
        return task
    }

    private static func fetch(base: String, scope: String) async {
        var got = false
        if let url = URL(string: base + "/api/token") {
            var req = URLRequest(url: url, timeoutInterval: 4)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            if let (data, resp) = try? await data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                got = keep(json, scope: scope)
            }
        }
        finish(base: base, got: got)
    }

    private static func finish(base: String, got: Bool) {
        lock.lock(); defer { lock.unlock() }
        pending[base] = nil
        if !got { quietUntil[base] = Date().addingTimeInterval(10 * 60) }
    }

    /// Sous `lock` : jetons gardés sur l'appareil, relus une fois.
    private static func loadLocked() {
        guard tokens == nil else { return }
        var out: [String: (value: String, exp: Date)] = [:]
        let saved = UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Any]] ?? [:]
        let now = Date().timeIntervalSince1970
        for (scope, x) in saved {
            guard let value = x["tu"] as? String, let exp = (x["exp"] as? NSNumber)?.doubleValue, exp > now else { continue }
            out[scope] = (value, Date(timeIntervalSince1970: exp))
        }
        tokens = out
    }

    /// Sous `lock` : gardés sur l'appareil, sans les expirés.
    private static func saveLocked() {
        let now = Date()
        var saved: [String: [String: Any]] = [:]
        for (scope, t) in tokens ?? [:] where t.exp > now {
            saved[scope] = ["tu": t.value, "exp": t.exp.timeIntervalSince1970]
        }
        UserDefaults.standard.set(saved, forKey: key)
    }
}
