import Foundation
import Combine

// ═══════════════════════════════════════════════════════════════════════════
//  Rétrospective annuelle de Twitch (comme twitch.tv/annual-recap), lue avec
//  la session web : heures, jours, messages, subs offerts, hype trains, clips,
//  chaînes les plus regardées avec leurs heures, catégories, emotes, et la
//  partie streamer s'il y en a une. Même logique que le site (extension
//  TwitchUnblock Connect 0.7.0, `recap.get`) et l'app Android :
//  - la requête est écrite pour l'année demandée (`... on ViewerRecap<année>`)
//    et se répare seule : un champ que Twitch n'a pas cette année-là
//    (« Cannot query field "x" on type "T" ») est retiré là où Twitch le dit
//    (`path`), puis elle repart (20 fois au plus) ;
//  - la dernière année est trouvée seule : l'année en cours dès que Twitch
//    l'a (YEAR_<année> dans son enum) avec des chiffres pour le compte, sinon
//    l'année d'avant. Rien à changer en décembre.
//  Sondé le 08/12 sans session (validation du schéma, puis « unauthenticated ») :
//  YEAR_2023 à YEAR_2026 ; heures, messages et points par chaîne
//  (topViewedChannels) depuis 2023. Lecture seule, sans jeton d'intégrité.
// ═══════════════════════════════════════════════════════════════════════════

struct RecapChannel: Identifiable, Equatable {
    let login: String
    let name: String
    let avatar: URL?
    let hours: Double?
    let chats: Double?
    let points: Double?
    var id: String { login }
}

struct RecapCategory: Equatable {
    let categoryID: String?
    let name: String
    let boxArt: URL?
}

struct RecapEmote: Identifiable, Equatable {
    let id: String
    let text: String
    let count: Double?
}

struct ViewerRecap: Equatable {
    var hoursWatched: Double?
    var daysWatched: Double?
    var chats: Double?
    var subsGifted: Double?
    var hypeTrains: Double?
    var clips: Double?
    var channels: [RecapChannel] = []
    var categories: [RecapCategory] = []
    var emotes: [RecapEmote] = []
    /// Quelque chose à montrer (pas que des 0).
    var hasContent: Bool {
        [hoursWatched, daysWatched, chats, subsGifted, hypeTrains, clips].contains { ($0 ?? 0) > 0 }
            || !channels.isEmpty || !categories.isEmpty || !emotes.isEmpty
    }
}

struct CreatorRecap: Equatable {
    var hoursStreamed: Double?
    var streams: Double?
    var peakViewers: Double?
    var hoursWatchedByViewers: Double?
    var newFollowers: Double?
    var newSubs: Double?
    var chatMessages: Double?
    var clips: Double?
    var hypeTrains: Double?
    var newAffiliate = false
    var newPartner = false
    var categories: [RecapCategory] = []
    var hasContent: Bool {
        [hoursStreamed, streams, peakViewers, hoursWatchedByViewers, newFollowers, newSubs, chatMessages, clips, hypeTrains]
            .contains { ($0 ?? 0) > 0 } || newAffiliate || newPartner || !categories.isEmpty
    }
}

struct AnnualRecap: Equatable {
    let viewer: ViewerRecap?
    let creator: CreatorRecap?
    /// Raison donnée par Twitch quand il n'y a rien (« NOT_FOUND »…).
    let error: String?
}

/// Ce que montre la page : l'année affichée, celles qu'on peut choisir (la
/// dernière d'abord) et sa rétrospective (nil : rien pour ce compte).
struct AnnualRecapPage: Equatable {
    let year: Int?
    let years: [Int]
    let recap: AnnualRecap?
}

enum AnnualRecapError: Error {
    /// Session web refusée par Twitch.
    case session
    case network
    case twitch(String)
}

@MainActor
enum AnnualRecapService {
    static let firstYear = 2023
    private static let maxFixes = 20
    /// Relue au plus toutes les 30 min par année, la dernière année toutes les 6 h.
    private static let yearTTL: TimeInterval = 30 * 60
    private static let latestTTL: TimeInterval = 6 * 3600

