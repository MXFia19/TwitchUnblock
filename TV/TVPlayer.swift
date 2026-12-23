import SwiftUI
import AVKit
import AVFoundation
import Combine

// ═══════════════════════════════════════════════════════════════════════════
//  Lecteur de l'app Apple TV : le lecteur natif de tvOS (barre de lecture,
//  glissés de la télécommande, panneau d'infos), avec en plus dans sa barre
//  Qualité, Chat (le chat posé sur l'image, direct ou VOD, voir TVChat) et
//  pour un direct Source. Mêmes liens que l'iPhone :
//  sources sans pub pour les lives, passages coupés rétablis sur les VODs
//  récentes quand c'est possible, et le même bandeau pendant une pause pub
//  de la chaîne (compte à rebours).
// ═══════════════════════════════════════════════════════════════════════════

struct TVPlayerScreen: View {
    let item: TVPlayback
    /// Bouton « Chaîne » de la barre de lecture : la page de la chaîne (ses
    /// vidéos), que l'appelant ouvre une fois le lecteur fermé.
    var onChannel: ((String) -> Void)? = nil
    @EnvironmentObject private var session: TVSession
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = TVPlayerModel()
    /// Chat tenu sans être observé par l'écran : chaque message redessinait
    /// le lecteur entier et reconstruisait les menus de la barre. Le chat posé
    /// sur l'image (TVChatOverlay) l'observe lui-même.
    @StateObject private var chatHolder = TVChatHolder()
    private var chat: TVChatModel { chatHolder.model }
    /// Battement d'une seconde (chat des VODs), créé une fois et pas à chaque
    /// rendu de l'écran.
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player = model.player {
                TVPlayerController(player: player, model: model, session: session, chat: chat,
                                   channel: item.channel, onChannel: openChannel)
                    .ignoresSafeArea()
                    .overlay(alignment: .top) {
                        VStack(spacing: 24) {
                            // Avis passager (source qui ne répond pas) : la lecture continue.
                            if let notice = model.notice {
                                Text(notice)
                                    .font(.headline)
                                    .padding(.horizontal, 32).padding(.vertical, 16)
                                    .background(.ultraThinMaterial, in: Capsule())
                            }
                            // Pause pub de la chaîne (direct) : ce qu'est cet écran,
                            // et dans combien de temps le direct revient.
                            TVAdBreakBanner(watcher: model.adBreaks, session: session)
                        }
                        .padding(.top, 60)
                        .allowsHitTesting(false)
                    }
            } else if let error = model.error {
                VStack(spacing: 40) {
                    Text(error).font(.title3).multilineTextAlignment(.center)
                    Button(session.t("tv_back")) { dismiss() }
                }
                .padding(80)
            } else {
                ProgressView()
            }
        }
        .task {
            switch item {
            case .live(let login, _): chat.start(login)
            case .vod(let id, _, _):  chat.startVod(id)
            // Clip : le chat de sa VOD d'origine, connue une fois le clip chargé.
            case .clip:               break
            }
            await model.load(item, session: session)
            if case .clip = item, let vod = model.clipVodId { chat.startVod(vod) }
        }
        // VOD : le chat suit la lecture (commentaires rejoués à leur instant) ;
        // clip : celui de sa VOD, décalé de l'instant du clip (comme l'iPhone).
        .onReceive(tick) { _ in
            guard let time = model.player?.currentTime().seconds else { return }
            switch item {
            case .live: break
            case .vod:  chat.update(offset: time)
            case .clip: if model.clipVodId != nil { chat.update(offset: model.clipOffset + time) }
            }
        }
        // Réseau revenu après une coupure : une lecture restée en échec repart.
        .onReceive(NotificationCenter.default.publisher(for: .tuNetworkRestored)) { _ in model.networkRestored() }
        .onDisappear {
            model.stop()
            chat.stop()
        }
        .onExitCommand { dismiss() }
    }

    /// « Chaîne » dans la barre de lecture : seulement si on sait laquelle
    /// (une VOD ouverte sans sa chaîne n'en a pas).
    private var openChannel: (() -> Void)? {
        guard let onChannel, !item.channel.isEmpty else { return nil }
        let login = item.channel
        return { onChannel(login) }
    }
}

