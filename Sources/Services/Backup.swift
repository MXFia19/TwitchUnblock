import SwiftUI
import UniformTypeIdentifiers

// ═══════════════════════════════════════════════════════════════════════════
//  Sauvegarde : export / import des chaînes, des réglages et de « Continuer à
//  regarder » dans un fichier.
//
//  Sert à passer de l'app à « TU Test » (une autre app, autre identifiant,
//  autres données) et inversement, à une réinstallation, ou au site. Même
//  format que le site : les chaînes et catégories suivies passent d'un
//  appareil à l'autre. Les réglages communs aux deux (langue, filtres du
//  chat, thème, épinglées…) portent le nom du site ; ceux propres à l'app
//  sont préfixés « ios_ » et ignorés par le site. La synchro des réglages
//  entre appareils (SettingsSync.swift) en reprend une partie, sous les mêmes
//  noms.
//
//  JAMAIS dans le fichier : jetons et sessions Twitch, jeton d'intégrité,
//  identifiant d'installation, Worker personnel (un fichier
//  piégé ferait passer le jeton chez un tiers). Seules les clés listées
//  ci-dessous partent, et seules elles sont relues.
//
//  Version 1 (jusqu'à la 1.6.0) : chaînes suivies et masquées, catégories,
//  une partie des réglages. Version 2 : en plus les chaînes épinglées,
//  l'apparence, les notifications, les drops, l'ordre des sources et
//  « Continuer à regarder ». Un fichier plus ancien, ou du site, s'importe
//  toujours : ce qui y manque ne change rien.
// ═══════════════════════════════════════════════════════════════════════════

/// Fichier JSON pour `fileExporter`.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Choix du fichier à importer, en mode copie : iOS copie le fichier dans le
/// dossier temporaire de l'app avant de le donner. `.fileImporter` (SwiftUI)
/// l'ouvre sur place, et dans LiveContainer « Ouvrir » ne répondait pas
/// (retour du 20/10/2026, réglé jusque-là par l'option « Fix File Picker »
/// de LiveContainer, que le tweak FilePickerFix reprend en forçant la copie).
final class BackupFilePicker: UIDocumentPickerViewController, UIDocumentPickerDelegate {
    private var onPick: ((Data?) -> Void)?

    static func present(onPick: @escaping (Data?) -> Void) {
        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        let picker = BackupFilePicker(forOpeningContentTypes: [.json], asCopy: true)
        picker.onPick = onPick
        picker.delegate = picker
        top.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let data = try? Data(contentsOf: url)
        // La copie ne sert plus une fois lue.
        try? FileManager.default.removeItem(at: url)
        onPick?(data)
    }
}

enum Backup {
    static let format = "twitchunblock-backup"
    /// Version écrite par cette app (voir l'en-tête).
    static let version = 2

    enum ImportError: Error { case invalid }

    /// Ce que reprend un import : tout, ou les chaînes seulement (suivies,
    /// épinglées, masquées, et les catégories suivies).
    enum Scope { case all, channelsOnly }

    /// Sauvegarde lue et reconnue, en attente du choix « Tout » ou
    /// « Chaînes seulement ».
    struct File {
        fileprivate let root: [String: Any]
        /// 1 pour les anciennes sauvegardes de l'app et celles du site.
        let version: Int
        /// App qui l'a écrite (« TwitchUnblock », « TU Test »), si elle le dit.
        var app: String? {
            (root["app"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(40)) }
        }
    }

    /// Ce qu'un import a repris, pour son résumé.
    struct Summary {
        var follows = 0
        /// Laissées de côté : 300 chaînes suivies au plus sur l'appareil.
        var followsSkipped = 0
        var categories = 0
        var pinned = 0
        /// Chaînes et catégories masquées ajoutées.
        var hidden = 0
        var settings = 0
        /// Réglages inconnus de cette version (ou propres au site) ou
        /// invalides : ignorés.
        var settingsIgnored = 0
        var continueWatching = 0
        /// Notifications de live de la sauvegarde (nil : pas dites, ou
        /// chaînes seulement) : leur activation demande l'autorisation
        /// d'iOS, faite par l'écran des réglages.
        var liveNotifications: Bool? = nil
    }

    /// « twitchunblock-ios-1.7.130-2026-12-22.json » : la plateforme (« mac »
    /// pour la version Mac, comme le compteur d'usage ; « ios » sur iPhone et
    /// iPad), la version telle que l'app l'affiche, puis la date. L'import,
    /// lui, accepte n'importe quel nom (tout fichier JSON).
    /// L'extension est écrite : avec les points de la version, le système
    /// pourrait prendre « .130-2026-12-22 » pour elle et ne plus ajouter .json.
    static func fileName() -> String {
        // Date grégorienne quel que soit le calendrier de l'appareil : sinon
        // « twitchunblock-2569-10-13 » sur un iPhone en calendrier bouddhiste.
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let platform = ProcessInfo.processInfo.isMacCatalystApp ? "mac" : "ios"
        // Chiffres et points seulement : un nom de fichier sûr partout.
        let raw = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let version = String(raw.filter { $0.isASCII && ($0.isNumber || $0 == ".") })
        let parts = ["twitchunblock", platform] + (version.isEmpty ? [] : [version]) + [df.string(from: Date())]
        return parts.joined(separator: "-") + ".json"
    }

