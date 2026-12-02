import Foundation

// ═══════════════════════════════════════════════════════════════════════════
//  « Mon proxy » (source « proxy », demande de bamy) : un proxy HTTP à soi
//  — hôte:port, identifiant et mot de passe facultatifs —, comme ceux de
//  TTV LOL PRO (github.com/younesaassila/ttv-lol-pro).
//
//  Twitch choisit ses pubs d'après l'adresse qui demande le direct : le
//  jeton de lecture (GQL), la liste maîtresse d'usher et les playlists de la
//  vidéo passent par le proxy, dans une session à part (requêtes https par
//  CONNECT) ; les segments vidéo restent lus en direct sur le CDN. C'est ce
//  que fait le tweak TwitchAdBlock (gunnerkidBT), qui fait passer GQL, usher,
//  *.playlist.ttvnw.net et video-weaver par son proxy.
//
//  Réglages → Lecteur, sous « Ma source » (LiveProxyRow). L'adresse et
//  l'identifiant sont des réglages (sauvegarde : « customProxy »,
//  « customProxyUser ») ; le mot de passe va dans le trousseau, jamais dans
//  la sauvegarde. Compilé aussi pour l'Apple TV (getLive), qui ne le règle pas.
//
//  Plusieurs proxys (carte du 30/11) : « Mon proxy » (source « proxy »,
//  clés d'avant), puis « Mon proxy 2 » à « Mon proxy 5 » (« proxy2 »…,
//  clés suffixées « _2 »…), chacun une source de l'ordre, avec ses
//  identifiants, sa session et son dernier résultat.
// ═══════════════════════════════════════════════════════════════════════════
enum LiveProxy {
    /// Proxys réglables : 1 (« Mon proxy ») à 5.
    static let slots = 1...5

    /// « hôte:port » du proxy n (vide : pas de proxy).
    static func addressKey(_ slot: Int) -> String { slot == 1 ? "cfg_live_proxy" : "cfg_live_proxy_\(slot)" }
    /// Identifiant (vide : proxy sans identifiants).
    static func userKey(_ slot: Int) -> String { slot == 1 ? "cfg_live_proxy_user" : "cfg_live_proxy_user_\(slot)" }
    /// Mot de passe, dans le trousseau (Keychain).
    private static func passwordKey(_ slot: Int) -> String { slot == 1 ? "live_proxy_password" : "live_proxy_password_\(slot)" }

    /// Source du proxy n : « proxy », puis « proxy2 »…
    static func id(_ slot: Int) -> String { slot == 1 ? "proxy" : "proxy\(slot)" }

    /// Numéro du proxy d'une source (« proxy3 » → 3), nil pour une autre.
    static func slot(of id: String) -> Int? {
        if id == "proxy" { return 1 }
        guard id.hasPrefix("proxy"), let n = Int(id.dropFirst("proxy".count)), n >= 2, slots.contains(n) else { return nil }
        return n
    }

    // MARK: Adresse
    /// Adresse saisie → « hôte:port » (minuscules ; IPv6 entre crochets), ou
    /// nil si ce n'est pas celle d'un proxy. « http:// » et « / » final
    /// tolérés ; ni chemin ni identifiants dans l'adresse (ils ont leurs
    /// champs) ; port de 1 à 65535.
    static func normalized(_ raw: String) -> String? {
        var v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.lowercased().hasPrefix("http://") { v = String(v.dropFirst("http://".count)) }
        while v.hasSuffix("/") { v.removeLast() }
        guard let parts = split(v) else { return nil }
        return parts.host.contains(":") ? "[\(parts.host)]:\(parts.port)" : "\(parts.host):\(parts.port)"
    }

    /// Adresse collée avec ses identifiants, sous l'une des formes des
    /// fournisseurs : « identifiant:mot de passe@hôte:port » (celle de TTV LOL
    /// PRO) ou « hôte:port:identifiant:mot de passe ». Rend l'adresse et les
    /// identifiants à part (LiveProxyRow les remet dans leurs champs), nil
    /// pour une autre forme.
    static func credentialsSplit(_ raw: String) -> (address: String, user: String, password: String)? {
        var v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.lowercased().hasPrefix("http://") { v = String(v.dropFirst("http://".count)) }
        if let at = v.lastIndex(of: "@") {
            let creds = v[..<at]
            let address = String(v[v.index(after: at)...])
            guard let colon = creds.firstIndex(of: ":") else { return (address, String(creds), "") }
            return (address, String(creds[..<colon]), String(creds[creds.index(after: colon)...]))
        }
        let parts = v.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
        guard !v.hasPrefix("["), parts.count == 4, Int(parts[1]) != nil else { return nil }
        return ("\(parts[0]):\(parts[1])", String(parts[2]), String(parts[3]))
    }