@MainActor
final class TVPlayerModel: ObservableObject {
    @Published private(set) var player: AVPlayer?
    @Published private(set) var error: String?
    @Published private(set) var links: QualityLinks = [:]
    @Published private(set) var quality = ""
    /// Hauteur et cadence de chaque qualité (qualité préférée, ordre du menu).
    private(set) var variants: [String: VariantInfo] = [:]
    private(set) var isLive = false
    /// Source qui sert le direct : getLive passe aux suivantes quand la
    /// préférée ne répond pas. C'est elle que le menu Source coche.
    private(set) var liveSource: String?

    private var current: TVPlayback?
    private var title = ""
    private var subtitle = ""
    private var vodId: String?
    /// Clip : sa VOD d'origine et l'instant du clip dans celle-ci, pour
    /// rejouer le chat de ce moment-là. nil : VOD supprimée, pas de chat.
    private(set) var clipVodId: String?
    private(set) var clipOffset: Double = 0
    /// Un chat à montrer : direct, VOD, ou clip dont la VOD existe encore.
    var hasChat: Bool { isLive || vodId != nil || clipVodId != nil }
    private var statusObs: NSKeyValueObservation?
    /// Élément arrêté en cours de lecture (segment refusé) : voir retryWithoutOriginals.
    private var failObs: NSObjectProtocol?
    private var timeObs: Any?
    /// Direct : relevé du délai mis par la chaîne (ChannelDelay), toutes les 5 s.
    private var delayObs: Any?
    /// Délai mis par la chaîne du direct (0 sans) : écrit sous les qualités.
    @Published private(set) var channelDelay = 0
    /// Chaînes dont le délai a déjà été dit (avis du haut) pendant ce lancement.
    private static var delayTold: Set<String> = []
    /// Textes de la session (avis du délai), pris au chargement.
    private var tr: @MainActor (String) -> String = { $0 }
    /// Siri, FaceTime… : la lecture mise en pause par tvOS repart à la fin
    /// (PlaybackInterruptions) — VOD à l'endroit, direct relu au bord.
    private var interruptions: PlaybackInterruptions?
    /// Session de la lecture : relance d'un élément en échec (liens redemandés).
    private weak var session: TVSession?
    /// Élément arrêté par une erreur du lecteur (direct, VOD) : relancé une
    /// fois tout seul, puis au retour du réseau (playbackFailed).
    private var itemFailed = false
    private var lastAutoRetry: Date?
    private var retryTask: Task<Void, Never>?

    /// Avis passager par-dessus la lecture (source qui ne répond pas…).
    @Published private(set) var notice: String?
    private var noticeTask: Task<Void, Never>?
    /// Pause pub cousue par Twitch dans le direct : bandeau avec compte à
    /// rebours, comme sur l'iPhone. Le son n'y est pas coupé : le lecteur de
    /// tvOS n'a pas de bouton pour le remettre.
    let adBreaks = AdBreakWatcher(managesAudio: false, onBreak: { TVUsage.countAdBreak(roll: $0) })

    /// Pendant une pause pub, le direct passe à un flux sans pub (autre
    /// source, ou 360p), puis revient à sa source, comme sur l'iPhone.
    private let adBackup = AdBackupController()
    private var adBreakSink: AnyCancellable?
    /// Qualité d'avant la pause, reprise au retour ; nil si une autre a été
    /// choisie entre-temps (la qualité préférée la donne alors).
    private var mainQuality: String?
    /// Bascule dite une fois par lancement (avis du haut).
    private static var adBackupTold = false

    init() {
        adBackup.candidates = { [weak self] main in
            guard let self, case .live(let login, _)? = self.current else { return [] }
            return adFreeCandidates(login: login, current: main.source, lowLatency: false, tightEdge: true)
        }
        adBackup.edge = { [weak self] stream in
            guard let self else { return nil }
            return await AdBreakMonitor.adWait(playing: stream.links[self.preferredQuality(stream)].flatMap { URL(string: $0) },
                                               window: 20)
        }
        adBackup.ready = { [weak self] in
            guard let self, self.isLive, let p = self.player, p.currentItem != nil else { return false }
            return p.timeControlStatus != .paused
        }
        adBackup.show = { [weak self] stream, back in self?.showAdStream(stream, back: back) }
        // Le guetteur publie depuis le fil principal (sa minuterie).
        adBreakSink = adBreaks.$remaining.sink { [weak self] left in
            MainActor.assumeIsolated { self?.adBackup.breakChanged(left) }
        }
    }