    /// Langue du top écrite comme le site (« zh_hk » là où l'app dit « zh-hk »).
    private static func siteTopLang(_ code: String) -> String {
        code.replacingOccurrences(of: "-", with: "_")
    }

    /// Langue venue d'une sauvegarde (« zh_hk » du site ramené à « zh-hk »),
    /// seulement si l'app la connaît.
    private static func appTopLang(_ raw: String) -> String? {
        let code = raw.lowercased().replacingOccurrences(of: "_", with: "-")
        return TopLanguage.codes.contains(code) ? code : nil
    }

    /// Textes d'une liste JSON (les autres éléments sont écartés).
    private static func strings(_ value: Any?) -> [String] {
        (value as? [Any] ?? []).compactMap { $0 as? String }
    }

    /// Réglages de la sauvegarde (`settings`) : ceux communs avec le site
    /// sous le nom du site, ceux propres à l'app préfixés « ios_ ». La synchro
    /// des réglages (SettingsSync) en tire ses sections : ses listes de clés
    /// décident de ce qui en part, pas ce dictionnaire.
    static func settingsJSON(_ store: AppStore) -> [String: Any] {
        // Réglages → Personnaliser : l'objet tel quel, relu par UICustomization.
        let customization: Any = (try? JSONEncoder().encode(store.customization))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? NSNull()
        // Deux dictionnaires plutôt qu'un seul très long, plus lent à
        // vérifier pour le compilateur.
        let common: [String: Any] = [
            // Communs avec le site (mêmes noms)
            "lang": store.lang.rawValue,
            "topLang": store.topLang.map { siteTopLang($0) as Any } ?? NSNull(),
            "catLang": store.categoryLang.map { siteTopLang($0) as Any } ?? NSNull(),
            "homeList": store.homeListLayout,
            "showRecent": store.showRecentChannels,
            // Recommandations de Twitch (pour toi, regardent aussi).
            "showRecommendations": store.showRecommendations,
            "discoverRecommended": store.discoverRecommended,
            "pinned": store.pinnedStreamers,
            "pinnedByViewers": store.customization.pinnedByViewers,
            "followSort": store.customization.followedSort.rawValue,
            "themeAccent": store.accent.rawValue,
            "themeBg": store.background.rawValue,
            "ios_showDiscoverTab": store.showDiscoverTab,
            "ios_customization": customization,
            "timestamps": store.chatTimestamps,
            "chatAltBg": store.chatAltBg.map { $0 as Any } ?? NSNull(),
            "timeFormat": store.timeFormat,
            "keepDeleted": store.chatShowDeleted,
            "loadHistory": store.chatLoadRecent,
            "hideBots": store.chatHideBots,
            "hideGiftSubs": store.chatHideGiftSubs,
            "hideWatchStreaks": store.chatHideWatchStreaks,
            "plainHighlights": store.chatPlainHighlights,
            "hideCommands": store.chatHideCommands,
            "mutedWords": store.chatMutedWords,
            "blockedUsers": store.chatBlockedUsers,
            "highlightWords": store.chatHighlightWords,
            "hiddenEmotes": store.hiddenEmotes,
            "favoriteEmotes": store.favoriteEmotes,
            "hiddenTags": store.hiddenTags,
            "shareUsage": store.shareUsage,
            "vodSpeed": store.vodSpeed,
            "qualityPref": store.preferredQuality,
            "liveSourceOrder": store.savedLiveSourceOrder,
            // Même nom que dans la sauvegarde du site.
            "customSource": store.customSource.isEmpty ? (NSNull() as Any) : (store.customSource as Any),
            // Mon proxy (propre aux apps, nommé comme Ma source) : jamais le
            // mot de passe, qui reste dans le trousseau.
            "customProxy": store.liveProxy.isEmpty ? (NSNull() as Any) : (store.liveProxy as Any),
            "customProxyUser": store.liveProxyUser,
            // Ma source 2 à 5 et Mon proxy 2 à 5 (carte du 30/11), null si non
            // réglés ; même nom que sur le site pour les sources.
            "customSources": store.customSources.dropFirst().map { $0.isEmpty ? (NSNull() as Any) : ($0 as Any) },
            "customProxies": LiveProxy.slots.dropFirst().map { slot -> Any in
                let address = store.liveProxies[slot - 1]
                return address.isEmpty ? NSNull() : ["address": address, "user": store.liveProxyUsers[slot - 1]]
            },
            "multiChat": store.multiLiveChat,
            "multiSplitChat": store.multiLiveSplitChat,
            // Même nom que dans la sauvegarde du site.
            "audioCompressor": store.audioCompressor,
        ]
        let app: [String: Any] = [
            // Propres à l'app
            "ios_autoClaimChest": store.autoClaimChest,
            "ios_showPinned": store.showPinnedMessages,
            "ios_showDropsNotice": store.showDropsNotice,
            "ios_showSpecialEvents": store.showSpecialEvents,
            "ios_showFollowButton": store.showFollowButton,
            "ios_showChatBell": store.showChatBell,
            "ios_showChatModes": store.showChatModes,
            "ios_showChatPoints": store.showChatPoints,
            "ios_showWatchStreak": store.showWatchStreak,
            "ios_showLiveEvents": store.showLiveEvents,
            "ios_showPolls": store.showPolls,
            "ios_showPredictions": store.showPredictions,
            "ios_showHypeTrain": store.showHypeTrain,
            "ios_enableRaids": store.enableRaids,
            "ios_landNoticesHidden": store.landscapeNoticesHidden,
            "ios_autoPurgeCache": store.autoPurgeImageCache,
            "ios_lowLatency": store.lowLatency,
            "ios_subAdFree": store.subAdFree,
            "ios_adBackup": store.adBackup,
            "ios_immersivePlayer": store.immersivePlayer,
            "ios_liveActivity": store.liveActivity,
            "ios_cellularQuality": store.cellularQuality,
            "ios_higherQualities": store.higherQualities,
            "ios_fillScreen": store.fillScreen,
            "ios_blurBars": store.blurBars,
            "ios_pipOnLeave": store.pipOnLeave,
            "ios_backgroundPlayback": store.backgroundPlayback,
            "ios_landscapeChat": store.landscapeChat.rawValue,
            "ios_chatOverlayLayout": store.chatOverlayLayout.raw,
            "ios_edgeSwipeClose": store.edgeSwipeClose,
            "ios_liveDoubleTapSeek": store.liveDoubleTapSeek,
            "ios_playerSwipes": store.playerSwipes,
            "ios_showLiveMiniPlayer": store.showLiveMiniPlayer,
            "ios_discoverAutoplay": store.discoverAutoplay,
            "ios_channelLivePreview": store.channelLivePreview,
            "ios_spatialAudio": store.spatialAudio,
            "ios_restoreMuted": store.restoreMutedAudio,
            "ios_chatFontSize": store.chatFontSize,
            "ios_chatSpacing": store.chatSpacing,
            "ios_chatBadgeScale": store.chatBadgeScale,
            "ios_chatEmoteScale": store.chatEmoteScale,
            "ios_chatWidthRatio": store.chatWidthRatio,
            "ios_chatAutocomplete": store.chatAutocomplete,
            "ios_chatKeyboardSuggestions": store.chatKeyboardSuggestions,
            "ios_chatReturnSends": store.chatReturnSends,
            "ios_chatShowInput": store.chatShowInput,
            "ios_chatSync": store.chatSync,
            "ios_chatSyncNudge": store.chatSyncNudge,
            "ios_showLatency": store.showLatency,
            "ios_liquidGlass": store.liquidGlass,
            "ios_textSize": UserDefaults.standard.string(forKey: TextSize.key) ?? "",
            "ios_dropsProgress": store.dropsProgress,
            "ios_autoClaimDrops": store.autoClaimDrops,
            "ios_dropsNotify": store.dropsNotify,
            // Notifications de live : l'état et les chaînes coupées.
            "ios_liveNotif": LiveNotifier.isEnabled,
            "ios_notifMuted": NotifChannels.muted.sorted(),
            "ios_downloadWifiOnly": store.downloadWifiOnly,
            "ios_syncSettings": store.syncSettings,
            // Pour les versions d'avant « qualityPref » (audio seul retenu).
            "ios_preferAudioOnly": store.preferAudioOnly,
        ]
        return common.merging(app) { first, _ in first }
    }