    /// « hôte:port » → hôte (sans crochets) et port, ou nil.
    private static func split(_ v: String) -> (host: String, port: Int)? {
        guard !v.isEmpty, v.count <= 260, let colon = v.lastIndex(of: ":"),
              let port = Int(v[v.index(after: colon)...]), (1...65535).contains(port) else { return nil }
        var host = String(v[..<colon]).lowercased()
        if host.hasPrefix("["), host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
            guard host.contains(":"),
                  host.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "." }) else { return nil }
        } else {
            guard let first = host.first, first.isLetter || first.isNumber,
                  host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) })
            else { return nil }
        }
        return (host, port)
    }

    /// Proxy n réglé et valable : hôte et port ; nil sans.
    static func endpoint(_ slot: Int) -> (host: String, port: Int)? {
        UserDefaults.standard.string(forKey: addressKey(slot)).flatMap { normalized($0) }.flatMap { split($0) }
    }

    static func isConfigured(_ slot: Int) -> Bool { endpoint(slot) != nil }

    /// Sources des proxys réglés (« proxy », « proxy3 »…), dans l'ordre des réglages.
    static var configuredIDs: [String] { slots.filter { isConfigured($0) }.map { id($0) } }

    /// « port 8080 » du proxy réglé (« #2 · port 8080 » pour le 2e…), pour le
    /// journal (joint aux signalements) : ni l'hôte — un proxy payant peut
    /// n'être protégé que par son adresse —, ni les identifiants.
    static func logLabel(_ slot: Int) -> String {
        endpoint(slot).map { slot == 1 ? "port \($0.port)" : "#\(slot) · port \($0.port)" } ?? ""
    }

    // MARK: Identifiants
    static func user(_ slot: Int) -> String { UserDefaults.standard.string(forKey: userKey(slot)) ?? "" }
    static func password(_ slot: Int) -> String { Keychain.loadToken(passwordKey(slot)) ?? "" }

    /// Mot de passe rangé dans le trousseau ; vide ou nil : retiré.
    static func setPassword(_ value: String?, slot: Int) {
        Keychain.storeToken((value ?? "").isEmpty ? nil : value, for: passwordKey(slot))
    }

    // MARK: Session
    private static let lock = NSLock()
    /// Session de chaque proxy, et ce pour quoi elle a été faite (adresse, identifiants).
    private static var cached: [Int: (key: String, session: URLSession)] = [:]

    /// Session qui passe par le proxy n (nil sans lui), refaite quand
    /// l'adresse ou les identifiants changent. L'ancienne n'est jamais
    /// invalidée : le chargeur des playlists garde celle d'un direct lancé
    /// avec elle (LivePlaylistLoader.route), et une session invalidée ne
    /// pourrait plus rien charger.
    static func session(_ slot: Int) -> URLSession? {
        guard let endpoint = endpoint(slot) else { return nil }
        let key = "\(endpoint.host)|\(endpoint.port)|\(user(slot))|\(password(slot))"
        lock.lock(); defer { lock.unlock() }
        if let kept = cached[slot], kept.key == key { return kept.session }
        let made = makeSession(host: endpoint.host, port: endpoint.port, slot: slot)
        cached[slot] = (key, made)
        return made
    }

    private static func makeSession(host: String, port: Int, slot: Int) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        // Sans cache : une playlist de direct change toutes les 2 s.
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        // Clés écrites en clair : les constantes HTTPS de CFNetwork
        // (kCFNetworkProxiesHTTPSEnable…) n'existent que sur macOS, mais iOS
        // et tvOS lisent ces clés ; les requêtes https passent alors par le
        // proxy avec CONNECT.
        config.connectionProxyDictionary = [
            "HTTPEnable": 1, "HTTPProxy": host, "HTTPPort": port,
            "HTTPSEnable": 1, "HTTPSProxy": host, "HTTPSPort": port,
        ]
        return URLSession(configuration: config, delegate: ProxyAuth.of(slot), delegateQueue: nil)
    }

    // MARK: Résultat
    /// Ce qu'a donné le dernier essai du proxy (direct ou « Tester ») : de
    /// quoi le dire dans les réglages.
    enum Status: Equatable {
        case ok
        /// Pas de réponse du proxy (adresse, port, réseau).
        case unreachable
        /// Identifiants absents ou refusés (407).
        case auth
        /// Twitch répond par le proxy, mais refuse (code HTTP).
        case refused(Int)

        /// Texte des réglages ({c} : `code`).
        var messageKey: String {
            switch self {
            case .ok:          return "src_proxy_ok"
            case .unreachable: return "src_proxy_unreachable"
            case .auth:        return "src_proxy_auth"
            case .refused:     return "src_proxy_failed"
            }
        }

        /// Code HTTP d'un refus de Twitch, vide sinon.
        var code: String {
            if case .refused(let status) = self { return String(status) }
            return ""
        }
    }

    private static var statuses: [Int: Status] = [:]

    /// Dernier résultat du proxy n ; nil s'il n'y en a pas eu depuis le lancement.
    static func lastStatus(_ slot: Int) -> Status? {
        lock.lock(); defer { lock.unlock() }
        return statuses[slot]
    }

    static func record(_ value: Status, slot: Int) {
        lock.lock(); statuses[slot] = value; lock.unlock()
    }

    // MARK: Envoi
    /// Demande envoyée par le proxy n (getLive : jeton, liste maîtresse ;
    /// « Tester ») : corps et code HTTP, ou nil si le proxy ne l'a pas menée
    /// au bout — injoignable, identifiants refusés (407) —, dit au journal et
    /// retenu pour les réglages. Une demande abandonnée (lecteur fermé pendant
    /// le chargement) ne compte pas.
    static func send(_ request: URLRequest, through session: URLSession, slot: Int) async -> (data: Data, status: Int)? {
        let auth = ProxyAuth.of(slot)
        let refusals = auth.refusals
        do {
            let (data, resp) = try await session.tracedData(for: request)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code != 407 else {
                record(.auth, slot: slot)
                logger.error("LIVE", "❌ Mon proxy : identifiants refusés (407)", logLabel(slot))
                return nil
            }
            return (data, code)
        } catch {
            if auth.refusals != refusals {
                record(.auth, slot: slot)
                logger.error("LIVE", "❌ Mon proxy : identifiants refusés (407)", logLabel(slot))
            } else if (error as? URLError)?.code == .cancelled || Task.isCancelled {
                return nil
            } else {
                record(.unreachable, slot: slot)
                logger.error("LIVE", "❌ Mon proxy injoignable", "\(logLabel(slot)) · \(error.localizedDescription)")
            }
            return nil
        }
    }

    /// « Tester » (réglages) : une petite demande publique à GQL par le proxy
    /// n (`query { __typename }`), son résultat retenu comme celui d'un direct.
    static func check(_ slot: Int) async -> Status {
        guard let proxied = session(slot), let url = URL(string: "https://gql.twitch.tv/gql") else { return .unreachable }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue(kGQLClientID, forHTTPHeaderField: "Client-ID")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(#"{"query":"query { __typename }"}"#.utf8)
        logger.info("LIVE", "Test de mon proxy…", logLabel(slot))
        guard let res = await send(req, through: proxied, slot: slot) else { return lastStatus(slot) ?? .unreachable }
        let ok = res.status == 200 && String(decoding: res.data, as: UTF8.self).contains("Query")
        let result: Status = ok ? .ok : .refused(res.status)
        record(result, slot: slot)
        if ok {
            logger.success("LIVE", "✅ Mon proxy répond", logLabel(slot))
        } else {
            logger.warn("LIVE", "⚠️ Twitch ne répond pas par mon proxy (\(res.status))", logLabel(slot))
        }
        return result
    }
}

