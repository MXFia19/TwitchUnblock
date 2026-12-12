import AVFoundation

// ═══════════════════════════════════════════════════════════════════════════
//  Ce que le lecteur vidéo ne disait pas : erreurs HLS (segment ou playlist
//  refusés, code HTTP, serveur) et lecture bloquée faute de données. Écouté
//  une fois pour tous les lecteurs (immersif, Apple, multi-live, Apple TV),
//  dans le journal : quand un direct coupe, on voit pourquoi.
//  Seul le serveur est noté, jamais l'adresse complète (elle porte le jeton
//  de lecture).
// ═══════════════════════════════════════════════════════════════════════════
enum PlaybackDiagnostics {
    private static var started = false
    /// Éléments des aperçus de Découvrir : leurs erreurs ne sont pas celles
    /// du lecteur (elles partaient dans les retours). Fil principal.
    private static let ignored = NSHashTable<AVPlayerItem>.weakObjects()

    static func ignore(_ item: AVPlayerItem) { ignored.add(item) }

    static func start() {
        guard !started else { return }
        started = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: .AVPlayerItemNewErrorLogEntry, object: nil, queue: .main) { note in
            guard let item = note.object as? AVPlayerItem, !PlaybackDiagnostics.ignored.contains(item),
                  let event = item.errorLog()?.events.last else { return }
            let host = event.uri.flatMap { URL(string: $0)?.host } ?? "?"
            let code = event.errorStatusCode
            // Le journal regroupe les répétitions (« ×N ») : une rafale de
            // segments refusés reste une seule ligne.
            logger.warn("LECTEUR", code >= 400 ? "Segment ou playlist refusé (HTTP \(code))" : "Erreur de lecture HLS",
                        "\(event.errorDomain) \(code) · \(host)\(event.errorComment.map { " · \($0)" } ?? "")")
        }
        nc.addObserver(forName: .AVPlayerItemPlaybackStalled, object: nil, queue: .main) { note in
            if let item = note.object as? AVPlayerItem, PlaybackDiagnostics.ignored.contains(item) { return }
            let host = ((note.object as? AVPlayerItem)?.asset as? AVURLAsset)?.url.host ?? "?"
            logger.warn("LECTEUR", "Lecture bloquée : plus de données (réseau trop lent ?)", host)
        }

        // ── Journal détaillé ────────────────────────────────────────
        // Ce qu'iOS dit de chaque élément : qualité qu'il a prise et débit
        // mesuré, calages, images perdues (une ligne par qualité jouée).
        // Serveur seul : le chemin d'une playlist de Twitch porte sa signature.
        nc.addObserver(forName: .AVPlayerItemNewAccessLogEntry, object: nil, queue: .main) { note in
            guard AppLogger.isDetailed, let item = note.object as? AVPlayerItem,
                  !PlaybackDiagnostics.ignored.contains(item), let e = item.accessLog()?.events.last else { return }
            logger.trace("LECTEUR", "Accès HLS vu par iOS", accessSummary(e))
        }
        nc.addObserver(forName: AVPlayerItem.timeJumpedNotification, object: nil, queue: .main) { note in
            guard AppLogger.isDetailed, let item = note.object as? AVPlayerItem,
                  !PlaybackDiagnostics.ignored.contains(item) else { return }
            logger.trace("LECTEUR", "Saut dans la lecture", String(format: "à %.1f s", item.currentTime().seconds))
        }
        nc.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { note in
            guard let item = note.object as? AVPlayerItem, !PlaybackDiagnostics.ignored.contains(item) else { return }
            logger.trace("LECTEUR", "Fin de l'élément atteinte")
        }
        // Session audio (hors du fil principal : lire la sortie interroge iOS).
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil) { note in
            guard AppLogger.isDetailed else { return }
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) ?? 0
            let outputs = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType.rawValue).joined(separator: ", ")
            logger.trace("SON", "Sortie audio changée", "raison \(reason) · \(outputs.isEmpty ? "aucune" : outputs)")
        }
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { note in
            guard AppLogger.isDetailed else { return }
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            logger.trace("SON", began ? "Interruption du son (début)" : "Interruption du son (fin)")
        }
        // L'instant où les services média d'iOS tombent : à comparer avec
        // « Fil principal bloqué » et leur redémarrage (-11819).
        nc.addObserver(forName: AVAudioSession.mediaServicesWereLostNotification, object: nil, queue: nil) { _ in
            logger.trace("SON", "Services média d'iOS perdus")
        }
    }

    /// Une ligne du journal d'accès d'iOS (AVPlayerItemAccessLogEvent).
    private static func accessSummary(_ e: AVPlayerItemAccessLogEvent) -> String {
        let host = e.uri.flatMap { URL(string: $0)?.host } ?? "?"
        func mbps(_ bits: Double) -> String { bits > 0 ? String(format: "%.1f Mb/s", bits / 1_000_000) : "?" }
        return "\(host) · annoncé \(mbps(e.indicatedBitrate)) · mesuré \(mbps(e.observedBitrate))"
            + " · \(e.numberOfStalls) calage(s) · \(e.numberOfDroppedVideoFrames) image(s) perdue(s)"
            + String(format: " · démarrage %.1f s · %.0f s lues", max(0, e.startupTime), max(0, e.durationWatched))
    }
}