    private enum YearResult { case recap(AnnualRecap?), missing }
    /// Session à qui sont les caches (empreinte en mémoire seulement).
    private static var owner: Int?
    private static var accountID: String?
    private static var cache: [Int: (at: Date, value: YearResult)] = [:]
    private static var latest: (at: Date, value: Int?)?

    /// Page de l'année `year` (nil : la dernière ; plus récente que la
    /// dernière : la dernière).
    static func load(year: Int?, token: String) async throws -> AnnualRecapPage {
        if owner != token.hashValue {
            owner = token.hashValue
            accountID = nil
            cache = [:]
            latest = nil
        }
        let id = try await userID(token: token)
        guard let last = try await latestYear(id: id, token: token) else {
            return AnnualRecapPage(year: nil, years: [], recap: nil)
        }
        let shown = max(min(year ?? last, last), firstYear)
        let r = try await yearResult(shown, id: id, token: token)
        var recap: AnnualRecap?
        if case .recap(let x) = r { recap = x }
        return AnnualRecapPage(year: shown, years: Array(stride(from: last, through: firstYear, by: -1)), recap: recap)
    }

    /// Compte de la session web (son id va dans la requête).
    private static func userID(token: String) async throws -> String {
        if let accountID { return accountID }
        switch await webSessionIdentity(token: token) {
        case .valid(let id, _):
            guard id.range(of: "^[0-9]{1,20}$", options: .regularExpression) != nil else {
                throw AnnualRecapError.twitch("id")
            }
            accountID = id
            return id
        case .invalid:
            throw AnnualRecapError.session
        case .unknown:
            throw AnnualRecapError.network
        }
    }

    private static func latestYear(id: String, token: String) async throws -> Int? {
        if let latest, Date().timeIntervalSince(latest.at) < latestTTL { return latest.value }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .current
        let now = utc.component(.year, from: Date())
        var found: Int?
        for y in stride(from: max(now, firstYear), through: firstYear, by: -1) {
            let r = try await yearResult(y, id: id, token: token)
            // Année absente chez Twitch (pas encore dans son enum) : celle d'avant.
            guard case .recap(let recap) = r else { continue }
            // Année en cours sans chiffres pour ce compte : pas encore sortie.
            if y == now, y > firstYear, recap?.viewer == nil, recap?.creator == nil { continue }
            found = y
            break
        }
        latest = (Date(), found)
        if let found { logger.debug("RECAP", "Dernière année", String(found)) }
        return found
    }

    private static func yearResult(_ year: Int, id: String, token: String) async throws -> YearResult {
        if let c = cache[year], Date().timeIntervalSince(c.at) < yearTTL { return c.value }
        let r = try await fetchYear(year, id: id, token: token)
        cache[year] = (Date(), r)
        return r
    }

    private static func fetchYear(_ year: Int, id: String, token: String) async throws -> YearResult {
        var tree = spec(year: year, id: id)
        for _ in 0...maxFixes {
            let json = try await post("query TURecap { \(render(tree)) }", token: token)
            if let data = json["data"] as? [String: Any], let r = data["annualRecap"] as? [String: Any] {
                return .recap(parse(r))
            }
            let err = (json["errors"] as? [[String: Any]])?.first
            let msg = err?["message"] as? String ?? ""
            if let field = firstGroup(msg, #"Cannot query field "([A-Za-z0-9_]{1,64})" on type "[A-Za-z0-9_]{1,64}""#) {
                let path = (err?["path"] as? [Any] ?? []).compactMap { $0 as? String }
                if drop(&tree, path: path, name: field) {
                    logger.debug("RECAP", "Champ retiré de la requête", "\(year) : \(field)")
                    continue
                }
            }
            if msg.contains("does not exist in \"AnnualRecapYear\"")
                || firstGroup(msg, #"Unknown type "((Viewer|Creator)Recap)"#) != nil {
                return .missing
            }
            if msg.isEmpty { return .recap(nil) }
            if msg.lowercased().contains("unauthenticated") { throw AnnualRecapError.session }
            logger.warn("RECAP", "Rétrospective refusée par Twitch", "\(year) : \(msg.prefix(160))")
            throw AnnualRecapError.twitch(msg)
        }
        throw AnnualRecapError.twitch("fixes")
    }

