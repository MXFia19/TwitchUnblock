import SwiftUI
import AVKit
import AVFoundation
import MediaPlayer

// ═══════════════════════════════════════════════════════════════════════════
//  Lecteur immersif : les informations et les commandes se superposent à
//  l'image, et s'effacent au bout de quelques secondes.
//
//  AVPlayerViewController pose ses propres contrôles exactement au même
//  endroit : impossible d'y superposer les nôtres proprement. On repasse donc
//  sur un AVPlayerLayer nu, et on refait play/pause, la barre de progression
//  et le PiP à la main.
//
//  Reprend le modèle du lecteur maison écrit puis annulé en juin (6acb66b),
//  corrigé : rattrapage du direct, latence remontée, fin de vie propre.
// ═══════════════════════════════════════════════════════════════════════════

// MARK: – Informations affichées en surimpression
struct PlayerOverlayInfo {
    var channel: String  = ""
    var avatar: String?  = nil
    var title: String    = ""
    var game: String     = ""
    var viewers: Int     = 0
    var uptime: String   = ""
    var latency: Double? = nil
    /// Hors direct : date de diffusion de la VOD, pour sa fiche.
    var date: String     = ""
}

// MARK: – Écran verrouillé
/// Ce que l'écran verrouillé et le centre de contrôle affichent pendant la
/// lecture : quoi, de qui, et une image.
struct NowPlayingMeta: Equatable {
    var title: String       = ""
    var artist: String      = ""
    var artworkURL: String? = nil
    // En plus, pour la Live Activity (PlayerActivity) : un direct y montre sa
    // catégorie, ses spectateurs et sa durée.
    var game: String        = ""
    var viewers: Int        = 0
    var startedAt: Date?    = nil
    /// « EN DIRECT », dans la langue choisie dans l'app.
    var liveLabel: String   = "LIVE"
}

// MARK: – Surface vidéo (AVPlayerLayer)
final class PlayerLayerUIView: UIView {
    let playerLayer = AVPlayerLayer()
    private lazy var geometry = PlayerLayerGeometry(layer: playerLayer)
    private var fill = false
    /// Fond flou (réglage « Fond flou au lieu des bandes noires ») : une copie
    /// de l'image, agrandie pour remplir la boîte et floutée, sous la vraie.
    private let backdrop = VideoBlurBackdrop()
    private var blur = false
    private weak var player: AVPlayer?
    private var observers: [NSObjectProtocol] = []
    /// App en arrière-plan : pas de 2e couche sur le lecteur pendant que le
    /// PiP automatique démarre de la vraie, ni de flux à rendre pour rien.
    private var inBackground = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Le fond d'abord : la couche de l'image, ajoutée après, passe devant.
        addSubview(backdrop)
        layer.addSublayer(playerLayer)
        clipsToBounds = true
        geometry.onBandsChange = { [weak self] _ in self?.updateBackdrop() }
        let center = NotificationCenter.default
        observers = [
            // Mode économie d'énergie : le flou s'arrête aussitôt, et revient après.
            center.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
                self?.updateBackdrop()
            },
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.inBackground = true
                self?.updateBackdrop()
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.inBackground = false
                self?.updateBackdrop()
            },
        ]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    func configure(player: AVPlayer, fill: Bool, blur: Bool = false) {
        self.fill = fill
        self.player = player
        self.blur = blur
        geometry.setPlayer(player)
        geometry.layout(in: bounds, fill: fill)
        updateBackdrop()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backdrop.frame = bounds
        geometry.layout(in: bounds, fill: fill)
    }

    func stopObserving() {
        geometry.stopObserving()
        backdrop.show(nil)
    }

    /// Fond flou seulement s'il est demandé, que l'image laisse des bandes
    /// (pas recadrée, autre format que la boîte), au premier plan, et hors du
    /// mode économie d'énergie.
    private func updateBackdrop() {
        let on = blur && geometry.hasBands && !inBackground
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
        backdrop.show(on ? player : nil)
    }
}

/// Fond flou du lecteur, à la place des bandes noires : la même vidéo (une
/// 2e AVPlayerLayer sur le même AVPlayer, rien de plus à décoder), agrandie
/// pour remplir la boîte, floutée (UIVisualEffectView, API publique) et un
/// peu assombrie pour garder les commandes lisibles. Détachée du lecteur
/// quand elle est masquée : elle ne coûte alors rien.
final class VideoBlurBackdrop: UIView {
    private let videoLayer = AVPlayerLayer()
    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let dimView = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isHidden = true
        isUserInteractionEnabled = false
        videoLayer.videoGravity = .resizeAspectFill
        layer.addSublayer(videoLayer)
        addSubview(blurView)
        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.2)
        addSubview(dimView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Un peu plus grande que la boîte : le flou assombrit sinon ses bords.
        videoLayer.frame = bounds.insetBy(dx: -24, dy: -24)
        CATransaction.commit()
        blurView.frame = bounds
        dimView.frame = bounds
    }

    /// Lecteur à montrer flouté, ou nil pour masquer le fond.
    func show(_ player: AVPlayer?) {
        if videoLayer.player !== player { videoLayer.player = player }
        isHidden = player == nil
    }
}

/// Adresse interne d'un @pseudo de titre (voir titleWithMentions).
fileprivate let titleMentionScheme = "tumention"

/// Titre avec ses @pseudo en liens internes (`tumention://c/<pseudo>`), que
/// la fiche du titre ouvre comme une chaîne. Pas d'adresse e-mail : il faut un
/// blanc ou une ponctuation avant le @ ; un pseudo Twitch fait 3 à 25 signes.
fileprivate func titleWithMentions(_ text: String) -> AttributedString {
    guard let regex = try? NSRegularExpression(pattern: #"(?<![\w@])@([A-Za-z0-9_]{3,25})\b"#) else {
        return AttributedString(text)
    }
    var out = AttributedString()
    var last = text.startIndex
    for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        guard let whole = Range(m.range, in: text), let name = Range(m.range(at: 1), in: text) else { continue }
        out += AttributedString(String(text[last..<whole.lowerBound]))
        var link = AttributedString(String(text[whole]))
        link.link = URL(string: "\(titleMentionScheme)://c/\(text[name].lowercased())")
        link.foregroundColor = .tPrimary
        out += link
        last = whole.upperBound
    }
    out += AttributedString(String(text[last...]))
    return out
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    /// `resizeAspectFill` recadre pour occuper toute la surface : plus de bandes
    /// noires, au prix du haut et du bas de l'image. Du 16:9 dans un écran de
    /// téléphone en paysage (≈2.16) ne peut pas faire les deux.
    var fill: Bool = false
    /// Fond flou à la place des bandes noires (lecteur immersif, réglage).
    var blur: Bool = false
    var onLayer: ((AVPlayerLayer) -> Void)? = nil

    func makeUIView(context: Context) -> PlayerLayerUIView {
        let v = PlayerLayerUIView()
        v.configure(player: player, fill: fill, blur: blur)
        v.backgroundColor = .black
        // Surface d'affichage seulement : les gestes du lecteur sont ceux de
        // SwiftUI, autour d'elle. Sous iOS 16, une fois le lecteur réduit
        // (effacé, allowsHitTesting faux), elle prenait encore les touchers
        // de tout l'écran (fb_mwens1m9).
        v.isUserInteractionEnabled = false
        onLayer?(v.playerLayer)
        return v
    }

    func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {
        uiView.configure(player: player, fill: fill, blur: blur)
    }

    static func dismantleUIView(_ uiView: PlayerLayerUIView, coordinator: ()) {
        uiView.stopObserving()
    }
}

/// Surface vidéo du lecteur immersif : agrandie et déplacée par le zoom à deux
/// doigts, rognée à sa boîte, avec derrière elle le repère du pincement
/// (PinchFocusAnchor : la boîte elle-même, jamais agrandie). Une vue à part :
/// le corps du lecteur est déjà très imbriqué (iOS 18 plante sur les types
/// trop profonds, voir SettingsView.sectionPage).
private struct ZoomedVideoSurface: View {
    let player: AVPlayer
    let fill: Bool
    /// Fond flou à la place des bandes noires (voir PlayerLayerUIView).
    let blur: Bool
    let zoom: CGFloat
    let pan: CGSize
    let pinch: PinchFocus
    let onLayer: (AVPlayerLayer) -> Void
    /// Taille de la boîte, à l'apparition et à chaque changement.
    let onSize: (CGSize) -> Void
    /// Glissé à deux doigts sur un trackpad (voir PinchFocusView).
    let onScroll: (CGSize, Bool) -> Void

    var body: some View {
        GeometryReader { geo in
            PlayerLayerView(player: player, fill: fill, blur: blur, onLayer: onLayer)
                .scaleEffect(zoom)
                .offset(pan)
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .background(PinchFocusAnchor(focus: pinch, zoomed: zoom > 1, onScroll: onScroll))
                .onAppear { onSize(geo.size) }
                .onChange(of: geo.size) { onSize($0) }
        }
    }
}

// MARK: – Modèle (lecture, fenêtre seekable, PiP)
final class ImmersivePlayerModel: NSObject, ObservableObject {
    let player = AVPlayer()

    @Published var isPlaying = true
    @Published var position:  Double = 0   // temps courant (s)
    @Published var startTime: Double = 0   // début de la fenêtre rembobinable
    @Published var endTime:   Double = 0   // bord du direct, ou fin de la VOD
    /// Heure réelle de l'image affichée (EXT-X-PROGRAM-DATE-TIME). C'est le
    /// seul repère commun entre le direct et son enregistrement : la base de
    /// temps HLS d'un live ne commence pas au début de la diffusion.
    @Published var currentDate: Date? = nil
    @Published var pipActive  = false
    @Published var pipPossible = false
    /// Son coupé (bouton du lecteur, ou pause pub) : suit `player.isMuted`.
    @Published private(set) var muted = false
    private var mutedObs: NSKeyValueObservation?

    /// Bouton haut-parleur : coupe ou remet le son.
    func toggleMute() { player.isMuted.toggle() }
    /// Élément en échec (réseau perdu longtemps, playlist ou segment refusés) :
    /// l'image restait figée et ▶ ne faisait rien. La vue le dit, avec
    /// « Réessayer ».
    @Published private(set) var failed = false
    /// Dernier échec d'une VOD refusé par le serveur (HTTP 403/404 : qualité
    /// absente du CDN), pas une coupure du réseau : le parent essaie une
    /// autre qualité (MainTabView.vodQualityFailed). Posé avant `failed`.
    private(set) var failureRefused = false
    /// Pause pub cousue par Twitch dans le direct : bandeau, son coupé.
    let adBreaks = AdBreakWatcher(onBreak: UsageService.adBreakSeen)

    /// Pas une constante : une bascule douce direct → enregistrement remplace
    /// la source sans reconstruire le modèle. Figée, elle laissait le lecteur
    /// se croire en direct sur une VOD (rattrapage, latence, bord du direct).
    private(set) var isLive: Bool
    /// Rattrape le bord du direct quand la lecture a dérivé (mode faible latence).
    var lowLatency = false

    /// Vitesse de lecture (cran de VodSpeed). Un direct joue à 1× : en direct,
    /// elle ne sert qu'à rattraper le bord après un retour en arrière
    /// (liveCatchUp), et elle est retenue pour la bascule sur l'enregistrement.
    @Published private(set) var speed: Double = 1
    /// Appui long sur l'image en cours (2×, voir beginBoost) : la vitesse
    /// d'avant, rendue au relâchement ; nil sans appui.
    @Published private(set) var boostFrom: Double? = nil
    /// Vitesse imposée par le lecteur (refus, AirPlay, bord du DVR rattrapé) :
    /// la vue la retient pour la lecture en cours (pas dans la préférence) et
    /// annonce `notice`.
    struct SpeedChange: Equatable {
        let value: Double
        let notice: String
        let id: Int
    }
    @Published private(set) var forcedSpeed: SpeedChange?
    private var rateObs: NSObjectProtocol?
    /// Réglage « Lecture en arrière-plan » (AppStore.backgroundPlayback) :
    /// qualité audio du contenu en cours, donnée par la vue (nil s'il n'y en a
    /// pas, ou si c'est déjà elle) ; pendant le son seul, l'adresse lue avant
    /// (rendue au retour) et celle de l'audio — un autre chargement entre-temps
    /// annule le retour.
    var backgroundAudioURL: URL?
    /// « Aller à une heure » (.tuSeekTo).
    private var seekObs: NSObjectProtocol?
    private var urlBeforeBackground: URL?
    private var audioInUse: URL?
    /// Adresse du dernier élément chargé (load).
    private var currentURL: URL?
    private var backgroundObs: [NSObjectProtocol] = []
    /// Vitesse d'avant le retour à 1× au bord d'un enregistrement en cours
    /// (fait ici, ou par AVPlayer). Un retour en arrière la laissait à 1× pour
    /// toute la lecture, et la choisir de nouveau près du bord la faisait
    /// retomber aussitôt : elle est rendue dès que la lecture s'éloigne du bord.
    private var edgeHeldSpeed: Double?
    /// Vitesse d'avant le bord, à rendre : la vue la passe au parent, qui la
    /// reprend si celle de la lecture est encore imposée (un choix fait
    /// entre-temps l'emporte).
    @Published private(set) var edgeRelease: SpeedChange?
    /// Direct reculé exprès lu en accéléré (liveCatchUp). La vue annonce le
    /// début (`liveCatchUpStarted`) et le bord rattrapé (`liveCaughtUp`).
    /// Refusé par le lecteur : plus d'essai avant le prochain retour en
    /// arrière, le prochain choix de vitesse ou le prochain élément.
    private var liveCatchUpActive = false
    private var liveCatchUpRefused = false
    @Published private(set) var liveCatchUpStarted = 0
    @Published private(set) var liveCaughtUp = 0
    /// Vitesse réellement tenue (voir checkEffectiveRate) : fenêtres manquées
    /// de suite, et vitesse déjà réappliquée une fois.
    private var rateProbe = EffectiveRateProbe()
    private var rateMisses = 0
    private var rateReapplied = false
    /// Saut de position (barre, PiP, reprise) : la mesure de la vitesse repart.
    private var jumpObs: NSObjectProtocol?

    private let onProgress: (Double) -> Void
    private let onLatency:  (Double?) -> Void
    /// Distance au bord du direct (s), base de la synchro du chat.
    private let onBehind:   (Double?) -> Void
    private var timeObs: Any?
    private var statusObs: NSKeyValueObservation?
    /// Position demandée avant que l'élément ne soit prêt. Chercher tout de
    /// suite après `replaceCurrentItem` ne tient pas : la playlist HLS n'est
    /// pas encore chargée, la recherche part à la poubelle et la lecture
    /// démarre au début.
    private var pendingSeek: Double?
    /// Élément créé par `load` : celui auquel s'applique la position en attente.
    private weak var loadedItem: AVPlayerItem?
    /// La position en attente vient de la progression enregistrée (ouverture,
    /// autre source) et pas d'un changement de qualité : une VOD finie repart
    /// alors du début.
    private var pendingIsResume = false
    /// Direct passé à une autre qualité alors qu'on l'avait reculé exprès :
    /// retard sur le bord à retrouver, une fois le nouvel élément prêt.
    private var pendingBehind: Double?
    /// Échecs : lecture interrompue en route, élément déjà traité (le statut
    /// et la notification arrivent tous deux), relances d'un direct.
    private var failObs: NSObjectProtocol?
    /// Calages de l'élément en cours (minute écoulée) : répétés, la qualité
    /// est trop haute pour le débit (.tuPlaybackStalling).
    private var stallObs: NSObjectProtocol?
    private var stallTimes: [Date] = []
    private var lastStallSignal = Date.distantPast
    private weak var failedItem: AVPlayerItem?
    private var autoReloads = 0
    private var lastAutoReload = Date.distantPast
    /// Pause voulue (bouton, écran verrouillé, PiP) : un direct en échec
    /// n'est alors pas relancé seul, il serait reparti avec le son (jamais
    /// après une pause voulue, comme PlaybackAudio) ; la carte propose
    /// « Réessayer ». Lue aussi par la vue (onFailed).
    private(set) var pausedByUser = false
    /// Démonté (vue fermée) : plus rien ne relance ce lecteur ni ne publie
    /// pour lui.
    private var tornDown = false
    private var pip: AVPictureInPictureController?
    /// PiP en cours : il tient la session audio tant qu'il dure. Fermer le
    /// lecteur la relâcherait sous lui, et iOS couperait son son. Rendue à la
    /// fin du PiP, au démontage, ou avec le modèle (le délégué ne reçoit pas
    /// toujours la fin, B9.1).
    private let pipOwner = "pip " + UUID().uuidString
    private var pipHoldsSession = false
    /// PiP démarré : le parent réduit le lecteur ; bouton « agrandir » de la
    /// fenêtre : il le rend en grand (MainTabView, voir PlayerPiP).
    private let onPiPStart: () -> Void
    /// PiP sur le point de démarrer : le parent efface déjà le lecteur, pendant
    /// que l'image file vers la fenêtre.
    private let onPiPWillStart: () -> Void
    private let onPiPRestore: () -> Void
    /// Retour au lecteur demandé par la fenêtre PiP, en cours : AVKit arrête
    /// lui-même le PiP, rien à arrêter de plus (stopPiPForPlayer).
    private var restoringUI = false
    /// Couche de la vidéo, gardée pour créer le PiP à la demande (attachPiP).
    private weak var pipLayer: AVPlayerLayer?
    /// PiP demandé, contrôleur tout juste créé : démarre quand AVKit est prêt.
    private var pipReadyObs: NSKeyValueObservation?
    /// PiP que l'app ferme en passant en arrière-plan (closePiPForBackground),
    /// et lecture à reprendre ensuite : AVKit la met en pause avec la fenêtre.
    private var closingPiP = false
    private var resumesAfterPiP = false
    private var lastCatchUp = Date.distantPast
    private var latency = LiveLatencyController()
    /// Délai mis par la chaîne (ChannelDelay), annoncé quand il change.
    private var channelDelay = 0
    private var sync = LiveSyncEstimator()
    private var diagnostics: LiveDiagnostics?

    // Écran verrouillé / centre de contrôle
    private var nowPlaying = NowPlayingMeta()
    private var artwork: MPMediaItemArtwork?
    private var artworkTask: Task<Void, Never>?
    private var remoteTargets: [(MPRemoteCommand, Any)] = []
    private var lastNowPlayingUpdate = Date.distantPast
    private var timeControlObs: NSKeyValueObservation?
    private var externalObs: NSKeyValueObservation?
    /// Durée de VOD déjà envoyée à la Live Activity.
    private var activityDuration: Double = 0
    private var spatialObs: NSObjectProtocol?
    /// Appui sur la latence sous le lecteur (.tuGoLive) : retour au direct.
    private var goLiveObs: NSObjectProtocol?
    /// Appel, Siri, autre app qui prend le son : la lecture repart à la fin
    /// (PlaybackInterruptions).
    private var interruptions: PlaybackInterruptions?
    /// Lecteur qui a publié « À l'écoute » en dernier : la fermeture d'un
    /// ancien lecteur, arrivée après l'ouverture du suivant, effaçait ses
    /// infos (écran verrouillé et Centre de contrôle vides quelques secondes).
    /// Lu aussi par le mini-lecteur (MainTabView), qui montre sa vidéo.
    private(set) static weak var nowPlayingOwner: ImmersivePlayerModel?

    /// Marge gardée au-dessus du début de la fenêtre d'un direct (~30 s chez
    /// Twitch). Posée tout au début, la lecture en sortait aussitôt : la
    /// playlist perd un segment toutes les 2 s, et la tenue du direct recolle
    /// au bord dès qu'on est à moins de 4 s du début (« Sortie de la fenêtre
    /// du direct »). La barre glissée tout à gauche ramenait donc au direct,
    /// quelques secondes plus à droite non (retour du 21/12).
    static let liveWindowMargin: Double = 8