    private func preferredQuality(_ stream: AdStream) -> String {
        preferredQualityKey(Array(stream.links.keys), pref: session?.qualityPref ?? "source", variants: stream.variants)
    }

    /// Flux de secours d'une pause pub, ou retour à la source d'avant : liens,
    /// qualités et source des menus suivent.
    private func showAdStream(_ stream: AdStream, back: Bool) {
        let before = back ? mainQuality : nil
        if back {
            mainQuality = nil
        } else if links == adBackup.main?.links {
            mainQuality = quality
        }
        links = stream.links
        variants = stream.variants
        liveSource = stream.source ?? adBackup.main?.source
        TVUsage.adSource = liveSource
        quality = before.flatMap { stream.links[$0] == nil ? nil : $0 } ?? preferredQuality(stream)
        start(at: 0)
        guard !back, !Self.adBackupTold else { return }
        Self.adBackupTold = true
        let height = variants[quality]?.height ?? 0
        flash(tr("hq_ad_fallback").replacingOccurrences(of: "{q}", with: height > 0 ? "\(height)p" : quality), seconds: 6)
    }

    /// VOD sans son chez Twitch (VodSilence) : sondée 4 s après le départ.
    private var silenceTask: Task<Void, Never>?

    /// Délai mesuré : gardé pour le menu, et dit une fois par chaîne.
    private func noteChannelDelay(_ d: Int) {
        guard isLive, d != channelDelay else { return }
        channelDelay = d
        guard d > 0, !title.isEmpty, !Self.delayTold.contains(title) else { return }
        Self.delayTold.insert(title)
        logger.info("TV/LECTEUR", "Délai ajouté par la chaîne : \(d) s", "« \(title) »")
        flash(tr("channel_delay_body").replacingOccurrences(of: "{s}", with: "\(d)"), seconds: 10)
    }