    private static func post(_ query: String, token: String) async throws -> [String: Any] {
        guard let url = URL(string: "https://gql.twitch.tv/gql"),
              let body = try? JSONSerialization.data(withJSONObject: ["operationName": "TURecap", "query": query]) else {
            throw AnnualRecapError.network
        }
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.httpMethod = "POST"
        req.setValue(kGQLClientID, forHTTPHeaderField: "Client-ID")
        req.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        guard let (data, resp) = try? await URLSession.shared.tracedData(for: req) else {
            throw AnnualRecapError.network
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw AnnualRecapError.session }
        guard status == 200, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AnnualRecapError.network
        }
        return json
    }

    // MARK: Requête (arbre de champs, réparable)

    /// Champ (`n`), ou fragment (`...Type`), ses arguments et ses sous-champs.
    private struct Node {
        var n: String
        var a = ""
        var c: [Node]?
    }

    private static func f(_ n: String, _ c: [Node]? = nil, _ a: String = "") -> Node { Node(n: n, a: a, c: c) }

    private static func spec(year: Int, id: String) -> [Node] {
        let cat = f("category", [f("id"), f("name"), f("displayName"), f("avatarURL", nil, "(width: 144, height: 192)")])
        return [f("annualRecap", [
            f("error"),
            f("viewerRecap", [f("...ViewerRecap\(year)", [
                f("totalHoursWatched"), f("distinctDaysWatched"), f("totalChatsSent"), f("totalSubsGifted"),
                f("totalHypeTrainsContributed"), f("totalClipsCreated"),
                f("topCategoriesWatched", [cat]),
                f("topEmotes", [f("emote", [f("id"), f("text")]), f("timesUsed")]),
                f("topViewedChannels", [
                    f("channel", [f("id"), f("displayName"),
                                  f("owner", [f("id"), f("login"), f("profileImageURL", nil, "(width: 70)")])]),
                    f("totalHoursWatched"), f("totalChatsSent"), f("totalChannelPointsEarned"),
                ]),
            ])]),
            f("creatorRecap", [f("...CreatorRecap\(year)", [
                f("totalHoursStreamed"), f("totalStreams"), f("peakViewerCount"), f("totalHoursWatchedByViewers"),
                f("totalNewFollowers"), f("totalNewSubs"), f("totalChatMessages"), f("totalClips"), f("totalHypeTrains"),
                f("isNewAffiliate"), f("isNewPartner"),
                f("topCategoriesStreamed", [cat]),
            ])]),
        ], "(channelID: \"\(id)\", options: {year: YEAR_\(year)})")]
    }

    private static func label(_ x: Node) -> String { x.n.hasPrefix("...") ? String(x.n.dropFirst(3)) : x.n }

    private static func render(_ nodes: [Node]) -> String {
        nodes.map { x in
            let head = x.n.hasPrefix("...") ? "... on \(x.n.dropFirst(3))" : x.n + x.a
            guard let c = x.c else { return head }
            return "\(head) { \(render(c)) }"
        }.joined(separator: " ")
    }

    /// Retire le champ refusé à l'endroit que Twitch indique (`path` : « query »,
    /// puis les champs et les types des fragments jusqu'au parent du champ) ;
    /// partout s'il n'y est pas. Les objets vidés partent aussi.
    private static func drop(_ nodes: inout [Node], path: [String], name: String) -> Bool {
        let steps = path.enumerated().filter { !($0.offset == 0 && $0.element == "query") }.map(\.element)
        var done = dropAt(&nodes, steps[...], name)
        if !done { done = dropAll(&nodes, name) > 0 }
        prune(&nodes)
        return done
    }

    private static func dropAt(_ nodes: inout [Node], _ steps: ArraySlice<String>, _ name: String) -> Bool {
        guard let step = steps.first else {
            guard let i = nodes.firstIndex(where: { $0.n == name }) else { return false }
            nodes.remove(at: i)
            return true
        }
        guard let i = nodes.firstIndex(where: { label($0) == step }), nodes[i].c != nil else { return false }
        return dropAt(&nodes[i].c!, steps.dropFirst(), name)
    }

    private static func dropAll(_ nodes: inout [Node], _ name: String) -> Int {
        var n = 0
        for i in stride(from: nodes.count - 1, through: 0, by: -1) {
            if nodes[i].n == name {
                nodes.remove(at: i)
                n += 1
            } else if nodes[i].c != nil {
                n += dropAll(&nodes[i].c!, name)
            }
        }
        return n
    }

    private static func prune(_ nodes: inout [Node]) {
        for i in stride(from: nodes.count - 1, through: 0, by: -1) where nodes[i].c != nil {
            prune(&nodes[i].c!)
            if nodes[i].c!.isEmpty { nodes.remove(at: i) }
        }
    }

    private static func firstGroup(_ s: String, _ pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    // MARK: Réponse relue (nombres positifs, images du CDN de Twitch, 10 au plus)

    private static func num(_ v: Any?) -> Double? {
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        let d = n.doubleValue
        guard d.isFinite, d >= 0 else { return nil }
        return (d * 10).rounded() / 10
    }

    private static func image(_ v: Any?) -> URL? {
        guard let s = v as? String, s.count <= 1000, s.hasPrefix("https://static-cdn.jtvnw.net/") else { return nil }
        return URL(string: s)
    }

    private static func text(_ v: Any?, _ max: Int) -> String? {
        guard let s = v as? String, !s.isEmpty else { return nil }
        return String(s.prefix(max))
    }

    private static func list(_ v: Any?) -> [[String: Any]] {
        Array(((v as? [Any]) ?? []).prefix(10)).compactMap { $0 as? [String: Any] }
    }

    private static func categories(_ v: Any?) -> [RecapCategory] {
        list(v).compactMap { item in
            guard let c = item["category"] as? [String: Any], let name = text(c["displayName"], 100) else { return nil }
            return RecapCategory(categoryID: text(c["id"], 128), name: name, boxArt: image(c["avatarURL"]))
        }
    }

    private static func parse(_ d: [String: Any]) -> AnnualRecap {
        var viewer: ViewerRecap?
        if let v = d["viewerRecap"] as? [String: Any] {
            let channels: [RecapChannel] = list(v["topViewedChannels"]).compactMap { item in
                let ch = item["channel"] as? [String: Any]
                let owner = ch?["owner"] as? [String: Any]
                guard let login = owner?["login"] as? String,
                      login.range(of: "^[a-z0-9_]{1,25}$", options: .regularExpression) != nil else { return nil }
                return RecapChannel(login: login, name: text(ch?["displayName"], 64) ?? login,
                                    avatar: image(owner?["profileImageURL"]), hours: num(item["totalHoursWatched"]),
                                    chats: num(item["totalChatsSent"]), points: num(item["totalChannelPointsEarned"]))
            }
            let emotes: [RecapEmote] = list(v["topEmotes"]).compactMap { item in
                let e = item["emote"] as? [String: Any]
                guard let id = e?["id"] as? String,
                      id.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil else { return nil }
                return RecapEmote(id: id, text: text(e?["text"], 64) ?? "", count: num(item["timesUsed"]))
            }
            viewer = ViewerRecap(hoursWatched: num(v["totalHoursWatched"]), daysWatched: num(v["distinctDaysWatched"]),
                                 chats: num(v["totalChatsSent"]), subsGifted: num(v["totalSubsGifted"]),
                                 hypeTrains: num(v["totalHypeTrainsContributed"]), clips: num(v["totalClipsCreated"]),
                                 channels: channels, categories: categories(v["topCategoriesWatched"]), emotes: emotes)
        }
        var creator: CreatorRecap?
        if let c = d["creatorRecap"] as? [String: Any] {
            creator = CreatorRecap(hoursStreamed: num(c["totalHoursStreamed"]), streams: num(c["totalStreams"]),
                                   peakViewers: num(c["peakViewerCount"]), hoursWatchedByViewers: num(c["totalHoursWatchedByViewers"]),
                                   newFollowers: num(c["totalNewFollowers"]), newSubs: num(c["totalNewSubs"]),
                                   chatMessages: num(c["totalChatMessages"]), clips: num(c["totalClips"]),
                                   hypeTrains: num(c["totalHypeTrains"]), newAffiliate: c["isNewAffiliate"] as? Bool == true,
                                   newPartner: c["isNewPartner"] as? Bool == true, categories: categories(c["topCategoriesStreamed"]))
        }
        return AnnualRecap(viewer: viewer, creator: creator, error: text(d["error"], 64))
    }
}

