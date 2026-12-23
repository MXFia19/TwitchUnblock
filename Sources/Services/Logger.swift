import Foundation
import Combine
import UIKit

// MARK: – Heure affichée (12 h / 24 h)
/// Format de l'heure du chat et du journal : réglage `cfg_time_format`
/// (« auto », « 12 », « 24 ») ; « auto » suit l'appareil (Réglages iOS →
/// Général → Date et heure, ou la région).
enum ClockFormat {
    static let key = "cfg_time_format"
    /// Format de l'appareil, lu une fois : 12 h si son modèle d'heure a AM/PM.
    static let device12h: Bool =
        (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")

    static func uses12h(_ pref: String? = UserDefaults.standard.string(forKey: ClockFormat.key)) -> Bool {
        switch pref ?? "auto" {
        case "12": return true
        case "24": return false
        default:   return device12h
        }
    }

    /// « 8:05 PM » ou « 20:05 » ; le journal ajoute secondes et millièmes.
    static func pattern(seconds: Bool = false, twelve: Bool = ClockFormat.uses12h()) -> String {
        let time = twelve ? "h:mm" : "HH:mm"
        let rest = seconds ? ":ss.SSS" : ""
        return twelve ? "\(time)\(rest) a" : "\(time)\(rest)"
    }
}

final class AppLogger: ObservableObject {
    static let shared = AppLogger()

    @Published private(set) var logs: [LogEntry] = []
    private var counter = 0

    // ─── Journal détaillé ────────────────────────────────────────
    /// Réglage « Journal détaillé » (coupé par défaut) : bien plus de lignes
    /// (lecteur, réseau, chat, app) pour comprendre un bug, rangées à part
    /// (`traceLogs`, 3 000 au plus) pour ne pas pousser les lignes normales
    /// hors du journal. Tant qu'il est actif, un signalement emporte les 400
    /// dernières lignes (journalForReport). Écrites pour le développeur, en
    /// français, jamais traduites (tools/log-translations les ignore).
    static let detailedKey = "cfg_detailed_log"
    @Published private(set) var detailed = UserDefaults.standard.bool(forKey: AppLogger.detailedKey)
    @Published private(set) var traceLogs: [LogEntry] = []
    private let maxTrace = 3000
    /// Lu de n'importe quel fil : les chargeurs de playlists et le réseau
    /// écrivent hors du fil principal.
    private static let detailedFlag = AtomicFlag(UserDefaults.standard.bool(forKey: AppLogger.detailedKey))
    static var isDetailed: Bool { detailedFlag.value }
    private static let traceFileURL: URL? = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("twitchunblock-trace.json")
    /// Gardées d'un lancement à l'autre : de quoi couvrir plusieurs sessions.
    private let maxLogs = 1000
    /// Ajout de la dernière ligne (regroupement des répétitions).
    private var lastAddedAt = Date.distantPast

    /// Fichier du journal : les erreurs d'une session précédente, ou d'avant
    /// un plantage, restent lisibles (il ne vivait qu'en mémoire et
    /// disparaissait avec l'app). Caches : seul dossier inscriptible sur tvOS.
    private static let fileURL: URL? = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("twitchunblock-logs.json")
    private let saveQueue = DispatchQueue(label: "twitchunblock.logs.save", qos: .utility)
    private var saveScheduled = false
    /// Vrai tant que l'app est au premier plan. Encore vrai au lancement
    /// suivant : la session précédente s'est arrêtée d'un coup (plantage,
    /// mémoire épuisée…), et non par une sortie normale.
    private static let foregroundKey = "log_in_foreground"