    /// `startAt` : départ voulu hors direct (instant visé sur la barre avant la
    /// fenêtre du direct), appliqué même à 0 — la progression enregistrée,
    /// elle, n'est reprise qu'au-delà de 5 s.
    init(url: URL, isLive: Bool, savedTime: Double, startAt: Double? = nil,
         onProgress: @escaping (Double) -> Void,
         onLatency:  @escaping (Double?) -> Void,
         onBehind:   @escaping (Double?) -> Void = { _ in },
         onPiPWillStart: @escaping () -> Void = {},
         onPiPStart: @escaping () -> Void = {},
         onPiPRestore: @escaping () -> Void = {}) {
        self.isLive     = isLive
        self.onProgress = onProgress
        self.onLatency  = onLatency
        self.onBehind   = onBehind
        self.onPiPWillStart = onPiPWillStart
        self.onPiPStart = onPiPStart
        self.onPiPRestore = onPiPRestore
        super.init()
        // Le son continue écran verrouillé et dans une autre app : sans ça,
        // iOS mettait la vidéo en pause au verrouillage, et les commandes de
        // l'écran verrouillé ne pouvaient rien relancer.
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        // Journaux LIVE (vitesse et raison, calages, sortie audio) : de quoi
        // vérifier sur appareil qu'un direct ne change plus de vitesse.
        diagnostics = LiveDiagnostics(player: player) { [weak self] in self?.isLive ?? false }
        adBreaks.attach(player)
        if let startAt, !isLive {
            load(url: url, seek: startAt, exact: true)
        } else {
            load(url: url, seek: savedTime, resume: true)
        }
        // Lecture arrêtée en route sur une erreur (réseau perdu longtemps,
        // segment refusé) : seulement pour l'élément en cours.
        failObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main
        ) { [weak self] note in
            guard let item = note.object as? AVPlayerItem else { return }
            self?.itemFailed(item, error: note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)
        }
        // Calage (mémoire tampon vide) : le direct prend de l'avance sur le
        // bord, et des calages répétés font baisser la qualité.
        stallObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled, object: nil, queue: .main
        ) { [weak self] note in
            guard let self, let item = note.object as? AVPlayerItem, item === self.player.currentItem else { return }
            // Attente d'une pause pub filtrée (trous EXT-X-GAP) : rien à voir
            // avec le débit, ni avance sur le bord ni qualité baissée.
            if AdBreakMonitor.monitor(of: item)?.waitingForAds == true { return }
            self.stalled()
        }
        timeObs = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] t in self?.tick(t) }
        // Pause venue d'ailleurs (appel, casque débranché, fin de la VOD) : le
        // bouton et l'écran verrouillé doivent la refléter, sinon il fallait
        // appuyer deux fois sur lecture. Et l'inverse : une reprise depuis le
        // PiP ne passe pas par setPlaying, le bouton restait sur « lecture ».
        timeControlObs = player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
            DispatchQueue.main.async {
                logger.mark("LECTEUR · état de lecture (timeControlStatus)")
                guard let self, self.player.currentItem != nil else { return }
                logger.trace("LECTEUR", "Lecture : " + (p.timeControlStatus == .playing ? "en cours"
                    : p.timeControlStatus == .paused ? "en pause" : "en attente"),
                             p.reasonForWaitingToPlay?.rawValue)
                // Pause ou attente : la vitesse tenue ne se mesure que sur
                // une lecture continue.
                if p.timeControlStatus != .playing { self.rateProbe.reset() }
                switch p.timeControlStatus {
                case .paused where self.isPlaying:   self.isPlaying = false
                case .playing where !self.isPlaying: self.isPlaying = true
                default: return
                }
                self.refreshNowPlaying(force: true)
                self.updateActivity()
            }
        }
        // Vitesse changée sans nous (récepteur AirPlay qui la refuse, bord d'un
        // enregistrement en cours atteint) : elle devient la vitesse retenue,
        // sinon le menu montrerait une vitesse qui ne joue pas.
        rateObs = NotificationCenter.default.addObserver(
            forName: AVPlayer.rateDidChangeNotification, object: player, queue: .main
        ) { [weak self] note in self?.rateChanged(note) }
        jumpObs = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.timeJumpedNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self, let item = note.object as? AVPlayerItem,
                  item === self.player.currentItem else { return }
            self.rateProbe.reset()
        }
        // AirPlay ne lit pas les playlists réécrites : retour à celle du CDN.
        externalObs = player.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self] p, _ in
            logger.trace("LECTEUR", p.isExternalPlaybackActive ? "AirPlay actif" : "AirPlay coupé")
            DispatchQueue.main.async { self?.fallBackForAirPlay() }
        }
        // Son coupé par le bouton ou par la pause pub : l'icône suit.
        mutedObs = player.observe(\.isMuted, options: [.initial, .new]) { [weak self] p, _ in
            let value = p.isMuted
            // Muet par la personne : les autres apps gardent leur son (voir
            // PlaybackAudio). Pas pendant une pause pub : la session mélangée,
            // iOS ne voyait plus l'app comme celle qui joue, pouvait la
            // suspendre en arrière-plan puis la fermer (fb_mxtgzor5), et
            // l'écran verrouillé passait à une autre app.
            PlaybackAudio.shared.setSilent("player", value && self?.adBreaks.mutesAd != true)
            DispatchQueue.main.async { if self?.muted != value { self?.muted = value } }
        }
        setupRemoteCommands()
        spatialObs = NotificationCenter.default.addObserver(
            forName: .tuSpatialAudioChanged, object: nil, queue: .main
        ) { [weak self] _ in self?.reloadForSpatialAudio() }
        goLiveObs = NotificationCenter.default.addObserver(
            forName: .tuGoLive, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.isLive else { return }
            self.goLive()
        }
        seekObs = NotificationCenter.default.addObserver(
            forName: .tuSeekTo, object: nil, queue: .main
        ) { [weak self] note in
            guard let self, !self.isLive, let s = note.object as? Double else { return }
            self.seek(to: s)
        }
        interruptions = PlaybackInterruptions(name: "lecteur") { [weak self] since in
            self?.resumeAfterInterruption(since: since)
        }
        interruptions?.watch(player)
        // Écran verrouillé, autre app : le réglage « Lecture en arrière-plan ».
        // Observé ici et pas par la vue : SwiftUI ne met plus rien à jour une
        // fois l'app en arrière-plan.
        backgroundObs = [
            NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.enteredBackground() },
            NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.returnedToForeground() },
            // Réglage changé lecteur ouvert (mini-lecteur) : le PiP qui
            // démarre seul en quittant l'app suit (PlayerPiP.startsWithApp).
            NotificationCenter.default.addObserver(
                forName: .tuBackgroundPlaybackChanged, object: nil, queue: .main
            ) { [weak self] _ in self?.keepPiPForSetting() },
        ]
    }

    /// App passée en arrière-plan sans PiP : la lecture continue (réglage par
    /// défaut), passe au son seul, ou s'arrête. Une seconde plus tard : le
    /// PiP automatique démarre juste après le passage, et l'emporte. Sur
    /// « Pause » et « Audio uniquement », il ne démarre plus seul
    /// (PlayerPiP.startsWithApp), et un PiP ouvert exprès (bouton, lecteur
    /// quitté) se ferme : il suit le réglage lui aussi (demande du 26/12).
    private func enteredBackground() {
        if pipActive, !PlayerPiP.startsWithApp { closePiPForBackground(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, !self.tornDown,
                  UIApplication.shared.applicationState == .background else { return }
            // PiP demandé juste avant de quitter l'app, démarré depuis.
            if self.pipActive, !PlayerPiP.startsWithApp { self.closePiPForBackground(); return }
            guard !self.pipActive, !PlayerPiP.shared.active else { return }
            self.applyBackgroundSetting()
        }
    }

    private func applyBackgroundSetting() {
        guard isPlaying, !failed else { return }
        switch UserDefaults.standard.string(forKey: "cfg_background_playback") {
        case "pause"?:
            logger.info("LECTEUR", "Arrière-plan : lecture mise en pause", "réglage")
            setPlaying(false, fromApp: false)
        case "audio"?:
            guard let audio = backgroundAudioURL, let now = currentURL, now != audio else { return }
            logger.info("LECTEUR", "Arrière-plan : son seul", "réglage")
            audioInUse = audio
            urlBeforeBackground = now
            switchQuality(to: audio)
        default:
            break
        }
    }

    /// PiP ouvert, app passée en arrière-plan sur « Pause » ou « Audio
    /// uniquement » : la fenêtre se ferme, le lecteur reste réduit. AVKit peut
    /// ignorer la demande en arrière-plan : 0,7 s plus tard, la source de la
    /// fenêtre lui est retirée. Un délai est demandé à iOS : en pause, l'app
    /// serait suspendue avant la fin.
    private func closePiPForBackground() {
        guard let pip, !closingPiP, !tornDown else { return }
        closingPiP = true
        logger.info("LECTEUR", "Arrière-plan : fenêtre PiP fermée", "réglage")
        resumesAfterPiP = isPlaying && !PlayerPiP.pausesInBackground
        let time = UIApplication.shared.beginBackgroundTask(withName: "pip-close")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { UIApplication.shared.endBackgroundTask(time) }
        if isPlaying, PlayerPiP.pausesInBackground { setPlaying(false, fromApp: false) }
        pip.stopPictureInPicture()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self, weak pip] in
            guard let self, self.closingPiP, !self.tornDown, let pip else { return }
            logger.debug("LECTEUR", "PiP encore ouvert : source retirée")
            pip.delegate = nil
            pip.contentSource = nil
            self.pip = nil
            self.pipClosedForBackground()
        }
    }

    /// Fenêtre fermée (closePiPForBackground) : la lecture repart si elle
    /// tournait, puis passe au son seul.
    private func pipClosedForBackground() {
        closingPiP = false
        pipEnded()
        DispatchQueue.main.async { [weak self] in self?.keepPiPForSetting() }
        guard resumesAfterPiP else { return }
        resumesAfterPiP = false
        // Le temps que la pause d'AVKit arrive.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, !self.tornDown, !self.failed else { return }
            if !self.isPlaying { self.setPlaying(true) }
            if UIApplication.shared.applicationState == .background { self.applyBackgroundSetting() }
        }
    }

    /// Retour au premier plan après le son seul : la qualité d'avant revient
    /// (en pause si la lecture y a été mise entre-temps), sauf si un autre
    /// chargement l'a remplacée.
    private func returnedToForeground() {
        guard !tornDown, let back = urlBeforeBackground, let audio = audioInUse,
              currentURL == audio else { return }
        urlBeforeBackground = nil
        audioInUse = nil
        let wasPlaying = isPlaying
        logger.info("LECTEUR", "Retour au premier plan : image rétablie", nil)
        switchQuality(to: back)
        if !wasPlaying { setPlaying(false) }
    }

    /// Réglage « Audio spatial » changé : l'élément est recréé au même endroit
    /// (rien ne garantit qu'iOS relise ce choix en cours de lecture).
    private func reloadForSpatialAudio() {
        guard let asset = player.currentItem?.asset as? AVURLAsset else { return }
        let wasPlaying = isPlaying
        // Départ encore en attente (reprise, recul d'un direct) : il suit le
        // nouvel élément, `position` vaut encore 0.
        load(url: asset.url, seek: isLive ? 0 : (pendingSeek ?? position),
             resume: pendingSeek != nil && pendingIsResume, behind: pendingBehind ?? heldBehind,
             exact: !isLive)
        if !wasPlaying { setPlaying(false) }
    }

    /// AirPlay ne lit pas les playlists réécrites : retour à celle du CDN
    /// (VodUnmuteLoader). Un départ encore en attente (reprise d'une VOD) suit
    /// le nouvel élément : effacé par `tick` (élément ≠ `loadedItem`), la VOD
    /// repartait de 0:00, et ce 0:00 écrasait la progression enregistrée.
    private func fallBackForAirPlay() {
        guard !tornDown else { return }
        let waiting = pendingSeek != nil
        guard let item = VodUnmuteLoader.fallBackForAirPlay(player, keepPosition: !waiting) else { return }
        loadedItem = item
        observeStatus(item)
    }

    /// Retard sur le bord d'un direct reculé exprès (barre, −10 s) ; nil au
    /// bord, ou hors direct.
    private var heldBehind: Double? {
        guard isLive, latency.holdingBehind, endTime > position else { return nil }
        return endTime - position
    }

    /// Autre qualité du même contenu : une VOD, un clip, une VOD retrouvée ou
    /// téléchargée reprennent à l'endroit lu ; un direct reculé exprès garde
    /// son retard sur le bord, sinon il repart au bord comme avant. Avant,
    /// tout repartait de la progression enregistrée, qui vaut 0 hors VOD de
    /// Twitch, et le recul d'un direct était perdu. Choisie avant que le
    /// départ ne s'applique (élément pas encore prêt), elle garde ce départ :
    /// `position` vaut encore 0, la VOD repartait de 0:00 et cette position
    /// écrasait la reprise.
    func switchQuality(to url: URL) {
        logger.trace("LECTEUR", "Changement de qualité demandé", "\(isLive ? "direct" : "hors direct") · \(url.scheme ?? "?")://\(url.host ?? "?")")
        if isLive {
            load(url: url, behind: pendingBehind ?? heldBehind)
        } else {
            load(url: url, seek: pendingSeek ?? position, resume: pendingSeek != nil && pendingIsResume,
                 exact: true)
        }
    }

    /// Calage de l'élément en cours. Deux en une minute (90 s au moins entre
    /// deux signaux) : MainTabView passe en « Auto » ou un cran en dessous.
    private func stalled() {
        if isLive { latency.noteStall() }
        let now = Date()
        stallTimes = stallTimes.filter { now.timeIntervalSince($0) < 60 } + [now]
        // Le calage lui-même est noté par PlaybackDiagnostics.
        if isLive { logger.debug("LIVE", "Avance sur le bord après un calage", "+\(Int(latency.stallMargin)) s") }
        guard stallTimes.count >= 2, now.timeIntervalSince(lastStallSignal) > 90 else { return }
        lastStallSignal = now
        stallTimes = []
        NotificationCenter.default.post(name: .tuPlaybackStalling, object: "immersive")
    }

    /// `resume` : `seek` vient de la progression enregistrée (une VOD finie
    /// repart alors du début). `behind` : direct seulement, retard sur le
    /// bord à retrouver une fois l'élément prêt. `exact` : hors direct, `seek`
    /// est l'endroit voulu (instant visé, autre qualité, relance), appliqué
    /// même sous 5 s — un enregistrement en cours partait sinon de son bord.
    func load(url: URL, seek: Double = 0, isLive: Bool? = nil,
              resume: Bool = false, behind: Double? = nil, exact: Bool = false) {
        if let isLive { self.isLive = isLive }
        // Autre chargement que le son seul : plus de retour prévu à l'image
        // d'avant (autre qualité, source, contenu).
        currentURL = url
        if url != audioInUse { audioInUse = nil; urlBeforeBackground = nil }
        stallTimes = []
        // Nouvel élément : la vitesse tenue se mesure de nouveau. La vitesse
        // d'avant le bord d'un enregistrement reste à rendre (retour au
        // direct puis nouveau retour en arrière).
        resetRateCheck()
        liveCatchUpActive = false
        liveCatchUpRefused = false
        // Repart d'une fenêtre vierge : garder les bornes de la source
        // précédente affichait une barre fantaisiste le temps du chargement.
        startTime = 0; endTime = 0; currentDate = nil
        sync.reset()
        // Même modèle pour un changement de qualité ou une bascule direct ↔
        // enregistrement : la tenue du direct repart de zéro (recalage compris).
        latency.reset()
        // Délai de la chaîne remesuré pour cette source (annoncé s'il change).
        channelDelay = 0
        // Nouvelle source, lancée : plus de reprise en attente, ni de pause
        // voulue (l'appelant la remet s'il le faut).
        interruptions?.settle()
        failureRefused = false
        failed = false
        pausedByUser = false
        // Étapes notées (journal détaillé, et dernière étape d'un « Fil
        // principal bloqué ») : un changement de qualité qui gèle l'app dit
        // ainsi sur quel appel (fb_mx68b5n8 : 10 s puis -11819).
        let began = Date()
        logger.step("LECTEUR", "Chargement : début", "\(self.isLive ? "direct" : "hors direct") · \(url.scheme ?? "?")://\(url.host ?? "?") · départ \(seek.isFinite ? Int(seek) : 0) s")
        if self.isLive {
            logger.step("LECTEUR", "Chargement : sortie audio lue")
            LiveDiagnostics.logAudioRoute("début du direct")
        }

        // Adresse `tuunmute://` : passages coupés rétablis (VodUnmuteLoader).
        logger.step("LECTEUR", "Chargement : nouvel élément")
        let item = VodUnmuteLoader.playerItem(url: url)
        loadedItem = item
        if seek > 5 {
            pendingSeek = seek
        } else {
            pendingSeek = exact && !self.isLive ? max(0, seek) : nil
        }
        pendingIsResume = resume
        pendingBehind = self.isLive ? behind : nil
        observeStatus(item)
        // Coupé pour une VOD téléchargée en AirPlay (fallBackForAirPlay) :
        // rétabli pour la lecture suivante, sur le même lecteur.
        player.allowsExternalPlayback = true
        logger.step("LECTEUR", "Chargement : remplacement de l'élément")
        player.replaceCurrentItem(with: item)
        // play() rend à la lecture la vitesse par défaut, qui survit au
        // changement d'élément : 1× pour un direct, même après une VOD en
        // accéléré (retour au direct sur le même lecteur).
        player.defaultRate = self.isLive ? 1 : Float(speed)
        logger.step("LECTEUR", "Chargement : play()")
        player.play()
        // AirPlay déjà actif (autre qualité, relance, bascule direct ↔
        // enregistrement) : l'état ne change pas, l'observateur ne voit rien,
        // et le récepteur ne sait pas lire une adresse maison. Repli tout de suite.
        logger.step("LECTEUR", "Chargement : AirPlay vérifié")
        if player.isExternalPlaybackActive { fallBackForAirPlay() }
        isPlaying = true
        lastCatchUp = Date()   // laisse le flux démarrer avant tout rattrapage
        logger.step("LECTEUR", "Chargement : écran verrouillé et activité")
        refreshNowPlaying(force: true)
        updateActivity()
        logger.trace("LECTEUR", "Chargement : fini", "\(Int(Date().timeIntervalSince(began) * 1000)) ms sur le fil principal")
    }

    /// Prêt : le départ en attente s'applique ; en échec : la carte.
    private func observeStatus(_ item: AVPlayerItem) {
        statusObs = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            logger.trace("LECTEUR", "État de l'élément", item.status == .readyToPlay ? "prêt" : item.status == .failed ? "en échec" : "inconnu")
            switch item.status {
            case .readyToPlay: DispatchQueue.main.async { self?.applyPendingSeek(on: item) }
            case .failed:      DispatchQueue.main.async { self?.itemFailed(item, error: item.error) }
            default:           break
            }
        }
    }

    private func applyPendingSeek(on item: AVPlayerItem) {
        logger.mark("LECTEUR · élément prêt : départ en attente")
        guard player.currentItem === item else { return }
        if let behind = pendingBehind {
            pendingBehind = nil
            // Direct reculé exprès, passé à une autre qualité : même retard
            // sur le bord, dans la fenêtre, et tenu — sinon le recalage du
            // démarrage le défaisait. Jamais plus près du bord que visé.
            // Pas plus près du début de la fenêtre que la marge
            // (liveWindowMargin) : elle en sortirait aussitôt.
            guard let range = item.seekableTimeRanges.last?.timeRangeValue,
                  range.duration.seconds > 0 else { return }
            let end = (range.start + range.duration).seconds
            let t = max(min(range.start.seconds + Self.liveWindowMargin, end), end - behind)
            player.seek(to: CMTime(seconds: t, preferredTimescale: 600),
                        toleranceBefore: .positiveInfinity, toleranceAfter: .zero)
            position = t
            latency.hold(true)
            return
        }
        guard let target = pendingSeek else { return }
        pendingSeek = nil
        // Reprise d'une VOD regardée jusqu'au bout (à moins de 30 s de la
        // fin, même règle que le site et le multi-live) : le début. Elle se
        // rouvrait sur sa dernière seconde, et « Tout lire » passait aussitôt
        // à la suivante. Un enregistrement en cours n'a pas de fin : rien.
        let length = item.duration.seconds
        if pendingIsResume, length.isFinite, length > 0, target > length - 30 {
            logger.info("LECTEUR", "VOD déjà vue jusqu'au bout", "reprise au début")
            position = 0
            return
        }
        var t = target
        if let range = item.seekableTimeRanges.last?.timeRangeValue,
           range.duration.seconds > 0 {
            t = max(range.start.seconds,
                    min((range.start + range.duration).seconds, t))
        }
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
        position = t
    }

    /// Élément en échec. Un direct se relit seul, deux fois au plus par
    /// minute (à 2 puis 4 s) : le flux revient souvent après une coupure.
    /// Sinon, ou pour une VOD, ou si on l'avait mis en pause (il repartirait
    /// seul, avec le son), la vue dit que la lecture s'est arrêtée et propose
    /// « Réessayer » (le lecteur relit alors les liens).
    private func itemFailed(_ item: AVPlayerItem, error: Error?) {
        guard !tornDown, player.currentItem === item, failedItem !== item else { return }
        failedItem = item
        let reason = Self.describe(error)
        if Date().timeIntervalSince(lastAutoReload) > 60 { autoReloads = 0 }
        if isLive, autoReloads < 2, !pausedByUser, let asset = item.asset as? AVURLAsset {
            autoReloads += 1
            lastAutoReload = Date()
            let attempt = autoReloads
            logger.warn("LECTEUR", "Lecture du direct interrompue", "\(reason) · relance \(attempt)/2")
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(attempt) * 2) { [weak self] in
                guard let self, !self.tornDown, self.player.currentItem === item else { return }
                // Mis en pause entre-temps : pas de relance, la carte.
                guard !self.pausedByUser else {
                    self.showFailure(reason + " · en pause, pas de relance")
                    return
                }
                self.load(url: asset.url)
            }
            return
        }
        // VOD lue telle quelle : un passage coupé listé « -unmuted.ts », que
        // le CDN refuse, l'arrête net. Relancée une fois au même endroit,
        // réécrite sur l'appareil. En `tuunmute://` (passages coupés
        // rétablis), un original sondé « servi » puis refusé (403) l'arrêtait
        // à chaque essai : relancée sans les originaux (`tumuted://`). Une
        // adresse `tumuted://` ne change plus : pas de seconde relance.
        if !isLive, let asset = item.asset as? AVURLAsset {
            let safe = VodUnmuteLoader.mutedSafe(asset.url)
            if safe != asset.url {
                // Arrêtée avant que la reprise ne s'applique : le départ en
                // attente, pas `position` (encore 0) — la VOD repartait du
                // début et écrasait la progression enregistrée.
                let at = pendingSeek ?? position
                let resume = pendingSeek != nil && pendingIsResume
                logger.warn("LECTEUR", "VOD interrompue", "\(reason) · relance, passages coupés réécrits")
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.tornDown, self.player.currentItem === item else { return }
                    self.load(url: safe, seek: at, resume: resume, exact: true)
                }
                return
            }
        }
        failureRefused = !isLive && Self.refusedByServer(error, item: item)
        showFailure(isLive && pausedByUser ? reason + " · en pause, pas de relance" : reason)
    }

    /// Refus du serveur (qualité ou fichier absent du CDN : HTTP 403, 404,
    /// 410) plutôt qu'une coupure du réseau, d'après l'erreur d'iOS et ses
    /// erreurs d'en dessous, ou le dernier événement du journal d'erreurs de
    /// l'élément. Message d'iOS du 403 : « You do not have permission to
    /// access the requested resource » (fb_mws3q3qr).
    static func refusedByServer(_ error: Error?, item: AVPlayerItem) -> Bool {
        var e = error as NSError?
        while let ns = e {
            switch (ns.domain, ns.code) {
            case (NSURLErrorDomain, NSURLErrorNoPermissionsToReadFile),
                 (NSURLErrorDomain, NSURLErrorFileDoesNotExist),
                 ("CoreMediaErrorDomain", -12660),   // HTTP 403
                 ("CoreMediaErrorDomain", -12938):   // HTTP 404
                return true
            default: break
            }
            e = ns.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        guard let last = item.errorLog()?.events.last else { return false }
        if [-12660, -12938].contains(last.errorStatusCode) { return true }
        let comment = last.errorComment ?? ""
        return ["HTTP 403", "HTTP 404", "HTTP 410"].contains { comment.contains($0) }
    }

    /// Message d'iOS, son domaine et son code, et l'erreur d'en dessous.
    /// « Cannot Complete Action » seul ne disait pas laquelle (services
    /// média d'iOS redémarrés, mémoire épuisée…) : fb_mwy5t87f, plantage au
    /// changement de qualité.
    private static func describe(_ error: Error?) -> String {
        guard let ns = error as NSError? else { return "?" }
        var out = ns.localizedDescription + " (\(ns.domain) \(ns.code))"
        if let under = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            out += " ← \(under.domain) \(under.code)"
        }
        return out
    }

    /// « Passer » un passage coupé alors que la lecture s'est arrêtée : un
    /// élément en échec ne cherche plus. Relu juste après, réécrit sur l'appareil.
    func reload(at t: Double) {
        guard let asset = (player.currentItem ?? loadedItem)?.asset as? AVURLAsset else { return }
        load(url: VodUnmuteLoader.mutedSafe(asset.url), seek: t)
    }

    /// La lecture s'est arrêtée : la carte « Réessayer » s'affiche.
    private func showFailure(_ reason: String) {
        logger.warn("LECTEUR", "Lecture interrompue", reason)
        failed = true
        isPlaying = false
        refreshNowPlaying(force: true)
        updateActivity()
    }

    /// Bornes de la barre. La durée d'abord : sur un enregistrement, la
    /// fenêtre cherchable ne couvre au départ que les premières secondes
    /// chargées, et la barre affichait « 0:00 / 0:24 » sur une VOD de
    /// plusieurs heures. Un direct n'a pas de durée finie, il retombe donc
    /// sur la fenêtre.
    private func updateWindow(_ item: AVPlayerItem) {
        let dur = item.duration.seconds
        if dur.isFinite, dur > 0 {
            startTime = 0
            endTime   = dur
        } else if let range = item.seekableTimeRanges.last?.timeRangeValue,
                  range.duration.seconds > 0 {
            startTime = range.start.seconds
            endTime   = (range.start + range.duration).seconds
        }
    }

    private func tick(_ t: CMTime) {
        // Repères (sans ligne au journal) : un « Fil principal bloqué » dit
        // sur quel appel au lecteur vidéo la minuterie attendait — le gel de
        // fb_mx68b5n8 commençait juste après « Lecture : en cours ».
        logger.mark("LECTEUR · minuterie : élément")
        guard let item = player.currentItem else { return }

        logger.mark("LECTEUR · minuterie : fenêtre (plages cherchables, durée)")
        updateWindow(item)
        // Élément remplacé sans nous (repli AirPlay) : la position en attente
        // ne s'y appliquera plus.
        if pendingSeek != nil, item !== loadedItem { pendingSeek = nil }
        // Position en attente (ouverture, autre qualité) : l'élément lit
        // encore 0:00. La garder évite d'enregistrer 0 comme progression le
        // temps du chargement, et de faire sauter la barre au début.
        if t.seconds.isFinite, pendingSeek == nil {
            position = t.seconds
            logger.mark("LECTEUR · minuterie : progression")
            onProgress(position)
        }
        logger.mark("LECTEUR · minuterie : écran verrouillé")
        refreshNowPlaying()
        // Durée d'une VOD connue après coup : la barre de la Live Activity en a
        // besoin. Celle d'un enregistrement en cours grandit sans cesse : on ne
        // la renvoie que par paliers d'une minute.
        if !isLive, endTime > 0, activityDuration == 0 || abs(endTime - activityDuration) > 60 {
            logger.mark("LECTEUR · minuterie : Live Activity")
            updateActivity()
        }

        // Latence : écart entre l'heure réelle et l'horodatage du segment lu.
        logger.mark("LECTEUR · minuterie : heure du segment (currentDate)")
        currentDate = item.currentDate()
        let total = isLive ? currentDate.map { Date().timeIntervalSince($0) } : nil
        onLatency(total)
        // Délai mis par la chaîne : retard affiché moins distance au bord.
        if isLive, endTime > position {
            let d = ChannelDelay.seconds(total: total, behind: endTime - position)
            if d != channelDelay { channelDelay = d; ChannelDelay.post(d) }
        }
        // Retard sur le direct tel que le voient les autres spectateurs : c'est
        // lui qui sépare le chat de l'image (voir LiveSyncEstimator). Bornes
        // pas encore connues (rechargement, autre qualité) : rien d'envoyé —
        // un nil remettait le retard du chat à 0 une ou deux secondes, et les
        // messages passaient devant l'image.
        if !(isLive && endTime == 0) {
            logger.mark("LECTEUR · minuterie : retard du chat")
            onBehind(isLive && endTime > position
                     ? sync.offset(latency: total, behind: endTime - position) : nil)
        }
        if isLive {
            logger.mark("LECTEUR · minuterie : diagnostics du direct")
            diagnostics?.tick(item: item)
        }
        logger.mark("LECTEUR · minuterie : vitesse")

        // Enregistrement d'un direct en cours lu en accéléré : près de son bord,
        // retour à 1× (rien ne le garantit avant iOS 26.4). La vitesse d'avant
        // revient quand la lecture s'en éloigne (retour en arrière).
        // Appui long (2×) : il s'arrête là, puis la vitesse d'avant suit la
        // même règle.
        if boostFrom != nil, nearRecordingEdge { endBoost() }
        if speed > 1, player.rate > 1, nearRecordingEdge {
            let held = speed
            force(speed: 1, notice: "speed_caught_up", why: "bord de l'enregistrement rattrapé")
            edgeHeldSpeed = held
        } else if let held = edgeHeldSpeed, clearOfRecordingEdge {
            edgeHeldSpeed = nil
            logger.info("LECTEUR", "Loin du bord de l'enregistrement : vitesse rendue", String(format: "×%g", held))
            edgeRelease = SpeedChange(value: held, notice: "", id: (edgeRelease?.id ?? 0) + 1)
        }
        // Direct reculé exprès : la vitesse retenue rattrape le bord.
        liveCatchUp()
        checkEffectiveRate()

        logger.mark("LECTEUR · minuterie : tenue du bord (latence)")
        catchUpIfNeeded(item)
        logger.mark("LECTEUR · minuterie : finie")
    }

    /// Tient le bord du direct par des sauts seulement (LiveLatencyController).
    /// Seuils volontairement larges : viser le bord en permanence fait caler.
    private func catchUpIfNeeded(_ item: AVPlayerItem) {
        // Le recalage du démarrage part dès que la lecture a commencé ; le
        // reste laisse d'abord le flux démarrer (quelques secondes).
        latency.adjust(player: player, item: item, behind: endTime - position,
                       total: currentDate.map { Date().timeIntervalSince($0) },
                       enabled: lowLatency && isLive && isPlaying && endTime > position,
                       settled: Date().timeIntervalSince(lastCatchUp) > 4,
                       catchingUp: liveCatchUpActive)
    }

    /// Au bord du direct : à moins de 12 s, ou du recul que le flux
    /// recommande (+ 4 s) s'il est plus grand. Sans faible latence, AVPlayer
    /// se tient à ~18 s du bord d'une playlist Twitch d'origine : « Direct ·
    /// −18 s » restait affiché en permanence au lieu de la durée du live.
    var atLiveEdge: Bool {
        guard isLive else { return false }
        var slack: Double = 12
        if let rec = player.currentItem?.recommendedTimeOffsetFromLive, rec.isValid, rec.isNumeric {
            slack = max(slack, rec.seconds + 4)
        }
        return endTime - position < slack
    }

    func togglePlay() { setPlaying(!isPlaying) }

    /// Pause faite dans l'app (bouton, toucher sur l'image) : une reprise
    /// venue de l'écran verrouillé ou des écouteurs la respecte. Une pause des
    /// écouteurs (AirPod retiré), d'iOS ou du réglage d'arrière-plan ne la
    /// pose pas.
    private var pausedInApp = false

    /// `fromApp` faux : commande de l'écran verrouillé, du centre de contrôle
    /// ou des écouteurs (MPRemoteCommandCenter), ou pause du réglage
    /// d'arrière-plan.
    func setPlaying(_ on: Bool, fromApp: Bool = true) {
        // En échec (carte « Réessayer ») : rien ne relance un élément mort —
        // ni « lecture » de l'écran verrouillé ou des écouteurs, ni « Direct ».
        // Le croire en lecture gardait l'écran allumé sans fin, et l'écran
        // verrouillé affichait « en lecture ». « Réessayer » relit les liens.
        if on, failed { return }
        if on, !fromApp, !pausedInApp { rejoinLiveEdgeIfBehind() }
        // Vrai seulement pendant une pause faite dans l'app ; toute reprise l'efface.
        pausedInApp = !on && fromApp
        logger.step("LECTEUR", on ? "Lecture demandée" : "Pause demandée", fromApp ? "dans l'app" : "hors de l'app")
        if on { player.play() } else { player.pause() }
        // Pause voulue (bouton, écran verrouillé) : rien ne la relance seul,
        // ni la fin d'une interruption, ni la relance d'un direct en échec.
        if !on { interruptions?.settle() }
        pausedByUser = !on
        isPlaying = on
        refreshNowPlaying(force: true)
        updateActivity()
    }

    func seek(to s: Double, exact: Bool = true) {
        guard endTime > startTime else { return }
        logger.step("LECTEUR", "Déplacement demandé", String(format: "%.1f s (fenêtre %.0f–%.0f s)", s, startTime, endTime))
        // Direct : jamais plus près du bord que le plancher du retard (4 s
        // affichées, voir LiveLatencyController), ni plus près du début de la
        // fenêtre que la marge (liveWindowMargin) — tout au début, la lecture
        // en sortait et la tenue du direct la renvoyait au bord.
        let ceiling = isLive ? endTime - (player.currentItem.map { latency.minBehind(for: $0) } ?? 6) : endTime
        let top = max(startTime, ceiling)
        let bottom = isLive ? min(startTime + Self.liveWindowMargin, top) : startTime
        let clamped = max(bottom, min(top, s))
        // Approché : on peut atterrir avant la position visée (début du
        // segment), jamais après — donc jamais plus près du bord que le plancher.
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600),
                    toleranceBefore: exact ? .zero : .positiveInfinity,
                    toleranceAfter:  .zero)
        position = clamped
        rateProbe.reset()
        // Recul voulu (barre, −10 s) : la tenue du direct ne doit pas le
        // défaire. Près du bord, elle reprend la main. Un rattrapage refusé
        // peut être réessayé.
        if isLive {
            latency.hold(ceiling - clamped > 3)
            liveCatchUpRefused = false
        }
        refreshNowPlaying(force: true)
        updateActivity()
    }

    func seekBy(_ delta: Double) { seek(to: position + delta) }

    /// Direct repris par les écouteurs ou l'écran verrouillé après une pause
    /// qui ne venait pas de l'app : un AirPod retiré met en pause, remis il
    /// envoie « lecture », et le direct repartait de l'endroit de la pause,
    /// en retard d'autant (retour de Nostalgia). Il repart au bord, comme
    /// après une interruption ; un recul voulu (barre, −10 s) reste où il est.
    private func rejoinLiveEdgeIfBehind() {
        guard isLive, !latency.holdingBehind, player.timeControlStatus == .paused,
              let item = player.currentItem, item.status == .readyToPlay else { return }
        // Bornes relues : en pause, `tick` ne tourne plus.
        updateWindow(item)
        guard !atLiveEdge else { return }
        let behind = endTime - position
        seek(to: endTime - latency.minBehind(for: item), exact: false)
        latency.hold(false)
        logger.info("LECTEUR", "Direct repris au bord après une pause", String(format: "%.0f s de retard", behind))
    }

    func goLive() {
        // Bornes relues : en pause, `tick` ne tourne plus et le bord du direct
        // a avancé sans elles (longue pause, interruption).
        if let item = player.currentItem { updateWindow(item) }
        // Même recul que la tenue du direct : plus près sur une playlist
        // relue toutes les 2 s (mode faible latence), jamais sous le plancher.
        let back = player.currentItem.map { latency.minBehind(for: $0) } ?? 6
        seek(to: endTime - back, exact: false)
        latency.hold(false)
        // Rattrapage en cours : fini, sans l'annoncer (« Direct » touché).
        endLiveCatchUp(announce: false)
        if !isPlaying { togglePlay() }
    }

    // MARK: Interruptions
    /// Fin d'une interruption du son (appel, Siri, autre app) : la lecture
    /// repart (voir PlaybackInterruptions). VOD, clip, VOD téléchargée,
    /// enregistrement d'un direct : à l'endroit exact. Direct : au bord, comme
    /// le bouton « Direct » — par un saut, jamais par la vitesse — et relu
    /// après une longue coupure ; reculé exprès, à l'endroit tant que le
    /// direct garde ce moment. Rend ce qui a été fait (journal).
    private func resumeAfterInterruption(since: TimeInterval) -> String? {
        guard let item = player.currentItem, item.status != .failed,
              player.timeControlStatus == .paused else { return nil }
        guard isLive else {
            // VOD finie : rien à reprendre. Un enregistrement encore en cours
            // (rembobinage d'un direct) n'a pas de fin : il repart.
            let length = item.duration.seconds
            if length.isFinite, length > 0, position >= length - 1 { return nil }
            setPlaying(true)
            return String(format: "à %.0f s", position)
        }
        // Recul voulu (barre, −10 s) : testé d'abord, quelle que soit la durée
        // de la coupure. La fenêtre du direct ne garde que ses 30 dernières
        // secondes : après un appel, le moment en est presque toujours sorti,
        // et on revient au bord comme un direct suivi.
        let held = latency.holdingBehind
        if held, LiveLatencyController.stillInWindow(item, after: since) {
            setPlaying(true)
            return "direct, à l'endroit (recul voulu)"
        }
        let lost = held ? " (recul voulu sorti de la fenêtre du direct)" : ""
        if since >= PlaybackInterruptions.longInterruption, let asset = item.asset as? AVURLAsset {
            // App suspendue pendant un long appel : le bord a pu partir sans
            // nous. Nouvel élément, pris au bord (recalage compris).
            load(url: asset.url, seek: 0)
            return "direct relu au bord" + lost
        }
        goLive()
        // goLive ne relance que si `isPlaying` est déjà faux : la pause
        // d'iOS peut ne pas encore avoir été vue.
        setPlaying(true)
        return "direct, au bord" + lost
    }

    // MARK: Vitesse (VODs)
    /// Vitesse voulue, ramenée au cran le plus proche. `defaultRate` d'abord :
    /// play() le restaure (écran verrouillé, PiP, repli AirPlay). L'état réel
    /// du lecteur (`rate ≠ 0`) plutôt que `isPlaying` pour l'appliquer tout de
    /// suite, qui peut être en retard d'un événement. `chosen` faux : la vue
    /// ne fait que renvoyer une vitesse imposée par le lecteur (echo).
    func setSpeed(_ value: Double, chosen: Bool = true) {
        let v = VodSpeed.nearest(value)
        // Choix de l'utilisateur : plus de vitesse d'avant le bord à rendre,
        // et la vitesse tenue se mesure de nouveau.
        if chosen {
            edgeHeldSpeed = nil
            resetRateCheck()
            liveCatchUpRefused = false
        }
        // Sous 1× : un élément prêt peut dire qu'il ne sait pas ralentir. Avant
        // qu'il le soit, la propriété n'a pas de sens : le refus éventuel
        // arrivera alors par rateDidChange.
        if !isLive, v < 1, let item = player.currentItem, item.status == .readyToPlay,
           !item.canPlaySlowForward {
            force(speed: 1, notice: "speed_unavailable", why: "lecture lente refusée par l'élément")
            return
        }
        speed = v
        // Direct : seulement pour rattraper le bord après un retour en
        // arrière ; ramenée à 1× (ou moins), le rattrapage s'arrête là.
        guard !isLive else {
            if liveCatchingUp { liveCatchUp() } else { endLiveCatchUp(announce: false) }
            return
        }
        player.defaultRate = Float(v)
        if player.rate != 0 { player.rate = Float(v) }
        refreshNowPlaying(force: true)
        updateActivity()
    }

    /// Appui long sur l'image, comme sur YouTube (fb_mx2aancv) : 2× tant que
    /// le doigt reste posé, puis la vitesse d'avant. VOD, clip, ou direct
    /// reculé (rattrapé en 2×, jusqu'au bord) ; pas en pause, pas déjà à 2×,
    /// pas au bord d'un enregistrement en cours. La vitesse retenue (menu,
    /// VODs suivantes) ne change pas : rien ne passe par `force`.
    func beginBoost() -> Bool {
        guard boostFrom == nil, isPlaying, player.rate > 0, speed < 2, pendingSeek == nil,
              let item = player.currentItem, item.status == .readyToPlay else { return false }
        if isLive {
            guard latency.holdingBehind, !atLiveEdge, !liveCatchUpRefused else { return false }
        } else {
            guard !nearRecordingEdge else { return false }
        }
        boostFrom = speed
        resetRateCheck()
        setSpeed(2, chosen: false)
        logger.info("LECTEUR", "Appui long : lecture en 2×", String(format: "×%g → ×2", boostFrom ?? 1))
        return true
    }

    /// Doigt levé (ou appui arrêté par le lecteur) : la vitesse d'avant.
    func endBoost() {
        guard let from = boostFrom else { return }
        boostFrom = nil
        resetRateCheck()
        setSpeed(from, chosen: false)
    }

    /// Mesure de la vitesse tenue remise à zéro (nouvel élément, nouvelle
    /// vitesse, vitesse imposée).
    private func resetRateCheck() {
        rateProbe.reset()
        rateMisses = 0
        rateReapplied = false
    }

    /// Vitesse réellement tenue, hors 1× (en direct : pendant un rattrapage) :
    /// `player.rate` n'est que la vitesse demandée, et un lecteur peut
    /// afficher 2× en lisant à 1×. Elle est d'abord réappliquée ; si la
    /// lecture ne la suit toujours pas, la vitesse réelle devient celle du
    /// lecteur — le menu montre ce qui joue, pas un « 2× » qui ne joue pas —,
    /// et un rattrapage du direct s'arrête.
    private func checkEffectiveRate() {
        // Appui long (2×) : rien de mesuré, une vitesse non tenue
        // remplacerait la vitesse retenue.
        guard boostFrom == nil, !isLive || liveCatchUpActive, speed != 1, pendingSeek == nil,
              UIApplication.shared.applicationState == .active,
              let measured = rateProbe.sample(player) else { return }
        if abs(measured - speed) <= max(0.15, speed * 0.12) {
            rateMisses = 0
            return
        }
        rateMisses += 1
        guard rateMisses >= 2 else { return }
        rateMisses = 0
        guard rateReapplied else {
            rateReapplied = true
            logger.warn("LECTEUR", "Vitesse non tenue : réappliquée",
                        String(format: "×%.2f mesuré pour ×%g", measured, speed))
            player.playImmediately(atRate: Float(speed))
            rateProbe.reset()
            return
        }
        if isLive {
            liveCatchUpRefused = true
            endLiveCatchUp(announce: false)
            logger.warn("LECTEUR", "Rattrapage du direct non tenu", String(format: "×%.2f mesuré", measured))
            return
        }
        force(speed: VodSpeed.nearest(measured), notice: "speed_unavailable",
              why: String(format: "×%.2f mesuré", measured))
    }

    /// Changement de vitesse venu du lecteur. Les nôtres (setSpeed, play())
    /// donnent la vitesse retenue et ne font rien ici. Comparée au cran : une
    /// vitesse hors cran maintenue par le lecteur ne relance rien. La raison
    /// va au journal (PiP, AirPlay, refus… à départager sur appareil).
    private func rateChanged(_ note: Notification) {
        logger.mark("LECTEUR · vitesse changée")
        let rate = Double(player.rate)
        let raw = note.userInfo?[AVPlayer.rateDidChangeReasonKey]
        let reason = (raw as? AVPlayer.RateDidChangeReason)?.rawValue ?? (raw as? String) ?? "?"
        // Pause ou reprise demandée depuis le PiP (ses boutons ne passent pas
        // par setPlaying) : retenue comme celle du bouton.
        if pipActive, reason == AVPlayer.RateDidChangeReason.setRateCalled.rawValue {
            pausedByUser = rate == 0
        }
        // Rattrapage du direct ramené à 1× par AVPlayer : au bord (iOS 26.4 et
        // après, parfois avant notre seuil `atLiveEdge`), il est fini ; sinon
        // refusé, sans nouvel essai à chaque relevé.
        if isLive, liveCatchUpActive, rate > 0, rate <= 1.01,
           reason != AVPlayer.RateDidChangeReason.setRateCalled.rawValue {
            if reachedLiveEdge(reason) {
                latency.hold(false)
                endLiveCatchUp(announce: true)
            } else {
                liveCatchUpRefused = true
                endLiveCatchUp(announce: false)
                logger.warn("LECTEUR", "Rattrapage du direct refusé par le lecteur", reason)
            }
            return
        }
        // Appui long (2×) : vitesse changée par le lecteur (refus, bord d'un
        // enregistrement) ; l'appui s'arrête, rien n'est retenu.
        if boostFrom != nil, !isLive, rate > 0, abs(rate - 2) > 0.01 {
            endBoost()
            return
        }
        let v = VodSpeed.nearest(rate)
        guard !isLive, player.currentItem != nil, rate > 0, abs(v - speed) > 0.01 else { return }
        // Ralenti par AVPlayer au bord d'un enregistrement en cours (iOS 26.4
        // et après) : la vitesse d'avant est rendue loin du bord, comme quand
        // c'est nous qui ralentissons.
        let held = speed
        let atEdge = nearRecordingEdge && v < held
        force(speed: v,
              notice: atEdge ? "speed_caught_up" : "speed_unavailable",
              why: String(format: "×%.2f imposé par le lecteur · ", rate) + reason,
              apply: false)
        if atEdge { edgeHeldSpeed = held }
    }

    /// AVPlayer revenu seul à 1× au bord du direct (playheadReachedLiveEdge).
    private func reachedLiveEdge(_ reason: String) -> Bool {
        if #available(iOS 26.4, *) {
            return reason == AVPlayer.RateDidChangeReason.playheadReachedLiveEdge.rawValue
        }
        return false
    }

    /// Direct reculé exprès (barre, −10 s), loin du bord, avec une vitesse
    /// au-delà de 1× : la lecture accélère pour le rattraper.
    var liveCatchingUp: Bool {
        isLive && speed > 1 && latency.holdingBehind && !atLiveEdge && !liveCatchUpRefused
    }

    /// Rattrapage d'un direct reculé, comme sur YouTube : la vitesse retenue
    /// (2× au plus) jusqu'au bord, puis 1× et la tenue du direct reprend la
    /// main. Avant, la barre affichait « 2× » et le direct restait à 1×
    /// (retour d'un testeur, iOS 27). La tenue du direct ne passe que par des
    /// sauts : elle ne se bat pas avec cette vitesse.
    private func liveCatchUp() {
        guard isLive else { return }
        if liveCatchingUp {
            guard isPlaying, player.rate > 0 else { return }
            if !liveCatchUpActive {
                liveCatchUpActive = true
                resetRateCheck()
                liveCatchUpStarted += 1
                logger.info("LECTEUR", "Direct reculé : rattrapage en accéléré", String(format: "×%g", speed))
            }
            if abs(Double(player.rate) - speed) > 0.01 { player.rate = Float(speed) }
        } else if liveCatchUpActive {
            // Encore reculé exprès, vitesse au-delà de 1× : c'est le bord
            // (atLiveEdge) qui arrête le rattrapage.
            let reached = latency.holdingBehind && speed > 1 && !liveCatchUpRefused
            if reached { latency.hold(false) }
            endLiveCatchUp(announce: reached)
        }
    }

    /// Fin du rattrapage : retour à 1×. `announce` quand le bord est atteint
    /// en lisant (pas après « Direct », un choix de 1× ou un refus).
    private func endLiveCatchUp(announce: Bool) {
        guard liveCatchUpActive else { return }
        liveCatchUpActive = false
        if player.rate > 1 { player.rate = 1 }
        guard announce else { return }
        liveCaughtUp += 1
        logger.info("LECTEUR", "Direct rattrapé : vitesse normale", nil)
    }

    /// Enregistrement d'un direct en cours (pas de fin déclarée) lu près de
    /// son bord : en accéléré, on finit par le rattraper.
    private var nearRecordingEdge: Bool {
        guard !isLive, let item = player.currentItem, !item.duration.seconds.isFinite,
              endTime > 0 else { return false }
        return endTime - position < 20
    }

    /// Lecture assez loin du bord d'un enregistrement en cours (retour en
    /// arrière) pour y reprendre de la vitesse — écart avec `nearRecordingEdge`
    /// pour ne pas osciller —, ou enregistrement terminé entre-temps. Pas
    /// pendant un départ en attente : `position` y est encore celle d'avant.
    private var clearOfRecordingEdge: Bool {
        guard !isLive, let item = player.currentItem, endTime > 0, pendingSeek == nil else { return false }
        return item.duration.seconds.isFinite || endTime - position > 45
    }

    /// Vitesse imposée : elle devient la vitesse retenue (la vue la garde
    /// pour la lecture en cours), sinon re-choisir la vitesse affichée dans le
    /// menu ne ferait rien. `apply` faux quand la vitesse vient du lecteur : elle
    /// est adoptée telle quelle, la reposer arrondie au cran relancerait
    /// rateDidChange sans fin s'il maintient la sienne.
    private func force(speed v: Double, notice: String, why: String, apply: Bool = true) {
        // Plus rien à rendre ni à mesurer de la vitesse d'avant : l'appelant
        // qui ralentit au bord d'un enregistrement la remet de côté après.
        edgeHeldSpeed = nil
        resetRateCheck()
        speed = v
        player.defaultRate = Float(v)
        if apply, player.rate != 0, abs(Double(player.rate) - v) > 0.01 { player.rate = Float(v) }
        forcedSpeed = SpeedChange(value: v, notice: notice, id: (forcedSpeed?.id ?? 0) + 1)
        logger.info("LECTEUR", "Vitesse ramenée à " + String(format: "×%g", v), why)
        refreshNowPlaying(force: true)
        updateActivity()
    }

    // MARK: PiP
    func attachPiP(layer: AVPlayerLayer) {
        // Mode multitâche de LiveContainer : pas d'image dans l'image (elle n'y
        // marche pas) — ni bouton, ni départ en quittant l'app ou le lecteur.
        if HostEnvironment.pipBlocked { HostEnvironment.notePiPBlocked(); return }
        guard pip == nil, !tornDown, AVPictureInPictureController.isPictureInPictureSupported(),
              pipLayer == nil else { return }
        pipLayer = layer
        keepPiPForSetting()
        // Celui que « PiP en quittant le lecteur » et la mini-barre commandent.
        PlayerPiP.shared.register(self,
                                  start: { [weak self] in self?.startPiPOnLeave() ?? false },
                                  stop: { [weak self] in self?.stopPiPForPlayer() })
        // Appelé depuis makeUIView, en pleine mise à jour des vues : publier
        // tout de suite donnait « Publishing changes from within view
        // updates » (bouton PiP absent jusqu'au rendu suivant).
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.tornDown else { return }
            self.pipPossible = true
        }
    }

    /// Contrôleur PiP selon « Lecture en arrière-plan ». « Continuer » : créé
    /// d'avance, le PiP part seul en quittant l'app. « Audio uniquement » et
    /// « Pause » : aucun contrôleur tant qu'un PiP n'est pas demandé. AVKit en
    /// démarre un pour une image en plein écran ou sur toute la largeur, quoi
    /// que dise canStartPictureInPictureAutomaticallyFromInline ; le refermer
    /// aussitôt ne marchait pas non plus, l'app déjà en arrière-plan (vidéo du
    /// 26/12 : la fenêtre restait sur « Pause » ; sur « Audio uniquement »,
    /// elle se fermait après 2 s et la lecture s'arrêtait avec elle).
    private func keepPiPForSetting() {
        guard !tornDown else { return }
        if PlayerPiP.startsWithApp {
            makePiP()
            pip?.canStartPictureInPictureAutomaticallyFromInline = true
        } else if let pip, !pipActive, !pip.isPictureInPictureActive, pipReadyObs == nil {
            pip.delegate = nil
            self.pip = nil
        }
    }

    private func makePiP() {
        guard pip == nil, let pipLayer,
              let p = AVPictureInPictureController(playerLayer: pipLayer) else { return }
        p.delegate = self
        p.canStartPictureInPictureAutomaticallyFromInline = PlayerPiP.startsWithApp
        pip = p
    }

    /// PiP demandé exprès. Un contrôleur créé à l'instant n'est pas prêt tout
    /// de suite : le départ attend qu'AVKit le dise, 2 s au plus.
    private func startPiP() {
        guard !tornDown, pipReadyObs == nil else { return }
        if let pip { pip.startPictureInPicture(); return }
        makePiP()
        guard let pip else { PlayerPiP.shared.failed(); return }
        pipReadyObs = pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] p, _ in
            guard p.isPictureInPicturePossible else { return }
            DispatchQueue.main.async {
                guard let self, self.pipReadyObs != nil, self.pip === p else { return }
                self.pipReadyObs = nil
                p.startPictureInPicture()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self, weak pip] in
            guard let self, self.pipReadyObs != nil, self.pip === pip else { return }
            self.pipReadyObs = nil
            logger.warn("LECTEUR", "PiP impossible", "AVKit pas prêt après 2 s")
            self.keepPiPForSetting()
            PlayerPiP.shared.failed()
        }
    }

    func togglePiP() {
        if let pip, pip.isPictureInPictureActive { pip.stopPictureInPicture() }
        else { startPiP() }
    }

    /// Lecteur quitté avec « PiP en quittant le lecteur » (PlayerPiP) : PiP
    /// seulement pendant une lecture, et si AVKit le permet maintenant (couche
    /// à l'écran). false sinon : le lecteur se réduit comme avant. Contrôleur
    /// pas encore créé (keepPiPForSetting) : le départ suit, ou `failed`.
    func startPiPOnLeave() -> Bool {
        guard pipLayer != nil, !tornDown, !failed, isPlaying else { return false }
        if let pip, pip.isPictureInPictureActive || !pip.isPictureInPicturePossible { return false }
        logger.info("LECTEUR", "PiP demandé en quittant le lecteur", nil)
        startPiP()
        return true
    }

    /// Lecteur rouvert en grand (mini-barre, notification…) pendant un PiP :
    /// l'image revient dans le lecteur. Rien pendant un retour demandé par la
    /// fenêtre elle-même : AVKit s'en charge.
    func stopPiPForPlayer() {
        guard let pip, pip.isPictureInPictureActive, !restoringUI else { return }
        pip.stopPictureInPicture()
    }

    /// Session audio prise par le PiP (début) ou rendue (fin, démontage).
    private func holdSessionForPiP(_ on: Bool) {
        guard on != pipHoldsSession else { return }
        pipHoldsSession = on
        if on { PlaybackAudio.shared.claim(pipOwner) } else { PlaybackAudio.shared.release(pipOwner) }
    }

    /// Fin du PiP, rappelée par AVKit ou faite au démontage (une seule fois) :
    /// le chat peut de nouveau se couper, la session audio est rendue.
    private func pipEnded() {
        restoringUI = false
        guard pipActive else { return }
        pipActive = false
        PlayerFullscreen.isActive = false
        holdSessionForPiP(false)
        PlayerPiP.shared.ended(by: self)
        logger.info("LECTEUR", "PiP arrêté", nil)
    }

    /// Vue fermée (croix, mini-barre, autre vidéo, chat seul, autre
    /// lecteur) : toujours un démontage complet, PiP compris. Le PiP était
    /// laissé en place, mais le modèle partait avec la vue : son délégué ne
    /// recevait jamais la fin, `PlayerFullscreen.isActive` restait vrai — les
    /// chats ouverts ensuite ne coupaient plus ni IRC, ni PubSub, ni points —
    /// et la Live Activity restait sur l'écran verrouillé. Un PiP qu'on garde
    /// (lecteur réduit, autre onglet, app en arrière-plan) ne passe pas par
    /// ici : la vue reste en place.
    func teardown() {
        guard !tornDown else { return }
        tornDown = true
        if let pip, pip.isPictureInPictureActive { pip.stopPictureInPicture() }
        pipEnded()
        if let o = timeObs { player.removeTimeObserver(o); timeObs = nil }
        statusObs = nil
        timeControlObs = nil
        pendingSeek = nil
        pendingBehind = nil
        // Lecteur fermé : une fin d'interruption ne doit plus le relancer.
        interruptions = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        adBreaks.detach()
        pipReadyObs = nil
        pip = nil
        PlayerPiP.shared.unregister(self)
        holdSessionForPiP(false)
        if let o = spatialObs { NotificationCenter.default.removeObserver(o); spatialObs = nil }
        if let o = goLiveObs { NotificationCenter.default.removeObserver(o); goLiveObs = nil }
        if let o = rateObs { NotificationCenter.default.removeObserver(o); rateObs = nil }
        if let o = jumpObs { NotificationCenter.default.removeObserver(o); jumpObs = nil }
        if let o = failObs { NotificationCenter.default.removeObserver(o); failObs = nil }
        if let o = stallObs { NotificationCenter.default.removeObserver(o); stallObs = nil }
        for o in backgroundObs { NotificationCenter.default.removeObserver(o) }
        backgroundObs = []
        if let o = seekObs { NotificationCenter.default.removeObserver(o); seekObs = nil }
        mutedObs = nil
        clearNowPlaying()
    }

    deinit {
        if let o = timeObs { player.removeTimeObserver(o) }
        if let o = spatialObs { NotificationCenter.default.removeObserver(o) }
        if let o = goLiveObs { NotificationCenter.default.removeObserver(o) }
        if let o = rateObs { NotificationCenter.default.removeObserver(o) }
        if let o = jumpObs { NotificationCenter.default.removeObserver(o) }
        if let o = failObs { NotificationCenter.default.removeObserver(o) }
        if let o = stallObs { NotificationCenter.default.removeObserver(o) }
        for o in backgroundObs { NotificationCenter.default.removeObserver(o) }
        if let o = seekObs { NotificationCenter.default.removeObserver(o) }
        for (command, target) in remoteTargets { command.removeTarget(target) }
        // Libéré pendant un PiP (lecteur fermé sans démontage) : la session
        // n'est plus tenue par personne d'ici.
        if pipHoldsSession { PlaybackAudio.shared.release(pipOwner) }
        // Libéré sans démontage : ni drapeau du PiP resté vrai, ni « À
        // l'écoute » ni Live Activity orphelins. Un lecteur qui a pris la main
        // entre-temps garde les siens (le lien faible vers celui-ci vaut déjà
        // nil ; vers l'autre, non).
        guard !tornDown else { return }
        if pipActive {
            PlayerFullscreen.isActive = false
            // Lien faible vers ce lecteur déjà nul : la fenêtre n'est plus à
            // personne, sauf si un autre lecteur l'a prise entre-temps.
            PlayerPiP.shared.ended(by: nil)
        }
        if Self.nowPlayingOwner == nil {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            PlayerActivity.end()
        }
    }

    // MARK: Écran verrouillé / centre de contrôle
    /// Lecture, pause et sauts de ±10 s depuis l'écran verrouillé, le centre de
    /// contrôle ou des écouteurs ; position réglable sur une VOD.
    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        func add(_ command: MPRemoteCommand,
                 _ handler: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus) {
            command.isEnabled = true
            remoteTargets.append((command, command.addTarget(handler: handler)))
        }
        add(center.playCommand)  { [weak self] _ in self?.setPlaying(true, fromApp: false);  return .success }
        add(center.pauseCommand) { [weak self] _ in self?.setPlaying(false, fromApp: false); return .success }
        add(center.togglePlayPauseCommand) { [weak self] _ in
            guard let self else { return .success }
            self.setPlaying(!self.isPlaying, fromApp: false)
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.preferredIntervals  = [10]
        add(center.skipBackwardCommand) { [weak self] _ in self?.seekBy(-10); return .success }
        add(center.skipForwardCommand)  { [weak self] _ in self?.seekBy(10);  return .success }
        add(center.changePlaybackPositionCommand) { [weak self] event in
            guard let self, !self.isLive,
                  let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self.seek(to: e.positionTime)
            return .success
        }
    }

    /// Titre, chaîne et image : l'image est téléchargée une fois par adresse.
    func setNowPlaying(_ meta: NowPlayingMeta) {
        guard meta != nowPlaying else { return }
        let newArtwork = meta.artworkURL != nowPlaying.artworkURL
        nowPlaying = meta
        if newArtwork { loadArtwork(meta.artworkURL) }
        refreshNowPlaying(force: true)
        updateActivity()
    }

    /// Live Activity : mêmes infos, plus l'état de la lecture. PlayerActivity
    /// n'envoie que ce qui change à l'écran.
    private func updateActivity() {
        // Démonté : rien à montrer (une vue réapparue après coup relançait
        // sinon une Live Activity pour un lecteur arrêté).
        guard !tornDown else { return }
        activityDuration = isLive ? 0 : endTime
        PlayerActivity.update(nowPlaying, isLive: isLive, isPlaying: isPlaying,
                              position: position, duration: activityDuration,
                              rate: isLive ? 1 : speed)
    }

    private func loadArtwork(_ address: String?) {
        artworkTask?.cancel()
        artwork = nil
        guard let address, let url = URL(string: address) else { return }
        artworkTask = Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.tracedData(from: url),
                  let image = UIImage(data: data), !Task.isCancelled else { return }
            await MainActor.run {
                // Autre image demandée pendant le téléchargement (raid, autre
                // direct) : celle-ci arrive trop tard. Tester l'annulation
                // avant ce bloc laissait passer l'ancienne miniature.
                guard let self, self.nowPlaying.artworkURL == address else { return }
                self.artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                self.refreshNowPlaying(force: true)
            }
        }
    }

    /// iOS fait avancer seul le temps affiché à partir de la vitesse (celle de
    /// la VOD, pas toujours 1×) : on ne réécrit qu'aux changements d'état, et
    /// toutes les 5 s contre la dérive.
    ///
    /// Publié dès qu'un élément se lit, titre connu ou non : sans « À
    /// l'écoute », iOS ne tient pas l'app pour celle qui joue, et le Centre de
    /// contrôle (audio spatial compris) ne la règle pas.
    private func refreshNowPlaying(force: Bool = false) {
        guard player.currentItem != nil else { return }
        // Place laissée à une autre app (PlaybackYield) : rien n'est
        // republié tant que la lecture ne reprend pas.
        guard isPlaying || !PlaybackYield.nowPlayingYielded else { return }
        guard force || Date().timeIntervalSince(lastNowPlayingUpdate) > 5 else { return }
        lastNowPlayingUpdate = Date()
        Self.nowPlayingOwner = self
        let untitled = nowPlaying.title.isEmpty && nowPlaying.artist.isEmpty
        let rate = isLive ? 1.0 : speed
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: untitled ? "TwitchUnblock" : nowPlaying.title,
            MPMediaItemPropertyArtist: nowPlaying.artist,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? rate : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: rate,
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        // Un direct n'a pas de durée : l'écran verrouillé affiche « EN DIRECT »
        // sans barre de progression.
        if !isLive, endTime > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = endTime
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        NowPlayingApp.claim()
        MPRemoteCommandCenter.shared().changePlaybackPositionCommand.isEnabled = !isLive
    }

    private func clearNowPlaying() {
        for (command, target) in remoteTargets { command.removeTarget(target) }
        remoteTargets.removeAll()
        artworkTask?.cancel()
        // Un autre lecteur a déjà pris la main : on ne touche pas à ses infos.
        guard Self.nowPlayingOwner == nil || Self.nowPlayingOwner === self else { return }
        Self.nowPlayingOwner = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        // En arrière-plan (raid suivi, VOD suivante), l'activité reste pour
        // le lecteur suivant (voir PlayerActivity.playerRemoved).
        PlayerActivity.playerRemoved()
    }
}