// MARK: – Annonce sur l'accueil

/// « Ta rétrospective Twitch <année> est disponible » en haut de l'accueil,
/// une fois par an : en décembre pour l'année en cours, en janvier encore
/// pour celle d'avant, dès que Twitch l'a pour ce compte (avec des
/// chiffres). Vérifié seulement ces deux mois, avec la session web, au plus
/// toutes les 6 h ; plus rien pour l'année une fois la carte fermée, « Voir »
/// touché ou la rétrospective de cette année ouverte dans les Réglages.
/// Même règle sur le site et dans l'app Android.
@MainActor
final class RecapAnnouncer: ObservableObject {
    static let shared = RecapAnnouncer()

    private let seenKey = "recap_announce_seen"
    private let readyKey = "recap_announce_ready"
    private let checkedKey = "recap_announce_checked"
    private let checkEvery: TimeInterval = 6 * 3600

    /// Année à annoncer (nil : rien à annoncer).
    @Published private(set) var year: Int?
    private var running = false

    private init() { year = pending() }

    /// Année annoncée ce mois-ci : en décembre l'année en cours, en janvier
    /// celle d'avant ; nil le reste de l'année (aucune requête alors).
    private static func target(_ date: Date = Date()) -> Int? {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .current
        let y = utc.component(.year, from: date)
        switch utc.component(.month, from: date) {
        case 12: return y
        case 1:  return y - 1
        default: return nil
        }
    }