    private func flash(_ text: String, seconds: UInt64 = 4) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    /// false si rien n'a pu être lu.
    @discardableResult
    func load(_ item: TVPlayback, session: TVSession) async -> Bool {
        current = item
        error = nil
        tr = { [weak session] key in session?.t(key) ?? key }
        self.session = session
        silenceTask?.cancel()
        silenceTask = nil
        clipVodId = nil
        clipOffset = 0
        switch item {
        case .live(let login, let name):
            isLive = true
            title = name
            vodId = nil
            let data = await getLive(channelName: login)
            guard let raw = data.links, !raw.isEmpty else {
                // Santé du direct (/stats) : hors ligne n'est pas un échec.
                if data.error != "offline" {
                    TVUsage.count("live_fail")
                    logger.error("TV/LECTEUR", "Direct impossible à lire : \(login)",
                                 "\(data.error ?? "?") · source \(session.liveSource)")
                }
                let message = session.t(data.error == "offline" ? "tv_offline" : "tv_error_live")
                // Changement de source pendant la lecture : elle continue sur
                // l'ancienne, l'avis passe par-dessus (rien ne s'affichait).
                if player != nil { flash(message) } else { error = message }
                return false
            }
            TVUsage.count("live_\(data.source ?? "unknown")")
            logger.info("TV/LECTEUR", "Direct : \(login)", "source \(data.source ?? "?")")
            subtitle = data.title
            liveSource = data.source
            TVUsage.adSource = data.source
            // Playlists réécrites avec la vraie durée des segments (2 s) : le
            // lecteur tient le bord du direct au lieu de rester ~20 s derrière.
            links = LivePlaylistLoader.wrap(raw)
            variants = data.variants
            mainQuality = nil
            adBackup.begin(AdStream(links: links, variants: variants, source: data.source))
        case .vod(let id, let videoTitle, _):
            isLive = false
            title = videoTitle
            subtitle = ""
            vodId = id
            async let markersTask = getVodMarkers(vodId: id)
            let data = await getM3U8(vodId: id)
            let markers = await markersTask
            guard !data.links.isEmpty else {
                TVUsage.count("vod_fail")
                logger.error("TV/LECTEUR", "VOD impossible à lire : \(id)", data.error ?? "?")
                // Code d'erreur (getM3U8) traduit : le texte venait en français.
                error = session.t(data.error.map(apiErrorKey) ?? "tv_error_vod")
                return false
            }
            TVUsage.count("vod")
            // VOD récente avec des passages coupés : le son d'origine est
            // peut-être encore sur le CDN (VodUnmuteLoader).
            // Pubs cousues dans la VOD : lue par le chargeur, qui les retire.
            if VodUnmuteLoader.worthTrying(markers) {
                links = VodUnmuteLoader.wrap(data.links)
            } else if await VodUnmuteLoader.hasAds(data.links) {
                links = VodUnmuteLoader.wrapMuted(data.links)
            } else {
                links = data.links
            }
            variants = data.variants
            // VOD dont la piste audio est vide chez Twitch : dit par l'avis du
            // haut (12 s : pas de croix à la télécommande), comme sur l'iPhone.
            let raw = data.links
            silenceTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled else { return }
                let verdict = await VodSilence.probe(links: raw)
                guard !Task.isCancelled, verdict == .silent, let self, self.vodId == id else { return }
                logger.info("TV/LECTEUR", "VOD sans son chez Twitch : piste audio vide (silence à 10, 50 et 90 %)")
                self.flash(session.t("vod_no_sound"), seconds: 12)
            }
        case .clip(let slug, let clipTitle, _):
            isLive = false
            title = clipTitle
            subtitle = ""
            // Pas de position gardée : un clip repart du début.
            vodId = nil
            guard let clip = await getClip(slug: slug) else {
                logger.error("TV/LECTEUR", "Clip impossible à lire : \(slug)")
                error = session.t("err_clip")
                return false
            }
            if !clip.title.isEmpty { title = clip.title }
            // MP4 signés, lus tels quels ; leur nom donne la hauteur (« 720p60 »).
            links = clip.links
            variants = [:]
            clipVodId = clip.vodId
            clipOffset = clip.vodOffset ?? 0
        }
        // Qualité préférée, sinon la plus proche en dessous (même règle que l'iPhone).
        quality = preferredQualityKey(Array(links.keys), pref: session.qualityPref, variants: variants)
        // Remesuré pour la nouvelle source, une fois celle-ci chargée : remis
        // à 0 au début, un changement de source raté l'effaçait alors que la
        // lecture continuait sur l'ancienne.
        channelDelay = 0
        start(at: isLive ? 0 : TVProgress.position(vodId))
        return true
    }

    /// (Re)lance la qualité choisie, à `seconds` pour une VOD. `play` : false
    /// pour rester en pause (qualité changée pendant une pause).
    private func start(at seconds: Double, play: Bool = true) {
        guard let link = links[quality], let url = URL(string: link) else { return }
        // Étapes notées (journal détaillé, et dernière étape d'un « Fil
        // principal bloqué »), comme sur l'iPhone.
        let began = Date()
        logger.step("TV/LECTEUR", "Chargement : début", "\(quality) · \(isLive ? "direct" : "VOD") · \(url.scheme ?? "?")://\(url.host ?? "?") · départ \(seconds.isFinite ? Int(seconds) : 0) s")
        let item = VodUnmuteLoader.playerItem(url: url)
        item.externalMetadata = metadata()
        // Chercher avant que la playlist soit chargée ne tient pas.
        statusObs = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            logger.trace("TV/LECTEUR", "État de l'élément", item.status == .readyToPlay ? "prêt" : item.status == .failed ? "en échec" : "inconnu")
            guard let model = self else { return }
            if item.status == .failed {
                let reason = item.error?.localizedDescription ?? "?"
                Task { @MainActor in model.playbackFailed(url, reason: reason) }
                return
            }
            guard item.status == .readyToPlay, seconds > 5 else { return }
            Task { @MainActor in
                model.player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                                   toleranceBefore: .zero, toleranceAfter: .zero)
                model.statusObs = nil
            }
        }
        // Arrêt en cours de lecture (segment refusé) : même relance.
        if let o = failObs { NotificationCenter.default.removeObserver(o) }
        failObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime,
                                                         object: item, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "?"
            Task { @MainActor in self?.playbackFailed(url, reason: reason) }
        }
        let p = player ?? AVPlayer()
        logger.step("TV/LECTEUR", "Chargement : remplacement de l'élément")
        p.replaceCurrentItem(with: item)
        if play {
            logger.step("TV/LECTEUR", "Chargement : play()")
            p.play()
        }
        logger.trace("TV/LECTEUR", "Chargement : fini", "\(Int(Date().timeIntervalSince(began) * 1000)) ms sur le fil principal")
        interruptions?.settle()
        if player == nil {
            player = p
            interruptions = PlaybackInterruptions(name: "Apple TV") { [weak self] _ in
                Task { @MainActor in self?.resumeAfterInterruption() }
                return "lecture relancée (VOD à l'endroit, direct au bord)"
            }
            interruptions?.watch(p)
            // Direct : pauses pub suivies d'après l'image affichée.
            if isLive { adBreaks.attach(p) }
            // Direct : délai mis par la chaîne (retard affiché moins distance au
            // bord), dit une fois par chaîne, puis écrit sous les qualités.
            if isLive {
                delayObs = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 5, preferredTimescale: 1),
                                                     queue: .main) { [weak self, weak p] _ in
                    guard let model = self, let item = p?.currentItem,
                          let edge = item.seekableTimeRanges.last?.timeRangeValue.end, edge.isNumeric else { return }
                    let total = item.currentDate().map { Date().timeIntervalSince($0) }
                    let d = ChannelDelay.seconds(total: total, behind: (edge - item.currentTime()).seconds)
                    Task { @MainActor in model.noteChannelDelay(d) }
                }
            }
            // Avancement d'une VOD gardé toutes les 10 s (reprise au même endroit).
            if let id = vodId {
                timeObs = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 10, preferredTimescale: 1),
                                                    queue: .main) { [weak p] time in
                    let duration = p?.currentItem?.duration.seconds ?? 0
                    TVProgress.save(id, at: time.seconds, duration: duration.isFinite ? duration : 0)
                }
            }
        }
    }

    /// Qualité choisie dans la barre : elle devient la qualité préférée.
    func setQuality(_ key: String, session: TVSession) {
        guard key != quality, links[key] != nil else { return }
        mainQuality = nil
        logger.step("TV/LECTEUR", "Qualité choisie", "\(quality) → \(key)")
        quality = key
        if let pref = qualityPreference(for: key, among: Array(links.keys), variants: variants) {
            session.qualityPref = pref
        }
        // En pause : elle le reste (la qualité changée relançait la lecture).
        start(at: isLive ? 0 : (player?.currentTime().seconds ?? 0), play: (player?.rate ?? 1) != 0)
    }

    /// Source du direct changée : liens redemandés à la nouvelle source.
    /// false si elle n'a rien donné (la lecture reste sur l'ancienne).
    func reload(session: TVSession) async -> Bool {
        guard let current else { return false }
        return await load(current, session: session)
    }

    /// Fin d'une interruption du son : VOD à l'endroit (rien en fin de VOD),
    /// direct relu au bord (même qualité).
    private func resumeAfterInterruption() {
        guard let p = player, let item = p.currentItem, item.status != .failed,
              p.timeControlStatus == .paused else { return }
        if isLive { start(at: 0); return }
        let length = item.duration.seconds
        if length.isFinite, length > 0, p.currentTime().seconds >= length - 1 { return }
        p.play()
    }

    func stop() {
        // Lecteur fermé : une fin d'interruption ne doit plus le relancer.
        interruptions = nil
        retryTask?.cancel()
        retryTask = nil
        itemFailed = false
        silenceTask?.cancel()
        silenceTask = nil
        adBackup.end()
        adBreaks.detach()
        if let p = player, let id = vodId {
            let duration = p.currentItem?.duration.seconds ?? 0
            TVProgress.save(id, at: p.currentTime().seconds, duration: duration.isFinite ? duration : 0)
        }
        if let o = timeObs { player?.removeTimeObserver(o) }
        timeObs = nil
        if let o = delayObs { player?.removeTimeObserver(o) }
        delayObs = nil
        channelDelay = 0
        statusObs = nil
        if let o = failObs { NotificationCenter.default.removeObserver(o) }
        failObs = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
    }

    /// VOD en `tuunmute://` (passages coupés rétablis) arrêtée : l'original
    /// d'un passage coupé, sondé « servi », est refusé (403) — effacé depuis,
    /// ou sondé sur un cache du CDN. Relancée une fois au même endroit, sans
    /// les originaux (`tumuted://`), comme sur l'iPhone ; ceux de cette VOD
    /// ne sont plus crus jusqu'au prochain lancement. Toute autre adresse, ou
    /// une seconde fois : la carte d'erreur du lecteur, comme avant.
    private func retryWithoutOriginals(_ url: URL, reason: String) {
        guard url.scheme == VodUnmuteLoader.scheme, links[quality] == url.absoluteString,
              let p = player else { return }
        let at = p.currentItem?.currentTime().seconds ?? 0
        VodUnmuteLoader.distrustOriginals(url)
        links = VodUnmuteLoader.wrapMuted(links)
        logger.warn("TV/LECTEUR", "VOD interrompue", "\(reason) · relance, passages coupés réécrits")
        start(at: at.isFinite ? at : 0)
    }

    /// Élément arrêté par une erreur du lecteur. VOD `tuunmute://` : relancée
    /// sans les originaux (retryWithoutOriginals). Direct, VOD ou clip
    /// normaux (relais coupé le temps d'une mise à jour, Wi-Fi perdu) :
    /// relancés une fois 2 s plus tard, liens redemandés, avec un avis ; un
    /// nouvel échec dans la minute affiche l'erreur. Avant : image figée,
    /// sans avis ni relance, il fallait fermer et rouvrir.
    private func playbackFailed(_ url: URL, reason: String) {
        guard links[quality] == url.absoluteString, player != nil else { return }
        // Flux de secours d'une pause pub : retour à la source d'avant.
        if adBackup.isActive {
            adBackup.failed()
            return
        }
        if url.scheme == VodUnmuteLoader.scheme {
            retryWithoutOriginals(url, reason: reason)
            return
        }
        itemFailed = true
        guard retryTask == nil else { return }
        if let last = lastAutoRetry, Date().timeIntervalSince(last) < 60 {
            logger.error("TV/LECTEUR", "Lecture arrêtée", "\(reason) · déjà relancée il y a moins d'une minute")
            flash(tr(isLive ? "tv_error_live" : "tv_error_vod"), seconds: 12)
            return
        }
        lastAutoRetry = Date()
        logger.warn("TV/LECTEUR", "Lecture arrêtée", "\(reason) · relance dans 2 s")
        flash(tr("tv_retrying"))
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.retryTask = nil
            await self.relaunch()
        }
    }

    /// Réseau revenu (NetworkStatus) : un élément resté en échec repart.
    func networkRestored() {
        guard itemFailed, retryTask == nil, player != nil else { return }
        logger.info("TV/LECTEUR", "Réseau revenu : relance de la lecture", nil)
        Task { await self.relaunch() }
    }

    /// Liens redemandés et lecture relancée (VOD : à la position du moment).
    private func relaunch() async {
        guard let current, let session, let p = player else { return }
        if let id = vodId {
            let at = p.currentTime().seconds
            let duration = p.currentItem?.duration.seconds ?? 0
            if at.isFinite, at > 0 { TVProgress.save(id, at: at, duration: duration.isFinite ? duration : 0) }
        }
        if await load(current, session: session) { itemFailed = false }
    }

    /// Titre et sous-titre du panneau d'infos de tvOS.
    private func metadata() -> [AVMetadataItem] {
        func entry(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let m = AVMutableMetadataItem()
            m.identifier = identifier
            m.value = value as NSString
            m.extendedLanguageTag = "und"
            return m
        }
        var out = [entry(.commonIdentifierTitle, title)]
        if !subtitle.isEmpty { out.append(entry(.iTunesMetadataTrackSubTitle, subtitle)) }
        return out
    }
}

