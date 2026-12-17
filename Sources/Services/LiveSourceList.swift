import Foundation

// ═══════════════════════════════════════════════════════════════════════════
//  Sources du direct, données par le Worker (/api/sources)
//
//  Demandées au démarrage, comme l'annonce : un relais ajouté, rangé ou coupé
//  depuis le tableau de bord du site arrive sans mise à jour de l'app. La
//  dernière liste reçue est gardée ; jamais reçue, ou Worker muet : celle
//  d'origine (LiveSourceRules.builtIn). Partagé avec l'Apple TV.
// ═══════════════════════════════════════════════════════════════════════════
enum LiveSourceList {
    /// Liste changée (sur le fil principal) : l'ordre affiché se recalcule.
    static let changed = Notification.Name("tuLiveSourcesChanged")
    private static let key = "live_source_list"

    private static let lock = NSLock()
    private static var loaded: [LiveSourceItem]?
    private static var asked = Date.distantPast

    static var items: [LiveSourceItem] {
        lock.lock(); defer { lock.unlock() }
        if let loaded { return loaded }
        let list = LiveSourceRules.clean(UserDefaults.standard.array(forKey: key)) ?? LiveSourceRules.builtIn
        loaded = list
        return list
    }
    /// Ordre automatique.
    static var ids: [String] { items.map(\.id) }
    /// Adresse du relais d'une source ; nil pour Twitch officiel ou une autre.
    static func relay(_ id: String) -> String? { items.first { $0.id == id }?.url }

    /// Nom donné par la liste : le pays, dans la langue de l'app, ou le texte ;
    /// nil : la source a son nom dans les traductions (« src_bg »).
    static func name(_ id: String, lang: Lang) -> String? {
        guard let item = items.first(where: { $0.id == id }) else { return nil }
        if let country = item.country,
           let name = Locale(identifier: lang.rawValue).localizedString(forRegionCode: country) { return name }
        return item.name
    }

    /// Relit la liste : à chaque lancement, puis au retour dans l'app, 10 min
    /// au moins après la dernière lecture. `force` : un relais vient de ne pas
    /// répondre, il a pu être remplacé (2 min au moins).
    static func refresh(force: Bool = false) async {
        guard !QuotaPause.active, mayAsk(after: force ? 2 * 60 : 10 * 60),
              let url = URL(string: "\(APIConfig.base)/api/sources") else { return }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, resp) = try? await URLSession.shared.tracedData(for: req) else { return }
        QuotaPause.note(resp)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = LiveSourceRules.clean(json["sources"]), keep(list) else { return }
        logger.info("LIVE", "Sources du direct reçues", list.map(\.id).joined(separator: ", "))
        await MainActor.run { NotificationCenter.default.post(name: changed, object: nil) }
    }

    private static func mayAsk(after wait: TimeInterval) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard Date().timeIntervalSince(asked) >= wait else { return false }
        asked = Date()
        return true
    }

    /// Gardée sur l'appareil ; faux si elle n'a pas changé.
    private static func keep(_ list: [LiveSourceItem]) -> Bool {
        guard list != items else { return false }
        let saved: [[String: String]] = list.map { item in
            var x = ["id": item.id]
            x["url"] = item.url
            x["country"] = item.country
            x["name"] = item.name
            return x
        }
        lock.lock(); defer { lock.unlock() }
        loaded = list
        UserDefaults.standard.set(saved, forKey: key)
        return true
    }
}
