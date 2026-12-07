import Foundation

/// Temps regardé par chaîne, sur cet appareil seulement : de quoi ranger les
/// chaînes suivies par « Les plus regardées » (Réglages → Personnaliser,
/// demande de la to-do Discord). La lecture d'un direct ou d'une VOD
/// compte pour sa chaîne ; le score perd la moitié de sa valeur tous les
/// 30 jours, 300 chaînes au plus. Même calcul que le site (tu_watch_time :
/// [secondes, date]), mais la date est ici en secondes (en ms sur le site et
/// Android) ; ni synchronisé ni dans la sauvegarde.
enum WatchTime {
    private static let key = "tu_watch_time"
    private static let halfLife: TimeInterval = 30 * 86_400
    private static let maxChannels = 300
    /// Ce qui se lit en ce moment, et depuis quand ce n'est pas compté.
    private static var current: (login: String, since: Date)?
    private static var tick: Task<Void, Never>?

    /// Score de chaque chaîne (pseudo en minuscules), en secondes, à l'instant `now`.
    static func scores(now: Date = Date()) -> [String: Double] {
        let all = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        var out: [String: Double] = [:]
        for (login, raw) in all {
            guard let v = raw as? [Double], v.count == 2, v[0].isFinite, v[1].isFinite else { continue }
            out[login] = v[0] * pow(0.5, max(0, now.timeIntervalSince1970 - v[1]) / halfLife)
        }
        return out
    }

    /// Ajoute `seconds` au score de la chaîne ; les plus petits scores
    /// partent au-delà de 300 chaînes.
    static func add(_ login: String, seconds: TimeInterval) {
        let l = login.lowercased()
        guard seconds > 0, l.range(of: "^[a-z0-9_]{1,25}$", options: .regularExpression) != nil else { return }
        let now = Date()
        var all = scores(now: now)
        all[l, default: 0] += seconds
        let t = now.timeIntervalSince1970
        let kept = all.filter { $0.value >= 1 }.sorted { $0.value > $1.value }.prefix(maxChannels)
        var out: [String: [Double]] = [:]
        for (k, v) in kept { out[k] = [v.rounded(), t] }
        UserDefaults.standard.set(out, forKey: key)
    }

    /// La chaîne en lecture (nil : rien, en pause, ou un clip). Le temps
    /// passé sur la précédente lui est compté ; pendant la lecture, il l'est
    /// chaque minute (un arrêt brutal de l'app n'en perd pas plus).
    static func track(_ login: String?) {
        let l = login?.lowercased()
        guard l != current?.login else { return }
        flush()
        tick?.cancel()
        tick = nil
        guard let l else { current = nil; return }
        current = (l, Date())
        tick = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard !Task.isCancelled else { return }
                WatchTime.flush()
            }
        }
    }

    /// Compte le temps écoulé depuis le dernier passage. Une minute et demie
    /// au plus : au-delà, l'app a été suspendue entre-temps, sans lecture.
    private static func flush() {
        guard let c = current else { return }
        let now = Date()
        let elapsed = now.timeIntervalSince(c.since)
        if elapsed > 0 { add(c.login, seconds: min(elapsed, 90)) }
        current = (c.login, now)
    }
}