    private init() {
        if let url = Self.fileURL, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([LogEntry].self, from: data) {
            logs = Array(saved.prefix(maxLogs))
            counter = (saved.map(\.id).max() ?? -1) + 1
        }
        // Lignes détaillées d'avant (un gel suivi d'une fermeture forcée se
        // comprend surtout par elles) : relues même réglage coupé depuis.
        if let url = Self.traceFileURL, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([LogEntry].self, from: data) {
            traceLogs = Array(saved.prefix(maxTrace))
            counter = max(counter, (saved.map(\.id).max() ?? -1) + 1)
        }
        let ud = UserDefaults.standard
        if ud.bool(forKey: Self.foregroundKey) {
            ud.set(false, forKey: Self.foregroundKey)
            // Figée avant l'arrêt (MainThreadWatch) : fermée de force, pas un
            // plantage — « App just freezes and have to hard close ».
            let start = ud.double(forKey: MainThreadWatch.startKey)
            let frozen = start > 0 ? Int(max(ud.double(forKey: MainThreadWatch.lastKey) - start, 3)) : nil
            if let frozen {
                // Dernière étape notée par le fil principal avant le blocage.
                let step = ud.string(forKey: MainThreadWatch.stepKey).map { " Dernière étape notée : \($0)." } ?? ""
                logs.insert(LogEntry(id: counter, timestamp: Self.stamp(Date()), level: .error, category: "APP",
                                     message: "Arrêt de l'app figée pendant la session précédente",
                                     detail: "Fil principal bloqué depuis au moins \(frozen) s, puis app fermée : les lignes juste en dessous montrent ce qui se passait.\(step)"),
                            at: 0)
            } else {
                logs.insert(LogEntry(id: counter, timestamp: Self.stamp(Date()), level: .error, category: "APP",
                                     message: "Arrêt brutal de l'app pendant la session précédente (plantage probable)",
                                     detail: "Elle était au premier plan : les lignes juste en dessous montrent ce qui se passait."),
                            at: 0)
            }
            counter += 1
        }
        ud.removeObject(forKey: MainThreadWatch.startKey)
        ud.removeObject(forKey: MainThreadWatch.lastKey)
        ud.removeObject(forKey: MainThreadWatch.stepKey)
        let nc = NotificationCenter.default
        // Journal détaillé : ce que dit iOS de l'appareil (mémoire, chauffe,
        // économie d'énergie), qui peut expliquer un gel ou une coupure.
        nc.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            self?.trace("APP", "Avertissement mémoire d'iOS", Self.memoryFootprint())
        }
        nc.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
            self?.trace("APP", "Chauffe de l'appareil", Self.thermalName(ProcessInfo.processInfo.thermalState))
        }
        nc.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: nil) { [weak self] _ in
            self?.trace("APP", "Économie d'énergie", ProcessInfo.processInfo.isLowPowerModeEnabled ? "activée" : "coupée")
        }
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            UserDefaults.standard.set(true, forKey: Self.foregroundKey)
            self?.debug("APP", "Premier plan", nil)
        }
        nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            UserDefaults.standard.set(false, forKey: Self.foregroundKey)
            self?.debug("APP", "Arrière-plan", nil)
            // Après les lignes en attente (ajoutées par main.async, dont celle
            // juste au-dessus) : elles manquaient au fichier.
            DispatchQueue.main.async { self?.saveNow() }
        }
        nc.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            UserDefaults.standard.set(false, forKey: Self.foregroundKey)
            self?.saveNow(sync: true)
        }
        // Exception non rattrapée : notée et écrite avant l'arrêt de l'app.
        NSSetUncaughtExceptionHandler { exception in
            AppLogger.shared.recordCrash(exception)
        }
        MainThreadWatch.shared.start()
    }

    private static func stamp(_ date: Date) -> String {
        stampFormatters[ClockFormat.uses12h()]?.string(from: date) ?? ""
    }

    /// Écrit le journal dans son fichier (en tâche de fond ; `sync` : tout de
    /// suite, l'app va s'arrêter). À appeler sur le fil principal. Les lignes
    /// détaillées dans le leur (vidé s'il n'y en a plus).
    func saveNow(sync: Bool = false) {
        guard let url = Self.fileURL else { return }
        let snapshot = logs
        let trace = traceLogs
        let traceURL = Self.traceFileURL
        let write = {
            if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: url, options: .atomic) }
            guard let traceURL else { return }
            if trace.isEmpty { try? FileManager.default.removeItem(at: traceURL); return }
            if let data = try? JSONEncoder().encode(trace) { try? data.write(to: traceURL, options: .atomic) }
        }
        if sync { write() } else { saveQueue.async(execute: write) }
    }

    /// Réglage « Journal détaillé ». Coupé, les lignes détaillées déjà là
    /// restent lisibles (et partent avec l'export) jusqu'à « Effacer ».
    func setDetailed(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.detailedKey)
        Self.detailedFlag.value = on
        DispatchQueue.main.async { self.detailed = on }
        info("APP", on ? "Journal détaillé activé" : "Journal détaillé coupé")
        if on { trace("APP", "Appareil", Self.deviceSummary()) }
    }

    /// Ligne du journal détaillé. Réglage coupé : rien, pas même le texte
    /// construit (arguments évalués seulement s'il est actif).
    func trace(_ category: String, _ message: @autoclosure () -> String, _ detail: @autoclosure () -> String? = nil) {
        guard Self.isDetailed else { return }
        let m = message()
        if Thread.isMainThread { MainThreadWatch.shared.note("\(category) · \(m)") }
        addTrace(category, m, detail())
    }

    /// Étape du fil principal qui peut le bloquer (élément du lecteur,
    /// session audio…) : retenue pour la ligne « Fil principal bloqué »
    /// même réglage coupé, notée au journal détaillé s'il est actif.
    func step(_ category: String, _ message: String, _ detail: String? = nil) {
        if Thread.isMainThread { MainThreadWatch.shared.note("\(category) · \(message)") }
        guard Self.isDetailed else { return }
        addTrace(category, message, detail)
    }

    /// Repère du fil principal sans ligne au journal, pour le travail
    /// régulier (minuterie du lecteur, deux fois par seconde) : seulement la
    /// dernière étape d'un « Fil principal bloqué ». Texte fixe : rien
    /// d'alloué à chaque appel.
    func mark(_ what: StaticString) {
        if Thread.isMainThread { MainThreadWatch.shared.mark(what) }
    }

    private func addTrace(_ category: String, _ message: String, _ detail: String?) {
        let timestamp = Self.stampFormatters[ClockFormat.uses12h()]?.string(from: Date()) ?? ""
        DispatchQueue.main.async {
            let entry = LogEntry(id: self.counter, timestamp: timestamp, level: .debug,
                                 category: category, message: message, detail: detail)
            self.counter += 1
            self.traceLogs.insert(entry, at: 0)
            if self.traceLogs.count > self.maxTrace {
                self.traceLogs.removeLast(self.traceLogs.count - self.maxTrace)
            }
            self.scheduleSave()
        }
    }

    /// Lignes normales et détaillées mêlées, de la plus récente à la plus
    /// ancienne (même compteur pour les deux).
    func mergedLogs() -> [LogEntry] {
        guard !traceLogs.isEmpty else { return logs }
        return (logs + traceLogs).sorted { $0.id > $1.id }
    }

    /// Journal joint à un signalement ou à une réponse, réglage actif : les
    /// `limit` dernières lignes, normales et détaillées, de la plus ancienne
    /// à la plus récente, telles qu'écrites (français), jetons et signatures
    /// retirés (LogScrub ; le Worker refait ce tri). Vide réglage coupé. Fil
    /// principal.
    func journalForReport(limit: Int = 400) -> [String] {
        guard detailed else { return [] }
        return mergedLogs().prefix(limit).reversed().map { e in
            let line = "\(e.level.icon) \(e.timestamp) · \(e.category) · \(e.message)"
                + (e.detail.map { " — \($0)" } ?? "") + (e.repeats > 1 ? " ×\(e.repeats)" : "")
            return LogScrub.clean(line.replacingOccurrences(of: "\n", with: " "))
        }
    }

    /// Modèle exact, système, mémoire de l'appli, chauffe et économie
    /// d'énergie : tête du journal détaillé.
    static func deviceSummary() -> String {
        var info = utsname()
        uname(&info)
        let model = withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let p = ProcessInfo.processInfo
        return "\(model) · \(UIDevice.current.systemName) \(UIDevice.current.systemVersion) · \(memoryFootprint())"
            + " · chauffe \(thermalName(p.thermalState)) · économie d'énergie \(p.isLowPowerModeEnabled ? "activée" : "coupée")"
    }

    /// Mémoire occupée par l'app (« 412 Mo »), comme la compte iOS.
    static func memoryFootprint() -> String {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return "mémoire ?" }
        return "mémoire \(info.phys_footprint / 1_048_576) Mo"
    }

    static func thermalName(_ s: ProcessInfo.ThermalState) -> String {
        switch s {
        case .nominal:  return "normale"
        case .fair:     return "tiède"
        case .serious:  return "élevée"
        case .critical: return "critique"
        @unknown default: return "?"
        }
    }

    /// Une écriture au plus toutes les 10 s pendant que le journal se remplit.
    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            self?.saveScheduled = false
            self?.saveNow()
        }
    }

    fileprivate func recordCrash(_ e: NSException) {
        let detail = ([e.reason ?? ""] + e.callStackSymbols.prefix(12)).joined(separator: "\n")
        var snapshot = logs
        snapshot.insert(LogEntry(id: counter, timestamp: Self.stamp(Date()), level: .error, category: "CRASH",
                                 message: "Plantage : \(e.name.rawValue)", detail: detail), at: 0)
        if let url = Self.fileURL, let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Nombre de lignes d'un niveau (comptées avec leurs répétitions).
    func count(_ level: LogLevel) -> Int {
        logs.reduce(0) { $0 + ($1.level == level ? $1.repeats : 0) }
    }

    /// Un formateur par format (12 h, 24 h), gardé : en créer un à chaque ligne
    /// coûtait cher. Locale POSIX : iOS ne réécrit plus le format fixe selon
    /// la région (« 3:04:05 PM.123 »).
    private static let stampFormatters: [Bool: DateFormatter] = {
        var out: [Bool: DateFormatter] = [:]
        for twelve in [false, true] {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = ClockFormat.pattern(seconds: true, twelve: twelve)
            out[twelve] = f
        }
        return out
    }()

    // ─── Core add ───────────────────────────────────────────────
    private func add(_ level: LogLevel, _ category: String, _ message: String, _ detail: String? = nil) {
        let now = Date()
        // 12 h ou 24 h selon le réglage (millièmes compris).
        let timestamp = Self.stampFormatters[ClockFormat.uses12h()]?.string(from: now) ?? ""
        // Identifiant attribué sur le fil principal : incrémenté depuis
        // plusieurs fils, le compteur pouvait donner deux fois le même id.
        DispatchQueue.main.async {
            // Même ligne que la précédente, moins de 30 s après : comptée
            // (« ×3 ») au lieu d'être répétée — une rafale d'erreurs ne
            // repousse plus tout le reste hors du journal.
            if var last = self.logs.first, last.level == level, last.category == category,
               last.message == message, last.detail == detail,
               now.timeIntervalSince(self.lastAddedAt) < 30 {
                last.repeats += 1
                last.timestamp = timestamp
                self.logs[0] = last
            } else {
                let entry = LogEntry(id: self.counter, timestamp: timestamp, level: level,
                                     category: category, message: message, detail: detail)
                self.counter += 1
                self.logs.insert(entry, at: 0)
                if self.logs.count > self.maxLogs {
                    self.logs.removeLast(self.logs.count - self.maxLogs)
                }
            }
            self.lastAddedAt = now
            self.scheduleSave()
        }
        #if DEBUG
        let icons = ["info": "ℹ️", "success": "✅", "warn": "⚠️", "error": "❌", "debug": "🔍"]
        let icon = icons[level.rawValue] ?? "•"
        print("\(icon) [\(category)] \(message)\(detail.map { " → \($0)" } ?? "")")
        #endif
    }

    func info   (_ c: String, _ m: String, _ d: String? = nil) { add(.info,    c, m, d) }
    func success(_ c: String, _ m: String, _ d: String? = nil) { add(.success, c, m, d) }
    func warn   (_ c: String, _ m: String, _ d: String? = nil) { add(.warn,    c, m, d) }
    func error  (_ c: String, _ m: String, _ d: String? = nil) { add(.error,   c, m, d) }
    func debug  (_ c: String, _ m: String, _ d: String? = nil) { add(.debug,   c, m, d) }
    func clear() { DispatchQueue.main.async { self.logs = []; self.traceLogs = []; self.saveNow() } }

    // ─── Session ─────────────────────────────────────────────────
    /// Début d'une session : date complète (le journal garde plusieurs
    /// sessions, ses lignes n'ont que l'heure), version et système.
    func sessionStart() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        self.info("SESSION", "━━━ Nouvelle session démarrée ━━━",
                  "\(formatter.string(from: Date())) · \(version) · \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
    }

    // ─── Réseau ──────────────────────────────────────────────────
    func network(_ method: String, _ url: String, status: Int? = nil, duration: Double? = nil) {
        let statusStr = status.map { " → HTTP \($0)" } ?? ""
        let durationStr = duration.map { String(format: " (%.0fms)", $0 * 1000) } ?? ""
        let level: LogLevel = status.map { $0 >= 400 ? .error : $0 >= 300 ? .warn : .success } ?? .debug
        add(level, "RÉSEAU", "\(method) \(url)\(statusStr)\(durationStr)")
    }

    // ─── Lecture ─────────────────────────────────────────────────
    func playStart(_ type: String, id: String, title: String? = nil) {
        info("LECTEUR", "▶️ Début \(type) : \(id)", title)
    }
    func playQuality(_ quality: String, url: String) {
        success("LECTEUR", "🎬 Qualité sélectionnée : \(quality)", url)
    }
    func playProgress(_ id: String, seconds: Double) {
        debug("LECTEUR", "⏱ Progression VOD \(id)", String(format: "%.0fs (%.1f min)", seconds, seconds / 60))
    }
    func playError(_ type: String, reason: String) {
        error("LECTEUR", "❌ Erreur lecture \(type)", reason)
    }

    // ─── Auth ────────────────────────────────────────────────────
    func authLogin(user: String) {
        success("AUTH", "🟣 Connexion Twitch réussie", "Utilisateur : \(user)")
    }
    func authLogout() {
        warn("AUTH", "🚪 Déconnexion Twitch")
    }
    func authTokenExpired() {
        error("AUTH", "⏰ Token Twitch expiré — reconnexion requise")
    }

    // ─── Recherche ───────────────────────────────────────────────
    func searchStreamer(_ name: String) {
        info("RECHERCHE", "🔍 Recherche streamer : \(name)")
    }
    func searchResult(_ name: String, vods: Int, isLive: Bool) {
        success("RECHERCHE", "📋 Résultats pour \(name)", "\(vods) VODs — Live: \(isLive ? "✅" : "❌")")
    }

    // ─── VOD ─────────────────────────────────────────────────────
    func vodUnlock(_ id: String, method: String, qualities: [String]) {
        success("VOD", "🔓 VOD \(id) déverrouillée via \(method)", "\(qualities.count) qualités : \(qualities.joined(separator: ", "))")
    }
    func vodFailed(_ id: String) {
        error("VOD", "❌ Impossible de débloquer VOD \(id)", "Toutes les méthodes ont échoué")
    }

    // ─── Navigation ──────────────────────────────────────────────
    func tabChange(_ tab: String) {
        debug("NAV", "📑 Onglet : \(tab)")
    }

    // ─── Settings ────────────────────────────────────────────────
    func settingChanged(_ key: String, value: String) {
        info("SETTINGS", "⚙️ \(key) → \(value)")
    }

    // ─── Historique ──────────────────────────────────────────────
    func historyAdded(_ type: String, term: String) {
        debug("HISTORIQUE", "📝 Ajouté (\(type)) : \(term)")
    }
    func historyCleared() {
        warn("HISTORIQUE", "🗑 Historique effacé")
    }

    // ─── Qualité exportée ────────────────────────────────────────
    func exportExternal(_ app: String, quality: String) {
        info("EXPORT", "📤 Ouverture dans \(app)", "Qualité : \(quality)")
    }

    // ─── Sync cloud ──────────────────────────────────────────────
    func syncPull(items: Int) {
        success("SYNC", "☁️ Sync cloud — \(items) éléments récupérés")
    }
    func syncPush(items: Int) {
        debug("SYNC", "☁️ Sync cloud — \(items) éléments envoyés")
    }
}

