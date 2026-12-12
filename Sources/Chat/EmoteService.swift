import Foundation

/// Emotes et badges du chat : 10 s au plus par requête (60 s par défaut). Un
/// service tiers bloqué (réseau filtré, VPN) ne doit pas tenir le chat sur
/// « Connecting… ».
let chatAssetSession: URLSession = {
    let config = URLSessionConfiguration.default
    config.timeoutIntervalForRequest = 10
    config.timeoutIntervalForResource = 20
    return URLSession(configuration: config)
}()

// MARK: – Onglets du sélecteur
/// Onglet du sélecteur d'emotes. `label` : clé de traduction (emotes_mine,
/// emotes_channel) ou nom de marque (7TV, BTTV, FFZ).
struct EmoteGroup {
    let label: String
    /// Toutes ses emotes, dans l'ordre affiché (recherche, onglet sans sections).
    let emotes: [TwitchEmote]
    /// « Mes emotes » : une section par chaîne, puis Twitch ; vide ailleurs.
    var sections: [EmoteSection] = []
}

/// Section de « Mes emotes » : une chaîne (ou Twitch) et ses emotes.
struct EmoteSection: Identifiable {
    /// Id Twitch de la chaîne ; « twitch » pour les jeux sans chaîne.
    let id: String
    let title: String
    let avatar: String?
    let emotes: [TwitchEmote]
}