extension ImmersivePlayerModel: AVPictureInPictureControllerDelegate {
    /// L'image part vers la fenêtre : le lecteur s'efface déjà (MainTabView),
    /// comme AVPlayerViewController. Il restait en grand, noir sous la
    /// vignette « lu en PiP », jusqu'à l'arrivée de l'image, puis filait vers
    /// le bas (fb_mx81145u).
    func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) {
        guard !tornDown else { return }
        onPiPWillStart()
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        logger.trace("LECTEUR", "PiP démarré")
        // Lecteur fermé pendant que le PiP démarrait : il n'a plus rien à
        // montrer, et ne doit rien retenir.
        guard !tornDown else { c.stopPictureInPicture(); return }
        pipActive = true
        restoringUI = false
        PlayerFullscreen.isActive = true   // garde l'IRC et les points actifs
        holdSessionForPiP(true)
        logger.info("LECTEUR", "PiP démarré", nil)
        PlayerPiP.shared.started(by: self)
        // Le lecteur se réduit (MainTabView) : il restait en grand et noir,
        // l'image partie dans la fenêtre, et il fallait le fermer à la main.
        onPiPStart()
    }

    func pictureInPictureController(_ c: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        logger.warn("LECTEUR", "PiP impossible", error.localizedDescription)
        PlayerPiP.shared.failed()
        DispatchQueue.main.async { [weak self] in self?.keepPiPForSetting() }
    }

    /// Bouton « agrandir » de la fenêtre, ou PiP arrêté pour rouvrir le
    /// lecteur : le lecteur revient en grand (MainTabView), puis AVKit y
    /// ramène l'image — le même AVPlayer, rien n'est rechargé. Sans ce
    /// rappel, l'image retournait dans le lecteur réduit, donc invisible : il
    /// fallait toucher la mini-barre.
    func pictureInPictureController(_ c: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        guard !tornDown else { completionHandler(false); return }
        // Fermée par l'app en arrière-plan : le lecteur reste réduit.
        if closingPiP { completionHandler(true); return }
        restoringUI = true
        logger.info("LECTEUR", "PiP : retour au lecteur", nil)
        onPiPRestore()
        // Le temps que le lecteur réapparaisse : AVKit anime alors la fenêtre
        // jusqu'à sa couche.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { completionHandler(true) }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        logger.trace("LECTEUR", "PiP arrêté")
        if closingPiP { pipClosedForBackground(); return }
        pipEnded()
        // Au tour suivant : le contrôleur n'est pas libéré sous son délégué.
        DispatchQueue.main.async { [weak self] in self?.keepPiPForSetting() }
    }
}