let logger = AppLogger.shared

/// Booléen lu et écrit de plusieurs fils.
final class AtomicFlag {
    private let lock = NSLock()
    private var stored: Bool
    init(_ value: Bool) { stored = value }
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

/// Jetons, signatures et en-têtes d'autorisation retirés d'une ligne du
/// journal avant qu'elle ne parte avec un signalement (le Worker refait ce
/// tri) : paramètres d'adresse (`token`, `sig` d'usher, `auth`, `tu` : jeton
/// de séance du proxy…) et « OAuth … » / « Bearer … ».
enum LogScrub {
    static func clean(_ line: String) -> String {
        line
            .replacingOccurrences(of: #"([?&;](?:token|sig|signature|auth|access_token|oauth_token|refresh_token|client_secret|password|pwd|apikey|api_key|tu)=)[^&\s"']+"#,
                                  with: "$1…", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\b(OAuth|Bearer)\s+[A-Za-z0-9._~+/-]{8,}=*"#,
                                  with: "$1 …", options: [.regularExpression, .caseInsensitive])
    }
}

// MARK: – Réseau au journal détaillé
/// Une requête vue par le journal détaillé : méthode, hôte et chemin (sans
/// les paramètres, où passent jetons et signatures), opération GQL, code,
/// durée et taille ; ou l'erreur d'iOS.
enum NetTrace {
    /// Images (badges, emotes, vignettes) : des dizaines à l'ouverture d'un
    /// chat, elles noyaient le reste du journal. Comme NetTrace d'Android.
    private static let imageHosts: Set<String> = ["static-cdn.jtvnw.net", "cdn.7tv.app", "cdn.betterttv.net",
                                                   "cdn.frankerfacez.com", "clips-media-assets2.twitch.tv"]
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "avif", "svg"]

