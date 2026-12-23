import Foundation

// Bascule vers un flux sans pub (Sources/Services/AdBackup.swift), sur une
// horloge simulée : chaque flux a ses pubs, à ses heures.

/// Horloge que le test fait avancer : les attentes se réveillent dans l'ordre.
@MainActor
final class Clock {
    private(set) var time: TimeInterval = 0
    private var sleepers: [(at: TimeInterval, wake: CheckedContinuation<Void, Never>)] = []
    var date: Date { Date(timeIntervalSince1970: time) }

    func sleep(_ seconds: TimeInterval) async {
        await withCheckedContinuation { sleepers.append((time + seconds, $0)) }
    }

    /// Laisse finir les tâches prêtes.
    func settle() async { for _ in 0..<200 { await Task.yield() } }

    func advance(to end: TimeInterval) async {
        await settle()
        while let next = sleepers.map(\.at).min(), next <= end {
            time = next
            let due = sleepers.filter { $0.at <= next }
            sleepers.removeAll { $0.at <= next }
            due.forEach { $0.wake.resume() }
            await settle()
        }
        time = end
        await settle()
    }
}

/// Un direct simulé : pubs de chaque flux, et ce que le lecteur montre.
@MainActor
final class Scene {
    let clock = Clock()
    /// Pubs d'un flux : [début, fin[.
    var ads: [String: [Range<TimeInterval>]] = [:]
    /// Pub d'ouverture de chaque séance neuve d'un flux, en secondes.
    var preroll: [String: TimeInterval] = [:]
    var dead: Set<String> = []
    var order = ["other", "autoplay"]
    var playing = true
    private(set) var screen = "main"
    private(set) var history: [String] = []
    private(set) var opens: [String: Int] = [:]
    private var openedAt: [String: TimeInterval] = [:]
    let backup: AdBackupController

    static func stream(_ name: String) -> AdStream { AdStream(links: ["q": name], variants: [:], source: name) }

    init(enabled: Bool = true) {
        let clock = self.clock
        backup = AdBackupController(enabled: { enabled },
                                    now: { MainActor.assumeIsolated { clock.date } },
                                    sleep: { await clock.sleep($0) })
        backup.candidates = { [unowned self] _ in
            self.order.map { key in
                AdFreeCandidate(key: key) {
                    self.opens[key, default: 0] += 1
                    guard !self.dead.contains(key) else { return nil }
                    self.openedAt[key] = self.clock.time
                    return Self.stream(key)
                }
            }
        }
        backup.edge = { [unowned self] in self.wait($0.links["q"]!) }
        backup.ready = { [unowned self] in self.playing }
        backup.show = { [unowned self] stream, _ in
            self.screen = stream.links["q"]!
            self.history.append(self.screen)
        }
        backup.begin(Self.stream("main"))
    }

    private func wait(_ key: String) -> TimeInterval? {
        guard !dead.contains(key) else { return nil }
        let t = clock.time
        if let first = preroll[key], let at = openedAt[key], t < at + first { return at + first - t }
        return ads[key]?.first { $0.contains(t) }.map { $0.upperBound - t } ?? 0
    }

    /// Seconde par seconde, comme le guetteur des pauses (AdBreakWatcher).
    func run(to end: Int) async {
        var t = Int(clock.time)
        while t < end {
            let left = wait(screen).flatMap { $0 > 0 ? Int($0.rounded(.up)) : nil }
            backup.breakChanged(left)
            t += 1
            await clock.advance(to: TimeInterval(t))
        }
    }
}

@main
struct AdBackupTests {
    static var failed = 0
    static func expect(_ ok: Bool, _ what: String) {
        print("\(ok ? "ok  " : "FAIL") \(what)")
        if !ok { failed += 1 }
    }