// MARK: – Lecteur immersif
struct ImmersivePlayer: View {
    let url: URL
    let isLive: Bool
    /// Autorise le rembobinage dans la fenêtre DVR du direct.
    let dvrEnabled: Bool
    let savedTime: Double
    /// Instant visé sur la barre avant la fenêtre du direct, à appliquer à
    /// l'enregistrement qui le remplace, même à 0:00 (MainTabView le garde :
    /// l'état local `archiveTarget` ne survit pas à une vue recréée).
    var startAt: Double? = nil
    /// iPhone Duo posé comme un ordinateur portable (pli horizontal), chat
    /// coupé ou absent : le cadre du pli dans la boîte du lecteur. L'image va
    /// au-dessus, les commandes de lecture en dessous (voir flexPanel).
    var flexFold: CGRect? = nil
    /// Mode flex avec un chat à montrer : allume ou coupe le chat (« Couper
    /// le chat »). Tuile du panneau quand il est coupé (flexFold), bouton de
    /// la barre du bas quand il est affiché sous le pli (flexFold nil).
    var onFlexChat: (() -> Void)? = nil
    /// Ce qui se lit, quelle que soit la qualité (« live:<chaîne> »,
    /// « vod:<id> »…) : une adresse qui change sans lui est un changement de
    /// qualité, et la lecture reste où elle en est.
    var contentID: String = ""
    let info: PlayerOverlayInfo
    /// Toucher le pseudo : page de la chaîne (nil = pas de chaîne connue).
    var onChannel: (() -> Void)? = nil
    /// Pseudo de la chaîne d'un direct : sa fiche montre « Les spectateurs de
    /// … regardent aussi » (nil hors direct).
    var liveChannel: String? = nil
    /// Direct choisi dans cette liste : ouvert une fois la fiche fermée.
    var onOpenLive: ((String) -> Void)? = nil