    /// Année trouvée disponible et pas encore vue.
    private func pending() -> Int? {
        guard let t = Self.target() else { return nil }
        let ud = UserDefaults.standard
        let ready = ud.integer(forKey: readyKey)
        return ready == t && ready > ud.integer(forKey: seenKey) ? ready : nil
    }

    func refresh(token: String?) async {
        year = pending()
        let ud = UserDefaults.standard
        guard year == nil, !running, let token, !token.isEmpty,
              let t = Self.target(), t >= AnnualRecapService.firstYear,
              t > ud.integer(forKey: seenKey),
              Date().timeIntervalSince1970 - ud.double(forKey: checkedKey) >= checkEvery else { return }
        // Noté avant : un échec (session refusée, réseau) attend lui aussi 6 h.
        ud.set(Date().timeIntervalSince1970, forKey: checkedKey)
        running = true
        defer { running = false }
        guard let page = try? await AnnualRecapService.load(year: t, token: token),
              page.year == t, let r = page.recap,
              r.viewer?.hasContent == true || r.creator?.hasContent == true else { return }
        ud.set(t, forKey: readyKey)
        logger.debug("RECAP", "Rétrospective disponible, annoncée sur l'accueil", String(t))
        year = pending()
    }

    /// Carte fermée, « Voir » touché, ou cette année ouverte dans les
    /// Réglages : plus d'annonce pour elle.
    func markSeen(_ y: Int) {
        let ud = UserDefaults.standard
        guard y > ud.integer(forKey: seenKey) else { return }
        ud.set(y, forKey: seenKey)
        year = pending()
    }
}