    /// « Continuer à regarder » : les VODs de l'historique entamées (plus de
    /// 30 s), avec leur position. L'accueil n'en montre que celles qui ne sont
    /// pas finies, une fois leur durée connue.
    static func continueJSON(_ store: AppStore) -> [[String: Any]] {
        store.history
            .filter { $0.type == .vod && store.getVodProgress($0.term) > 30 }
            .prefix(50)
            .map { item -> [String: Any] in
                var o: [String: Any] = ["id": item.term, "title": item.display,
                                        "position": store.getVodProgress(item.term).rounded(),
                                        "addedAt": item.addedAt]
                if let t = item.thumb, !t.isEmpty { o["thumb"] = t }
                if let s = item.streamer, !s.isEmpty { o["streamer"] = s }
                return o
            }
    }

    /// `compact` : sans mise en page (envoi à l'autre app, BackupTransfer).
    static func export(store: AppStore, compact: Bool = false) -> Data {
        let info = Bundle.main.infoDictionary ?? [:]
        let root: [String: Any] = [
            "format": format,
            "version": version,
            "platform": "ios",
            // D'où vient le fichier (l'app ou « TU Test »), pour qui le lit.
            "app": info["CFBundleDisplayName"] as? String ?? "TwitchUnblock",
            "appVersion": info["CFBundleShortVersionString"] as? String ?? "",
            "appBuild": info["CFBundleVersion"] as? String ?? "",
            "exportedAt": ISO8601DateFormatter().string(from: Date()),
            "follows": store.localFollows,
            "accountFollows": store.accountFollowLogins,
            "followedCategories": store.followedCategories.map { ["id": $0.id, "name": $0.name, "box": $0.boxArtURL] },
            // Chaînes et catégories masquées, même format que le site (`at`
            // en millisecondes). Clé ignorée par les versions d'avant.
            "hidden": store.hidden.backupJSON(),
            "settings": settingsJSON(store),
            "continueWatching": continueJSON(store),
        ]
        let options: JSONSerialization.WritingOptions = compact ? [.sortedKeys] : [.prettyPrinted, .sortedKeys]
        return (try? JSONSerialization.data(withJSONObject: root, options: options)) ?? Data()
    }