    static func log(_ request: URLRequest, response: URLResponse?, bytes: Int, start: Date, error: Error?) {
        if let url = request.url, imageHosts.contains(url.host ?? "") || imageExtensions.contains(url.pathExtension.lowercased()) { return }
        if response?.mimeType?.hasPrefix("image/") == true { return }
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        let method = request.httpMethod ?? "GET"
        let url = request.url
        // Morceaux de chemin trop longs remplacés : une playlist de Twitch
        // porte sa signature dans le chemin (/v1/playlist/<signée>.m3u8).
        let path = (url?.path ?? "").split(separator: "/", omittingEmptySubsequences: false)
            .map { $0.count > 40 ? "…" : String($0) }.joined(separator: "/")
        var target = (url?.host ?? "?") + path
        if target.count > 120 { target = String(target.prefix(119)) + "…" }
        if let op = operationName(request) { target += " (\(op))" }
        if let error {
            let ns = error as NSError
            logger.trace("RÉSEAU", "\(method) \(target) en échec", "\(ms) ms · \(ns.domain) \(ns.code)")
            return
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let size = bytes >= 10_240 ? "\(bytes / 1024) Ko" : "\(bytes) o"
        logger.trace("RÉSEAU", "\(method) \(target) → \(code)", "\(ms) ms · \(size)")
    }

    /// Nom de l'opération d'une requête GQL (« PlaybackAccessToken »).
    private static func operationName(_ request: URLRequest) -> String? {
        guard request.url?.host == "gql.twitch.tv", let body = request.httpBody, body.count < 32_768,
              let text = String(data: body, encoding: .utf8),
              let key = text.range(of: "\"operationName\"") else { return nil }
        let rest = text[key.upperBound...].drop { $0 == " " || $0 == ":" }
        guard rest.first == "\"" else { return nil }
        let name = rest.dropFirst().prefix { $0 != "\"" }
        return name.isEmpty || name.count > 60 ? nil : String(name)
    }
}

extension URLSession {
    /// `data(for:)` noté au journal détaillé (NetTrace). Réglage coupé :
    /// `data(for:)` tel quel, sans rien de plus. Une adresse qui porte le
    /// jeton du proxy ne suit pas une redirection vers un autre serveur
    /// (ProxyToken.redirectGuard).
    func tracedData(for request: URLRequest, delegate: URLSessionTaskDelegate? = nil) async throws -> (Data, URLResponse) {
        let delegate = delegate ?? ProxyToken.redirectGuard(for: request.url)
        guard AppLogger.isDetailed else { return try await self.data(for: request, delegate: delegate) }
        let start = Date()
        do {
            let (body, response) = try await self.data(for: request, delegate: delegate)
            NetTrace.log(request, response: response, bytes: body.count, start: start, error: nil)
            return (body, response)
        } catch {
            NetTrace.log(request, response: nil, bytes: 0, start: start, error: error)
            throw error
        }
    }