    /// Compte à rebours du minuteur de veille, nil s'il n'est pas armé.
    var sleepLabel: String? = nil
    /// Place du chat en paysage : colonne, superposé, ou replié.
    var chatMode: LandscapeChat = .column
    /// Orientation, fournie par le parent : lue sur UIApplication elle ne serait
    /// pas observable, et la vue ne se redessinerait pas à la rotation.
    var isLandscape: Bool = false
    /// Marge des barres de commande du côté du chat superposé : le calque
    /// occupe cette largeur, et les boutons doivent rester à côté.
    var controlsInset: CGFloat = 0
    /// Chat superposé à gauche (réglage « Chat posé sur l'image ») : la marge
    /// passe de ce côté.
    var controlsOnLeft: Bool = false
    /// Chat superposé sur la moitié haute ou basse seulement : seule la barre
    /// de ce côté s'écarte (nil : toute la hauteur, les deux barres).
    var controlsHalf: VerticalEdge? = nil
    private var controlsEdge: Edge.Set { controlsOnLeft ? .leading : .trailing }
    /// Décalage de ce qui se centre sur la partie visible de l'image.
    private var centerShift: CGFloat { controlsOnLeft ? controlsInset / 2 : -controlsInset / 2 }
    /// Marge d'une barre : celle que le chat couvre.
    private func barInset(_ bar: VerticalEdge) -> CGFloat {
        controlsHalf == nil || controlsHalf == bar ? controlsInset : 0
    }
    /// Écart des barres aux coins arrondis de l'écran, là où iOS ne réserve
    /// rien : un côté sans zone sûre alors que le haut (ou le bas, où la barre
    /// descend au bord en paysage) n'en a pas non plus. C'est l'iPhone Duo en
    /// plein écran, sa colonne d'état masquée : retour, titre, AirPlay,
    /// fermer, durée et boutons touchaient l'arrondi des coins. Un iPhone à
    /// encoche garde ses marges des côtés en paysage : rien n'y change.
    private var cornerPad: EdgeInsets {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return EdgeInsets() }
        let s = UIApplication.safeAreaInsets
        let topOpen = s.top < 1
        let bottomOpen = isLandscape || s.bottom < 1
        let leftOpen = s.left < 20
        let rightOpen = s.right < 20
        guard (topOpen || bottomOpen) && (leftOpen || rightOpen) else { return EdgeInsets() }
        return EdgeInsets(top: topOpen ? 8 : 0, leading: leftOpen ? 20 : 0,
                          bottom: bottomOpen ? 6 : 0, trailing: rightOpen ? 20 : 0)
    }
    /// Image verticale d'un direct, en portrait, chat posé dessus (comme
    /// « Affichage vertical » dans l'app de Twitch) : l'image remplit la
    /// boîte, et le double-tap ou le bouton Chat montre ou masque le chat.
    var verticalLayout: Bool = false
    /// Hauteur du chat posé sur le bas de l'image (image verticale) : les
    /// commandes remontent d'autant pour rester entièrement visibles.
    var controlsBottomInset: CGFloat = 0
    /// Recadrer pour remplir l'écran au lieu de laisser des bandes noires.
    /// Coupe le haut et le bas de l'image : c'est le compromis, d'où le réglage.
    var fillScreen: Bool = false
    /// Paysage : l'image va aussi sous les marges des côtés, rien ne l'y
    /// cachant (MainTabView décide : colonne d'état de l'iPhone Duo, marge
    /// du côté sans île). En portrait : iPhone Duo seulement, dont la colonne
    /// d'état prend une marge sur un côté.
    var sideBleed: Bool = false
    /// On regarde le DVR d'un direct : proposer d'y retourner.
    var canReturnToLive: Bool = false
    var onBackToLive: () -> Void = {}
    /// Début de la diffusion. Fourni avec `archiveAvailable`, il étale la barre
    /// sur tout le direct au lieu de la seule fenêtre rembobinable.
    var streamStartedAt: Date? = nil
    var archiveAvailable: Bool = false
    /// Chapitres de la VOD (changements de jeu) : repères et liste pour sauter.
    var chapters: [VodChapter] = []
    /// Passages dont Twitch a coupé le son (musique protégée), en orange sur la
    /// barre ; et nombre de segments dont l'app a pu remettre le son.
    var mutedRanges: [MutedRange] = []
    var unmutedCount: Int = 0
    /// VOD dont la piste audio est vide chez Twitch (VodSilence) : un avis le
    /// dit, jusqu'à sa croix (`onDismissSilent`).
    var silentVod = false
    var onDismissSilent: () -> Void = {}
    /// Rembobinage au-delà de la fenêtre DVR : le direct ne sait pas y aller,
    /// on bascule sur l'enregistrement à ce nombre de secondes du début.
    var onSeekToArchive: (Double) -> Void = { _ in }
    /// Multi-live et rembobinage, quand c'est possible : boutons de la barre
    /// du bas s'ils y sont mis (Réglages → Personnaliser).
    var onMultiLive: (() -> Void)? = nil
    var multiLiveOn = false
    var multiLiveFull = false
    var onRewind: (() -> Void)? = nil
    /// Direct en « Dual Format » : passer à son image verticale ou en revenir
    /// (bouton de la barre, seulement pour ces directs).
    var onVertical: (() -> Void)? = nil
    var verticalOn = false
    /// Titre, chaîne et image affichés sur l'écran verrouillé.
    var nowPlaying = NowPlayingMeta()
    /// Vitesse voulue hors direct : celle des VODs, retenue (store.vodSpeed),
    /// ou celle du clip en cours. Ignorée en direct.
    var speed: Double = 1
    /// Vitesse imposée par le lecteur (refus, AirPlay, bord du DVR) : le parent
    /// la garde pour la lecture en cours (MainTabView.forcedVodSpeed).
    var onSpeedChange: (Double) -> Void = { _ in }
    /// Loin du bord d'un enregistrement en cours (retour en arrière) : la
    /// vitesse d'avant le retour à 1×, que le parent rend si celle de la
    /// lecture est encore imposée.
    var onSpeedRestore: (Double) -> Void = { _ in }
    /// Annonce brève au lancement (direct servi par le compte, sans pub).
    var notice: String? = nil
    /// Qualité audio du contenu, pour le son seul en arrière-plan (réglage
    /// « Lecture en arrière-plan ») ; nil si le réglage ne la demande pas.
    var backgroundAudioURL: URL? = nil
    /// Archive d'un direct : début de la diffusion, pour l'heure réelle de
    /// l'instant lu (« 22:15 ») à côté de la position.
    var vodStartedAt: Date? = nil

    var onProgress: (Double) -> Void = { _ in }
    var onLatency:  (Double?) -> Void = { _ in }
    var onBehind:   (Double?) -> Void = { _ in }
    /// Lecture en cours ou non (pause, échec) : le parent n'empêche la mise
    /// en veille de l'écran que pendant la lecture.
    var onPlaying:  (Bool) -> Void = { _ in }
    /// Glissé vers le bas en cours (décalage en points, 0 = relâché sans
    /// réduire) : le parent fait suivre le lecteur au doigt.
    var onPull:     (CGFloat) -> Void = { _ in }
    /// Doigt levé : distance glissée et distance projetée (élan). Le parent
    /// décide de réduire ou de remettre le lecteur en place.
    var onPullEnd:  (CGFloat, CGFloat) -> Void = { _, _ in }
    var onReduce:   () -> Void = {}
    var onClose:    () -> Void = {}
    var onMenu:     () -> Void = {}
    var onRefresh:  () -> Void = {}
    var onToggleChat: () -> Void = {}
    /// Direct en paysage : le double-tap affiche ou masque le chat ; rend le
    /// nouvel état, pour le bandeau.
    var onToggleChatVisibility: () -> LandscapeChat = { .hidden }
    var onSleep:    () -> Void = {}
    /// Pause pub à l'écran (secondes restantes, nil hors pause), et lecture
    /// arrêtée sur une erreur (après les relances) : le parent bascule de
    /// source (qualités supérieures sans abonnement, MainTabView).
    var onAdBreak:  (Int?) -> Void = { _ in }
    /// Vrai : refus du serveur sur une VOD (ImmersivePlayerModel.failureRefused).
    var onFailed:   (Bool) -> Void = { _ in }
    /// Faux juste avant la réduction en mini-barre, sous iOS 16 seulement
    /// (MainTabView.hidePlayer) : le lecteur retire ses commandes pendant
    /// qu'il est encore visible et immobile.
    var isPresented: Bool = true

    @EnvironmentObject private var store: AppStore
    @StateObject private var model: ImmersivePlayerModel
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>? = nil
    /// iOS a refusé de tourner l'écran (app en fenêtre : écran intérieur de
    /// l'iPhone Duo) : le bouton de rotation disparaît pour cette lecture.
    @State private var rotationRefused = false
    /// Touchers sur l'image (voir `tap`) : le précédent, l'état des commandes
    /// avant lui, et une série de doubles-tapes en cours.
    @State private var lastTapAt = Date.distantPast
    @State private var lastTapZone: TapZone? = nil
    /// Appui long sur l'image (2× tant que le doigt reste posé) : le doigt
    /// tenu, revenu seul à faux à la fin du geste, même interrompu (appel,
    /// Centre de contrôle) ; l'appui accepté par le modèle ; sa fin, pour que
    /// le doigt levé ne compte pas comme un toucher.
    @GestureState private var boostTouch = false
    @State private var boostStarted = false
    @State private var boostEndedAt = Date.distantPast
    @State private var controlsBeforeTap = true
    @State private var tapStreak = false
    @State private var dragging  = false
    @State private var dragValue: Double = 0
    /// Bornes gelées le temps d'un glissement. En direct, `endTime` et la durée
    /// écoulée avancent deux fois par seconde : la plage du `Slider` changeait
    /// sous le doigt, le curseur sautait et le geste était perdu — il fallait
    /// re-balayer. Le repère est donc figé à la prise, et le saut calculé
    /// dessus à la relâche.
    @State private var dragSpan: BroadcastSpan? = nil
    @State private var dragBounds: ClosedRange<Double>? = nil
    @State private var seekFlash: String? = nil
    /// Effacement prévu du bandeau fugace : un seul à la fois.
    @State private var flashTask: Task<Void, Never>? = nil
    /// Contenu chargé dans le modèle (voir `contentID`).
    @State private var shownContent = ""
    /// Instant visé avant la fenêtre du direct (barre « toute la diffusion »),
    /// appliqué tel quel à l'enregistrement quand il arrive. Passé par la
    /// seule progression enregistrée, un instant proche du début était ignoré
    /// (sous 5 s) : l'enregistrement en cours partait de son bord, le présent.
    @State private var archiveTarget: Double? = nil
    /// Secondes cumulées des doubles-tapes rapprochés, pour afficher « +30 s »
    /// au troisième plutôt que trois fois « +10 s » sans savoir où l'on est.
    @State private var seekTotal: Double = 0
    @State private var seekResetTask: Task<Void, Never>? = nil
    /// Liste des chapitres ouverte (feuille : ne se referme pas toute seule).
    @State private var showChapters = false
    /// Fiche du direct ou de la VOD (titre en entier, catégorie…), ouverte en
    /// touchant le titre ; « Voir la chaîne » l'ouvre une fois la fiche fermée.
    @State private var showInfo = false
    @State private var channelAfterInfo = false
    /// @pseudo touché dans le titre de la fiche : sa chaîne s'ouvre une fois
    /// la fiche fermée, comme « Voir la chaîne ».
    @State private var mentionAfterInfo: String? = nil
    /// Direct touché dans « Regardent aussi » : ouvert une fois la fiche fermée.
    @State private var liveAfterInfo: String? = nil
    /// Largeur de la bulle du temps visé, mesurée : elle la garde dans la barre
    /// près des bords.
    @State private var bubbleWidth: CGFloat = 0
    /// Zoom à deux doigts sur l'image (1 = taille normale) et décalage de
    /// l'image agrandie. `panBase` : décalage d'avant le glissé à un doigt en
    /// cours, qui s'y ajoute.
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var panBase: CGSize = .zero
    @State private var surfaceSize: CGSize = .zero
    /// Doigts posés sur l'image et pincement en cours (voir PinchFocus) :
    /// le zoom part du point entre les doigts.
    @State private var pinch = PinchFocus()
    /// Glissé vers le bas pour réduire le lecteur : décidé au début du geste
    /// (nil tant qu'on ne sait pas si le doigt descend ou va de côté).
    @State private var pulling: Bool? = nil
    /// Glissé vers le haut en cours : plein écran au doigt levé (canRise).
    @State private var rising = false
    /// Vrai pendant le geste. Revient seul à faux quand le geste s'arrête,
    /// y compris interrompu (Centre de contrôle, appel) — cas où onEnded
    /// n'est jamais appelé et où le lecteur restait décalé.
    @GestureState private var panActive = false
    /// Zoom à deux doigts en cours : il prime sur le glissé vers le bas.
    /// Revient seul à faux, même si le geste est interrompu (Centre de
    /// contrôle, appel) : remis à faux dans onEnded seulement, il bloquait
    /// ensuite le glissé vers le bas.
    @GestureState private var pinching = false
    /// Volume et luminosité au doigt (PlayerSwipes.swift) : le glissé en
    /// cours sur un côté de l'image, l'indicateur affiché (son niveau vit
    /// dans `swipeLevel`, observé par lui seul), le cadre de la boîte dans
    /// l'écran, et l'effacement prévu de l'indicateur.
    @State private var swipeAdjust: PlayerSwipeAdjust? = nil
    @State private var swipeShown = false
    @State private var swipeLevel = PlayerSwipeLevel()
    @State private var swipeArea = PlayerSwipeArea()
    @State private var swipeHideTask: Task<Void, Never>? = nil
    /// Relance prévue au retour du réseau (une seule à la fois).
    @State private var networkRetry: Task<Void, Never>? = nil

    init(url: URL, isLive: Bool, dvrEnabled: Bool, savedTime: Double,
         startAt: Double? = nil,
         flexFold: CGRect? = nil,
         onFlexChat: (() -> Void)? = nil,
         contentID: String = "",
         info: PlayerOverlayInfo,
         onChannel: (() -> Void)? = nil,
         liveChannel: String? = nil,
         onOpenLive: ((String) -> Void)? = nil,
         sleepLabel: String? = nil,
         chatMode: LandscapeChat = .column,
         isLandscape: Bool = false,
         controlsInset: CGFloat = 0,
         controlsOnLeft: Bool = false,
         controlsHalf: VerticalEdge? = nil,
         verticalLayout: Bool = false,
         controlsBottomInset: CGFloat = 0,
         fillScreen: Bool = false,
         sideBleed: Bool = false,
         canReturnToLive: Bool = false,
         streamStartedAt: Date? = nil,
         archiveAvailable: Bool = false,
         chapters: [VodChapter] = [],
         mutedRanges: [MutedRange] = [],
         unmutedCount: Int = 0,
         silentVod: Bool = false,
         onDismissSilent: @escaping () -> Void = {},
         nowPlaying: NowPlayingMeta = NowPlayingMeta(),
         speed: Double = 1,
         onSpeedChange: @escaping (Double) -> Void = { _ in },
         onSpeedRestore: @escaping (Double) -> Void = { _ in },
         notice: String? = nil,
         backgroundAudioURL: URL? = nil,
         vodStartedAt: Date? = nil,
         onProgress: @escaping (Double) -> Void = { _ in },
         onLatency:  @escaping (Double?) -> Void = { _ in },
         onBehind:   @escaping (Double?) -> Void = { _ in },
         onPlaying:  @escaping (Bool) -> Void = { _ in },
         onPull:     @escaping (CGFloat) -> Void = { _ in },
         onPullEnd:  @escaping (CGFloat, CGFloat) -> Void = { _, _ in },
         onReduce:   @escaping () -> Void = {},
         onClose:    @escaping () -> Void = {},
         onMenu:     @escaping () -> Void = {},
         onRefresh:  @escaping () -> Void = {},
         onToggleChat: @escaping () -> Void = {},
         onToggleChatVisibility: @escaping () -> LandscapeChat = { .hidden },
         onSleep:    @escaping () -> Void = {},
         onBackToLive: @escaping () -> Void = {},
         onSeekToArchive: @escaping (Double) -> Void = { _ in },
         onMultiLive: (() -> Void)? = nil,
         multiLiveOn: Bool = false,
         multiLiveFull: Bool = false,
         onRewind: (() -> Void)? = nil,
         onVertical: (() -> Void)? = nil,
         verticalOn: Bool = false,
         onAdBreak: @escaping (Int?) -> Void = { _ in },
         onFailed: @escaping (Bool) -> Void = { _ in },
         onPiPWillStart: @escaping () -> Void = {},
         onPiPStart: @escaping () -> Void = {},
         onPiPRestore: @escaping () -> Void = {},
         isPresented: Bool = true) {
        self.url = url; self.isLive = isLive; self.dvrEnabled = dvrEnabled
        self.savedTime = savedTime; self.contentID = contentID
        self.startAt = startAt; self.flexFold = flexFold; self.onFlexChat = onFlexChat
        self.info = info; self.onChannel = onChannel
        self.liveChannel = liveChannel; self.onOpenLive = onOpenLive
        self.onProgress = onProgress; self.onLatency = onLatency
        self.onBehind = onBehind; self.onPlaying = onPlaying
        self.onPull = onPull; self.onPullEnd = onPullEnd
        self.sleepLabel = sleepLabel; self.chatMode = chatMode
        self.isLandscape = isLandscape; self.controlsInset = controlsInset
        self.controlsOnLeft = controlsOnLeft; self.controlsHalf = controlsHalf
        self.verticalLayout = verticalLayout; self.controlsBottomInset = controlsBottomInset
        self.fillScreen = fillScreen; self.canReturnToLive = canReturnToLive
        self.sideBleed = sideBleed
        self.streamStartedAt = streamStartedAt; self.archiveAvailable = archiveAvailable
        self.chapters = chapters; self.nowPlaying = nowPlaying
        self.speed = speed; self.onSpeedChange = onSpeedChange; self.notice = notice
        self.backgroundAudioURL = backgroundAudioURL
        self.vodStartedAt = vodStartedAt
        self.onSpeedRestore = onSpeedRestore
        self.mutedRanges = mutedRanges; self.unmutedCount = unmutedCount
        self.silentVod = silentVod; self.onDismissSilent = onDismissSilent
        self.onReduce = onReduce; self.onClose = onClose
        self.onMenu = onMenu; self.onRefresh = onRefresh
        self.onToggleChat = onToggleChat; self.onSleep = onSleep
        self.onToggleChatVisibility = onToggleChatVisibility
        self.onBackToLive = onBackToLive; self.onSeekToArchive = onSeekToArchive
        self.onMultiLive = onMultiLive; self.multiLiveOn = multiLiveOn
        self.multiLiveFull = multiLiveFull; self.onRewind = onRewind
        self.onVertical = onVertical; self.verticalOn = verticalOn
        self.onAdBreak = onAdBreak; self.onFailed = onFailed
        self.isPresented = isPresented
        // PiP : démarré, le parent réduit le lecteur ; agrandi depuis la
        // fenêtre, il le rend en grand. Rappels du modèle (délégué d'AVKit).
        _model = StateObject(wrappedValue: ImmersivePlayerModel(
            url: url, isLive: isLive, savedTime: savedTime, startAt: startAt,
            onProgress: onProgress, onLatency: onLatency, onBehind: onBehind,
            onPiPWillStart: onPiPWillStart, onPiPStart: onPiPStart, onPiPRestore: onPiPRestore))
    }

    /// Un direct sans DVR n'est pas rembobinable : la barre reste décorative.
    private var canScrub: Bool { !isLive || dvrEnabled }

    /// Le recadrage est réservé au paysage. En portrait la boîte fait déjà
    /// 16:9, comme l'image : il n'y a rien à remplir, et agrandir ne faisait
    /// que couper les côtés. Sauf l'image verticale, qui remplit l'écran comme
    /// dans l'app de Twitch (le streamer la compose pour : un peu des côtés
    /// coupé sur les téléphones plus allongés que du 9:16).
    private var croppingFill: Bool { (fillScreen && isLandscape) || verticalLayout }

    /// Repères de la barre « toute la diffusion », en secondes depuis le début.
    /// Tout est exprimé par rapport à l'horloge réelle : la base de temps HLS
    /// d'un direct ne commence pas au début de la diffusion, et celle de
    /// l'enregistrement, si, — l'heure est le seul repère commun aux deux.
    private struct BroadcastSpan {
        let total: Double        // durée écoulée depuis le début
        let current: Double      // position lue, en secondes depuis le début
        let playhead: Double     // la même, dans la base de temps du flux
        let windowStart: Double  // bornes de ce que le flux sait rembobiner
        let windowEnd: Double
    }

    private var broadcastSpan: BroadcastSpan? {
        guard isLive, archiveAvailable, canScrub,
              let start = streamStartedAt,
              let now   = model.currentDate,
              model.endTime > model.startTime else { return nil }

        let total   = Date().timeIntervalSince(start)
        let current = now.timeIntervalSince(start)
        guard total > 60, current >= 0, current <= total + 60 else { return nil }

        return BroadcastSpan(
            total: total,
            current: min(current, total),
            playhead: model.position,
            windowStart: max(0, current - (model.position - model.startTime)),
            windowEnd:   min(total, current + (model.endTime - model.position))
        )
    }

    /// Rembobinage sur la barre complète : dans la fenêtre du flux on cherche
    /// normalement, avant elle on passe la main à l'enregistrement. Au bout de
    /// la barre (aimanté sur quelques secondes) : le direct, comme le bouton
    /// « Direct ». La fenêtre s'arrête avant la fin de la barre (délai de
    /// publication de Twitch), et ramener le curseur à droite ouvrait la VOD
    /// en cours à sa fin.
    /// Les premières secondes de la fenêtre (liveWindowMargin) vont aussi à
    /// l'enregistrement, qui a l'instant exact : le direct n'y tient pas (il
    /// en sort et repart au bord), et 0:00 tombait dans la fenêtre quand
    /// celle-ci remontait jusqu'au début de la diffusion (retour du 21/12).
    private func seekBroadcast(to target: Double, span: BroadcastSpan) {
        if target >= span.windowEnd - 3 {
            model.goLive()
        } else if target >= span.windowStart + ImmersivePlayerModel.liveWindowMargin {
            // `span.playhead`, pas `model.position` : le repère est celui de la
            // prise du curseur. La lecture a continué pendant le glissement, et
            // s'appuyer sur la position courante décalait l'arrivée d'autant.
            model.seek(to: span.playhead + (target - span.current))
        } else {
            logger.info("LECTEUR", "Rembobinage hors fenêtre DVR",
                        String(format: "→ %.0f s depuis le début", target))
            archiveTarget = target
            onSeekToArchive(target)
        }
    }

    /// Mode flex (iPhone Duo posé comme un ordinateur portable, chat coupé
    /// ou absent) : l'image et ses commandes au-dessus du pli, la lecture en
    /// dessous (flexPanel). Hors de ce mode, la même pile n'a qu'une part,
    /// qui prend tout : le lecteur et sa couche vidéo ne sont jamais recréés
    /// quand on plie ou déplie (le PiP reste branché sur la même couche).
    var body: some View {
        VStack(spacing: 0) {
            playerContent
                .frame(height: flexFold.map { max($0.minY, 0) })
            if let fold = flexFold {
                Color.clear.frame(height: fold.height)
                flexPanel
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.black)
    }

    /// Fond flou à la place des bandes noires (réglage, coupé d'office) : pas
    /// en image dans l'image. Le mode économie d'énergie et l'absence de
    /// bandes sont vus par la surface elle-même (PlayerLayerUIView).
    private var blurBackdrop: Bool { store.blurBars && !model.pipActive }

    private var playerContent: some View {
        ZStack {
            // Surface vidéo, agrandie et déplacée par le zoom à deux doigts.
            // Rognée à sa propre boîte : agrandie, l'image débordait sinon sur
            // le chat en portrait. Cette boîte ignore déjà la zone sûre en
            // paysage (plus bas) : « remplir l'écran » n'y perd rien.
            ZoomedVideoSurface(player: model.player, fill: croppingFill, blur: blurBackdrop,
                               zoom: zoom, pan: pan,
                               pinch: pinch,
                               onLayer: { model.attachPiP(layer: $0) },
                               onSize: { size in
                                   surfaceSize = size
                                   pan = clampedPan(pan)
                                   panBase = pan
                               },
                               onScroll: scrollPan)
            // En paysage la surface va jusqu'en haut et en bas de l'écran
            // (indicateur d'accueil compris) : l'image reste centrée sur l'écran
            // réel. Sur les côtés, elle s'arrête à la zone sûre quand l'île (ou
            // l'encoche) tomberait sur elle : une image plus étroite que l'écran
            // (chat en colonne) passait dessous. Sinon (`sideBleed`) elle va
            // aussi jusqu'aux bords, centrée sur l'écran entier : colonne d'état
            // de l'iPhone Duo, marge du côté sans île. « Remplir l'écran » va
            // toujours jusqu'aux bords, île comprise.
            //
            // En portrait, jamais vers le haut ou le bas : la boîte est déjà en
            // 16:9, déborder ne faisait que la rendre plus haute que large et
            // rogner les côtés. Sur les côtés, l'iPhone Duo seul (`sideBleed`).
            .ignoresSafeArea(isLandscape || sideBleed ? SafeAreaRegions.all : [],
                             edges: !isLandscape ? .horizontal
                                 : !croppingFill && !sideBleed ? .vertical : .all)

            // Double-tap ±10 s en VOD. En direct : en paysage, le double-tap
            // affiche ou masque le chat, et le bouton « Direct » des commandes
            // ramène au bord après une pause ou un retard. Avec le réglage
            // « Double appui en direct : ±10 s » (liveDoubleTapSeek), ±10 s
            // aussi, dans la fenêtre du direct (seek s'arrête avant le bord).
            // Toujours une zone : elle porte aussi l'appui long (2×).
            tapZones

            // Appui long en cours : « 2× » en haut de l'image, comme YouTube.
            if model.boostFrom != nil {
                HStack(spacing: 6) {
                    Text("2×").font(.system(size: 15, weight: .bold))
                    Image(systemName: "forward.fill").font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Color.black.opacity(0.6))
                .clipShape(Capsule())
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, TSpace.md)
                .padding(controlsEdge, controlsInset)
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            if let flash = seekFlash {
                Text(flash)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Color.black.opacity(0.6))
                    .clipShape(Capsule())
                    // Centré sur la partie visible de l'image, comme ▶ dont il
                    // prend la place (chat superposé) ; un long message se
                    // replie dans cette largeur au lieu de passer sous le chat.
                    .padding(controlsEdge, controlsInset)
                    .padding(.bottom, controlsBottomInset)
                    .transition(.opacity)
            }

            if showControls { controls }

            // Volume ou luminosité réglés au doigt : l'indicateur, centré sur
            // la partie visible de l'image (à la place de ▶).
            if swipeShown {
                PlayerSwipeHUD(state: swipeLevel)
                    .offset(x: centerShift, y: -controlsBottomInset / 2)
                    .transition(.opacity)
            }

            // Lecture arrêtée sur une erreur : on le dit, avec de quoi relancer
            // (le lecteur relit alors les liens). Visible commandes masquées.
            if model.failed { failureCard }

            // VOD sans son chez Twitch (piste audio vide, toute la VOD) : on le
            // dit, sinon on croit à une panne ; la croix le ferme.
            if silentVod && !isLive {
                silentNotice
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, showControls ? 58 : TSpace.sm)
                    .padding(controlsEdge, controlsInset)
                    .transition(.opacity)
            } else if let muted = currentMuted {
                // Passage dont Twitch a coupé le son : on le dit (sinon on
                // croit à une panne) et on propose de le sauter.
                mutedNotice(muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, showControls ? 58 : TSpace.sm)
                    .padding(controlsEdge, controlsInset)
                    .transition(.opacity)
            }

            // Pause pub de la chaîne (direct) : on dit ce qu'est cet écran et
            // quand le direct revient ; le son est coupé pendant ce temps.
            AdBreakBanner(watcher: model.adBreaks)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, showControls ? 58 : TSpace.sm)
                .padding(.horizontal, TSpace.md)
                .padding(controlsEdge, controlsInset)
        }
        // La boîte est fixée par le parent (16:9 en portrait, toute la colonne en
        // paysage) : ici on remplit ce qu'on nous donne, sans jamais dériver la
        // taille des contrôles. PlayerLayerGeometry garde les proportions de
        // l'image réellement affichée, y compris pendant un GAP publicitaire.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        // Volume et luminosité au doigt : le cadre de la boîte dans l'écran
        // (côtés du geste), relevé sans rien redessiner, et le curseur caché
        // du volume d'iOS. Seulement quand le réglage peut servir.
        .overlay {
            if swipesOn {
                GeometryReader { geo in
                    SystemVolumeHost()
                        .frame(width: 1, height: 1)
                        .onAppear { swipeArea.frame = geo.frame(in: .global) }
                        .onChange(of: geo.frame(in: .global)) { swipeArea.frame = $0 }
                }
                .allowsHitTesting(false)
            }
        }
        // Pas de `clipped()` : il rognerait précisément le débordement que
        // « remplir l'écran » vient de demander. AVPlayerLayer borne déjà son
        // image à ses propres limites, y compris en `resizeAspectFill`.
        .contentShape(Rectangle())
        .onTapGesture { tap(.plain) }
        // Zoom à deux doigts, comme sur l'app Twitch : il part du point entre
        // les doigts, qui déplacent aussi l'image ; une fois agrandie, elle
        // se déplace au doigt. À taille normale, glisser vers le bas réduit
        // le lecteur, comme la flèche en haut à gauche.
        .simultaneousGesture(zoomGesture)
        // Simultané : le glissé suit le doigt dès le premier point, sans
        // attendre que le toucher (commandes, ±10 s) renonce.
        .simultaneousGesture(panGesture)
        // Appui long : 2× le temps que le doigt reste posé.
        .onChange(of: boostTouch) { held in held ? startBoost() : stopBoost() }
        // Geste interrompu en plein glissé : le lecteur reprend sa place.
        .onChange(of: panActive) { active in
            if !active {
                if pulling == true { onPull(0) }
                pulling = nil
                rising = false
                PlayerPull.noteEnd()
                pinch.drag = .zero
                // Volume ou luminosité : la valeur atteinte reste.
                endSwipe()
                // Pincement interrompu avec lui (Centre de contrôle, appel) :
                // sans onEnded, il se termine ici.
                if pinch.start != nil, !pinching { finishPinch(showScale: false) }
            }
        }
        // Changement de source (direct ↔ enregistrement) : la position voulue
        // et la nature du flux doivent suivre. Sans elles, basculer sur
        // l'enregistrement rouvrait la VOD à 0:00 — il fallait re-balayer la
        // barre — et le modèle continuait de se croire en direct.
        // Même contenu, autre qualité : la lecture reste où elle en est
        // (voir switchQuality).
        .onChange(of: url) { newURL in
            if !contentID.isEmpty, contentID == shownContent, isLive == model.isLive {
                model.switchQuality(to: newURL)
                return
            }
            shownContent = contentID
            let wasLive = model.isLive
            if wasLive, !isLive, let target = archiveTarget ?? startAt {
                // Instant visé sur la barre : même au tout début.
                model.load(url: newURL, seek: target, isLive: false, exact: true)
            } else {
                model.load(url: newURL, seek: savedTime, isLive: isLive, resume: true)
            }
            archiveTarget = nil
            // Bascule sur l'enregistrement : la vitesse retenue s'y applique.
            // Pas à un changement de qualité ou de source d'une VOD.
            if wasLive, !isLive, model.speed != 1 { flash(speedFlash) }
        }
        // La boîte change du tout au tout : on repart de l'image entière.
        .onChange(of: isLandscape) { _ in resetZoom() }
        // Réduction sous iOS 16 : les commandes partent sur-le-champ, sans
        // fondu, lecteur encore visible, et rien ne les masquera plus tard
        // dans le lecteur réduit. La barre de progression (un UISlider)
        // présente pendant la réduction restait dessinée par-dessus l'app
        // (photo du retour fb_mw3h29pt) ; retirée en même temps, l'app ne
        // répondait plus aux touchers.
        .onChange(of: isPresented) { shown in
            guard !shown else { return }
            hideTask?.cancel()
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { showControls = false }
        }
        .onAppear {
            shownContent = contentID
            // Sans condition : le modèle sait s'il lit un direct (la tenue du
            // bord ne joue qu'en direct). Fixé à faux par une vue ouverte sur
            // l'enregistrement, il le restait au retour au direct.
            model.lowLatency = store.lowLatency
            model.backgroundAudioURL = backgroundAudioURL
            model.setNowPlaying(nowPlaying)
            // L'élément se charge encore : rien n'a joué à 1×. Une vitesse
            // retenue est annoncée, elle ne doit pas surprendre.
            model.setSpeed(speed)
            if !isLive, model.speed != 1 { flash(speedFlash, duration: 1_500_000_000) }
            if let notice { flash(notice, duration: 2_500_000_000) }
            scheduleAutoHide()
            onPlaying(model.isPlaying)
        }
        .onChange(of: model.isPlaying) { onPlaying($0) }
        // Qualités supérieures sans abonnement : le parent bascule de source
        // pendant les pauses pub, ou si le flux du compte ne joue pas — pas
        // après une pause voulue : la bascule relancerait la lecture, avec le
        // son ; la carte « Réessayer » reste, comme sur les autres sources.
        .onReceive(model.adBreaks.$remaining) { onAdBreak($0) }
        .onChange(of: model.failed) { if $0, !model.pausedByUser { onFailed(model.failureRefused) } }
        .onChange(of: notice) { n in
            if let n { flash(n, duration: 2_500_000_000) }
        }
        // Vitesse choisie dans le menu ⋯. Égale à celle du modèle : c'est la
        // réécriture d'une vitesse imposée, déjà annoncée.
        .onChange(of: speed) { v in
            let echo = VodSpeed.nearest(v) == model.speed
            model.setSpeed(v, chosen: !echo)
            if !echo, !isLive || model.liveCatchingUp { flash(speedFlash) }
        }
        // Direct reculé lu en accéléré, puis bord rattrapé (liveCatchUp).
        // Pas pendant un appui long : « 2× » est déjà affiché.
        .onChange(of: model.liveCatchUpStarted) { _ in
            if model.boostFrom == nil { flash(speedFlash) }
        }
        .onChange(of: model.liveCaughtUp) { _ in
            flash(store.t("speed_caught_up"), duration: 2_500_000_000)
        }
        .onChange(of: model.forcedSpeed) { change in
            guard let change else { return }
            onSpeedChange(change.value)
            flash(store.t(change.notice), duration: 2_500_000_000)
        }
        // Retour en arrière loin du bord d'un enregistrement en cours : la
        // vitesse d'avant revient (annoncée par le changement de `speed`).
        .onChange(of: model.edgeRelease) { release in
            guard let release else { return }
            onSpeedRestore(release.value)
        }
        .onChange(of: nowPlaying) { model.setNowPlaying($0) }
        .onChange(of: backgroundAudioURL) { model.backgroundAudioURL = $0 }
        // Son rétabli sur des passages coupés : on le signale une fois.
        .onChange(of: unmutedCount) { n in
            if n > 0 { flash(store.t("vod_unmuted"), duration: 2_500_000_000) }
        }
        .animation(.easeInOut(duration: 0.2), value: currentMuted)
        .onChange(of: store.lowLatency) { model.lowLatency = $0 }
        // Réseau revenu après une coupure : une lecture arrêtée (carte
        // « Réessayer ») repart seule, une fois, 2 s plus tard — le temps que
        // la connexion s'établisse. Rien si elle n'était pas en échec, ni si
        // elle était en pause : la relance la remettrait en route, avec le son,
        // sans geste de l'utilisateur (la carte « Réessayer » reste).
        .onReceive(NotificationCenter.default.publisher(for: .tuNetworkRestored)) { _ in
            guard model.failed, !model.pausedByUser, networkRetry == nil else { return }
            networkRetry = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                networkRetry = nil
                guard !Task.isCancelled, model.failed, !model.pausedByUser else { return }
                logger.info("LECTEUR", "Réseau revenu : relance de la lecture", nil)
                onRefresh()
            }
        }
        .onDisappear {
            hideTask?.cancel()
            flashTask?.cancel()
            networkRetry?.cancel()
            // Retirée en plein glissé (relance, rotation) : ni onEnded ni fin
            // du geste, la garde des boutons ne doit pas rester levée.
            if pulling != nil { PlayerPull.noteEnd() }
            // Ni le réglage du volume en cours (le curseur d'iOS se recache).
            endSwipe()
            swipeHideTask?.cancel()
            // Pas de retour au portrait ici : la vue disparaît aussi à chaque
            // relance (⟳, « Réessayer », raid suivi, VOD suivante), et le
            // lecteur suivant s'ouvrait en portrait malgré le paysage forcé.
            // La fermeture, la réduction et le chat seul s'en chargent
            // (MainTabView).
            // Toujours démonté, PiP compris : la vue ne disparaît que quand
            // on ferme le lecteur ou qu'on passe à autre chose (voir
            // ImmersivePlayerModel.teardown). Réduit ou en arrière-plan, elle
            // reste en place et le PiP continue.
            model.teardown()
        }
        // Attachée à la racine : la feuille reste ouverte même quand les
        // commandes se masquent (un Menu dans la barre se refermait avec elle).
        .sheet(isPresented: $showChapters, onDismiss: { scheduleAutoHide() }) {
            chaptersSheet
        }
        .sheet(isPresented: $showInfo, onDismiss: {
            let openChannel = channelAfterInfo
            let mention = mentionAfterInfo
            let live = liveAfterInfo
            channelAfterInfo = false
            mentionAfterInfo = nil
            liveAfterInfo = nil
            if let live { onOpenLive?(live) }
            else if let mention { store.openChannelPage(mention) }
            else if openChannel { onChannel?() } else { scheduleAutoHide() }
        }) {
            infoSheet
        }
    }

    // ── Fiche : le titre en entier (coupé dans la barre du haut) ──────
    @ViewBuilder private var infoSheet: some View {
        NavigationStack {
            List {
                Section {
                    // Les @pseudo du titre (« playing with @test ») ouvrent leur
                    // chaîne (carte de deputize7538, 22/11), comme sur le site.
                    Text(titleWithMentions(info.title.isEmpty ? info.channel : info.title))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.tText)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .environment(\.openURL, OpenURLAction { url in
                            guard url.scheme == titleMentionScheme else { return .systemAction }
                            let login = url.lastPathComponent
                            guard !login.isEmpty, login != "/" else { return .discarded }
                            mentionAfterInfo = login
                            showInfo = false
                            return .handled
                        })
                }
                .listRowBackground(Color.tCard)
                if !info.game.isEmpty || info.viewers > 0 || !info.uptime.isEmpty || !info.date.isEmpty {
                    Section {
                        if !info.game.isEmpty { infoRow("gamecontroller.fill", info.game) }
                        if info.viewers > 0 {
                            infoRow("eye.fill", "\(formatViewers(info.viewers)) \(store.tn("viewers", info.viewers, abbreviated: info.viewers >= 1000))")
                        }
                        if !info.uptime.isEmpty { infoRow("clock.fill", info.uptime) }
                        if !info.date.isEmpty { infoRow("calendar", info.date) }
                    }
                    .listRowBackground(Color.tCard)
                }
                if onChannel != nil {
                    Section {
                        Button {
                            channelAfterInfo = true
                            showInfo = false
                        } label: {
                            Label(store.t("see_channel"), systemImage: "person.crop.square")
                                .foregroundColor(.tPrimary)
                        }
                    }
                    .listRowBackground(Color.tCard)
                }
                // Direct : « Les spectateurs de … regardent aussi » (5 directs
                // proches, recommandations de Twitch). Rien si la liste est vide.
                if isLive, let login = liveChannel, onOpenLive != nil {
                    SimilarLivesSection(login: login, channelName: info.channel.isEmpty ? login : info.channel) { other in
                        liveAfterInfo = other
                        showInfo = false
                    }
                    .environmentObject(store)
                }
            }
            .task(id: isLive ? liveChannel : nil) {
                guard isLive, let login = liveChannel, onOpenLive != nil, store.showRecommendations else { return }
                await Recommendations.shared.loadSimilar(to: login, lang: store.lang)
            }
            .scrollContentBackground(.hidden)
            .background(Color.tDark)
            .navigationTitle(info.channel)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.t("close")) { showInfo = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private func infoRow(_ icon: String, _ text: String) -> some View {
        Label {
            Text(text).foregroundColor(.tText)
        } icon: {
            Image(systemName: icon).foregroundColor(.tMuted)
        }
        .font(.system(size: 15))
    }

    // ── Liste des chapitres ───────────────────────────────────────────
    @ViewBuilder private var chaptersSheet: some View {
        let current = currentChapter
        NavigationStack {
            ScrollViewReader { proxy in
                List(chapters) { c in
                    Button {
                        model.seek(to: c.start)
                        showChapters = false
                    } label: {
                        HStack(spacing: 10) {
                            Text(timeLabel(c.start))
                                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                .foregroundColor(.tMuted)
                                .frame(minWidth: 56, alignment: .leading)
                            Text(c.title)
                                .font(.system(size: 15, weight: c == current ? .bold : .regular))
                                .foregroundColor(c == current ? .tPrimary : .tText)
                                .lineLimit(2)
                            Spacer(minLength: 0)
                            if c == current {
                                Image(systemName: "checkmark").foregroundColor(.tPrimary)
                            }
                        }
                    }
                    .listRowBackground(Color.tCard)
                }
                .scrollContentBackground(.hidden)
                .background(Color.tDark)
                // Ouverte sur le chapitre en cours, au milieu (demande de joey,
                // 09/11) : dans une longue VOD, il fallait le chercher.
                .onAppear {
                    guard let current else { return }
                    DispatchQueue.main.async { proxy.scrollTo(current.id, anchor: .center) }
                }
            }
            .navigationTitle(store.t("chapters"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.t("close")) { showChapters = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    // MARK: – Commandes en surimpression
    @ViewBuilder private var controls: some View {
        ZStack {
            // Voile : rend le texte lisible sur une image claire. Il porte les
            // mêmes doubles-tapes que l'image (il la couvre tant que les
            // commandes sont affichées : le premier toucher les masquait, et
            // le double-tap ne faisait rien).
            LinearGradient(colors: [.black.opacity(0.65), .black.opacity(0.15),
                                    .black.opacity(0.65)],
                           startPoint: .top, endPoint: .bottom)
                .overlay { controlsTapLayer }
                // En paysage, l'image descend jusqu'aux bords physiques : le
                // voile suit. Sinon il s'arrêtait à la zone sûre et laissait
                // une bande de vidéo en pleine lumière au-dessus et en dessous.
                .ignoresSafeArea(isLandscape ? SafeAreaRegions.all : [], edges: .vertical)

            // Play / pause au centre — centré sur la partie visible de l'image,
            // pas sur l'écran entier : le chat superposé en masque la droite.
            // En échec, la carte « Réessayer » prend sa place. Comme tous les
            // boutons du lecteur, rien pendant un glissé (PlayerPull.guarded).
            //
            // Le bandeau fugace (zoom, ±10 s, son coupé…) la prend aussi, le
            // temps de s'afficher. Posé au même endroit, il passait sous le
            // bouton, qui en cachait le milieu : du « 2.0× » du zoom, il ne
            // restait que les bords. Pas de place au-dessus ni au-dessous : en
            // portrait, la boîte 16:9 ne laisse qu'une vingtaine de points entre
            // la barre du haut et le bouton, et quelques-uns sous lui.
            // Mode flex : lecture/pause et la barre du bas sont sous le pli.
            if !model.failed, seekFlash == nil, !swipeShown, flexFold == nil {
                Button {
                    PlayerPull.guarded { model.togglePlay(); scheduleAutoHide() }
                } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 58, height: 58)
                        .tGlass(in: Circle(), fallback: Color.black.opacity(0.45), clear: true)
                }
                .buttonStyle(.plain)
                .offset(x: centerShift, y: -controlsBottomInset / 2)
            }

            // Les barres se replient de la largeur du chat superposé, de son
            // côté : leurs boutons restent entièrement visibles et cliquables,
            // et suivent la largeur du chat quand on la fait varier. Chat dans
            // un coin (moitié haute ou basse) : seule la barre de ce côté.
            // Pas d'animation ici : pendant un glissement la marge doit coller
            // au doigt. Le changement de disposition, lui, est déjà animé par
            // le `withAnimation` du bouton qui le déclenche.
            VStack(spacing: 0) {
                topBar.padding(controlsEdge, barInset(.top))
                Spacer(minLength: 0)
                if flexFold == nil {
                    bottomBar.padding(controlsEdge, barInset(.bottom))
                }
            }
            .padding(TSpace.sm)
            // Coins arrondis là où iOS ne laisse aucune marge (iPhone Duo).
            .padding(cornerPad)
            // Image verticale : la barre du bas passe au-dessus du chat posé
            // sur le bas de l'image.
            .padding(.bottom, controlsBottomInset)
            // Un peu d'air sous la barre du bas en paysage : les commandes y
            // descendent jusqu'au bord physique, et le trait de la barre
            // d'accueil passerait sinon au ras des boutons.
            .padding(.bottom, isLandscape ? TSpace.xs : 0)
            // En paysage, la barre du bas descend jusqu'au bord physique : sans
            // ça elle flottait à une trentaine de points du bord quand le haut
            // n'en avait que huit — la barre d'accueil réserve cet espace.
            //
            // Le haut, lui, garde sa zone sûre. Sur iPad la barre d'état reste
            // affichée en paysage (et iPadOS 26 y loge les boutons de fenêtre) :
            // c'est le système qui reçoit les touchers à cet endroit. Glissés
            // dessous, retour, AirPlay et fermer ne répondaient plus. Sur
            // iPhone, rien ne change : la zone sûre du haut y est nulle en
            // paysage. Sur les côtés non plus : l'encoche rognerait le retour.
            .ignoresSafeArea(isLandscape ? SafeAreaRegions.all : [], edges: .bottom)
        }
        .transition(.opacity)
    }

    // ── Mode flex : commandes sous le pli ─────────────────────────────
    /// iPhone Duo posé comme un ordinateur portable, chat coupé ou absent :
    /// sous le pli, de grandes tuiles à portée de doigt d'un appareil posé
    /// sur une table (comme le lecteur de YouTube sur les pliables, modèle
    /// envoyé par un testeur) :
    ///  - en haut, une carte avec le streamer et le titre, puis le son et le
    ///    menu ⋯ (qualité, vitesse…) ;
    ///  - au milieu, −10 s, lecture/pause (plus large) et +10 s sur toute la
    ///    hauteur libre (±10 s dès qu'on peut se déplacer) ;
    ///  - une carte de progression (barre, état du flux) ;
    ///  - en bas, les boutons de la barre du bas en tuiles.
    /// Tout s'efface avec les commandes de l'image (3,5 s) ; toucher la zone
    /// noire, comme l'image, les fait revenir. Type effacé : le lecteur est
    /// déjà profond.
    private var flexPanel: AnyView {
        AnyView(ZStack {
            Color.black
                .contentShape(Rectangle())
                .onTapGesture { PlayerPull.guarded { toggleControls() } }
            if showControls {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        flexInfoCard
                        flexTile(model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", size: 20) {
                            model.toggleMute()
                            flash(store.t(model.player.isMuted ? "player_muted" : "player_unmuted"))
                            scheduleAutoHide()
                        }
                        .frame(width: 58)
                        if let onFlexChat {
                            flexTile("bubble.left.and.bubble.right", size: 20) {
                                hideTask?.cancel()
                                onFlexChat()
                                flash(store.t("chat_mode_shown"))
                            }
                            .frame(width: 58)
                            .accessibilityLabel(store.t("chat_mode_shown"))
                        }
                        flexTile("ellipsis", size: 20) { onMenu() }
                            .frame(width: 58)
                    }
                    .frame(height: 58)

                    GeometryReader { geo in
                        let side = canScrub ? (geo.size.width - 20) * 0.29 : 0
                        HStack(spacing: 10) {
                            if canScrub {
                                flexTile("gobackward.10", size: 34) {
                                    model.seekBy(-10); accumulateSeek(-10); scheduleAutoHide()
                                }
                                .frame(width: side)
                            }
                            flexTile(model.isPlaying ? "pause.fill" : "play.fill", size: 44) {
                                model.togglePlay(); scheduleAutoHide()
                            }
                            if canScrub {
                                flexTile("goforward.10", size: 34) {
                                    model.seekBy(10); accumulateSeek(10); scheduleAutoHide()
                                }
                                .frame(width: side)
                            }
                        }
                    }

                    VStack(spacing: 2) {
                        progressBar
                        HStack(spacing: TSpace.md) {
                            barStatus(0)
                            Spacer(minLength: 0)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.11)))

                    barActions
                        .frame(maxWidth: .infinity)
                        .environment(\.playerTiles, true)
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 12)
                .transition(.opacity)
            }
        })
    }

    /// Carte du streamer en haut du panneau du mode flex : avatar, titre sur
    /// une ligne (le nom s'il n'y en a pas), puis le streamer et le jeu.
    /// Toucher l'avatar ouvre la chaîne ; le reste, la fiche du titre.
    private var flexInfoCard: some View {
        HStack(spacing: 10) {
            AsyncImage(url: URL(string: info.avatar ?? "")) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                Circle().fill(Color.white.opacity(0.15))
            }
            .frame(width: 36, height: 36)
            .clipShape(Circle())
            .onTapGesture { PlayerPull.guarded { onChannel?() } }

            VStack(alignment: .leading, spacing: 1) {
                Text(info.title.isEmpty ? info.channel : info.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(info.game.isEmpty || info.title.isEmpty ? info.channel : "\(info.channel) · \(info.game)")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                PlayerPull.guarded {
                    hideTask?.cancel()
                    showInfo = true
                }
            }
            .accessibilityAddTraits(.isButton)
        }
        .padding(.horizontal, 12)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.11)))
    }

    /// Tuile du panneau du mode flex : symbole blanc sur un rectangle arrondi
    /// gris, qui prend la place qu'on lui donne. Le nom du symbole sert aussi
    /// d'étiquette à VoiceOver (« Pause », « Reculer de 10 »…).
    private func flexTile(_ icon: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button { PlayerPull.guarded(action) } label: {
            Image(systemName: icon)
                .font(.system(size: size, weight: .bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.11)))
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // ── Barre haute : qui regarde-t-on ────────────────────────────────
    @ViewBuilder private var topBar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: TSpace.sm) {
                overlayButton(icon: "chevron.left", action: onReduce)

                // Mode flex, panneau sous le pli : le streamer et le titre y
                // sont, en plus grand (flexInfoCard).
                if flexFold != nil {
                    Spacer(minLength: 0)
                } else {
                    AsyncImage(url: URL(string: info.avatar ?? "")) { img in
                        img.resizable().scaledToFill()
                    } placeholder: {
                        Circle().fill(Color.white.opacity(0.15))
                    }
                    .frame(width: 26, height: 26)
                    .clipShape(Circle())

                    // Nom en clair, titre estompé : le nom prime. Toucher le nom
                    // ouvre la chaîne ; le titre (souvent coupé), sa fiche. Rien
                    // pendant un glissé du lecteur (PlayerPull.guarded).
                    if info.title.isEmpty {
                        Text(info.channel).font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { PlayerPull.guarded { onChannel?() } }
                    } else {
                        HStack(spacing: 0) {
                            Text(info.channel).font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .layoutPriority(1)
                                .contentShape(Rectangle())
                                .onTapGesture { PlayerPull.guarded { onChannel?() } }
                            Text("  \(info.title)").font(.system(size: 14))
                                .foregroundColor(.white.opacity(0.65))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    PlayerPull.guarded {
                                        hideTask?.cancel()
                                        showInfo = true
                                    }
                                }
                                .accessibilityAddTraits(.isButton)
                        }
                    }
                }

                // AirPlay : envoyer la vidéo vers une Apple TV ou une TV
                // compatible. Masquable (Réglages → Personnaliser).
                if store.customization.shows(player: "airplay") {
                    AirPlayButton()
                        .frame(width: 32, height: 32)
                        .tGlass(in: Circle(), fallback: Color.black.opacity(0.4), clear: true)
                }
                // Mode flex : le menu a sa tuile dans le panneau sous le pli.
                if flexFold == nil {
                    overlayButton(icon: "ellipsis", action: onMenu)
                }
                overlayButton(icon: "xmark", action: onClose)
            }

            if !info.game.isEmpty, flexFold == nil {
                HStack(spacing: TSpace.xs) {
                    Image(systemName: "gamecontroller.fill").font(.system(size: 9))
                    Text(info.game).font(.system(size: 12, weight: .medium)).lineLimit(1)
                }
                .foregroundColor(.white.opacity(0.75))
                .padding(.leading, 68)
            }
        }
    }

    // ── Barre basse : état du flux et commandes ───────────────────────
    @ViewBuilder private var bottomBar: some View {
        VStack(spacing: TSpace.xs) {

            progressBar

            // Une ligne si tout tient, quitte à alléger l'état d'une VOD (sans
            // l'heure de la diffusion, puis le chapitre réduit à son icône) :
            // sur deux lignes, en portrait, la barre de progression remontait
            // jusqu'au bouton lecture/pause. Sinon (direct en portrait avec
            // l'image verticale : deux boutons de plus), les boutons passent
            // sous l'état du flux. Sur une ligne, la durée du live s'écrasait
            // jusqu'à une lettre par ligne.
            ViewThatFits(in: .horizontal) {
                barRow(0)
                barRow(1)
                barRow(2)
                VStack(alignment: .leading, spacing: TSpace.sm) {
                    HStack(spacing: TSpace.md) {
                        barStatus(0)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: TSpace.md) {
                        Spacer(minLength: 0)
                        barActions
                    }
                }
            }
        }
    }

    /// Barre de progression de la barre du bas (VOD, ou direct avec DVR),
    /// à part pour la carte de progression du mode flex (flexPanel).
    @ViewBuilder private var progressBar: some View {
        // Barre de progression : VOD, ou direct avec DVR.
        if let live = broadcastSpan {
            // Direct dont l'enregistrement existe : la barre couvre toute
            // la diffusion, pas seulement la fenêtre rembobinable du flux.
            // Pendant le glissement on lit le repère gelé, pas celui qui
            // avance avec la diffusion.
            let span = dragging ? (dragSpan ?? live) : live
            Slider(
                value: Binding(
                    get: { dragging ? dragValue : span.current },
                    set: { dragValue = $0 }
                ),
                in: 0...max(span.total, 1),
                onEditingChanged: { editing in
                    if editing {
                        dragSpan  = live
                        dragValue = live.current
                        dragging  = true
                        hideTask?.cancel()
                    } else {
                        let frozen = dragSpan ?? live
                        dragging = false
                        dragSpan = nil
                        seekBroadcast(to: dragValue, span: frozen)
                        scheduleAutoHide()
                    }
                }
            )
            .tint(.tPrimary)
            // Le tronçon réellement accessible dans le flux est teinté :
            // au-delà, c'est l'enregistrement qui prendra le relais, avec
            // le temps de chargement que ça suppose.
            .background(alignment: .leading) {
                GeometryReader { geo in
                    let w = geo.size.width
                    let a = CGFloat(span.windowStart / max(span.total, 1)) * w
                    let b = CGFloat(span.windowEnd   / max(span.total, 1)) * w
                    // Centrée sur la ligne de la barre : posée en haut du
                    // cadre, elle se voyait comme un petit trait gris
                    // au-dessus, à droite du curseur.
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: max(0, b - a), height: 3)
                        .position(x: a + max(0, b - a) / 2, y: geo.size.height / 2)
                }
                .allowsHitTesting(false)
            }
            // Instant visé, compté depuis le début du live (comme la durée).
            .overlay {
                if dragging {
                    scrubBubble(fraction: dragValue / max(span.total, 1),
                                label: timeLabel(dragValue))
                }
            }

        } else if canScrub, model.endTime > model.startTime {
            // Même gel des bornes : sur un direct sans enregistrement, la
            // fenêtre rembobinable glisse en permanence vers l'avant.
            let window: ClosedRange<Double> =
                model.startTime...max(model.endTime, model.startTime + 1)
            let bounds = dragging ? (dragBounds ?? window) : window
            Slider(
                value: Binding(
                    get: { dragging ? dragValue : model.position },
                    set: { dragValue = $0 }
                ),
                in: bounds,
                onEditingChanged: { editing in
                    if editing {
                        dragBounds = window
                        dragValue  = model.position
                        dragging   = true
                        hideTask?.cancel()
                    } else {
                        dragging   = false
                        dragBounds = nil
                        model.seek(to: dragValue)
                        scheduleAutoHide()
                    }
                }
            )
            .tint(.tPrimary)
            // Passages au son coupé, en orange sur la piste.
            .overlay {
                if !isLive, !mutedRanges.isEmpty, model.endTime > 0 {
                    GeometryReader { geo in
                        let inset: CGFloat = 12
                        let w = max(1, geo.size.width - inset * 2)
                        ForEach(mutedRanges) { r in
                            let a = CGFloat(min(1, r.start / model.endTime)) * w
                            let b = CGFloat(min(1, r.end / model.endTime)) * w
                            Capsule()
                                .fill(Color.tWarning.opacity(0.9))
                                .frame(width: max(2, b - a), height: 4)
                                .position(x: inset + (a + b) / 2, y: geo.size.height / 2)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            // Repères de chapitres sur la barre.
            .overlay {
                if !isLive, chapters.count > 1, model.endTime > 0 {
                    GeometryReader { geo in
                        let inset: CGFloat = 12   // le curseur ne va pas jusqu'au bord
                        let w = max(1, geo.size.width - inset * 2)
                        ForEach(chapters.dropFirst()) { c in
                            Rectangle()
                                .fill(Color.white.opacity(0.85))
                                .frame(width: 2, height: 7)
                                .position(x: inset + CGFloat(min(1, c.start / model.endTime)) * w,
                                          y: geo.size.height / 2)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            // Instant visé : la position dans la VOD (et son chapitre), ou
            // le retard sur le direct quand on remonte sa fenêtre.
            .overlay {
                if dragging {
                    let range = max(bounds.upperBound - bounds.lowerBound, 1)
                    scrubBubble(fraction: (dragValue - bounds.lowerBound) / range,
                                label: isLive ? "−\(timeLabel(bounds.upperBound - dragValue))"
                                              : scrubLabel(dragValue))
                }
            }

        } else if canScrub {
            // Bornes encore inconnues — le temps qu'une nouvelle source se
            // charge. On garde la place de la barre : la faire disparaître
            // puis revenir faisait sauter la rangée de boutons dessous.
            Capsule()
                .fill(Color.white.opacity(0.18))
                .frame(height: 3)
                .frame(height: 28)
        }
    }

    /// La barre du bas sur une ligne : l'état du flux (allégé selon `level`,
    /// voir barStatus), puis les boutons.
    private func barRow(_ level: Int) -> AnyView {
        AnyView(HStack(spacing: TSpace.md) {
            barStatus(level)
            Spacer(minLength: 0)
            barActions
        })
    }

    /// État du flux, à gauche de la barre du bas : point rouge et durée du
    /// live (ou « Direct » et le retard), spectateurs, latence ; position et
    /// chapitre d'une VOD. `level` (VOD seulement) : 0 tout, 1 sans l'heure
    /// de la diffusion, 2 aussi le chapitre réduit à son icône. Type effacé :
    /// la barre le pose plusieurs fois (ViewThatFits), et ce lecteur est déjà
    /// profond.
    private func barStatus(_ level: Int) -> AnyView {
        AnyView(HStack(spacing: TSpace.md) {
            if isLive {
                // Au bord : point rouge et durée du live. En retard (pause,
                // coupure, retour en arrière), un vrai bouton « Direct » avec
                // le retard, qui ramène au bord — le point grisé d'avant
                // passait inaperçu.
                Button {
                    PlayerPull.guarded { model.goLive(); scheduleAutoHide() }
                } label: {
                    if model.atLiveEdge && model.isPlaying {
                        HStack(spacing: TSpace.xs) {
                            Circle().fill(Color.tLive).frame(width: 7, height: 7)
                            Text(info.uptime.isEmpty ? store.t("live_on") : info.uptime)
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .lineLimit(1)
                        }
                        .foregroundColor(.white)
                    } else {
                        HStack(spacing: TSpace.xs) {
                            Image(systemName: "forward.end.fill").font(.system(size: 10, weight: .bold))
                            Text(store.t("back_to_live") + lateLabel(model.endTime - model.position))
                                .font(.system(size: 12, weight: .bold).monospacedDigit())
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, TSpace.sm)
                        .frame(height: 28)
                        .background(Color.tLive.opacity(0.85))
                        .clipShape(Capsule())
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(store.t("back_to_live"))

                if info.viewers > 0 {
                    overlayMeta(icon: "eye.fill", text: formatViewers(info.viewers))
                }
                // Un appui sur la latence ramène au bord, comme « Direct ».
                if store.showLatency, let l = info.latency {
                    Button { PlayerPull.guarded { model.goLive(); scheduleAutoHide() } } label: {
                        overlayMeta(icon: "waveform.path.ecg",
                                    text: String(format: "%.0f s", max(0, l)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(store.t("back_to_live"))
                }
            } else {
                // Pendant un glissement, l'instant visé plutôt que la
                // position courante (en violet : ce n'est pas encore lu).
                HStack(spacing: 0) {
                    Text("\(timeLabel(dragging ? dragValue : model.position)) / \(timeLabel(model.endTime))")
                        .foregroundColor(dragging ? .tPurple : .white)
                    // Heure réelle de la diffusion à cet instant (archives).
                    if level == 0, let clock = clockLabel(dragging ? dragValue : model.position) {
                        Text(" · " + clock)
                            .foregroundColor(.white.opacity(0.7))
                    }
                    // Vitesse retenue d'une VOD à l'autre : toujours visible
                    // quand elle n'est pas normale. En direct, seulement
                    // pendant un rattrapage (elle ne joue pas sinon).
                    if model.speed != 1, !model.isLive || model.liveCatchingUp {
                        Text(" · " + VodSpeed.label(model.speed, store.lang))
                            .foregroundColor(.white)
                            .accessibilityLabel(store.t("speed") + " " + VodSpeed.label(model.speed, store.lang))
                    }
                }
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                // Chapitre en cours ; un appui liste les chapitres pour y sauter.
                if chapters.count > 1 {
                    Button {
                        PlayerPull.guarded {
                            hideTask?.cancel()
                            showChapters = true
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "list.bullet").font(.system(size: 10, weight: .bold))
                            if level < 2 {
                                Text(currentChapter?.title ?? "")
                                    .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            }
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, TSpace.sm)
                        .frame(height: 28)
                        .background(Color.black.opacity(0.4))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(currentChapter?.title ?? "")
                }
            }
        })
    }

    /// Boutons de la barre du bas : minuteur, retour au direct, image
    /// verticale, puis ceux choisis (Réglages → Personnaliser).
    private var barActions: AnyView {
        AnyView(HStack(spacing: TSpace.md) {
            // Minuteur de veille : visible pendant la lecture, pas seulement
            // dans les Réglages. Un appui ouvre le réglage rapide.
            if let sleep = sleepLabel {
                Button { PlayerPull.guarded { onSleep(); scheduleAutoHide() } } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "moon.zzz.fill").font(.system(size: 10))
                        Text(sleep)
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, TSpace.sm)
                    .frame(height: 32)
                    .background(Color.black.opacity(0.4))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            // On regarde l'enregistrement d'un direct en cours : le retour
            // au direct était enfoui dans le menu « ⋯ », alors que c'est
            // l'action qu'on cherche en premier.
            if canReturnToLive {
                Button { PlayerPull.guarded { onBackToLive() } } label: {
                    HStack(spacing: TSpace.xs) {
                        Circle().fill(Color.tLive).frame(width: 7, height: 7)
                        Text(store.t("back_to_live"))
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, TSpace.sm)
                    .frame(height: 32)
                    .background(Color.tLive.opacity(0.35))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            // Direct en « Dual Format » : son image verticale, ou retour à
            // l'habituelle. Seulement pour ces directs, hors personnalisation
            // (comme le retour au direct).
            // Mode flex, chat affiché sous le pli : le couper ramène les
            // commandes en tuiles (hors personnalisation, seul moyen d'y revenir).
            if flexFold == nil, let onFlexChat {
                overlayButton(icon: "bubble.left.and.bubble.right.fill") {
                    onFlexChat()
                    flash(store.t("chat_mode_hidden"))
                }
                .accessibilityLabel(store.t("chat_mode_hidden"))
            }

            if let onVertical {
                overlayButton(icon: verticalOn ? "rectangle" : "rectangle.portrait") {
                    onVertical()
                    flash(store.t(verticalOn ? "vertical_off" : "vertical_on"))
                    scheduleAutoHide()
                }
                .accessibilityLabel(store.t("vertical_format"))
            }

            // Son, PiP, recharger, chat, rotation… dans l'ordre choisi
            // (Réglages → Personnaliser), chacun seulement quand il sert.
            ForEach(barButtons, id: \.self) { key in
                barButton(key)
            }
        })
    }

    // MARK: – Briques d'interface
    private var currentChapter: VodChapter? { chapter(at: model.position) }

    /// Passage coupé en cours de lecture (VOD seulement).
    private var currentMuted: MutedRange? {
        guard !isLive, !mutedRanges.isEmpty else { return nil }
        let t = dragging ? dragValue : model.position
        return mutedRanges.first { $0.contains(t) }
    }

    @ViewBuilder
    private func mutedNotice(_ r: MutedRange) -> some View {
        HStack(spacing: TSpace.sm) {
            Image(systemName: "speaker.slash.fill").font(.system(size: 11, weight: .bold))
            Text(store.t("vod_muted_here"))
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            Button {
                PlayerPull.guarded {
                    let after = model.endTime > 0 ? min(r.end + 0.5, model.endTime) : r.end + 0.5
                    // Lecture arrêtée (élément en échec) : chercher ne fait plus
                    // rien, on relit juste après le passage.
                    if model.failed { model.reload(at: after) } else { model.seek(to: after) }
                    scheduleAutoHide()
                }
            } label: {
                HStack(spacing: 3) {
                    Text(store.t("vod_muted_skip")).font(.system(size: 12, weight: .bold))
                    Image(systemName: "forward.end.fill").font(.system(size: 10, weight: .bold))
                }
                .padding(.horizontal, 9).frame(height: 24)
                .background(Color.white.opacity(0.18))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .foregroundColor(.white)
        .padding(.leading, 11).padding(.trailing, 4).frame(height: 32)
        .background(Color.black.opacity(0.62))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.tWarning.opacity(0.6), lineWidth: 1))
    }

    /// VOD dont la piste audio est vide chez Twitch : même pastille que les
    /// passages coupés, avec une croix au lieu de « Passer ».
    private var silentNotice: some View {
        HStack(spacing: TSpace.sm) {
            Image(systemName: "speaker.slash.fill").font(.system(size: 11, weight: .bold))
            Text(store.t("vod_no_sound"))
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            Button {
                PlayerPull.guarded {
                    onDismissSilent()
                    scheduleAutoHide()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.18))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.t("close"))
        }
        .foregroundColor(.white)
        .padding(.leading, 11).padding(.trailing, 4).frame(height: 32)
        .background(Color.black.opacity(0.62))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.tWarning.opacity(0.6), lineWidth: 1))
    }

    /// Lecture arrêtée sur une erreur (ImmersivePlayerModel.failed) :
    /// « Réessayer » relit les liens, comme ⟳.
    private var failureCard: some View {
        VStack(spacing: TSpace.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(.tWarning)
            Text(store.t("player_failed"))
                .font(.system(size: 14, weight: .semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button { PlayerPull.guarded { onRefresh() } } label: {
                Text(store.t("retry"))
                    .font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 16).frame(height: 34)
                    .background(Capsule().fill(Color.tPrimary))
            }
            .buttonStyle(.plain)
        }
        .foregroundColor(.white)
        .padding(TSpace.md)
        .frame(maxWidth: 300)
        .background(Color.black.opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        // Centrée sur la partie visible de l'image, comme ▶ (chat superposé).
        .offset(x: centerShift, y: -controlsBottomInset / 2)
        .transition(.opacity)
    }

    /// Touchers du voile des commandes : mêmes zones que sur l'image, voir
    /// `tapZones` et `tap`.
    private var controlsTapLayer: some View { tapZones }

    /// Zones du double-tap, sur l'image comme sur le voile des commandes.
    /// ±10 s en VOD, ou en direct avec liveDoubleTapSeek : tiers gauche
    /// −10 s, tiers droit +10 s ; en paysage (ou image verticale), le tiers
    /// du milieu garde la bascule du chat (suggestion du 03/12 : avec le
    /// réglage, plus aucun double-tap ne la faisait). En portrait, deux
    /// moitiés : le chat est sous l'image. Sinon, en direct : le chat en
    /// paysage, rien en portrait.
    @ViewBuilder private var tapZones: some View {
        if !isLive || store.liveDoubleTapSeek {
            HStack(spacing: 0) {
                tapZone(.back)
                if isLandscape || verticalLayout { tapZone(.chat) }
                tapZone(.forward)
            }
        } else {
            tapZone(isLandscape || verticalLayout ? .chat : .plain)
        }
    }

    /// Ce qu'un double-tap fait à cet endroit de l'image.
    private enum TapZone { case back, forward, chat, plain }

    private func tapZone(_ zone: TapZone) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture { tap(zone) }
            // Sur les zones seulement : pas sur les boutons ni la barre.
            .simultaneousGesture(boostGesture)
    }

    /// Appui long (0,45 s sans bouger) : 2× jusqu'au relâchement. Le glissé
    /// qui suit l'appui tient le geste jusqu'au doigt levé ; un doigt qui
    /// bouge avant (glissé vers le bas, volume) l'annule.
    private var boostGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.45, maximumDistance: 10)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .updating($boostTouch) { value, held, _ in
                if case .second(true, _) = value { held = true }
            }
    }

    private func startBoost() {
        guard !dragging, pulling != true, swipeAdjust == nil, !pinching,
              model.beginBoost() else { return }
        boostStarted = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        // Commandes affichées : elles restent le temps de l'appui. Le voile
        // qui porte le geste ne doit pas disparaître sous le doigt (le geste
        // s'arrêterait, et la vitesse avec lui).
        if showControls { hideTask?.cancel() }
    }

    private func stopBoost() {
        guard boostStarted else { return }
        boostStarted = false
        boostEndedAt = Date()
        model.endBoost()
        if showControls { scheduleAutoHide() }
    }

    /// Un toucher agit aussitôt (commandes affichées ou masquées). Avec un
    /// double-tap reconnu par SwiftUI, chaque simple toucher attendait de
    /// savoir si un second suivait : en paysage pendant un direct et en VOD,
    /// les commandes mettaient près d'une seconde à répondre. Le double-tap se
    /// déduit donc de l'écart : un second toucher au même endroit dans les
    /// 0,3 s remet les commandes comme avant le premier et fait son action
    /// (±10 s, chat) ; en VOD les suivants l'enchaînent (+20 s, +30 s…).
    private func tap(_ zone: TapZone) {
        // Doigt levé à la fin d'un appui long (2×) : pas un toucher.
        if boostStarted || Date().timeIntervalSince(boostEndedAt) < 0.35 { return }
        let now = Date()
        let quick = zone != .plain && zone == lastTapZone && now.timeIntervalSince(lastTapAt) < 0.3
        lastTapAt = now
        lastTapZone = zone
        guard quick else {
            tapStreak = false
            controlsBeforeTap = showControls
            toggleControls()
            return
        }
        if !tapStreak {
            tapStreak = true
            if showControls != controlsBeforeTap { toggleControls() }
        }
        switch zone {
        case .back:    model.seekBy(-10); accumulateSeek(-10)
        case .forward: model.seekBy(10); accumulateSeek(10)
        case .chat:
            toggleChatVisibility()
            // Une bascule par double-tap : le toucher suivant repart de zéro.
            lastTapAt = .distantPast
        case .plain:   break
        }
        if showControls { scheduleAutoHide() }
    }

    /// Direct en paysage : chat affiché ou masqué, et le nouvel état annoncé.
    private func toggleChatVisibility() {
        // Chat coupé dans les réglages : le double-tap ne le rouvre pas.
        guard !store.chatOff else { return }
        let mode = onToggleChatVisibility()
        flash(store.t(mode.labelKey))
    }

    /// Boutons affichés de la barre du bas, dans l'ordre choisi.
    private var barButtons: [String] {
        let c = store.customization
        // Mode flex : le son a sa tuile en haut du panneau, et tourner l'écran
        // n'a pas de sens (iOS refuse sur l'iPhone Duo plié : le bouton
        // disparaissait sans rien faire).
        return c.playerButtons.filter {
            c.shows(player: $0) && !(flexFold != nil && ($0 == "mute" || $0 == "rotate"))
        }
    }

    /// Un bouton de la barre du bas (clés de UICustomization.defaultPlayer) ;
    /// rien quand il ne sert pas ici.
    @ViewBuilder
    private func barButton(_ key: String) -> some View {
        switch key {
        case "mute":
            // Couper / remettre le son, sans toucher au volume du téléphone.
            overlayButton(icon: model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                model.toggleMute()
                flash(store.t(model.player.isMuted ? "player_muted" : "player_unmuted"))
                scheduleAutoHide()
            }
        case "pip":
            if model.pipPossible {
                overlayButton(icon: "pip.enter") { model.togglePiP(); scheduleAutoHide() }
            }
        case "refresh":
            overlayButton(icon: "arrow.clockwise") { onRefresh() }
        case "chat":
            // En paysage seulement : colonne → superposé → replié, en boucle.
            // Un libellé apparaît brièvement, sinon trois icônes muettes ne
            // disent pas dans quel état on vient d'entrer. Chat coupé dans
            // les réglages : pas de bouton.
            if store.chatOff {
                EmptyView()
            } else if isLandscape {
                overlayButton(icon: chatMode.icon) {
                    onToggleChat()
                    flash(store.t(chatMode.next.labelKey))
                    scheduleAutoHide()
                }
            } else if verticalLayout {
                // Image verticale : chat posé dessus, ou masqué.
                overlayButton(icon: chatMode.icon) {
                    toggleChatVisibility()
                    scheduleAutoHide()
                }
            }
        case "rotate":
            // Bascule portrait / paysage. Le même bouton fait l'aller ET le
            // retour : sans ça, un téléphone dont la rotation est verrouillée
            // reste coincé en paysage. Retiré quand iOS refuse de tourner
            // (app en fenêtre, écran intérieur de l'iPhone Duo) : il ne
            // faisait plus rien.
            if !rotationRefused {
                overlayButton(icon: isLandscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate") {
                    toggleOrientation(); scheduleAutoHide()
                }
            }
        case "sleep":
            // Minuteur en cours : sa pastille, plus à gauche, en tient lieu.
            if sleepLabel == nil {
                overlayButton(icon: "moon.zzz") { onSleep(); scheduleAutoHide() }
            }
        case "multi":
            if let onMultiLive {
                overlayButton(icon: multiLiveOn ? "minus.square" : "square.grid.2x2") {
                    let done = multiLiveOn ? "multi_removed" : (multiLiveFull ? "multi_full" : "multi_added")
                    onMultiLive()
                    flash(store.t(done))
                    scheduleAutoHide()
                }
            }
        case "rewind":
            if let onRewind {
                overlayButton(icon: "gobackward") { onRewind(); scheduleAutoHide() }
            }
        default:
            EmptyView()
        }
    }

    /// Bouton rond des commandes. Son action est ignorée pendant un glissé du
    /// lecteur et juste après (voir PlayerPull.guarded) : parti sur le bouton,
    /// le glissé l'emporte avec le doigt, encore dessus au doigt levé.
    private func overlayButton(icon: String, action: @escaping () -> Void) -> some View {
        PlayerBarButton(icon: icon, action: action)
    }

    @ViewBuilder
    private func overlayMeta(icon: String, text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 10))
            Text(text).font(.system(size: 12, weight: .medium))
        }
        .foregroundColor(.white.opacity(0.85))
        .fixedSize()
    }

    /// Bulle au-dessus du curseur pendant un glissement : l'instant visé. Avant,
    /// rien ne l'indiquait — le compteur gardait la position courante — et on
    /// cherchait le bon moment à l'aveugle. `fraction` : place sur la barre (0…1).
    private func scrubBubble(fraction: Double, label: String) -> some View {
        GeometryReader { geo in
            // Le curseur du Slider s'arrête à une demi-largeur de pouce des bords.
            let inset: CGFloat = 14
            let x = inset + CGFloat(min(max(fraction, 0), 1)) * max(1, geo.size.width - inset * 2)
            // Bornée par sa propre largeur : près des bords, la bulle reste
            // entière au lieu de sortir de l'écran.
            let half = min(bubbleWidth / 2, geo.size.width / 2)
            Text(label)
                .font(.system(size: 14, weight: .bold).monospacedDigit())
                .foregroundColor(.white)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.8))
                .clipShape(Capsule())
                .fixedSize()
                .background(GeometryReader { g in
                    Color.clear.preference(key: BubbleWidthKey.self, value: g.size.width)
                })
                .position(x: min(max(x, half), geo.size.width - half), y: -18)
        }
        .onPreferenceChange(BubbleWidthKey.self) { bubbleWidth = $0 }
        .allowsHitTesting(false)
    }

    /// « 1:23:45 · Just Chatting » : l'instant, et le chapitre où il tombe.
    private func scrubLabel(_ t: Double) -> String {
        let time = clockLabel(t).map { "\(timeLabel(t)) · \($0)" } ?? timeLabel(t)
        guard chapters.count > 1, let c = chapter(at: t) else { return time }
        let title = c.title.count > 28 ? String(c.title.prefix(27)) + "…" : c.title
        return "\(time) · \(title)"
    }

    /// Heure réelle d'un instant d'une archive (« 22:15 », réglages de
    /// l'appareil) ; nil hors archive.
    private func clockLabel(_ t: Double) -> String? {
        guard !isLive, let start = vodStartedAt, t.isFinite else { return nil }
        return start.addingTimeInterval(max(0, t)).formatted(date: .omitted, time: .shortened)
    }

    private func chapter(at t: Double) -> VodChapter? {
        var found: VodChapter? = nil
        for c in chapters where c.start <= t + 0.5 { found = c }
        return found
    }

    // MARK: – Zoom à deux doigts
    /// Comme sur l'app Twitch : le zoom part du point entre les doigts, et
    /// les déplacer pendant le pincement déplace l'image. Le point de l'image
    /// pris entre les doigts au départ reste sous eux, autant que les bords le
    /// permettent. Doigts pas relevés (PinchFocus) : zoom depuis le milieu,
    /// comme avant.
    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .updating($pinching) { _, active, _ in
                // Nouveau pincement : le départ d'un précédent, interrompu
                // sans fin (Centre de contrôle, appel), ne compte plus.
                if !active { pinch.start = nil }
                active = true
            }
            .onChanged { value in
                if pinch.start == nil {
                    pinch.start = (focus: pinch.point, fingers: pinch.fingers, zoom: zoom, pan: pan, scale: 1)
                } else if let s = pinch.start, pinch.fingersChanged(since: s.fingers) {
                    // Doigt levé puis reposé (ou un troisième) pendant le
                    // geste : le point entre les doigts saute d'un coup, et
                    // l'image sautait avec lui. Départ repris d'ici (zoom,
                    // décalage et échelle d'à présent).
                    pinch.start = (focus: pinch.point, fingers: pinch.fingers, zoom: zoom, pan: pan,
                                   scale: max(value, 0.01))
                }
                guard let start = pinch.start else { return }
                let z = min(max(start.zoom * value / start.scale, 1), 4)
                zoom = z
                guard let f0 = start.focus, let f = pinch.point else {
                    pan = clampedPan(pan, zoom: z)
                    return
                }
                // Sous les doigts au départ : le point de l'image f0, décalé
                // de start.pan et agrandi start.zoom fois autour du milieu c.
                // Il doit arriver en f, agrandi z fois.
                let c = CGPoint(x: surfaceSize.width / 2, y: surfaceSize.height / 2)
                let k = z / start.zoom
                pan = clampedPan(CGSize(width:  f.x - c.x - (f0.x - c.x - start.pan.width)  * k,
                                        height: f.y - c.y - (f0.y - c.y - start.pan.height) * k),
                                 zoom: z)
            }
            .onEnded { _ in finishPinch(showScale: true) }
    }

    /// Fin du pincement, ou geste interrompu : rapetissée jusqu'au bout,
    /// l'image reprend sa place ; sinon son décalage devient la base du glissé
    /// à un doigt — celui d'un doigt resté posé compte depuis son départ,
    /// avant le pincement, d'où le retrait de son déplacement.
    private func finishPinch(showScale: Bool) {
        pinch.start = nil
        if zoom < 1.05 {
            resetZoom()
        } else {
            panBase = CGSize(width: pan.width - pinch.drag.width, height: pan.height - pinch.drag.height)
            if showScale { flash(String(format: "%.1f×", Double(zoom))) }
        }
    }

    /// Repère global : pendant le glissé vers le bas, le lecteur descend avec
    /// le doigt ; mesuré dans son propre repère (qui bouge), le déplacement se
    /// faussait à chaque image et le lecteur avançait par à-coups.
    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: CoordinateSpace.global)
            .updating($panActive) { _, active, _ in active = true }
            .onChanged { value in
                // Appui long en cours (2×) : le doigt peut bouger un peu, il
                // ne réduit pas le lecteur et ne règle rien.
                if boostStarted { return }
                // Gardé pour la fin d'un pincement (voir finishPinch).
                pinch.drag = value.translation
                // Un glissement sur la barre de lecture ne déplace rien. Le
                // geste partant dès le premier point, il a pu commencer avant
                // que la barre ne prenne la main : le lecteur reprend sa place.
                guard !dragging else {
                    if pulling == true { onPull(0) }
                    pulling = false
                    rising = false
                    endSwipe()
                    return
                }
                // Deux doigts : c'est un zoom, le lecteur reste en place, et
                // l'image suit le point entre les doigts (zoomGesture).
                if pinching {
                    if pulling == true { onPull(0) }
                    pulling = false
                    rising = false
                    endSwipe()
                    return
                }
                if zoom > 1 {
                    // Glissé parti avant le zoom (le second doigt arrive après
                    // le premier point) : le lecteur reprend sa place, sinon il
                    // restait décalé vers le bas.
                    if pulling == true { onPull(0); pulling = false }
                    rising = false
                    pan = clampedPan(CGSize(width: panBase.width + value.translation.width,
                                            height: panBase.height + value.translation.height))
                    return
                }
                // Réglage « Volume et luminosité en glissant », en paysage :
                // parti d'un côté de l'image, un geste franchement vertical
                // règle le volume (à droite) ou la luminosité (à gauche) ; de
                // côté, rien. Le milieu garde le glissé vers le bas.
                if pulling == nil, let kind = swipeKind(at: value.startLocation) {
                    guard let vertical = PlayerSwipe.direction(for: value.translation) else { return }
                    pulling = false
                    if vertical { beginSwipe(kind) }
                }
                if swipeAdjust != nil {
                    updateSwipe(value.translation)
                    return
                }
                // Taille normale : vers le bas, le lecteur se réduit ; vers le
                // haut, l'image passe en plein écran au doigt levé ; un
                // glissement de côté ne fait rien.
                if pulling == nil {
                    pulling = PlayerPull.direction(for: value.translation)
                    rising = pulling == false && canRise && PlayerPull.rises(value.translation)
                }
                // Parti d'un bouton : il ne fait rien au doigt levé.
                if rising { PlayerPull.noteMove(-value.translation.height) }
                if pulling == true {
                    let y = max(0, value.translation.height)
                    // Garde des boutons du lecteur (voir PlayerPull.guarded).
                    PlayerPull.noteMove(y)
                    onPull(y)
                }
            }
            .onEnded { value in
                defer {
                    pulling = nil
                    rising = false
                    PlayerPull.noteEnd()
                }
                pinch.drag = .zero
                // Volume ou luminosité : la dernière valeur, puis l'indicateur
                // s'efface.
                if swipeAdjust != nil {
                    updateSwipe(value.translation)
                    endSwipe()
                    return
                }
                if zoom > 1 {
                    if pulling == true { onPull(0) }
                    panBase = pan
                    return
                }
                if rising {
                    if canRise, PlayerPull.risen(value.translation, predicted: value.predictedEndTranslation) {
                        toggleOrientation()
                        scheduleAutoHide()
                    }
                    return
                }
                guard pulling == true else { return }
                let y = max(0, value.translation.height)
                PlayerPull.noteMove(y)
                onPullEnd(y, value.predictedEndTranslation.height)
            }
    }

    /// Image agrandie déplacée à deux doigts sur un trackpad, comme dans
    /// Photos : sans cliquer. `glide` : l'élan, doigts levés.
    private func scrollPan(_ delta: CGSize, glide: Bool) {
        guard zoom > 1, !pinching else { return }
        let target = clampedPan(CGSize(width: pan.width + delta.width, height: pan.height + delta.height))
        if glide {
            withAnimation(.easeOut(duration: 0.35)) { pan = target }
        } else {
            pan = target
        }
        panBase = target
    }

    /// Glissé vers le haut : plein écran, comme le bouton de rotation et là où
    /// il sert — en portrait, image horizontale, iOS qui accepte de tourner.
    private var canRise: Bool { !isLandscape && !verticalLayout && !rotationRefused }

    /// L'image agrandie ne laisse jamais apparaître de vide : le décalage est
    /// borné à ce qui dépasse de la boîte. `zoom` : celui qui va s'appliquer
    /// (pincement en cours), sinon l'actuel.
    private func clampedPan(_ p: CGSize, zoom z: CGFloat? = nil) -> CGSize {
        let scale = z ?? zoom
        let maxX = max(0, surfaceSize.width  * (scale - 1) / 2)
        let maxY = max(0, surfaceSize.height * (scale - 1) / 2)
        return CGSize(width:  min(max(p.width,  -maxX), maxX),
                      height: min(max(p.height, -maxY), maxY))
    }

    private func resetZoom() {
        withAnimation(.easeOut(duration: 0.2)) {
            zoom = 1
            pan = .zero
        }
        panBase = .zero
        pinch.start = nil
    }

    // MARK: – Volume et luminosité au doigt (PlayerSwipes.swift)
    /// Réglage allumé, en paysage, pas sur Mac.
    private var swipesOn: Bool { store.playerSwipes && PlayerSwipe.supported && isLandscape }

    /// Ce que règle un geste parti de ce point (repère de l'écran) : tiers
    /// droit de la partie visible de l'image, le volume ; tiers gauche, la
    /// luminosité ; nil au milieu, ou réglage coupé.
    private func swipeKind(at point: CGPoint) -> PlayerSwipe? {
        guard swipesOn else { return nil }
        var area = swipeArea.frame
        // Chat posé sur l'image : il prend ses propres touchers, les tiers se
        // comptent sur ce qu'il laisse voir.
        if controlsInset > 0 {
            area.size.width -= controlsInset
            if controlsOnLeft { area.origin.x += controlsInset }
        }
        return PlayerSwipe.zone(at: point, in: area)
    }

    private func beginSwipe(_ kind: PlayerSwipe) {
        let start = kind == .volume ? SystemVolume.current : ScreenBrightness.current
        swipeAdjust = PlayerSwipeAdjust(kind: kind, start: start)
        swipeLevel.show(kind, start)
        if kind == .volume { SystemVolume.begin() }
        swipeHideTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { swipeShown = true }
    }

    /// Vers le haut, plus fort ou plus clair ; vers le bas, l'inverse.
    private func updateSwipe(_ translation: CGSize) {
        guard let adjust = swipeAdjust else { return }
        let travel = PlayerSwipe.travel(for: swipeArea.frame.height)
        let value = min(1, max(0, adjust.start - translation.height / travel))
        // Boutons du lecteur sous le doigt : rien au doigt levé (PlayerPull.guarded).
        PlayerPull.noteMove(abs(translation.height))
        swipeLevel.set(value)
        switch adjust.kind {
        case .volume:     SystemVolume.set(value)
        case .brightness: ScreenBrightness.set(value)
        }
    }

    /// Fin du geste, ou geste interrompu : la valeur atteinte reste,
    /// l'indicateur s'efface peu après.
    private func endSwipe() {
        guard let adjust = swipeAdjust else { return }
        swipeAdjust = nil
        if adjust.kind == .volume { SystemVolume.end() }
        swipeHideTask?.cancel()
        swipeHideTask = Task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { swipeShown = false }
        }
    }

    /// Retard sur le direct, à côté de « Direct » : « · −45 s », « · −2:05 » ;
    /// rien sous 15 s (une pause à peine commencée).
    private func lateLabel(_ seconds: Double) -> String {
        let s = Int(max(0, seconds).rounded())
        guard s >= 15 else { return "" }
        return s >= 60 ? " · −\(s / 60):\(String(format: "%02d", s % 60))" : " · −\(s) s"
    }

    /// Additionne les sauts tant qu'ils s'enchaînent. Un saut dans l'autre sens
    /// repart de zéro : enchaîner −10 après +30 doit afficher −10, pas +20.
    private func accumulateSeek(_ seconds: Double) {
        if seekTotal != 0, (seekTotal < 0) != (seconds < 0) { seekTotal = 0 }
        seekTotal += seconds
        let value = abs(Int(seekTotal.rounded()))
        flash("\(seekTotal < 0 ? "−" : "+")\(value) s", duration: 900_000_000)

        seekResetTask?.cancel()
        seekResetTask = Task {
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            guard !Task.isCancelled else { return }
            seekTotal = 0
        }
    }

    /// « Vitesse 1,5× », annoncé au changement et à l'ouverture. 1× se dit
    /// « Normale », comme dans le menu ⋯.
    private var speedFlash: String {
        store.t("speed") + " " + (model.speed == 1 ? store.t("speed_normal")
                                                    : VodSpeed.label(model.speed, store.lang))
    }

    /// Bandeau fugace au centre de l'image (±10 s, changement de mode du chat),
    /// à la place du bouton lecture / pause quand les commandes sont affichées.
    /// Un seul effacement en attente : celui d'un bandeau précédent effaçait
    /// aussi le suivant, trop tôt (deux doubles-tapes à 0,5 s d'écart :
    /// « +20 s » disparaissait au bout de 0,4 s).
    private func flash(_ text: String, duration: UInt64 = 700_000_000) {
        withAnimation(.easeOut(duration: 0.15)) { seekFlash = text }
        flashTask?.cancel()
        flashTask = Task {
            try? await Task.sleep(nanoseconds: duration)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { seekFlash = nil }
        }
    }

    // MARK: – Affichage des commandes
    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
        if showControls { scheduleAutoHide() } else { hideTask?.cancel() }
    }

    /// Les commandes s'effacent seules après 3,5 s d'inactivité.
    private func scheduleAutoHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.25)) { showControls = false }
            }
        }
    }

    private func timeLabel(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "0:00" }
        let total = Int(s), h = total / 3600, m = (total % 3600) / 60, sec = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec)
                     : String(format: "%d:%02d", m, sec)
    }

    /// Passe en paysage, ou revient en portrait. Indispensable : avec la
    /// rotation verrouillée sur l'iPhone, tourner le téléphone ne suffit pas
    /// à ressortir du plein écran.
    private func toggleOrientation() {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first else { return }
        let target: UIInterfaceOrientationMask = isLandscape ? .portrait : .landscapeRight
        PlayerOrientation.forcedLandscape = target == .landscapeRight
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { error in
            logger.warn("LECTEUR", "Rotation refusée", error.localizedDescription)
            // Refus (mode de fenêtre qui interdit de choisir l'orientation) :
            // rien de forcé à défaire à la fermeture, et plus de bouton.
            DispatchQueue.main.async {
                PlayerOrientation.forcedLandscape = false
                rotationRefused = true
            }
        }
        // Sans ça, iOS peut garder l'ancienne orientation tant qu'aucune vue
        // ne redemande la mise à jour.
        UIViewController.attemptRotationToDeviceOrientation()
    }
}