    @MainActor static func main() async {
        // Pause sur la source seulement : l'autre source, puis retour.
        var s = Scene()
        s.ads["main"] = [10..<70]
        await s.run(to: 13)
        expect(s.screen == "other", "Une pause passe à l'autre source")
        await s.run(to: 100)
        expect(s.history == ["other", "main"], "Une seule bascule, puis retour à la source")

        // Autre source en pub : le flux autoplay.
        s = Scene()
        s.ads = ["main": [10..<70], "other": [10..<70]]
        await s.run(to: 13)
        expect(s.screen == "autoplay", "Autre source en pub : flux autoplay")

        // Toutes en pub : la première libérée, bien avant la fin de la pause.
        s = Scene()
        s.ads = ["main": [10..<130], "other": [10..<40], "autoplay": [10..<90]]
        await s.run(to: 39)
        expect(s.screen == "main", "Toutes les sources en pub : la source reste")
        await s.run(to: 52)
        expect(s.screen == "other", "La première source sans pub est prise en cours de pause")
        expect(s.opens["other"] == 1, "Sa séance est relue, pas rouverte")

        // Pub d'ouverture à chaque séance neuve : rouvrir sans cesse n'en sortait pas.
        s = Scene()
        s.ads["main"] = [10..<130]
        s.preroll = ["other": 30, "autoplay": 30]
        await s.run(to: 55)
        expect(s.screen == "other", "La pub d'ouverture d'une séance gardée finit")

        // Pub sur le flux de secours : un autre, ou la source si elle est libre.
        s = Scene()
        s.ads = ["main": [10..<100], "other": [30..<100]]
        await s.run(to: 45)
        expect(s.history == ["other", "autoplay"], "Pub sur le flux de secours : un autre flux")
        s = Scene()
        s.ads = ["main": [10..<40], "other": [35..<200], "autoplay": [0..<200]]
        await s.run(to: 60)
        expect(s.history == ["other", "main"], "Source libérée : retour dès qu'elle l'est")

        // Injoignables : rien ne change, et pas de demande à chaque passage.
        s = Scene()
        s.ads["main"] = [10..<70]
        s.dead = ["other", "autoplay"]
        await s.run(to: 100)
        expect(s.history.isEmpty, "Aucun flux joignable : rien ne change")
        expect(s.opens["other"]! <= 4, "Flux injoignable redemandé toutes les 20 s au plus (\(s.opens["other"]!) fois)")

        // En pause, réglage coupé, lecture arrêtée.
        s = Scene()
        s.ads["main"] = [10..<70]
        s.playing = false
        await s.run(to: 60)
        expect(s.history.isEmpty, "Lecture en pause : aucune bascule")
        s = Scene(enabled: false)
        s.ads["main"] = [10..<70]
        await s.run(to: 60)
        expect(s.history.isEmpty && s.opens.isEmpty, "Réglage coupé : rien n'est demandé")
        s = Scene()
        s.ads["main"] = [10..<70]
        await s.run(to: 20)
        s.backup.end()
        await s.run(to: 120)
        expect(s.history == ["other"], "Lecture arrêtée : plus de retour après coup")

        // Mise en pause pendant la bascule : le retour attend la reprise.
        s = Scene()
        s.ads["main"] = [10..<40]
        await s.run(to: 20)
        s.playing = false
        await s.run(to: 100)
        expect(s.screen == "other", "En pause : pas de retour")
        s.playing = true
        await s.run(to: 110)
        expect(s.screen == "main", "Lecture reprise : retour à la source")

        // Flux de secours en échec : retour, un autre flux, et arrêt au troisième.
        s = Scene()
        s.ads["main"] = [10..<400]
        for _ in 0..<6 {
            await s.run(to: Int(s.clock.time) + 40)
            s.backup.failed()
        }
        expect(s.screen == "main" && s.history.filter { $0 != "main" }.count == 3, "Trois échecs : plus de bascule")
        expect(Array(s.history.prefix(3)) == ["other", "main", "autoplay"], "Le flux en échec est écarté un moment")

        // Pubs enchaînées : le séjour s'allonge.
        s = Scene()
        s.ads["main"] = [10..<30, 45..<60, 75..<90]
        await s.run(to: 200)
        expect(s.history.count <= 4, "Pubs enchaînées : pas d'aller-retour à chaque pub (\(s.history.count))")
        expect(s.screen == "main", "Et retour à la source à la fin")

        if failed > 0 { print("\(failed) échec(s)"); exit(1) }
        print("Tout est bon")
    }
}