/// Identifiants d'un proxy, quand il répond 407 : donnés une fois par
/// demande. Absents ou refusés, la demande échoue (comptée : LiveProxy.send
/// le dit) et getLive passe à la source suivante. Un par proxy (ses
/// identifiants à lui).
private final class ProxyAuth: NSObject, URLSessionTaskDelegate {
    private static let registryLock = NSLock()
    private static var registry: [Int: ProxyAuth] = [:]

    static func of(_ slot: Int) -> ProxyAuth {
        registryLock.lock(); defer { registryLock.unlock() }
        if let kept = registry[slot] { return kept }
        let made = ProxyAuth(slot: slot)
        registry[slot] = made
        return made
    }

    private let slot: Int
    private init(slot: Int) { self.slot = slot }

    private let lock = NSLock()
    private var refused = 0

    /// Identifiants refusés depuis le lancement.
    var refusals: Int {
        lock.lock(); defer { lock.unlock() }
        return refused
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        // Le reste (certificat de Twitch au bout du tunnel) : comme d'habitude.
        guard challenge.protectionSpace.isProxy() else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        let user = LiveProxy.user(slot)
        guard challenge.previousFailureCount == 0, !user.isEmpty else {
            lock.lock(); refused += 1; lock.unlock()
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential,
                          URLCredential(user: user, password: LiveProxy.password(slot), persistence: .forSession))
    }
}