    /// Lit un fichier sans rien appliquer ; refusé s'il n'est pas une
    /// sauvegarde TwitchUnblock (app ou site, toute version).
    static func read(_ data: Data) throws -> File {
        guard data.count < 2_000_000,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["format"] as? String == format else { throw ImportError.invalid }
        return File(root: root, version: max(1, root["version"] as? Int ?? 1))
    }

    /// Applique une sauvegarde lue : chaînes suivies, épinglées et masquées,
    /// et catégories suivies, ajoutées aux nôtres (rien n'est retiré) ; pour
    /// « Tout », en plus les réglages connus et valides (les autres sont
    /// ignorés et comptés) et « Continuer à regarder ».
    @discardableResult
    static func apply(_ file: File, scope: Scope, store: AppStore) -> Summary {
        let root = file.root
        let settings = root["settings"] as? [String: Any]
        var summary = Summary()

        // Suivis. Comptés après la limite : avant, « 400 chaînes ajoutées »
        // quand 100 tombaient en silence. Les suivis déjà là restent tous.
        let incoming = (strings(root["follows"]) + strings(root["accountFollows"]))
            .map { $0.lowercased() }.filter(HiddenContent.validLogin)
        var follows = store.localFollows
        var fresh = 0
        for l in incoming where !follows.contains(l) { follows.append(l); fresh += 1 }
        let before = store.localFollows.count
        let kept = Array(follows.prefix(max(300, before)))
        summary.follows = kept.count - before
        summary.followsSkipped = fresh - summary.follows
        if kept != store.localFollows { store.localFollows = kept }

        // Catégories suivies : identifiant numérique, jaquette en https.
        var cats = store.followedCategories
        for c in root["followedCategories"] as? [[String: Any]] ?? [] {
            guard let id = c["id"] as? String, HiddenContent.validCategoryId(id),
                  let name = c["name"] as? String,
                  !cats.contains(where: { $0.id == id }) else { continue }
            let box = c["box"] as? String ?? ""
            cats.append(TwitchCategory(id: id, name: String(name.prefix(100)),
                                       boxArtURL: box.hasPrefix("https://") && box.count <= 500 ? box : ""))
        }
        cats = Array(cats.prefix(200))
        summary.categories = max(0, cats.count - store.followedCategories.count)
        if summary.categories > 0 { store.followedCategories = cats }

        // Épinglées : dans les réglages, sous le nom du site (« pinned »),
        // ajoutées après les nôtres.
        var pins = store.pinnedStreamers
        for l in strings(settings?["pinned"]).map({ $0.lowercased() })
            where HiddenContent.validLogin(l) && !pins.contains(l) { pins.append(l) }
        pins = Array(pins.prefix(300))
        summary.pinned = max(0, pins.count - store.pinnedStreamers.count)
        if summary.pinned > 0 { store.pinnedStreamers = pins }

        // Masquées : ajoutées aux nôtres, validées (pseudo, identifiant).
        let hiddenChannels = Set(store.hidden.channels.map(\.login))
        let hiddenCategories = Set(store.hidden.categories.map(\.id))
        var hidden = store.hidden
        hidden.merge(backup: root["hidden"])
        summary.hidden = hidden.channels.filter { !hiddenChannels.contains($0.login) }.count
            + hidden.categories.filter { !hiddenCategories.contains($0.id) }.count
        if hidden != store.hidden { store.hidden = hidden }

        guard scope == .all else { return summary }

        if let settings {
            let result = applySettings(settings, to: store)
            summary.settings = result.applied
            summary.settingsIgnored = result.ignored
            // Chaînes dont les notifications de live sont coupées.
            if settings["ios_notifMuted"] != nil {
                NotifChannels.setMuted(Set(strings(settings["ios_notifMuted"])
                    .map { $0.lowercased() }.filter(HiddenContent.validLogin).prefix(500)))
                summary.settings += 1
            }
            if let on = settings["ios_liveNotif"] as? Bool {
                summary.liveNotifications = on
                summary.settings += 1
            }
        }
        summary.continueWatching = importContinue(root["continueWatching"], store: store)
        return summary
    }