@MainActor
struct TVPlayerController: UIViewControllerRepresentable {
    let player: AVPlayer
    @ObservedObject var model: TVPlayerModel
    @ObservedObject var session: TVSession
    let chat: TVChatModel
    /// Chaîne regardée : le chat y garde la place choisie dans le menu Chat.
    let channel: String
    /// Bouton « Chaîne » : sa page, pour voir ses vidéos sans passer par Recherche.
    let onChannel: (() -> Void)?

    final class Coordinator {
        var chatHost: UIHostingController<TVChatOverlay>?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        // Vitesse : le contrôle de tvOS sur une VOD, aucun sur un direct (il
        // n'y a rien à accélérer). L'écran est propre à un seul contenu.
        vc.speeds = model.isLive ? [] : AVPlaybackSpeed.systemDefaultSpeeds
        vc.transportBarCustomMenuItems = menus()
        // Chat dans le calque du lecteur : sur l'image, sous les commandes,
        // sans jamais prendre le focus.
        let host = UIHostingController(rootView: overlay())
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        if let overlay = vc.contentOverlayView {
            vc.addChild(host)
            host.view.frame = overlay.bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            overlay.addSubview(host.view)
            host.didMove(toParent: vc)
        }
        context.coordinator.chatHost = host
        showChat(context)
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {
        if vc.player !== player { vc.player = player }
        vc.transportBarCustomMenuItems = menus()
        showChat(context)
    }

