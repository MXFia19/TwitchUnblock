import AVFoundation

// ═══════════════════════════════════════════════════════════════════════════
//  Direct au plus près : playlists de direct réécrites pour AVPlayer.
//
//  Twitch annonce des segments de 6 s (EXT-X-TARGETDURATION:6) qui en durent
//  2. AVPlayer s'y fie : il ne relit la liste que toutes les 6 s, et se tient
//  par défaut à trois fois cette durée du bord — 18 s, plus le temps que le
//  segment arrive : une vingtaine de secondes de retard. Réécrite avec la
//  vraie durée, la liste est relue toutes les 2 s et le lecteur peut tenir à
//  quelques secondes du bord (LiveLatencyController).
//
//  La liste passe par ce chargeur (adresse `tulive://…`) ; les segments, eux,
//  restent lus sur le CDN en direct (adresses absolues). Les lignes
//  TWITCH-PREFETCH (segments pas encore finis) sont retirées. Utilisé avec le
//  mode faible latence pour la durée cible ; les pubs sont toujours filtrées.
//  AirPlay ne sait pas lire ces adresses : repli sur la playlist d'origine
//  (VodUnmuteLoader.fallBackForAirPlay).
// ═══════════════════════════════════════════════════════════════════════════
final class LivePlaylistLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let shared = LivePlaylistLoader()
    static let scheme = LivePlaylistRewriter.scheme
    static let bufferedScheme = LivePlaylistRewriter.bufferedScheme
    static let playlistNotification = Notification.Name("TULivePlaylist")
    private var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]
    /// Variantes d'une liste maîtresse passée par le chargeur → la maîtresse.
    private let owners = PlaylistOwners()

    let queue = DispatchQueue(label: "twitchunblock.live")
    /// Sans cache : une playlist de direct change toutes les 2 s.
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    /// Playlists lues par une autre session que celle du chargeur (PlaylistRoutes).
    private static let routes = PlaylistRoutes()

    // MARK: Adresses
    static func wrap(_ links: QualityLinks, lowLatency: Bool = true) -> QualityLinks {
        links.mapValues { LivePlaylistRewriter.wrap($0, lowLatency: lowLatency) }
    }

    static func unwrap(_ url: URL) -> URL? { LivePlaylistRewriter.unwrap(url) }

    /// Ces playlists (liens d'un direct, en https ou déjà enveloppés) seront
    /// lues par `session` : celle de Mon proxy (LiveProxy), pour que Twitch
    /// voie son adresse et pas celle de l'appareil. Les segments, eux,
    /// restent lus en direct sur le CDN.
    static func route(_ links: [String], through session: URLSession) {
        routes.add(links.compactMap { URL(string: $0).map { LivePlaylistRewriter.unwrap($0) } }, session: session)
    }

    /// Session de cette playlist si elle n'est pas lue en direct (Mon proxy),
    /// pour l'adresse elle-même ou pour la maîtresse dont elle vient. Aussi
    /// pour qui relit la playlist hors du chargeur (AdBreakMonitor.adWait) :
    /// lue sans le proxy, Twitch voyait l'adresse de l'appareil.
    static func routedSession(for url: URL) -> URLSession? {
        routes.session(for: url) ?? shared.owners.owner(of: url).flatMap { routes.session(for: $0) }
    }

    // MARK: Chargement
    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        guard let url = loadingRequest.request.url, LivePlaylistRewriter.isWrapped(url),
              let real = Self.unwrap(url) else { return false }
        let id = ObjectIdentifier(loadingRequest)
        tasks[id] = Task {
            let data = await self.playlist(real, lowLatency: url.scheme == Self.scheme)
            self.queue.async {
                self.tasks.removeValue(forKey: id)
                guard !loadingRequest.isCancelled else { return }
                if let data {
                    loadingRequest.dataRequest?.respond(with: data)
                    loadingRequest.finishLoading()
                } else {
                    loadingRequest.finishLoading(with: URLError(.badServerResponse))
                }
            }
        }
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        tasks.removeValue(forKey: ObjectIdentifier(loadingRequest))?.cancel()
    }

    private func playlist(_ url: URL, lowLatency: Bool) async -> Data? {
        let req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        // Direct lancé par Mon proxy : ses playlists (et les variantes d'une
        // maîtresse qui vient de lui) repassent par lui ; les autres, par nous.
        let via = Self.routedSession(for: url) ?? session
        guard let (data, resp) = try? await via.tracedData(for: req), !Task.isCancelled,
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        guard text.hasPrefix("#EXTM3U") else { return nil }
        let playlist = TwitchAdPlaylist(text)
        logger.trace("LIVE", playlist.segments.isEmpty ? "Liste maîtresse lue" : "Playlist du direct lue",
                     "\(url.host ?? "?") · \(playlist.segments.count) segments · \(playlist.breaks.count) pause(s) pub · \(data.count / 1024) Ko")
        let rewritten = Self.rewrite(text, base: resp.url ?? url, lowLatency: lowLatency)
        // Liste maîtresse (qualité « Auto ») : AVPlayer lit ensuite ses
        // variantes, par ce chargeur aussi, mais l'élément (et son guetteur
        // de pubs) ne connaît que l'adresse de la maîtresse. On retient d'où
        // viennent les variantes : leurs instantanés portent cette adresse
        // en « owner », sinon le compte à rebours manquait en Auto.
        if playlist.segments.isEmpty {
            owners.remember(LivePlaylistRewriter.wrappedChildren(in: rewritten), of: owners.owner(of: url) ?? url)
        }
        let owner = owners.owner(of: url)
        // Feed the countdown even when AVPlayer is waiting on an all-GAP
        // playlist and hasn't produced timed metadata or a currentDate yet.
        await MainActor.run {
            guard !Task.isCancelled else { return }
            var info: [String: Any] = ["playlist": playlist]
            if let owner { info["owner"] = owner }
            NotificationCenter.default.post(name: Self.playlistNotification, object: url, userInfo: info)
        }
        return Data(rewritten.utf8)
    }

    static func rewrite(_ text: String, base: URL, lowLatency: Bool = true) -> String {
        LivePlaylistRewriter.rewrite(text, base: base, lowLatency: lowLatency)
    }
}