    /// Résumé d'un import, une ligne par sorte de chose reprise (dans la
    /// langue de l'app, peut-être changée par l'import) : Réglages →
    /// Importer, et réglages reçus de l'autre app (BackupTransfer).
    static func summaryText(_ s: Summary, scope: Scope, store: AppStore) -> String {
        func line(_ key: String, _ n: Int) -> String {
            store.t(key).replacingOccurrences(of: "{n}", with: "\(n)")
        }
        var follows = line("import_sum_follows", s.follows)
        // Au-delà de 300 suivis sur l'appareil, le reste n'est pas pris :
        // dit, plutôt que compté comme ajouté.
        if s.followsSkipped > 0 { follows += " " + String(format: store.t("import_capped"), s.followsSkipped) }
        var lines = [follows,
                     line("import_sum_categories", s.categories),
                     line("import_sum_pinned", s.pinned),
                     line("import_sum_hidden", s.hidden)]
        if scope == .all {
            lines.append(line("import_sum_settings", s.settings))
            if s.settingsIgnored > 0 { lines.append(line("import_sum_ignored", s.settingsIgnored)) }
            lines.append(line("import_sum_continue", s.continueWatching))
        } else {
            lines.append(store.t("import_sum_channels_only"))
        }
        return lines.joined(separator: "\n")
    }

    /// VODs entamées d'une sauvegarde : identifiant numérique, position de
    /// plus de 30 s ; titre, image et chaîne bornés. Rend le nombre de VODs
    /// ajoutées à l'historique ou avancées.
    private static func importContinue(_ raw: Any?, store: AppStore) -> Int {
        var items: [HistoryItem] = []
        var progress: [String: Double] = [:]
        for o in (raw as? [[String: Any]] ?? []).prefix(50) {
            guard let id = o["id"] as? String, !id.isEmpty, id.count <= 20,
                  id.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let position = o["position"] as? Double, position.isFinite,
                  position > 30, position < 7 * 24 * 3600,
                  progress[id] == nil else { continue }
            let title = String((o["title"] as? String ?? "").prefix(300))
            let thumb = (o["thumb"] as? String).flatMap { $0.hasPrefix("https://") && $0.count <= 500 ? $0 : nil }
            let streamer = (o["streamer"] as? String).map { String($0.prefix(60)) }.flatMap { $0.isEmpty ? nil : $0 }
            let added = (o["addedAt"] as? Double).flatMap { $0.isFinite && $0 > 0 && $0 < 1e14 ? $0 : nil } ?? 0
            items.append(HistoryItem(term: id, type: .vod, display: title.isEmpty ? "VOD \(id)" : title,
                                     thumb: thumb, streamer: streamer, addedAt: added))
            progress[id] = position
        }
        return store.importContinueWatching(items, progress: progress)
    }

    /// Réglages d'une sauvegarde — ou d'une section reçue par la synchro des
    /// réglages — repris : chaque valeur validée ; une clé absente, inconnue
    /// ou invalide ne change rien. Rend le nombre de réglages repris, et
    /// celui des clés ignorées (inconnues, propres au site, invalides).
    @discardableResult
    static func applySettings(_ s: [String: Any], to store: AppStore) -> (applied: Int, ignored: Int) {
        var applied = Set<String>()
        func ok(_ k: String) { applied.insert(k) }
        func bool(_ k: String, _ apply: (Bool) -> Void) {
            if let v = s[k] as? Bool { apply(v); ok(k) }
        }
        func num(_ k: String, _ range: ClosedRange<Double>, _ apply: (Double) -> Void) {
            if let v = s[k] as? Double, range.contains(v) { apply(v); ok(k) }
        }
        // Tailles du chat : ramenées dans les bornes des curseurs des Réglages.
        func size(_ k: String, _ range: ClosedRange<Double>, _ apply: (Double) -> Void) {
            if let v = s[k] as? Double, v.isFinite { apply(AppStore.clamped(v, to: range)); ok(k) }
        }
        func words(_ k: String, _ max: Int, _ apply: ([String]) -> Void) {
            // Rognés, sans les vides : un mot vide (ou fait d'espaces) masquait
            // tous les messages des autres.
            if let v = s[k] as? [String] {
                let clean = v.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }
                apply(Array(clean.prefix(max))); ok(k)
            }
        }