    /// Chat posé sur l'image, à la place retenue pour cette chaîne.
    private func overlay() -> TVChatOverlay {
        TVChatOverlay(model: chat, waitingText: session.t(model.isLive ? "tv_chat_waiting" : "tv_chat_loading"),
                      layout: session.chatLayout(for: channel), quietText: session.t("tv_chat_quiet"))
    }

    private func showChat(_ context: Context) {
        guard let host = context.coordinator.chatHost else { return }
        // Clip dont la VOD n'existe plus : pas de chat (« Chargement » sans fin).
        host.view.isHidden = !model.hasChat || !session.chatShown(for: channel)
        host.rootView = overlay()
    }

    /// Menus de la barre de lecture : Qualité, et Source pour un direct.
    private func menus() -> [UIMenuElement] {
        let model = self.model
        let session = self.session
        var qualities: [UIMenuElement] = sortQualities(Array(model.links.keys), variants: model.variants).map { key in
            UIAction(title: label(key), state: key == model.quality ? .on : .off) { _ in
                Task { @MainActor in model.setQuality(key, session: session) }
            }
        }
        // Grisés sous les qualités d'un direct : le délai mis par la chaîne, la
        // qualité unique (chaîne sans transcodage), comme l'iPhone et le site.
        if model.isLive {
            var notes: [String] = []
            if model.channelDelay > 0 {
                notes.append(session.t("channel_delay_note").replacingOccurrences(of: "{s}", with: "\(model.channelDelay)"))
            }
            if isSourceOnly(Array(model.links.keys)) { notes.append(session.t("q_source_only_short")) }
            if !notes.isEmpty {
                qualities.append(UIMenu(title: "", options: .displayInline,
                                        children: notes.map { UIAction(title: $0, attributes: .disabled) { _ in } }))
            }
        }
        var items: [UIMenuElement] = [
            UIMenu(title: session.t("quality"), image: UIImage(systemName: "slider.horizontal.3"),
                   children: qualities)
        ]
        if model.isLive {
            // Cochée : la source qui sert le direct — la préférée a pu ne pas
            // répondre et une suivante la remplacer, la coche restait sur elle.
            // « Automatique » tant que c'est le choix ; le Worker, absent du
            // menu, laisse le choix coché.
            let served = model.liveSource.flatMap { kLiveSourceChoices.contains($0) ? $0 : nil }
            let checked = session.shownLiveSource == "auto" ? "auto" : (served ?? session.shownLiveSource)
            let sources: [UIMenuElement] = kLiveSourceChoices.map { id in
                UIAction(title: session.liveSourceName(id), state: id == checked ? .on : .off) { _ in
                    Task { @MainActor in
                        let before = session.liveSource
                        session.liveSource = id
                        // Rien sur cette source : l'ancienne reste cochée (et lue).
                        if !(await model.reload(session: session)) { session.liveSource = before }
                    }
                }
            }
            items.append(UIMenu(title: session.t("live_source"),
                                image: UIImage(systemName: "antenna.radiowaves.left.and.right"),
                                children: sources))
        }
        if model.hasChat { items.append(chatMenu()) }
        if let onChannel {
            items.append(UIAction(title: session.t("tv_open_channel"),
                                  image: UIImage(systemName: "person.crop.rectangle")) { _ in
                Task { @MainActor in onChannel() }
            })
        }
        return items
    }

