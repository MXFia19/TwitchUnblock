import Foundation

// ═══════════════════════════════════════════════════════════════════════════
//  Sources du direct données par le Worker : les règles (sans réseau ni
//  stockage, voir LiveSourceList). Les mêmes que sources.js du site et que
//  l'app Android ; essayées en CI par Tests/LiveSourceRulesTests.swift.
// ═══════════════════════════════════════════════════════════════════════════

/// Une source du direct : un relais (`url`), ou Twitch officiel (sans adresse).
struct LiveSourceItem: Equatable {
    let id: String
    var url: String? = nil
    /// Pays (« RO ») : son nom s'affiche dans la langue de l'app.
    var country: String? = nil
    var name: String? = nil
}

enum LiveSourceRules {
    /// Liste d'origine : le relais de Moldavie (« bg », le nom qu'il avait à
    /// Sofia), puis Twitch officiel.
    static let builtIn = [LiveSourceItem(id: "bg", url: "https://bg.twitchunblock.tech"), LiveSourceItem(id: "twitch")]

    /// Un relais est sous notre nom de domaine, sinon il est refusé : même un
    /// Worker détourné n'enverrait personne ailleurs.
    private static let relay = #"^https://(?:[a-z0-9](?:[a-z0-9-]{0,40}[a-z0-9])?\.){1,3}twitchunblock\.tech$"#
    /// Identifiants pris par autre chose (sources perso, compte, réglages).
    private static let taken = #"^(?:auto|account|worker|unknown|other|custom[0-9]?|proxy[0-9]?|as|pp|al2?|eu2?)$"#

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) == s.startIndex..<s.endIndex
    }
    static func isPersonal(_ id: String) -> Bool { matches(id, "^(?:custom|proxy)[0-9]?$") }

    /// Liste reçue, vérifiée ; nil si elle ne vaut rien.
    static func clean(_ raw: Any?) -> [LiveSourceItem]? {
        guard let list = raw as? [Any], !list.isEmpty, list.count <= 12 else { return nil }
        var out: [LiveSourceItem] = []
        for case let x as [String: Any] in list {
            guard let id = x["id"] as? String, matches(id, "^[a-z][a-z0-9]{1,11}$"), !matches(id, taken),
                  !out.contains(where: { $0.id == id }) else { continue }
            if id == "twitch" { out.append(LiveSourceItem(id: id)); continue }
            guard let url = x["url"] as? String, matches(url, relay) else { continue }
            let country = (x["country"] as? String).flatMap { matches($0, "^[A-Z]{2}$") ? $0 : nil }
            let name = (x["name"] as? String).map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) }
            out.append(LiveSourceItem(id: id, url: url, country: country, name: name?.isEmpty == false ? name : nil))
        }
        // Twitch officiel : le dernier recours, toujours là.
        if !out.contains(where: { $0.id == "twitch" }) { out.append(LiveSourceItem(id: "twitch")) }
        return out
    }

    // MARK: Ordre de chacun
    // Un ordre jamais touché est l'ordre d'origine (« bg,twitch »), que l'app
    // enregistrait tel quel : il veut dire « automatique », et suit la liste.
    // Qui choisit exactement celui-là alors que l'automatique est devenu
    // autre : « mine » à la fin, une source inconnue que tout client ignore,
    // dit que c'est un vrai choix.
    private static let origin = builtIn.map(\.id)
    private static let mine = "mine"

    /// Ordre enregistré → ordre à essayer. `ids` : ordre automatique ; `known` :
    /// source perso réglée. Une source coupée ou inconnue est ignorée ; une
    /// nouvelle va après celle qui la précède dans `ids`, jamais devant le
    /// premier choix, et à la fin derrière des sources perso seules.
    static func complete(_ saved: [String], ids: [String], known: (String) -> Bool = { _ in false }) -> [String] {
        var list = saved
        if let at = saved.firstIndex(of: origin[0]), saved.dropFirst(at).starts(with: origin),
           saved.filter({ !isPersonal($0) }).count == origin.count {
            list.replaceSubrange(at..<(at + origin.count), with: ids)
        }
        var out: [String] = []
        for id in list where !out.contains(id) && (ids.contains(id) || (isPersonal(id) && known(id))) { out.append(id) }
        for (n, id) in ids.enumerated() where !out.contains(id) {
            let before = ids[..<n].last { out.contains($0) }
            let at = before.flatMap { out.firstIndex(of: $0) } ?? out.firstIndex { ids.contains($0) }
            out.insert(id, at: at.map { $0 + 1 } ?? out.count)
        }
        return out
    }

    /// Ordre choisi → ordre à enregistrer (voir plus haut).
    static func toSave(_ order: [String], ids: [String]) -> [String] {
        let own = order.filter { !isPersonal($0) }
        if own == ids, let first = ids.first, let at = order.firstIndex(of: first), order.dropFirst(at).starts(with: ids) {
            var saved = order
            saved.replaceSubrange(at..<(at + ids.count), with: origin)
            return saved
        }
        return own == origin ? order + [mine] : order
    }
}