        if let l = s["lang"] as? String, let lang = Lang(rawValue: l) { store.lang = lang; ok("lang") }
        // Langue du top : « zh_hk » du site ramené à « zh-hk », et seulement
        // une langue que l'app connaît (sinon aucune case n'était cochée).
        if s["topLang"] is NSNull { store.topLang = nil; ok("topLang") }
        else if let t = s["topLang"] as? String, let code = appTopLang(t) { store.topLang = code; ok("topLang") }
        // Langue des lives dans les catégories ; null = toutes.
        if s["catLang"] is NSNull { store.categoryLang = nil; ok("catLang") }
        else if let t = s["catLang"] as? String, let code = appTopLang(t) { store.categoryLang = code; ok("catLang") }
        bool("homeList") { store.homeListLayout = $0 }
        bool("showRecent") { store.showRecentChannels = $0 }
        bool("showRecommendations") { store.showRecommendations = $0 }
        bool("discoverRecommended") { store.discoverRecommended = $0 }
        bool("ios_showDiscoverTab") { store.showDiscoverTab = $0 }
        // Après l'ancien réglage de Découvrir, qu'elle contient aussi.
        if let o = s["ios_customization"] as? [String: Any],
           let data = try? JSONSerialization.data(withJSONObject: o),
           let c = try? JSONDecoder().decode(UICustomization.self, from: data) {
            store.customization = c
            ok("ios_customization")
        } else {
            // Sauvegarde du site : seuls ces choix de la personnalisation y sont.
            bool("pinnedByViewers") { store.customization.pinnedByViewers = $0 }
            if let v = s["followSort"] as? String, let sort = FollowedChannelSort(rawValue: v) {
                store.customization.followedSort = sort
                ok("followSort")
            }
        }
        // Apparence (noms du site) : un fond que l'app n'a pas (« auto »,
        // « light » du site) est ignoré.
        if let v = s["themeAccent"] as? String, let a = AccentTheme(rawValue: v) { store.accent = a; ok("themeAccent") }
        if let v = s["themeBg"] as? String, let b = BackgroundTheme(rawValue: v) { store.background = b; ok("themeBg") }
        bool("ios_liquidGlass") { store.liquidGlass = $0 }
        // Taille du texte : "" (celle d'iOS) ou un cran connu.
        if let v = s["ios_textSize"] as? String, v.isEmpty || TextSize.size(v) != nil {
            UserDefaults.standard.set(v, forKey: TextSize.key)
            ok("ios_textSize")
        }
        bool("timestamps") { store.chatTimestamps = $0 }
        // Fond alterné (nom du site) : null ou "" = coupé, sinon une couleur connue.
        if s["chatAltBg"] is NSNull || s["chatAltBg"] as? String == "" { store.chatAltBg = nil; ok("chatAltBg") }
        else if let v = s["chatAltBg"] as? String, ChatStyle.altKeys.contains(v) { store.chatAltBg = v; ok("chatAltBg") }
        if let v = s["timeFormat"] as? String, ["auto", "12", "24"].contains(v) { store.timeFormat = v; ok("timeFormat") }
        bool("keepDeleted") { store.chatShowDeleted = $0 }
        bool("loadHistory") { store.chatLoadRecent = $0 }
        bool("hideBots") { store.chatHideBots = $0 }
        bool("hideGiftSubs") { store.chatHideGiftSubs = $0 }
        bool("hideWatchStreaks") { store.chatHideWatchStreaks = $0 }
        bool("plainHighlights") { store.chatPlainHighlights = $0 }
        bool("hideCommands") { store.chatHideCommands = $0 }
        words("mutedWords", 50) { store.chatMutedWords = $0 }
        words("blockedUsers", 500) { store.chatBlockedUsers = $0 }
        words("highlightWords", 30) { store.chatHighlightWords = $0 }
        // Emotes masquées (nom du site) : codes exacts, la casse compte —
        // pas de mise en minuscules comme les mots.
        if let v = s["hiddenEmotes"] as? [String] {
            store.hiddenEmotes = AppStore.emoteCodes(v)
            ok("hiddenEmotes")
        }
        // Emotes favorites (nom du site) : codes exacts aussi.
        if let v = s["favoriteEmotes"] as? [String] {
            store.favoriteEmotes = Array(AppStore.emoteCodes(v).suffix(AppStore.maxFavoriteEmotes))
            ok("favoriteEmotes")
        }
        // Tags masqués (nom du site) : nettoyés comme ici (minuscules, sans « # »).
        if let v = s["hiddenTags"] as? [String] {
            store.hiddenTags = HiddenContent.cleanTags(v)
            ok("hiddenTags")
        }
        bool("shareUsage") { store.shareUsage = $0 }
        num("vodSpeed", 0.25...2) { store.vodSpeed = VodSpeed.nearest($0) }
        // Ordre des sources du direct (nom du site) : sources connues, sans
        // doublon, celles qui manquent juste après celle qu'elles secourent.
        // Ma source avant l'ordre : celui-ci ne garde « custom » que si elle
        // est réglée.
        if s["customSource"] is NSNull {
            store.setCustomSource("")
            ok("customSource")
        } else if let v = s["customSource"] as? String, store.setCustomSource(v) {
            ok("customSource")
        }
        // Mon proxy (hôte:port, identifiant) avant l'ordre aussi, qui ne garde
        // « proxy » que s'il est réglé. Le mot de passe n'est jamais dans la
        // sauvegarde : celui du trousseau reste.
        if s["customProxy"] is NSNull {
            store.setLiveProxy("", user: "", password: nil)
            ok("customProxy"); ok("customProxyUser")
        } else if let v = s["customProxy"] as? String,
                  store.setLiveProxy(v, user: s["customProxyUser"] as? String ?? "", password: nil) {
            ok("customProxy"); ok("customProxyUser")
        }
        // Ma source 2 à 5, Mon proxy 2 à 5 : null efface, une adresse refusée
        // laisse celle de l'appareil.
        if let list = s["customSources"] as? [Any] {
            for (i, v) in list.prefix(kCustomSourceSlots.count - 1).enumerated() {
                if v is NSNull { store.setCustomSource("", slot: i + 2) }
                else if let address = v as? String { store.setCustomSource(address, slot: i + 2) }
            }
            ok("customSources")
        }
        if let list = s["customProxies"] as? [Any] {
            for (i, v) in list.prefix(LiveProxy.slots.count - 1).enumerated() {
                if v is NSNull {
                    store.setLiveProxy("", user: "", password: nil, slot: i + 2)
                } else if let p = v as? [String: Any], let address = p["address"] as? String {
                    store.setLiveProxy(address, user: p["user"] as? String ?? "", password: nil, slot: i + 2)
                }
            }
            ok("customProxies")
        }
        if let v = s["liveSourceOrder"] as? [String], v.contains(where: { kLiveSources.contains($0) }) {
            store.setSavedLiveSourceOrder(v)
            ok("liveSourceOrder")
        }
        bool("multiChat") { store.multiLiveChat = $0 }
        bool("multiSplitChat") { store.multiLiveSplitChat = $0 }
        // Réglage caché avant iOS 27 : jamais allumé là où il ne fait rien.
        bool("audioCompressor") { store.audioCompressor = $0 && AudioCompressor.isSupported }

