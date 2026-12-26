import Foundation

// ═══════════════════════════════════════════════════════════════════════════
//  Pauses pub : passer à un flux du direct qui n'a pas de pub.
//
//  AdFreeFinder cherche ce flux, dans l'ordre qu'on lui donne
//  (adFreeCandidates, TwitchAPI). Un flux ouvert qui a lui aussi une pub est
//  gardé, et le bord de sa playlist relu jusqu'à ce qu'elle finisse : Twitch
//  coud ses pubs par séance et selon l'heure, donc une séance neuve à chaque
//  essai pouvait retomber à chaque fois sur une pub d'ouverture. Quand toutes
//  les sources ont une pub en même temps, l'image revient ainsi sur la
//  première qui n'en a plus, au lieu d'attendre la fin de la pause.
//
//  AdBackupController fait la bascule et le retour pour les tuiles du
//  multi-live et le lecteur de l'Apple TV. Le lecteur de l'iPhone a la sienne
//  (MainTabView.startAdBackup : qualités supérieures, enregistrement, image
//  verticale), avec le même AdFreeFinder.
//
//  Foundation seulement : vérifié seul par tools/test-ad-backup.sh.
// ═══════════════════════════════════════════════════════════════════════════

/// Un flux du direct, dans toutes ses qualités, prêt à lire. `source` : celle
/// à nommer dans le lecteur ; nil pour le flux autoplay de Twitch.
struct AdStream: Equatable {
    let links: QualityLinks
    let variants: [String: VariantInfo]
    let source: String?
}

/// Un flux à essayer pendant une pause pub. `key` le désigne d'un essai à
/// l'autre ; `open` ouvre une séance (nil : injoignable).
struct AdFreeCandidate {
    let key: String
    let open: @MainActor () async -> AdStream?
}

/// Réglage « Pendant les pubs : autre source ou 360p », actif par défaut.
enum AdBackupSetting {
    static let key = "cfg_ad_backup"
    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

@MainActor
final class AdFreeFinder {
    /// Secondes entre deux passages sur la liste.
    static let pace: TimeInterval = 5
    /// Séance gardée au plus : la plus longue pause de Twitch (3 min).
    private static let maxAge: TimeInterval = 180
    /// Flux injoignable : pas redemandé avant.
    private static let retry: TimeInterval = 20

    private struct Opened {
        var stream: AdStream?
        let at: Date
        var nextCheck: Date
    }
    private var opened: [String: Opened] = [:]
    private let now: () -> Date

    init(now: @escaping () -> Date = { Date() }) { self.now = now }

    /// Premier flux de la liste dont le bord est sans pub ; nil si aucun ne
    /// l'est pour l'instant. `edge` : secondes de pub au bord de sa playlist
    /// (0 : sans pub, nil : injoignable).
    func pick(_ candidates: [AdFreeCandidate],
              edge: @MainActor (AdStream) async -> TimeInterval?) async -> (key: String, stream: AdStream)? {
        for candidate in candidates {
            guard !Task.isCancelled else { return nil }
            let key = candidate.key
            var known = opened[key]
            if let at = known?.at, now().timeIntervalSince(at) > Self.maxAge { known = nil }
            if let known, now() < known.nextCheck { continue }
            let at: Date, stream: AdStream
            if let known, let open = known.stream {
                (at, stream) = (known.at, open)
            } else if let fresh = await candidate.open() {
                (at, stream) = (now(), fresh)
            } else {
                fail(key)
                continue
            }
            switch await edge(stream) {
            case .some(let wait) where wait <= 0:
                opened[key] = Opened(stream: stream, at: at, nextCheck: now())
                return (key, stream)
            case .some(let wait):
                if known == nil { logger.info("PUB", "Pub aussi sur un flux de secours", "\(key) · \(Int(wait)) s") }
                // Une pub peut finir plus tôt que prévu : relu au plus tard 10 s après.
                opened[key] = Opened(stream: stream, at: at,
                                     nextCheck: now().addingTimeInterval(min(max(wait, 1), 10)))
            case .none:
                logger.warn("PUB", "Flux de secours injoignable", key)
                fail(key)
            }
        }
        return nil
    }

    /// Flux injoignable, ou en échec dans le lecteur : une séance neuve, et
    /// pas tout de suite.
    func fail(_ key: String) {
        opened[key] = Opened(stream: nil, at: now(), nextCheck: now().addingTimeInterval(Self.retry))
    }

    /// Autre lecture : plus rien à garder.
    func reset() { opened = [:] }
}

@MainActor
final class AdBackupController {
    /// Flux à essayer pour la source d'avant la pause (adFreeCandidates).
    var candidates: @MainActor (AdStream) -> [AdFreeCandidate] = { _ in [] }
    /// Secondes de pub au bord d'un flux, dans la qualité que ce lecteur en lirait.
    var edge: @MainActor (AdStream) async -> TimeInterval? = { _ in nil }
    /// Lecture en route (pas en pause) : sans elle, rien ne bascule.
    var ready: @MainActor () -> Bool = { true }
    /// Le lecteur passe à ce flux ; `back` : retour à la source d'avant.
    var show: @MainActor (_ stream: AdStream, _ back: Bool) -> Void = { _, _ in }

    /// Source habituelle de cette lecture, retrouvée à la fin de la pause.
    private(set) var main: AdStream?
    /// Flux de secours à l'écran.
    private var current: (key: String, stream: AdStream)?
    var isActive: Bool { current != nil }