// MARK: – Emote cache per channel
actor EmoteService {
    static let shared = EmoteService()
    private init() {}

    private var globalBTTV: [String: TwitchEmote] = [:]
    private var globalFFZ:  [String: TwitchEmote] = [:]
    private var global7TV:  [String: TwitchEmote] = [:]

    // Toutes les sources de canal sont maintenant indexées par channelId (cohérent)
    private var channelBTTV: [String: [String: TwitchEmote]] = [:]
    private var channelFFZ:  [String: [String: TwitchEmote]] = [:]   // clé = channelId (fix!)
    private var channel7TV:  [String: [String: TwitchEmote]] = [:]

    private var twitchById:     [String: TwitchEmote] = [:]
    private var loadedChannels: Set<String> = []
    /// Dernier nouvel essai des services d'une chaîne restés sans réponse.
    private var channelRetryAt: [String: Date] = [:]
    /// Nom affiché de la chaîne (« Trymacs »), donné par FFZ ou 7TV : BTTV ne
    /// le donne pas pour les emotes mises en ligne par la chaîne.
    private var channelDisplayNames: [String: String] = [:]

    /// Emotes personnelles BTTV Pro, par identifiant Twitch de leur
    /// propriétaire (annoncées par BTTVLive) ; 500 personnes au plus.
    private var personalBTTV: [String: [String: TwitchEmote]] = [:]
    private var personalOrder: [String] = []

    /// Emote Twitch d'une chaîne pour le sélecteur, avec son jeu d'emotes
    /// (nil pour une emote de follower : jamais grisée).
    private struct ChannelTwitchEmote {
        let emote: TwitchEmote
        let setId: String?
    }
    /// Emotes Twitch des chaînes (followers, puis abonnés par niveau), dans
    /// l'ordre de Twitch. Jamais dans resolve() : dans un message, une emote
    /// Twitch n'en est une que si le tag IRC le dit.
    private var channelTwitch: [String: [ChannelTwitchEmote]] = [:]
    /// Chargements en cours, et essais par chaîne : deux au plus par séance
    /// (une coupure se rattrape, une panne ne fait pas de boucle).
    private var twitchLoading: Set<String> = []
    private var twitchAttempts: [String: Int] = [:]
    /// Jeux d'emotes du compte connecté au chat (tag IRC `emote-sets`) : ceux
    /// d'un autre compte ne comptent pas.
    private var userEmoteSets: (login: String, sets: Set<String>)? = nil

    /// Contenu d'un jeu du compte, pour « Mes emotes » : sa chaîne (nil pour
    /// les jeux de Twitch : globales, Prime…) et ses emotes, avec leur type
    /// GQL (SUBSCRIPTIONS, GLOBALS, SMILIES, FOLLOWER…).
    private struct UserEmoteSet {
        struct Owner {
            let id: String
            let login: String
            let name: String
            let avatar: String?
        }
        let owner: Owner?
        let emotes: [(emote: TwitchEmote, kind: String)]
    }
    /// Jeux du compte déjà lus, par id : une série de requêtes par séance,
    /// gardée même vide (jeu inconnu de Twitch).
    private var userSetContents: [String: UserEmoteSet] = [:]
    /// Jeux demandés en ce moment, et essais par jeu : deux au plus par séance.
    private var userSetsLoading: Set<String> = []
    private var userSetAttempts: [String: Int] = [:]

    // MARK: – Load globals once
    /// Emotes globales : une fois par séance et par service (reset() les
    /// oublie). Un service encore vide (délai dépassé, réseau) est retenté au
    /// prochain chat, sans recharger ceux qui ont répondu.
    func loadGlobals() async {
        let bttv = globalBTTV.isEmpty, ffz = globalFFZ.isEmpty, stv = global7TV.isEmpty
        guard bttv || ffz || stv else { return }
        await withTaskGroup(of: Void.self) { group in
            if bttv { group.addTask { await self.loadBTTVGlobal() } }
            if ffz  { group.addTask { await self.loadFFZGlobal() } }
            if stv  { group.addTask { await self.load7TVGlobal() } }
        }
        logger.success("EMOTES", "Emotes globales chargées",
                       "BTTV:\(globalBTTV.count) FFZ:\(globalFFZ.count) 7TV:\(global7TV.count)")
        NotificationCenter.default.post(name: .thirdPartyEmotesLoaded, object: nil)
    }

    // MARK: – Load per channel
    /// Chargement en cours par chaîne : un second appel (réentrance de
    /// l'acteur, deux chats ouverts ensemble) l'attend au lieu de tout
    /// redemander en double.
    private var channelLoads: [String: Task<Void, Never>] = [:]

    func loadChannel(channelId: String, channelName: String) async {
        if let running = channelLoads[channelId] { await running.value; return }
        let task = Task { await self.loadChannelNow(channelId: channelId, channelName: channelName) }
        channelLoads[channelId] = task
        await task.value
        channelLoads[channelId] = nil
    }

    private func loadChannelNow(channelId: String, channelName: String) async {
        guard !loadedChannels.contains(channelId) else {
            // Déjà chargée, mais un service est resté sans réponse (délai,
            // coupure) : nouvel essai à la réouverture du chat, au plus une
            // fois par minute. Avant, plus rien jusqu'au redémarrage de l'app
            // — des jours, l'app restant ouverte en arrière-plan.
            guard missingSources(channelId),
                  Date().timeIntervalSince(channelRetryAt[channelId] ?? .distantPast) > 60 else { return }
            await loadChannelSources(channelId: channelId, channelName: channelName, onlyMissing: true)
            return
        }
        loadedChannels.insert(channelId)
        await loadChannelSources(channelId: channelId, channelName: channelName, onlyMissing: false)
        // Un service sans réponse (coupure, erreur 5xx) : nouvel essai 30 s plus
        // tard — « catJAM » restait en texte jusqu'au redémarrage. Une chaîne
        // sans compte BTTV, FFZ ou 7TV (404) est une réponse : rien à retenter.
        if missingSources(channelId) {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                await self?.loadChannelSources(channelId: channelId, channelName: channelName, onlyMissing: true)
            }
        }
    }

    /// Un service de la chaîne n'a pas encore répondu (un 404 est une
    /// réponse : sa liste est alors vide).
    private func missingSources(_ channelId: String) -> Bool {
        channelBTTV[channelId] == nil || channelFFZ[channelId] == nil || channel7TV[channelId] == nil
    }

    private func loadChannelSources(channelId: String, channelName: String, onlyMissing: Bool) async {
        let bttv = !onlyMissing || channelBTTV[channelId] == nil
        let ffz  = !onlyMissing || channelFFZ[channelId] == nil
        let stv  = !onlyMissing || channel7TV[channelId] == nil
        guard bttv || ffz || stv else { return }
        if onlyMissing { channelRetryAt[channelId] = Date() }
        await withTaskGroup(of: Void.self) { group in
            if bttv { group.addTask { await self.loadBTTVChannel(channelId: channelId, channelName: channelName) } }
            // FFZ reçoit maintenant les deux : channelId pour stocker, channelName pour l'API
            if ffz { group.addTask { await self.loadFFZChannel(channelId: channelId, channelName: channelName) } }
            if stv { group.addTask { await self.load7TVChannel(channelId: channelId) } }
        }
        // Auteur des emotes BTTV de la chaîne : le login passé en repli
        // (« trymacs ») devient le nom affiché, comme pour les emotes partagées.
        if let shown = channelDisplayNames[channelId], shown != channelName,
           var map = channelBTTV[channelId] {
            for (key, e) in map where e.author == channelName { map[key]?.author = shown }
            channelBTTV[channelId] = map
        }
        let total = (channelBTTV[channelId]?.count ?? 0)
                  + (channelFFZ[channelId]?.count ?? 0)
                  + (channel7TV[channelId]?.count ?? 0)
        logger.success("EMOTES", "Emotes canal \(channelName) chargées",
                       "BTTV:\(channelBTTV[channelId]?.count ?? 0) " +
                       "FFZ:\(channelFFZ[channelId]?.count ?? 0) " +
                       "7TV:\(channel7TV[channelId]?.count ?? 0) — total:\(total)")
        // Messages déjà affichés sans elles (chat connecté au bout de 3,5 s,
        // nouvel essai) : les chats de la chaîne les relisent.
        NotificationCenter.default.post(name: .thirdPartyEmotesLoaded, object: nil,
                                        userInfo: ["channelId": channelId])
    }

    // MARK: – Register Twitch emote from chat tag
    /// Vide les emotes chargées pour forcer un rechargement complet
    /// (action « Recharger emotes et badges » du menu du chat).
    /// `channelId` : seule cette chaîne est vidée (avec les globales) ; vider
    /// toutes les chaînes laissait les autres chats du multi-live sans leurs
    /// emotes jusqu'à leur réouverture. nil : toutes.
    func reset(channelId: String? = nil) {
        globalBTTV.removeAll(); globalFFZ.removeAll(); global7TV.removeAll()
        if let channelId {
            channelBTTV[channelId] = nil; channelFFZ[channelId] = nil; channel7TV[channelId] = nil
            loadedChannels.remove(channelId); channelDisplayNames[channelId] = nil
            channelTwitch[channelId] = nil; twitchAttempts[channelId] = nil
        } else {
            channelBTTV.removeAll(); channelFFZ.removeAll(); channel7TV.removeAll()
            loadedChannels.removeAll(); channelDisplayNames.removeAll()
            channelTwitch.removeAll(); twitchAttempts.removeAll()
        }
        // « Mes emotes » : relues à la prochaine ouverture du sélecteur.
        userSetContents.removeAll(); userSetAttempts.removeAll()
        // twitchById est alimenté au fil des messages reçus : on le garde,
        // sinon les emotes Twitch des messages déjà affichés disparaîtraient.
    }

    func registerTwitchEmote(id: String, name: String) {
        if twitchById[id] == nil {
            twitchById[id] = TwitchEmote(
                id: id, name: name,
                url: "https://static-cdn.jtvnw.net/emoticons/v2/\(id)/default/dark/2.0",
                source: .twitch
            )
        }
    }

    // MARK: – Resolve emote by name (channel-first, toutes les sources par channelId)
    /// `userId` : auteur du message, pour ses emotes personnelles BTTV Pro
    /// (après celles de la chaîne, avant les globales).
    func resolve(name: String, channelId: String?, userId: String? = nil) -> TwitchEmote? {
        if let cid = channelId {
            if let e = channelBTTV[cid]?[name] { return e }
            if let e = channelFFZ[cid]?[name]  { return e }   // fix : clé = channelId
            if let e = channel7TV[cid]?[name]  { return e }
        }
        if let uid = userId, let e = personalBTTV[uid]?[name] { return e }
        if let e = globalBTTV[name] { return e }
        if let e = globalFFZ[name]  { return e }
        if let e = global7TV[name]  { return e }
        return nil
    }

    func resolveById(_ id: String) -> TwitchEmote? { twitchById[id] }

    /// Emotes tierces de ces mots en une fois (sans les personnelles BTTV) :
    /// pour relire les messages affichés avant leur arrivée.
    func resolveMany(_ names: Set<String>, channelId: String?) -> [String: TwitchEmote] {
        var found: [String: TwitchEmote] = [:]
        for name in names { if let e = resolve(name: name, channelId: channelId) { found[name] = e } }
        return found
    }

    /// Emote Twitch par son nom, pour l'écho de nos propres messages, qui n'a
    /// pas de balises d'emotes : parmi celles déjà vues dans ce chat (celles
    /// que les suggestions proposent), puis celles des jeux du compte (« Mes
    /// emotes » : abonnements à d'autres chaînes, globales…), que Twitch
    /// reconnaît pour qui les a. Une emote follower d'une autre chaîne ne
    /// marche que chez elle (`channelId`). Sans ces jeux, une emote choisie
    /// dans « Mes emotes » restait écrite en texte chez nous.
    func twitchEmote(named name: String, channelId: String? = nil) -> TwitchEmote? {
        if let seen = twitchById.values.first(where: { $0.name == name }) { return seen }
        guard let sets = userEmoteSets?.sets else { return nil }
        for id in sets.sorted() {
            guard let set = userSetContents[id] else { continue }
            for item in set.emotes where item.emote.name == name {
                if item.kind == "FOLLOWER", set.owner?.id != channelId { continue }
                return item.emote
            }
        }
        return nil
    }

    // MARK: – Grouped emotes for the picker
    /// `login` : compte du sélecteur. Ses jeux d'emotes (tag IRC) donnent
    /// l'onglet « Mes emotes » et grisent les emotes d'abonné de la chaîne
    /// qu'il n'a pas ; inconnus (pas encore de USERSTATE, autre compte, pas
    /// de compte), ni l'un ni l'autre.
    func groupedEmotes(channelId: String?, login: String? = nil) -> [EmoteGroup] {
        var groups: [EmoteGroup] = []
        var sets: Set<String>? = nil
        if let known = userEmoteSets, known.login == login?.lowercased() { sets = known.sets }

        // ── Mes emotes : celles du compte, utilisables partout ──────
        if let sets {
            let sections = userSections(sets, channelId: channelId)
            if !sections.isEmpty {
                groups.append(EmoteGroup(label: "emotes_mine", emotes: sections.flatMap { $0.emotes },
                                         sections: sections))
            }
        }

        // ── Emotes du canal (toutes sources) ────────────────────────
        if let cid = channelId {
            var canal: [TwitchEmote] = []
            canal += Array((channel7TV[cid]  ?? [:]).values)
            canal += Array((channelBTTV[cid] ?? [:]).values)
            canal += Array((channelFFZ[cid]  ?? [:]).values)   // fix : clé = channelId
            canal.sort { $0.name.lowercased() < $1.name.lowercased() }
            // Emotes Twitch de la chaîne (une chaîne sans 7TV, BTTV ni FFZ
            // n'avait pas d'onglet) : celles du compte d'abord, puis les
            // tierces, puis les emotes d'abonné hors de ses jeux, grisées.
            var usable: [TwitchEmote] = [], locked: [TwitchEmote] = []
            for item in channelTwitch[cid] ?? [] {
                if let sets, let setId = item.setId, !sets.contains(setId) {
                    var e = item.emote
                    e.locked = true
                    locked.append(e)
                } else {
                    usable.append(item.emote)
                }
            }
            canal = usable + canal + locked
            if !canal.isEmpty {
                // Clé de traduction : le sélecteur l'affiche dans la langue de
                // l'app (les autres onglets sont des noms de marque).
                groups.append(EmoteGroup(label: "emotes_channel", emotes: canal))
            }
        }

        // ── Globaux par source ───────────────────────────────────────
        let g7tv  = Array(global7TV.values).sorted  { $0.name.lowercased() < $1.name.lowercased() }
        let gBttv = Array(globalBTTV.values).sorted { $0.name.lowercased() < $1.name.lowercased() }
        let gFfz  = Array(globalFFZ.values).sorted  { $0.name.lowercased() < $1.name.lowercased() }

        if !g7tv.isEmpty  { groups.append(EmoteGroup(label: "7TV",  emotes: g7tv))  }
        if !gBttv.isEmpty { groups.append(EmoteGroup(label: "BTTV", emotes: gBttv)) }
        if !gFfz.isEmpty  { groups.append(EmoteGroup(label: "FFZ",  emotes: gFfz))  }

        return groups
    }

    // MARK: – Mes emotes (sélecteur)
    /// Types rangés sous la chaîne du jeu. Les autres (globales, Prime, Turbo,
    /// 2FA, Hype Train…) vont dans « Twitch » : le jeu des emotes 2FA, par
    /// exemple, appartient à un compte interne de Twitch (qa_TW_Partner).
    private static let channelEmoteKinds: Set<String> = ["SUBSCRIPTIONS", "FOLLOWER", "BITS_BADGE_TIERS", "CHANNEL_POINTS"]
    /// Nom d'emote proposé : lettres, chiffres et « _ » (les smileys « :) »,
    /// « B-) »… n'en sont pas). Id de jeu envoyé à Twitch : les mêmes, et « - ».
    private static let wordChars = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")
    private static let setIdChars = wordChars.union("-")

    /// Jeux par id croissant (les ids sont des nombres) : les plus anciens
    /// d'abord — les globales (jeu 0) en tête de « Twitch ».
    private static func setOrder(_ a: String, _ b: String) -> Bool {
        switch (Int(a), Int(b)) {
        case let (x?, y?):     return x < y
        case (.some, .none):   return true
        case (.none, .some):   return false
        case (.none, .none):   return a < b
        }
    }

    /// Sections de « Mes emotes » : la chaîne regardée d'abord si le compte a
    /// ses emotes, puis les autres par ordre alphabétique, puis « Twitch ».
    /// Ni smileys (« :) », « <3 » et leurs variantes : ils se tapent tels
    /// quels), ni emotes follower d'une autre chaîne (utilisables chez elle
    /// seulement). Une emote présente dans deux jeux ne sort qu'une fois.
    private func userSections(_ sets: Set<String>, channelId: String?) -> [EmoteSection] {
        var channels: [String: (owner: UserEmoteSet.Owner, emotes: [TwitchEmote])] = [:]
        var twitch: [TwitchEmote] = []
        var seen = Set<String>()
        for setId in sets.sorted(by: Self.setOrder) {
            guard let set = userSetContents[setId] else { continue }
            for (emote, kind) in set.emotes {
                guard kind != "SMILIES", emote.name.allSatisfy({ Self.wordChars.contains($0) }) else { continue }
                let owner = Self.channelEmoteKinds.contains(kind) ? set.owner : nil
                if kind == "FOLLOWER", owner == nil || owner?.id != channelId { continue }
                guard seen.insert(emote.id).inserted else { continue }
                if let owner {
                    channels[owner.id, default: (owner: owner, emotes: [])].emotes.append(emote)
                } else {
                    twitch.append(emote)
                }
            }
        }
        let ordered = channels.values.sorted { a, b in
            let aHere = a.owner.id == channelId, bHere = b.owner.id == channelId
            if aHere != bHere { return aHere }
            return a.owner.name.localizedCaseInsensitiveCompare(b.owner.name) == .orderedAscending
        }
        var out = ordered.map {
            EmoteSection(id: $0.owner.id, title: $0.owner.name, avatar: $0.owner.avatar, emotes: $0.emotes)
        }
        if !twitch.isEmpty { out.append(EmoteSection(id: "twitch", title: "Twitch", avatar: nil, emotes: twitch)) }
        return out
    }

    /// Jeux d'emotes du compte, lus dans GLOBALUSERSTATE et USERSTATE ; le
    /// contenu de ceux pas encore lus (« Mes emotes ») est demandé aussitôt.
    func setUserEmoteSets(_ sets: Set<String>, login: String) async {
        userEmoteSets = (login: login, sets: sets)
        await loadUserEmoteSets()
    }

    /// Contenu des jeux du compte pas encore lus, 15 par requête GQL publique
    /// (au-delà, Twitch refuse les alias), 300 jeux au plus. Sans compte
    /// connecté au chat, aucun jeu connu : aucune requête. Sans réponse, un
    /// second essai au prochain appel (USERSTATE, ouverture du sélecteur), pas
    /// plus : l'onglet n'apparaît simplement pas.
    func loadUserEmoteSets() async {
        guard let known = userEmoteSets else { return }
        let todo = known.sets.filter { id in
            guard !id.isEmpty, id.count <= 64, id.allSatisfy({ Self.setIdChars.contains($0) }) else { return false }
            return userSetContents[id] == nil && !userSetsLoading.contains(id) && userSetAttempts[id, default: 0] < 2
        }
        let ids = Array(todo.sorted(by: Self.setOrder).prefix(300))
        guard !ids.isEmpty else { return }
        userSetsLoading.formUnion(ids)
        for id in ids { userSetAttempts[id, default: 0] += 1 }
        var loaded = 0
        for start in stride(from: 0, to: ids.count, by: 15) {
            let batch = Array(ids[start..<min(start + 15, ids.count)])
            let result = await fetchUserSets(batch)
            userSetsLoading.subtract(batch)
            guard let result else {
                logger.debug("EMOTES", "Jeux d'emotes du compte indisponibles", "\(batch.count)")
                continue
            }
            for (id, set) in result { userSetContents[id] = set }
            loaded += result.count
        }
        if loaded > 0 { logger.success("EMOTES", "Jeux d'emotes du compte chargés", "\(loaded)") }
    }

    /// nil : pas de réponse lisible de Twitch (réseau, GQL en panne). Un jeu
    /// absent du résultat (erreur partielle) sera redemandé.
    private func fetchUserSets(_ ids: [String]) async -> [String: UserEmoteSet]? {
        // Un alias par jeu ; les ids passent en variables, jamais collés dans le texte.
        let params = ids.indices.map { "$s\($0): ID!" }.joined(separator: ", ")
        let fields = ids.indices.map {
            "s\($0): emoteSet(id: $s\($0)) { id owner { id login displayName profileImageURL(width: 50) } emotes { id token type } }"
        }.joined(separator: " ")
        var vars: [String: String] = [:]
        for (i, id) in ids.enumerated() { vars["s\(i)"] = id }
        guard let url = URL(string: "https://gql.twitch.tv/gql"),
              let body = try? JSONSerialization.data(withJSONObject: ["query": "query(\(params)) { \(fields) }",
                                                                      "variables": vars]) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(kGQLClientID, forHTTPHeaderField: "Client-ID")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        guard let (data, resp) = try? await chatAssetSession.tracedData(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = json["data"] as? [String: Any] else { return nil }
        let partial = (json["errors"] as? [Any])?.isEmpty == false
        var out: [String: UserEmoteSet] = [:]
        for (i, id) in ids.enumerated() {
            guard let set = d["s\(i)"] as? [String: Any] else {
                // `null` : jeu inconnu de Twitch (gardé vide) ou erreur partielle.
                if !partial { out[id] = UserEmoteSet(owner: nil, emotes: []) }
                continue
            }
            var owner: UserEmoteSet.Owner? = nil
            if let o = set["owner"] as? [String: Any],
               let oid = o["id"] as? String, !oid.isEmpty,
               let login = o["login"] as? String, !login.isEmpty {
                owner = UserEmoteSet.Owner(
                    id: oid, login: login,
                    name: (o["displayName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? login,
                    avatar: (o["profileImageURL"] as? String).flatMap { $0.hasPrefix("https://") ? $0 : nil })
            }
            var emotes: [(emote: TwitchEmote, kind: String)] = []
            for e in set["emotes"] as? [[String: Any]] ?? [] {
                guard let eid = e["id"] as? String, !eid.isEmpty,
                      let token = e["token"] as? String, !token.isEmpty else { continue }
                let emote = TwitchEmote(id: eid, name: token,
                                        url: "https://static-cdn.jtvnw.net/emoticons/v2/\(eid)/default/dark/2.0",
                                        source: .twitch)
                emotes.append((emote: emote, kind: e["type"] as? String ?? ""))
            }
            out[id] = UserEmoteSet(owner: owner, emotes: emotes)
        }
        return out
    }

    // MARK: – Emotes Twitch de la chaîne (sélecteur)

    /// Emotes Twitch de la chaîne (followers, abonnés par niveau) : une
    /// requête GQL publique par chaîne et par séance, gardée même vide. Sans
    /// réponse, un second essai au prochain appel, pas plus.
    func loadTwitchChannel(channelId: String) async {
        guard !channelId.isEmpty, channelTwitch[channelId] == nil, !twitchLoading.contains(channelId),
              twitchAttempts[channelId, default: 0] < 2 else { return }
        twitchLoading.insert(channelId)
        twitchAttempts[channelId, default: 0] += 1
        let list = await fetchTwitchChannel(channelId)
        twitchLoading.remove(channelId)
        guard let list else {
            logger.debug("EMOTES", "Emotes Twitch de la chaîne indisponibles", channelId)
            return
        }
        channelTwitch[channelId] = list
        logger.success("EMOTES", "Emotes Twitch de la chaîne chargées", "\(list.count)")
    }

    private static let twitchChannelQuery = """
    query($id: ID!) { user(id: $id) { subscriptionProducts { tier emotes { id token setID } } } \
    channel(id: $id) { localEmoteSets { emotes { id token setID } } } }
    """

    /// nil : pas de réponse lisible de Twitch (réseau, GQL en panne).
    private func fetchTwitchChannel(_ channelId: String) async -> [ChannelTwitchEmote]? {
        // Les valeurs passent en variables, jamais collées dans le texte.
        guard let url = URL(string: "https://gql.twitch.tv/gql"),
              let body = try? JSONSerialization.data(withJSONObject: ["query": Self.twitchChannelQuery,
                                                                      "variables": ["id": channelId]]) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(kGQLClientID, forHTTPHeaderField: "Client-ID")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        guard let (data, resp) = try? await chatAssetSession.tracedData(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = json["data"] as? [String: Any] else { return nil }
        var out: [ChannelTwitchEmote] = []
        var seen = Set<String>()
        func add(_ list: Any?, follower: Bool) {
            for e in list as? [[String: Any]] ?? [] {
                guard let id = e["id"] as? String, !id.isEmpty,
                      let token = e["token"] as? String, !token.isEmpty,
                      seen.insert(id).inserted else { continue }
                let emote = TwitchEmote(id: id, name: token,
                                        url: "https://static-cdn.jtvnw.net/emoticons/v2/\(id)/default/dark/2.0",
                                        source: .twitch, scope: .channel)
                out.append(ChannelTwitchEmote(emote: emote, setId: follower ? nil : (e["setID"] as? String)))
            }
        }
        // Followers d'abord, puis les niveaux d'abonnement dans l'ordre
        // (« 1000 », « 2000 », « 3000 »).
        let local = (d["channel"] as? [String: Any])?["localEmoteSets"] as? [[String: Any]] ?? []
        for group in local { add(group["emotes"], follower: true) }
        let products = (d["user"] as? [String: Any])?["subscriptionProducts"] as? [[String: Any]] ?? []
        let tier = { (p: [String: Any]) -> Int in Int(p["tier"] as? String ?? "") ?? Int.max }
        for p in products.sorted(by: { tier($0) < tier($1) }) { add(p["emotes"], follower: false) }
        // Erreur partielle sans rien d'utilisable (« service timeout »…) : pas
        // gardée, l'essai suivant redemandera.
        if out.isEmpty, (json["errors"] as? [Any])?.isEmpty == false { return nil }
        return out
    }

    // MARK: – Autocomplétion
    /// Emotes dont le nom commence par `prefix`, puis celles qui le contiennent.
    /// Le préfixe l'emporte : en tapant « Kappa » on veut Kappa avant KappaPride.
    func suggest(prefix: String, channelId: String?, limit: Int = 24) -> [TwitchEmote] {
        let kw = prefix.lowercased()
        guard !kw.isEmpty else { return [] }

        var pool: [String: TwitchEmote] = [:]
        if let cid = channelId {
            for dict in [channel7TV[cid], channelBTTV[cid], channelFFZ[cid]] {
                for (k, v) in dict ?? [:] { pool[k] = v }
            }
        }
        for dict in [global7TV, globalBTTV, globalFFZ, twitchById] {
            for (_, v) in dict where pool[v.name] == nil { pool[v.name] = v }
        }

        var starts: [TwitchEmote] = [], contains: [TwitchEmote] = []
        for emote in pool.values {
            let name = emote.name.lowercased()
            if name.hasPrefix(kw) { starts.append(emote) }
            else if name.contains(kw) { contains.append(emote) }
        }
        let byName: (TwitchEmote, TwitchEmote) -> Bool = { $0.name.lowercased() < $1.name.lowercased() }
        return Array((starts.sorted(by: byName) + contains.sorted(by: byName)).prefix(limit))
    }

    // ─────────────────────────────────────────────────────────────────────
    // MARK: – BTTV
    private func loadBTTVGlobal() async {
        guard case .json(let value) = await fetch("https://api.betterttv.net/3/cached/emotes/global", service: "BTTV"),
              let arr = value as? [[String: Any]] else { return }
        for obj in arr { if let e = bttvEmote(obj, scope: .global) { globalBTTV[e.name] = e } }
    }

    private func loadBTTVChannel(channelId: String, channelName: String) async {
        let reply = await fetch("https://api.betterttv.net/3/cached/users/twitch/\(channelId)", service: "BTTV")
        if case .absent = reply { channelBTTV[channelId] = [:]; return }
        guard case .json(let value) = reply, let json = value as? [String: Any] else { return }
        var map: [String: TwitchEmote] = [:]
        // channelEmotes : mises en ligne par la chaîne ; sharedEmotes : leur
        // créateur est dans `user`.
        for key in ["channelEmotes", "sharedEmotes"] {
            if let arr = json[key] as? [[String: Any]] {
                for obj in arr {
                    if let e = bttvEmote(obj, scope: .channel, author: channelName) { map[e.name] = e }
                }
            }
        }
        channelBTTV[channelId] = map
    }

    // MARK: – BTTV en direct (BTTVLive)
    func removePersonalBTTV(userId: String) {
        guard personalBTTV.removeValue(forKey: userId) != nil else { return }
        personalOrder.removeAll { $0 == userId }
    }

    func setPersonalBTTV(userId: String, emotes: [[String: Any]]) {
        var map: [String: TwitchEmote] = [:]
        for obj in emotes {
            if var e = bttvEmote(obj, scope: .personal) { e.personal = true; map[e.name] = e }
        }
        guard !map.isEmpty else { removePersonalBTTV(userId: userId); return }
        if personalBTTV[userId] == nil { personalOrder.append(userId) }
        personalBTTV[userId] = map
        if personalOrder.count > 500 { personalBTTV[personalOrder.removeFirst()] = nil }
    }

    /// Emote ajoutée ou modifiée (renommée) sur la chaîne pendant le live.
    func upsertChannelBTTV(channelId: String, emote obj: [String: Any]) {
        guard let id = obj["id"] as? String else { return }
        // Liste de la chaîne pas encore lue (ou en échec) : rien n'est créé.
        // Une table à une emote passait pour chargée, n'était plus redemandée,
        // et les autres emotes BTTV restaient en texte. Elle viendra avec la liste.
        guard var map = channelBTTV[channelId] else { return }
        let old = map.first { $0.value.id == id }
        guard let code = (obj["code"] as? String) ?? old?.key, !code.isEmpty else { return }
        if let old { map[old.key] = nil }
        // Renommage : l'événement ne porte que l'id et le nom, l'auteur connu
        // est gardé.
        map[code] = TwitchEmote(id: id, name: code,
                                url: "https://cdn.betterttv.net/emote/\(id)/2x", source: .bttv,
                                scope: .channel,
                                author: ((obj["user"] as? [String: Any])?["displayName"] as? String) ?? old?.value.author,
                                isModifier: (obj["modifier"] as? Bool) ?? old?.value.isModifier ?? false,
                                largeURL: "https://cdn.betterttv.net/emote/\(id)/3x")
        channelBTTV[channelId] = map
    }

    func removeChannelBTTV(channelId: String, emoteId: String) {
        guard var map = channelBTTV[channelId],
              let key = map.first(where: { $0.value.id == emoteId })?.key else { return }
        map[key] = nil
        channelBTTV[channelId] = map
    }

    /// `author` : repli quand l'emote ne nomme pas son créateur (emotes mises
    /// en ligne par la chaîne elle-même).
    private func bttvEmote(_ obj: [String: Any], scope: EmoteScope, author: String? = nil) -> TwitchEmote? {
        guard let id = obj["id"] as? String, let name = obj["code"] as? String else { return nil }
        let user = obj["user"] as? [String: Any]
        return TwitchEmote(id: id, name: name,
                           url: "https://cdn.betterttv.net/emote/\(id)/2x", source: .bttv,
                           scope: scope,
                           author: (user?["displayName"] as? String) ?? (user?["name"] as? String) ?? author,
                           // c!, w!… : modificateurs, pas des emotes qui se superposent.
                           isModifier: obj["modifier"] as? Bool ?? false,
                           largeURL: "https://cdn.betterttv.net/emote/\(id)/3x")
    }

    // ─────────────────────────────────────────────────────────────────────
    // MARK: – FFZ
    private func loadFFZGlobal() async {
        guard case .json(let value) = await fetch("https://api.frankerfacez.com/v1/set/global", service: "FFZ"),
              let json = value as? [String: Any],
              let sets = json["sets"] as? [String: Any] else { return }
        for (_, setValue) in sets {
            guard let setObj = setValue as? [String: Any],
                  let emoticons = setObj["emoticons"] as? [[String: Any]] else { continue }
            for obj in emoticons { if let e = ffzEmote(obj, scope: .global) { globalFFZ[e.name] = e } }
        }
    }

    // Fix : stockage par channelId (API appellée avec channelName)
    private func loadFFZChannel(channelId: String, channelName: String) async {
        let reply = await fetch("https://api.frankerfacez.com/v1/room/\(channelName)", service: "FFZ")
        if case .absent = reply { channelFFZ[channelId] = [:]; return }
        guard case .json(let value) = reply, let json = value as? [String: Any] else { return }
        let sets = json["sets"] as? [String: Any] ?? [:]
        if let shown = (json["room"] as? [String: Any])?["display_name"] as? String, !shown.isEmpty {
            channelDisplayNames[channelId] = shown
        }
        var map: [String: TwitchEmote] = [:]
        for (_, setValue) in sets {
            guard let setObj = setValue as? [String: Any],
                  let emoticons = setObj["emoticons"] as? [[String: Any]] else { continue }
            for obj in emoticons { if let e = ffzEmote(obj, scope: .channel) { map[e.name] = e } }
        }
        channelFFZ[channelId] = map   // ← stocké par channelId, pas channelName
    }

    /// Les emotes animées sont dans `animated` (WebP) : `urls` n'en garde
    /// qu'une image fixe. `animated` vaut null pour les autres.
    private func ffzEmote(_ obj: [String: Any], scope: EmoteScope) -> TwitchEmote? {
        let urls = obj["urls"] as? [String: Any] ?? [:]
        let anim = obj["animated"] as? [String: Any] ?? [:]
        func link(_ d: [String: Any], _ size: String) -> String? {
            guard let u = d[size] as? String, !u.isEmpty else { return nil }
            return u.hasPrefix("//") ? "https:\(u)" : u
        }
        guard let id   = obj["id"] as? Int,
              let name = obj["name"] as? String,
              let url  = link(anim, "2") ?? link(urls, "2") ?? link(urls, "1") else { return nil }
        return TwitchEmote(id: "\(id)", name: name, url: url, source: .ffz,
                           scope: scope,
                           author: (obj["owner"] as? [String: Any])?["display_name"] as? String,
                           // ffzW, ffzHyper… : effets appliqués à une autre emote.
                           isModifier: obj["modifier"] as? Bool ?? false,
                           largeURL: link(anim, "4") ?? link(urls, "4"))
    }

    // ─────────────────────────────────────────────────────────────────────
    // MARK: – 7TV
    private func load7TVGlobal() async {
        guard case .json(let value) = await fetch("https://7tv.io/v3/emote-sets/global", service: "7TV"),
              let json = value as? [String: Any],
              let emotes = json["emotes"] as? [[String: Any]] else { return }
        for obj in emotes { if let e = stvEmote(obj, scope: .global) { global7TV[e.name] = e } }
    }

    private func load7TVChannel(channelId: String) async {
        let reply = await fetch("https://7tv.io/v3/users/twitch/\(channelId)", service: "7TV")
        if case .absent = reply { channel7TV[channelId] = [:]; return }
        guard case .json(let value) = reply, let json = value as? [String: Any] else { return }
        // Compte 7TV sans jeu d'emotes actif : une réponse, liste vide.
        let emotes = (json["emote_set"] as? [String: Any])?["emotes"] as? [[String: Any]] ?? []
        if channelDisplayNames[channelId] == nil,
           let shown = json["display_name"] as? String, !shown.isEmpty {
            channelDisplayNames[channelId] = shown
        }
        var map: [String: TwitchEmote] = [:]
        for obj in emotes { if let e = stvEmote(obj, scope: .channel) { map[e.name] = e } }
        channel7TV[channelId] = map
    }

    // ─────────────────────────────────────────────────────────────────────
    // MARK: – Requêtes
    /// Réponse de BTTV, FFZ ou 7TV.
    private enum ServiceReply {
        case json(Any)
        /// 404 : la chaîne n'a pas de compte chez ce service. Une réponse, pas
        /// une panne : sa liste est vide, sans nouvel essai.
        case absent
        case failed
    }

    /// Requête à un service d'emotes. Un échec va au journal avec sa raison
    /// (délai, code HTTP, réponse illisible) : avant, rien ne disait quel
    /// service manquait ni pourquoi (fb_mwmcdrvb, emotes 7TV absentes).
    private func fetch(_ address: String, service: String) async -> ServiceReply {
        guard let url = URL(string: address) else { return .failed }
        do {
            let (data, response) = try await chatAssetSession.tracedData(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 { return .absent }
            guard (200..<300).contains(status), let json = try? JSONSerialization.jsonObject(with: data) else {
                logger.warn("EMOTES", "Service d'emotes indisponible", "\(service) · HTTP \(status) · \(data.count) o")
                return .failed
            }
            return .json(json)
        } catch {
            if !Task.isCancelled {
                logger.warn("EMOTES", "Service d'emotes sans réponse", "\(service) · \(error.localizedDescription)")
            }
            return .failed
        }
    }

    private func stvEmote(_ obj: [String: Any], scope: EmoteScope) -> TwitchEmote? {
        guard let id   = obj["id"] as? String,
              let name = obj["name"] as? String,
              let data = obj["data"] as? [String: Any],
              let host = (data["host"] as? [String: Any])?["url"] as? String else { return nil }
        // `name` : nom choisi par la chaîne ; `data.name` : nom d'origine.
        let original = data["name"] as? String
        return TwitchEmote(id: id, name: name, url: "https:\(host)/2x.webp", source: .seventv,
                           scope: scope,
                           author: (data["owner"] as? [String: Any])?["display_name"] as? String,
                           originalName: original.flatMap { $0.isEmpty || $0 == name ? nil : $0 },
                           // Drapeau actif dans ce jeu d'emotes (data.flags n'est
                           // qu'une recommandation).
                           zeroWidth: ((obj["flags"] as? Int) ?? 0) & 1 != 0,
                           largeURL: "https:\(host)/4x.webp")
    }
}

extension Notification.Name {
    /// Emotes BTTV, FFZ ou 7TV chargées : globales (sans `userInfo`) ou d'une
    /// chaîne (`userInfo["channelId"]`). Les chats y relisent les messages
    /// affichés avant leur arrivée.
    static let thirdPartyEmotesLoaded = Notification.Name("TUThirdPartyEmotesLoaded")
}