    /// `data(from:)` noté au journal détaillé.
    func tracedData(from url: URL) async throws -> (Data, URLResponse) {
        try await tracedData(for: URLRequest(url: url))
    }
}

// MARK: – Fil principal bloqué
/// L'app gèle (le fil principal ne répond plus) et finit fermée de force, ce
/// que le journal prenait pour un plantage (fb_mwy5ueg4 : « App just freezes
/// and have to hard close »). Un fil à part demande un signe de vie au fil
/// principal toutes les demi-secondes, app au premier plan seulement.
/// Débloqué : une ligne avec la durée. Fermée pendant le blocage : le
/// lancement suivant le dit (début, et dernier instant vu bloqué, gardés dans
/// les réglages, lisibles d'un fil à l'autre).
private final class MainThreadWatch {
    static let shared = MainThreadWatch()
    static let startKey = "log_hang_start"
    static let lastKey = "log_hang_last"
    /// Dernière étape notée par le fil principal avant un blocage en cours
    /// (AppLogger.step / trace), pour le lancement suivant s'il finit fermé.
    static let stepKey = "log_hang_step"
    /// Blocage noté à partir de 3 s.
    private static let threshold: TimeInterval = 3

    private let lock = NSLock()
    // Sous `lock`.
    private var lastPong = Date()
    /// Dernière étape notée par le fil principal, et quand.
    private var lastStep: (what: String, at: Date)?
    /// Étape en cours au début du blocage noté (retenue par `tick`) : lue
    /// au déblocage, avant que le fil principal n'en note d'autres.
    private var blockedStep: String?