    /// Menu Chat : affiché ou masqué, et sa place sur l'image — côté,
    /// hauteur —, retenus pour cette chaîne.
    private func chatMenu() -> UIMenu {
        let session = self.session
        let channel = self.channel
        let layout = session.chatLayout(for: channel)
        let shown = session.chatShown(for: channel)
        /// Place changée : chat affiché s'il était masqué, pour la voir.
        func place(_ change: @escaping (inout TVChatLayout) -> Void) {
            Task { @MainActor in
                var next = session.chatLayout(for: channel)
                change(&next)
                session.setChatLayout(next, for: channel)
                if !session.chatShown(for: channel) { session.setChatShown(true, for: channel) }
            }
        }
        let sides: [UIMenuElement] = TVChatLayout.Side.allCases.map { side in
            UIAction(title: session.t("tv_chat_\(side.rawValue)"), state: layout.side == side ? .on : .off) { _ in
                place { $0.side = side }
            }
        }
        let heights: [UIMenuElement] = TVChatLayout.Height.allCases.map { height in
            UIAction(title: session.t("tv_chat_\(height.rawValue)"), state: layout.height == height ? .on : .off) { _ in
                place { $0.height = height }
            }
        }
        var children: [UIMenuElement] = [
            // Pour cette chaîne seulement (son streamer incruste peut-être déjà le sien).
            UIAction(title: session.t("tv_chat_show"), state: shown ? .on : .off) { _ in
                Task { @MainActor in session.setChatShown(!shown, for: channel) }
            },
            UIMenu(title: session.t("tv_chat_side"), options: .displayInline, children: sides),
            UIMenu(title: session.t("tv_chat_height"), options: .displayInline, children: heights),
        ]
        // Réglages propres à cette chaîne : les garder partout, ou revenir au défaut.
        if session.hasOwnChatSettings(channel) {
            children.append(UIMenu(title: "", options: .displayInline, children: [
                UIAction(title: session.t("tv_chat_all")) { _ in
                    Task { @MainActor in session.makeDefaultChatLayout(from: channel) }
                },
                UIAction(title: session.t("tv_chat_reset")) { _ in
                    Task { @MainActor in session.resetChatSettings(for: channel) }
                },
            ]))
        }
        return UIMenu(title: session.t("tv_chat"),
                      image: UIImage(systemName: shown ? "bubble.left.and.bubble.right.fill"
                                                       : "bubble.left.and.bubble.right"),
                      children: children)
    }