/// Paysage demandé par le bouton de rotation du lecteur. Avec la rotation
/// verrouillée, l'app restait couchée une fois le lecteur fermé ou réduit :
/// sur iPhone, elle revient alors au portrait. L'iPad, ou un téléphone
/// simplement tourné (rotation libre), garde son orientation. Appelé
/// seulement depuis l'interface (fil principal).
enum PlayerOrientation {
    static var forcedLandscape = false
    /// Paysage forcé quand le PiP a réduit le lecteur (réduction qui l'a
    /// perdu) : remis quand la fenêtre le rouvre (pipRestore de MainTabView).
    static var landscapeBeforePiP = false

    /// Paysage du bouton de rotation, remis au retour d'un PiP. iPhone
    /// seulement, une fois le paysage permis (lecteur en grand).
    static func forceLandscape() {
        guard UIDevice.current.userInterfaceIdiom == .phone,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        forcedLandscape = true
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { error in
            logger.warn("LECTEUR", "Rotation refusée", error.localizedDescription)
            DispatchQueue.main.async { forcedLandscape = false }
        }
        UIViewController.attemptRotationToDeviceOrientation()
    }

    static func restorePortraitIfForced() {
        guard forcedLandscape else { return }
        forcedLandscape = false
        guard UIDevice.current.userInterfaceIdiom == .phone,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              scene.effectiveGeometry.interfaceOrientation.isLandscape else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { error in
            logger.warn("LECTEUR", "Retour au portrait refusé", error.localizedDescription)
        }
        UIViewController.attemptRotationToDeviceOrientation()
    }
}