    /// Dernier repère fixe (AppLogger.mark), et quand.
    private var lastMark: (what: StaticString, at: Date)?

    /// Fil principal : étape qui commence (changement d'élément du lecteur…).
    func note(_ what: String) {
        lock.lock()
        lastStep = (String(what.prefix(160)), Date())
        lock.unlock()
    }

    /// Fil principal : repère fixe du travail régulier (AppLogger.mark).
    func mark(_ what: StaticString) {
        lock.lock()
        lastMark = (what, Date())
        lock.unlock()
    }
    /// Premier plan depuis ; nil hors du premier plan (l'app suspendue en
    /// arrière-plan ne répond pas non plus, sans être bloquée).
    private var activeSince: Date?
    // Sur `queue`.
    private var hangStart: Date?
    private let queue = DispatchQueue(label: "twitchunblock.mainwatch", qos: .utility)
    private var timer: DispatchSourceTimer?

    func start() {
        guard timer == nil else { return }
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.setActive(true)
        }
        nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.setActive(false)
        }
        DispatchQueue.main.async { [weak self] in
            if UIApplication.shared.applicationState == .active { self?.setActive(true) }
        }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 1, repeating: 0.5, leeway: .milliseconds(100))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    private func setActive(_ on: Bool) {
        lock.lock()
        activeSince = on ? Date() : nil
        lastPong = Date()
        lock.unlock()
    }

    /// Sur `queue` : signe de vie demandé ; sans réponse depuis le seuil, le
    /// blocage est retenu pour le lancement suivant.
    private func tick() {
        DispatchQueue.main.async { [weak self] in self?.pong() }
        lock.lock()
        let since = Date().timeIntervalSince(lastPong)
        let active = activeSince != nil
        lock.unlock()
        guard active, since >= Self.threshold else { return }
        let now = Date()
        let ud = UserDefaults.standard
        if hangStart == nil {
            let start = now.addingTimeInterval(-since)
            hangStart = start
            ud.set(start.timeIntervalSince1970, forKey: Self.startKey)
            // Le fil principal est bloqué : aucune étape notée depuis. Celle-ci
            // est donc la dernière avant le blocage (avec son avance sur lui).
            lock.lock()
            // La plus récente des deux : étape notée ou repère fixe.
            var latest: (what: String, at: Date)? = lastStep
            if let m = lastMark, m.at > (latest?.at ?? .distantPast) { latest = ("\(m.what)", m.at) }
            let step = latest.map { s in
                "\(s.what) (\(String(format: "%.1f", max(0, start.timeIntervalSince(s.at)))) s avant)"
            }
            blockedStep = step
            lock.unlock()
            if let step { ud.set(step, forKey: Self.stepKey) } else { ud.removeObject(forKey: Self.stepKey) }
        }
        ud.set(now.timeIntervalSince1970, forKey: Self.lastKey)
    }

    /// Fil principal : signe de vie. Après un blocage, sa durée au journal.
    private func pong() {
        let now = Date()
        lock.lock()
        let gap = now.timeIntervalSince(lastPong)
        // Attente commencée au premier plan : pas une suspension de l'app.
        let counted = activeSince.map { lastPong >= $0 } ?? false
        lastPong = now
        let step = blockedStep
        blockedStep = nil
        lock.unlock()
        queue.async { [weak self] in
            guard let self, self.hangStart != nil else { return }
            self.hangStart = nil
            UserDefaults.standard.removeObject(forKey: Self.startKey)
            UserDefaults.standard.removeObject(forKey: Self.lastKey)
            UserDefaults.standard.removeObject(forKey: Self.stepKey)
        }
        guard counted, gap >= Self.threshold else { return }
        // La dernière étape notée dit sur quoi il a bloqué (avec son avance
        // sur le blocage : longue, elle n'y est peut-être pour rien).
        logger.warn("APP", "Fil principal bloqué",
                    String(format: "%.1f s", gap) + (step.map { " · dernière étape : \($0)" } ?? ""))
    }
}