    /// Libellé commun avec l'iPhone (« 1440p (Source) » quand la hauteur de
    /// Source est connue) ; l'audio seul garde le texte de la TV.
    private func label(_ key: String) -> String {
        isAudioQuality(key) ? session.t("tv_audio") : qualityText(key, session.lang, variants: model.variants)
    }
}

// MARK: – Pause pub de la chaîne
/// Bandeau d'une pause pub cousue par Twitch (AdBreakWatcher), comme celui
/// du lecteur de l'iPhone (AdBreakBanner) : ce qu'est l'écran violet, et
/// dans combien de temps le direct revient. Rien hors pause ; jamais le
/// focus.
struct TVAdBreakBanner: View {
    @ObservedObject var watcher: AdBreakWatcher
    @ObservedObject var session: TVSession

    var body: some View {
        if let left = watcher.remaining {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Image(systemName: "megaphone.fill")
                    Text(session.t("ad_break_title"))
                }
                .font(.headline)
                Text(session.t("ad_break_sub").replacingOccurrences(of: "{n}", with: "\(left)"))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 32).padding(.vertical, 20)
            .frame(maxWidth: 760, alignment: .leading)
            .background(Color.black.opacity(0.7))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.tPurple.opacity(0.6), lineWidth: 2))
            .allowsHitTesting(false)
            .transition(.opacity)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Porte le modèle du chat sans que l'écran du lecteur l'observe : rien de
/// publié ici, donc pas de nouveau rendu de l'écran à chaque message.
@MainActor
final class TVChatHolder: ObservableObject {
    let model = TVChatModel()
}