/// Largeur mesurée de la bulle du temps visé (voir `scrubBubble`).
private struct BubbleWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: – Bouton AirPlay
/// Sélecteur de sortie (AirPlay) natif d'iOS.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(red: 0.57, green: 0.27, blue: 1, alpha: 1)
        v.prioritizesVideoDevices = true
        v.backgroundColor = .clear
        // Bouton UIKit : la garde du glissé du lecteur passe par un geste
        // (voir PlayerPullTouchGuard), pas par PlayerPull.guarded.
        v.addGestureRecognizer(PlayerPullTouchGuard(target: nil, action: nil))
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

// MARK: – Pause pub de la chaîne
/// Bandeau d'une pause pub cousue par Twitch (AdBreakWatcher) : ce qu'est
/// l'écran violet, et dans combien de temps le direct revient. Rien hors
/// pause. `compact` : une ligne, pour les tuiles du multi-live.
struct AdBreakBanner: View {
    @ObservedObject var watcher: AdBreakWatcher
    var compact = false

    @EnvironmentObject private var store: AppStore

    /// Un abonné qui ne profite pas de son abonnement sans pub : sans session
    /// web, la connecter ; avec, mais réglage coupé, l'activer (l'astuce
    /// disait de connecter une session déjà là). Rien sans compte Twitch.
    private var hintKey: String? {
        guard !store.accountHidden else { return nil }
        if (store.twitchWebToken ?? "").isEmpty { return "ad_break_login_hint" }
        return store.subAdFree ? nil : "ad_break_setting_hint"
    }