    private let finder: AdFreeFinder
    private let enabled: () -> Bool
    private let now: () -> Date
    private let sleep: (TimeInterval) async -> Void
    /// Pause à l'écran (AdBreakWatcher).
    private var inBreak = false
    private var breakLeft: Int = 0
    private var search: Task<Void, Never>?
    private var comeback: Task<Void, Never>?
    private var lastReturn: Date?
    private var quickAds = 0
    private var fails = 0
    private var lastFail: Date?
    /// Échecs oubliés après ce délai : un direct laissé ouvert des heures
    /// n'avait plus aucune bascule après trois ratés de sa première pause.
    private static let failMemory: TimeInterval = 600

    init(enabled: @escaping () -> Bool = { AdBackupSetting.enabled },
         now: @escaping () -> Date = { Date() },
         sleep: @escaping (TimeInterval) async -> Void = {
             try? await Task.sleep(nanoseconds: UInt64(max(0, $0) * 1_000_000_000))
         }) {
        self.enabled = enabled
        self.now = now
        self.sleep = sleep
        finder = AdFreeFinder(now: now)
    }

    /// Le lecteur lit cette source : toute bascule précédente est oubliée.
    func begin(_ main: AdStream) {
        end()
        self.main = main
    }

    /// Lecture arrêtée, ou relancée.
    func end() {
        search?.cancel()
        search = nil
        comeback?.cancel()
        comeback = nil
        current = nil
        main = nil
        inBreak = false
        finder.reset()
    }

    /// Secondes restantes de la pause à l'écran, nil hors pause.
    func breakChanged(_ left: Int?) {
        inBreak = left != nil
        breakLeft = left ?? 0
        startSearch()
    }

    /// Le flux de secours s'est arrêté sur une erreur : retour à la source
    /// d'avant ; au troisième échec, plus de bascule pendant dix minutes.
    func failed() {
        guard let current else { return }
        fails += 1
        lastFail = now()
        finder.fail(current.key)
        logger.warn("PUB", "Flux de secours en échec", "\(current.key) · retour à la source d'avant")
        goBack()
    }

    private func startSearch() {
        if let lastFail, now().timeIntervalSince(lastFail) > Self.failMemory {
            fails = 0
            self.lastFail = nil
        }
        guard inBreak, main != nil, search == nil, fails < 3 else { return }
        search = Task { [weak self, sleep] in
            while !Task.isCancelled {
                guard let more = await self?.searchOnce(), more, !Task.isCancelled else { break }
                await sleep(AdFreeFinder.pace)
            }
            // Annulée : `search` désigne déjà la suivante, ou plus rien.
            if !Task.isCancelled { self?.search = nil }
        }
    }

    /// Un essai. false : plus rien à chercher (pause finie, ou trop d'échecs).
    private func searchOnce() async -> Bool {
        guard inBreak, fails < 3, let main else { return false }
        guard enabled(), ready() else { return true }
        if let playing = current {
            // Bandeau resté de la source d'avant, ou pub qui finit : rien à faire.
            guard let own = await edge(playing.stream), own > 0, !Task.isCancelled else { return true }
            let free = await edge(main) == 0
            guard !Task.isCancelled, current?.key == playing.key, ready() else { return true }
            if free {
                goBack()
                return true
            }
        }
        let playing = current?.key
        let found = await finder.pick(candidates(main).filter { $0.key != playing }, edge: edge)
        // Pause finie pendant la recherche, ou lecture changée entre-temps.
        guard !Task.isCancelled, inBreak, ready(), current?.key == playing, let found else { return true }
        if playing == nil {
            // Pub revenue moins de 30 s après un retour : le séjour s'allonge
            // d'une minute à chaque fois, cinq au plus.
            let back = lastReturn.map { now().timeIntervalSince($0) } ?? .infinity
            quickAds = back < 30 ? quickAds + 1 : 0
        }
        current = found
        logger.info("PUB", "Pause pub : flux de secours", "\(found.key) · \(breakLeft) s")
        show(found.stream, false)
        scheduleReturn(after: max(TimeInterval(breakLeft) + 2, min(Double(quickAds) * 60, 300)))
        return true
    }

    /// Retour quand le bord de la source d'avant est sans pub. Vingt
    /// vérifications au plus, puis retour quand même (la pub restante y est
    /// filtrée et annoncée). Lecture en pause : on attend sa reprise.
    private func scheduleReturn(after delay: TimeInterval) {
        comeback?.cancel()
        comeback = Task { [weak self, sleep] in
            var wait = delay
            var checks = 0
            while true {
                await sleep(max(1, wait))
                guard !Task.isCancelled, let self, self.current != nil, let main = self.main else { return }
                wait = AdFreeFinder.pace
                guard self.ready() else { continue }
                checks += 1
                if checks <= 20 {
                    let pending = await self.edge(main)
                    guard !Task.isCancelled, self.current != nil else { return }
                    guard let pending else { continue }
                    if pending > 0 {
                        wait = min(pending + 1, 30)
                        continue
                    }
                    guard self.ready() else { continue }
                } else {
                    logger.warn("PUB", "Pub toujours là après 20 vérifications", "retour à la source d'avant")
                }
                self.goBack()
                return
            }
        }
    }

    private func goBack() {
        comeback?.cancel()
        comeback = nil
        guard current != nil, let main else { return }
        current = nil
        lastReturn = now()
        logger.info("PUB", "Fin de la pause pub : retour à la source d'avant", main.source)
        show(main, true)
    }
}