/// Variante → liste maîtresse dont elle vient (adresses https, en texte).
/// Appelé depuis plusieurs tâches à la fois : protégé par un verrou ; les
/// plus anciennes oubliées au-delà de 400 entrées (adresses de séance
/// renouvelées au fil des heures), jamais les dernières. Vidée en entier,
/// elle faisait perdre aux autres directs du multi-live leur compte à
/// rebours des pubs et « Mon proxy ».
final class PlaylistOwners {
    private let lock = NSLock()
    private var map: [String: URL] = [:]
    private var order: [String] = []

    func remember(_ children: [URL], of owner: URL) {
        guard !children.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        for child in children where child != owner {
            let key = child.absoluteString
            if map.updateValue(owner, forKey: key) == nil { order.append(key) }
        }
        guard order.count > 400 else { return }
        let drop = order.count - 300
        for key in order.prefix(drop) { map.removeValue(forKey: key) }
        order.removeFirst(drop)
    }

    func owner(of url: URL) -> URL? {
        lock.lock(); defer { lock.unlock() }
        return map[url.absoluteString]
    }
}

/// Playlist → session qui la lit (source « Mon proxy » : celle du proxy),
/// adresses https en texte. Appelé depuis plusieurs tâches à la fois :
/// protégé par un verrou ; les plus anciennes oubliées au-delà de 400
/// (adresses de séance renouvelées au fil des heures), jamais les dernières.
final class PlaylistRoutes {
    private let lock = NSLock()
    private var map: [String: URLSession] = [:]
    private var order: [String] = []

    func add(_ urls: [URL], session: URLSession) {
        lock.lock(); defer { lock.unlock() }
        for url in urls {
            let key = url.absoluteString
            if map.updateValue(session, forKey: key) == nil { order.append(key) }
        }
        guard order.count > 400 else { return }
        let drop = order.count - 300
        for key in order.prefix(drop) { map.removeValue(forKey: key) }
        order.removeFirst(drop)
    }

    func session(for url: URL) -> URLSession? {
        lock.lock(); defer { lock.unlock() }
        return map[url.absoluteString]
    }
}
