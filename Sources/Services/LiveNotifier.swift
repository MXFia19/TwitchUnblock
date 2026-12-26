import Foundation
import BackgroundTasks
import UserNotifications

// MARK: – Notifications « chaîne suivie en live »
//
// iOS réveille l'app de temps en temps en arrière-plan (BGAppRefreshTask, au
// mieux toutes les 15 min, souvent moins : c'est iOS qui décide). À chaque
// réveil, on relit les chaînes suivies en live et on notifie celles qui ne
// l'étaient pas au réveil précédent. Rien ne passe par un serveur.
enum LiveNotifier {
    /// Identifiant de la tâche : celui que l'Info.plist de l'app installée
    /// autorise. Un outil d'installation (SideStore…) peut réécrire cette
    /// liste ; l'app demandait toujours l'identifiant d'origine, et iOS le
    /// refusait (« Unrecognized Identifier », carte de ocx3, 26/11).
    static let taskId: String = {
        let permitted = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        return permitted.first { $0.hasSuffix("liveRefresh") } ?? permitted.first
            ?? "com.mxfia19.TwitchUnblock.liveRefresh"
    }()
    /// Dernière demande refusée parce que la tâche n'est pas autorisée pour
    /// cette installation : un message clair dans les réglages, pas l'erreur brute.
    static let notPermittedKey = "notif_submit_not_permitted"
    private static let knownKey = "notif_known_live"
    static let enabledKey = "notif_live_enabled"
    /// Dernier réveil en arrière-plan (date, réussite) : affiché dans les
    /// réglages pour savoir si iOS réveille bien l'app.
    static let lastRunKey = "notif_last_bg_run"
    static let lastOkKey  = "notif_last_bg_ok"
    /// La dernière demande de réveil a été refusée par iOS (identifiant non
    /// autorisé, actualisation en arrière-plan coupée…).
    static let submitErrorKey = "notif_submit_error"

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// Catégorie des notifications de live et ses actions (AppDelegate).
    static let categoryId  = "LIVE_CHANNEL"
    static let watchAction = "LIVE_WATCH"
    static let muteAction  = "LIVE_MUTE"

    /// À appeler au lancement, avant la fin de didFinishLaunching.
    static func register() {
        let ok = BGTaskScheduler.shared.register(forTaskWithIdentifier: taskId, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            handle(task)
        }
        // Refusée dès le lancement : la liste de l'app installée ne l'autorise
        // pas (retirée par l'outil d'installation ?). Ce qu'elle contient,
        // et l'identifiant de l'app, pour le prochain signalement.
        if !ok {
            let permitted = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
            logger.warn("NOTIF", "Tâche de fond refusée au lancement",
                        "\(taskId) · autorisées : " + (permitted.isEmpty ? "aucune" : permitted.joined(separator: ", "))
                        + " · app : \(Bundle.main.bundleIdentifier ?? "?")")
        }
        registerCategory()
    }