        bool("ios_autoClaimChest") { store.autoClaimChest = $0 }
        bool("ios_showPinned") { store.showPinnedMessages = $0 }
        bool("ios_showDropsNotice") { store.showDropsNotice = $0 }
        bool("ios_showSpecialEvents") { store.showSpecialEvents = $0 }
        bool("ios_showFollowButton") { store.showFollowButton = $0 }
        bool("ios_showChatBell") { store.showChatBell = $0 }
        bool("ios_showChatModes") { store.showChatModes = $0 }
        bool("ios_showChatPoints") { store.showChatPoints = $0 }
        bool("ios_showWatchStreak") { store.showWatchStreak = $0 }
        bool("ios_showLiveEvents") { store.showLiveEvents = $0 }
        bool("ios_showPolls") { store.showPolls = $0 }
        bool("ios_showPredictions") { store.showPredictions = $0 }
        bool("ios_showHypeTrain") { store.showHypeTrain = $0 }
        bool("ios_enableRaids") { store.enableRaids = $0 }
        bool("ios_landNoticesHidden") { store.landscapeNoticesHidden = $0 }
        bool("ios_autoPurgeCache") { store.autoPurgeImageCache = $0 }
        bool("ios_lowLatency") { store.lowLatency = $0 }
        bool("ios_subAdFree") { store.subAdFree = $0 }
        bool("ios_adBackup") { store.adBackup = $0 }
        bool("ios_immersivePlayer") { store.immersivePlayer = $0 }
        bool("ios_liveActivity") { store.liveActivity = $0 }
        if let q = s["ios_cellularQuality"] as? String, kCellularQualityPrefs.contains(q) {
            store.cellularQuality = q
            ok("ios_cellularQuality")
        }
        bool("ios_higherQualities") { store.higherQualities = $0 }
        bool("ios_fillScreen") { store.fillScreen = $0 }
        bool("ios_blurBars") { store.blurBars = $0 }
        bool("ios_pipOnLeave") { store.pipOnLeave = $0 }
        // Lecture en arrière-plan : seules les trois valeurs du réglage.
        if let v = s["ios_backgroundPlayback"] as? String, ["continue", "audio", "pause"].contains(v) {
            store.backgroundPlayback = v
            ok("ios_backgroundPlayback")
        }
        if let v = s["ios_landscapeChat"] as? String, let lc = LandscapeChat(rawValue: v) {
            store.landscapeChat = lc
            ok("ios_landscapeChat")
        }
        if let v = s["ios_chatOverlayLayout"] as? String, let layout = ChatOverlayLayout(raw: v) {
            store.chatOverlayLayout = layout
            ok("ios_chatOverlayLayout")
        }
        bool("ios_edgeSwipeClose") { store.edgeSwipeClose = $0 }
        bool("ios_liveDoubleTapSeek") { store.liveDoubleTapSeek = $0 }
        bool("ios_playerSwipes") { store.playerSwipes = $0 }
        bool("ios_showLiveMiniPlayer") { store.showLiveMiniPlayer = $0 }
        bool("ios_discoverAutoplay") { store.discoverAutoplay = $0 }
        bool("ios_channelLivePreview") { store.channelLivePreview = $0 }
        if let v = s["ios_spatialAudio"] as? String, ["auto", "off"].contains(v) {
            store.spatialAudio = v
            ok("ios_spatialAudio")
        }
        bool("ios_restoreMuted") { store.restoreMutedAudio = $0 }
        size("ios_chatFontSize", AppStore.chatFontRange) { store.chatFontSize = $0 }
        size("ios_chatSpacing", AppStore.chatSpacingRange) { store.chatSpacing = $0 }
        size("ios_chatBadgeScale", AppStore.chatScaleRange) { store.chatBadgeScale = $0 }
        size("ios_chatEmoteScale", AppStore.chatScaleRange) { store.chatEmoteScale = $0 }
        size("ios_chatWidthRatio", AppStore.chatWidthRange) { store.chatWidthRatio = $0 }
        bool("ios_chatAutocomplete") { store.chatAutocomplete = $0 }
        bool("ios_chatKeyboardSuggestions") { store.chatKeyboardSuggestions = $0 }
        bool("ios_chatReturnSends") { store.chatReturnSends = $0 }
        bool("ios_chatShowInput") { store.chatShowInput = $0 }
        bool("ios_chatSync") { store.chatSync = $0 }
        // Bornes du réglage fin de la synchro du chat (ChatSync).
        num("ios_chatSyncNudge", -20...20) { store.chatSyncNudge = $0 }
        bool("ios_showLatency") { store.showLatency = $0 }
        bool("ios_dropsProgress") { store.dropsProgress = $0 }
        bool("ios_autoClaimDrops") { store.autoClaimDrops = $0 }
        bool("ios_dropsNotify") { store.dropsNotify = $0 }
        bool("ios_downloadWifiOnly") { store.downloadWifiOnly = $0 }
        bool("ios_syncSettings") { store.syncSettings = $0 }
        // Qualité préférée (nom du site). « auto » du site devient « source »
        // tant que l'app n'a pas d'Auto ; une hauteur hors paliers retenue
        // par le lecteur du site (« 1440 », « 936 ») prend le palier le plus
        // proche, « source » au-dessus de 1080 ; sans elle (sauvegarde d'une
        // version d'avant), seul l'audio seul était retenu.
        if let q = s["qualityPref"] as? String {
            if kQualityPrefs.contains(q) { store.preferredQuality = q; ok("qualityPref") }
            else if q == "auto" { store.preferredQuality = "source"; ok("qualityPref") }
            else if let h = Int(q), h > 0 {
                store.preferredQuality = h > 1080 ? "source"
                    : String([1080, 720, 480, 360, 160].min { abs($0 - h) < abs($1 - h) } ?? 1080)
                ok("qualityPref")
            }
        } else if let audio = s["ios_preferAudioOnly"] as? Bool {
            if audio { store.preferredQuality = "audio" }
            else if store.preferAudioOnly { store.preferredQuality = "source" }
            ok("ios_preferAudioOnly")
        }

        // Ni reprises ni ignorées : lues ailleurs (chaînes épinglées,
        // notifications : `apply`), ou doublons d'un réglage déjà repris
        // (audio seul et Découvrir, déjà dans la qualité et la
        // personnalisation ; ordre d'épinglage et des suivies, dans la
        // personnalisation).
        let elsewhere: Set<String> = ["pinned", "pinnedByViewers", "followSort", "ios_liveNotif", "ios_notifMuted",
                                      "ios_preferAudioOnly", "ios_showDiscoverTab"]
        let ignored = s.keys.filter { !applied.contains($0) && !elsewhere.contains($0) }.count
        return (applied.count, ignored)
    }
}