    var body: some View {
        if let left = watcher.remaining {
            Group {
                if compact {
                    HStack(spacing: 5) {
                        Image(systemName: "megaphone.fill").font(.system(size: 10, weight: .bold))
                        Text(store.t("ad_break_short").replacingOccurrences(of: "{n}", with: "\(left)"))
                            .font(.system(size: 11, weight: .bold))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 9).frame(height: 24)
                    .background(Capsule().fill(Color.black.opacity(0.65)))
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: "megaphone.fill").font(.system(size: 12, weight: .bold))
                            Text(store.t("ad_break_title")).font(.system(size: 13, weight: .bold))
                        }
                        Text(store.t("ad_break_sub").replacingOccurrences(of: "{n}", with: "\(left)"))
                            .font(.system(size: 12, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        if let hintKey {
                            Text(store.t(hintKey))
                                .font(.system(size: 11))
                                .opacity(0.75)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .frame(maxWidth: 360, alignment: .leading)
                    .background(Color.black.opacity(0.7))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.tPurple.opacity(0.6), lineWidth: 1))
                }
            }
            .foregroundColor(.white)
            .allowsHitTesting(false)
            .transition(.opacity)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: – Boutons de la barre du lecteur
/// Mode flex : les boutons de la barre du bas en tuiles (flexPanel).
private struct PlayerTilesKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Boutons de la barre du lecteur dessinés en tuiles (mode flex).
    var playerTiles: Bool {
        get { self[PlayerTilesKey.self] }
        set { self[PlayerTilesKey.self] = newValue }
    }
}

/// Bouton de la barre du lecteur : rond de verre sur l'image ; tuile grise
/// qui prend la largeur offerte sous le pli du mode flex (playerTiles).
private struct PlayerBarButton: View {
    let icon: String
    let action: () -> Void
    @Environment(\.playerTiles) private var tiles

    var body: some View {
        Button { PlayerPull.guarded(action) } label: {
            if tiles {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 50, maxHeight: 50)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.11)))
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 32, height: 32)
                    .tGlass(in: Circle(), fallback: Color.black.opacity(0.4), clear: true)
            }
        }
        .buttonStyle(.plain)
    }
}