    /// Actions « Regarder » et « Ne plus notifier cette chaîne », dans la
    /// langue de l'app : au lancement, puis avant chaque envoi (la langue a pu
    /// changer entre-temps).
    static func registerCategory(lang: Lang? = nil) {
        let lang = lang ?? Lang(rawValue: UserDefaults.standard.string(forKey: "lang") ?? "en") ?? .en
        let watch = UNNotificationAction(identifier: watchAction,
                                         title: translate("notif_action_watch", lang),
                                         options: [.foreground],
                                         icon: UNNotificationActionIcon(systemImageName: "play.fill"))
        let mute = UNNotificationAction(identifier: muteAction,
                                        title: translate("notif_action_mute", lang),
                                        options: [.destructive],
                                        icon: UNNotificationActionIcon(systemImageName: "bell.slash"))
        let category = UNNotificationCategory(identifier: categoryId, actions: [watch, mute],
                                              intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// « Ne plus notifier cette chaîne » (action d'une notification) : la
    /// chaîne passe dans les coupées de « Chaînes notifiées ». Attendu par
    /// AppDelegate : l'app, réveillée en arrière-plan pour l'action, peut être
    /// suspendue dès qu'elle rend la main. Fil principal : les cloches
    /// affichées suivent .notifChannelsChanged.
    @MainActor
    static func mute(_ login: String) async {
        let l = login.lowercased()
        guard !l.isEmpty else { return }
        NotifChannels.setNotify(l, false)
        logger.info("NOTIF", "Chaîne retirée des notifications", "@\(l)")
    }

    /// Programme le prochain réveil : pour les lives suivis (option), ou pour
    /// les réponses aux retours envoyés (FeedbackStore).
    static func schedule() {
        guard isEnabled || UserDefaults.standard.bool(forKey: FeedbackStore.hasReportsKey) else { return }
        let req = BGAppRefreshTaskRequest(identifier: taskId)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        do {
            try BGTaskScheduler.shared.submit(req)
            UserDefaults.standard.removeObject(forKey: submitErrorKey)
            UserDefaults.standard.removeObject(forKey: notPermittedKey)
        } catch {
            // Jusqu'ici avalé en silence : c'est ce qui cachait la panne.
            let notPermitted = (error as? BGTaskScheduler.Error)?.code == .notPermitted
            UserDefaults.standard.set(String(describing: error), forKey: submitErrorKey)
            UserDefaults.standard.set(notPermitted, forKey: notPermittedKey)
            logger.warn("NOTIF", "Réveil en arrière-plan refusé par iOS",
                        String(describing: error) + " · app : \(Bundle.main.bundleIdentifier ?? "?")")
        }
    }

    /// Notification immédiate, pour vérifier autorisations et affichage.
    static func sendTest(lang: Lang) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return false }
        let content = UNMutableNotificationContent()
        content.title = translate("notif_test_title", lang)
        content.body = translate("notif_test_body", lang)
        content.sound = .default
        // 3 s : le temps de quitter l'app pour la voir arriver comme une vraie.
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: "live-test", content: content, trigger: trigger))
            return true
        } catch { return false }
    }

    static var lastRun: Date? {
        let t = UserDefaults.standard.double(forKey: lastRunKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    /// Active l'option : demande l'autorisation, mémorise l'état actuel (pour
    /// ne pas notifier tout ce qui est déjà en live), programme le réveil.
    static func enable() async -> Bool {
        let granted = (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        UserDefaults.standard.set(granted, forKey: enabledKey)
        guard granted else { return false }
        _ = await check(notify: false)
        schedule()
        return true
    }

    static func disable() {
        UserDefaults.standard.set(false, forKey: enabledKey)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskId)
    }

    private static func handle(_ task: BGAppRefreshTask) {
        schedule()   // le suivant d'abord : un échec ne doit pas tout arrêter
        let work = Task {
            let ok = isEnabled ? await check(notify: true) : true
            // Réponses aux retours envoyés : notifiées par FeedbackStore.
            await FeedbackStore.shared.refresh(force: true)
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastRunKey)
            UserDefaults.standard.set(ok, forKey: lastOkKey)
            task.setTaskCompleted(success: ok)
        }
        task.expirationHandler = { work.cancel() }
    }

    /// Relit les lives suivis ; notifie les nouveaux si `notify`.
    @discardableResult
    static func check(notify: Bool) async -> Bool {
        guard isEnabled else { return false }
        let ud = UserDefaults.standard
        // Suivis du compte Twitch (si connecté) + suivis sur cet appareil.
        var streams: [TwitchStream] = []
        var reached = false
        // Liste partielle (une page suivante n'a pas répondu) : un live qui
        // n'y est pas n'est pas fini pour autant. Le retirer des connus le
        // faisait notifier de nouveau au contrôle suivant, en rafale.
        var partial = false
        if let token = Keychain.loadToken("twitch_token"),
           let userId = ud.string(forKey: "twitch_user_id"), !userId.isEmpty {
            if let followed = try? await getFollowedStreamsPaged(token: token, userId: userId) {
                streams = followed.streams
                partial = !followed.complete
                reached = true
            } else {
                // Jeton expiré, Helix en panne : les suivis de l'appareil sont
                // quand même relus (plus aucune notification sinon, tant que
                // l'app n'était pas rouverte) ; liste partielle, rien n'est
                // retiré des connus.
                partial = true
            }
        }
        let local = ud.stringArray(forKey: "local_follows") ?? []
        if !local.isEmpty {
            let known = Set(streams.map { $0.userLogin.lowercased() })
            if let live = await getLiveStreamsGQL(logins: local) {
                streams += live.filter { !known.contains($0.userLogin.lowercased()) }
                reached = true
            } else {
                // Pas de réponse : les lives du compte, déjà lus, sont
                // notifiés quand même ; liste partielle, rien n'est oublié.
                partial = true
            }
        }
        guard reached else { return false }
        let known = Set(ud.stringArray(forKey: knownKey) ?? [])
        let now = Set(streams.map { $0.userLogin.lowercased() })
        let firstPass = ud.object(forKey: knownKey) == nil
        if notify && !firstPass {
            let lang = Lang(rawValue: ud.string(forKey: "lang") ?? "en") ?? .en
            // Chaînes coupées dans « Chaînes notifiées » : connues quand même,
            // pour ne pas notifier un live en cours le jour où on les rallume.
            let muted = NotifChannels.muted
            let fresh = streams.filter { !known.contains($0.userLogin.lowercased())
                                         && !muted.contains($0.userLogin.lowercased()) }
            if !fresh.isEmpty {
                registerCategory(lang: lang)
                // En parallèle : la vignette lente d'une chaîne ne retarde pas
                // les autres notifications.
                await withTaskGroup(of: Void.self) { group in
                    for s in fresh {
                        group.addTask { await LiveNotifier.post(s, lang: lang) }
                    }
                }
            }
        }
        ud.set(Array(partial ? known.union(now) : now), forKey: knownKey)
        return true
    }

    /// Une notification de live : vignette jointe si elle arrive à temps, un
    /// fil par chaîne, actions « Regarder » et « Ne plus notifier ».
    private static func post(_ s: TwitchStream, lang: Lang) async {
        let login = s.userLogin.lowercased()
        let content = UNMutableNotificationContent()
        content.title = translate("notif_live_title", lang).replacingOccurrences(of: "{u}", with: s.userName)
        content.body = s.title.isEmpty ? s.gameName : "\(s.title)\(s.gameName.isEmpty ? "" : " · \(s.gameName)")"
        content.sound = .default
        content.userInfo = ["login": login]
        content.threadIdentifier = "live-\(login)"
        content.categoryIdentifier = categoryId
        let thumb = await thumbnail(of: s)
        if let thumb { content.attachments = [thumb] }
        let center = UNUserNotificationCenter.current()
        do {
            try await center.add(UNNotificationRequest(identifier: "live-\(login)", content: content, trigger: nil))
        } catch {
            // Refusée : iOS ne déplace la vignette qu'avec une notification
            // acceptée (le fichier temporaire restait), et une vignette qu'il
            // juge invalide empêchait toute la notification. Renvoyée sans.
            guard let thumb else { return }
            try? FileManager.default.removeItem(at: thumb.url)
            logger.debug("NOTIF", "Notification refusée avec sa vignette : renvoyée sans", error.localizedDescription)
            content.attachments = []
            try? await center.add(UNNotificationRequest(identifier: "live-\(login)", content: content, trigger: nil))
        }
    }

    /// Vignette du live, téléchargée dans un fichier temporaire (iOS le range
    /// avec la notification). 6 s au plus : sans elle, la notification part
    /// quand même.
    private static func thumbnail(of s: TwitchStream) async -> UNNotificationAttachment? {
        let login = s.userLogin.lowercased()
        let template = s.thumbnailURL.isEmpty
            ? "https://static-cdn.jtvnw.net/previews-ttv/live_user_\(login)-{width}x{height}.jpg"
            : s.thumbnailURL
        let address = template.replacingOccurrences(of: "{width}", with: "640")
                              .replacingOccurrences(of: "{height}", with: "360")
        guard let url = URL(string: address) else { return nil }
        let req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        guard let (data, resp) = try? await URLSession.shared.tracedData(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty,
              // Aperçu pas encore prêt (live tout juste lancé) : Twitch renvoie
              // vers son image « 404 », pas vers une vignette du live.
              resp.url?.absoluteString.contains("404_preview") != true else {
            logger.debug("NOTIF", "Vignette du live indisponible", "@\(login)")
            return nil
        }
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("live-\(login)-\(UUID().uuidString).jpg")
        do {
            try data.write(to: file)
            return try UNNotificationAttachment(identifier: "thumbnail", url: file, options: nil)
        } catch {
            try? FileManager.default.removeItem(at: file)
            logger.debug("NOTIF", "Vignette non jointe", error.localizedDescription)
            return nil
        }
    }
}

extension LiveNotifier {
    /// Direct demandé (notification touchée, lien) avant que l'écran principal
    /// soit là pour l'entendre : app fermée, l'avis partait avant son premier
    /// rendu et l'app s'ouvrait sur l'accueil. MainTabView le reprend à son
    /// apparition, puis le vide.
    static var pendingLiveLogin: String?

    /// Ouvre le direct de `login` : retenu, puis annoncé (openLiveChannel).
    static func requestLive(_ login: String) {
        pendingLiveLogin = login
        NotificationCenter.default.post(name: .openLiveChannel, object: nil, userInfo: ["login": login])
    }
}

extension Notification.Name {
    /// Ouvrir le direct d'une chaîne (touche d'une notification).
    static let openLiveChannel = Notification.Name("OpenLiveChannel")
    /// Ouvrir « Mes signalements » (notification d'une réponse).
    static let openMyFeedback = Notification.Name("OpenMyFeedback")
    /// Formulaire de signalement, sur le type en `object` (« bug », « idea ») :
    /// boutons d'une annonce (AnnouncementBanner).
    static let openFeedbackForm = Notification.Name("OpenFeedbackForm")
    /// Réglages ouverts sur une page, nommée en `object` (« recap ») : carte
    /// « Ta rétrospective Twitch est disponible » de l'accueil.
    static let openSettingsPage = Notification.Name("OpenSettingsPage")
}
