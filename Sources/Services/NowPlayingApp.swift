import Foundation

// ═══════════════════════════════════════════════════════════════════════════
//  L'app que « À l'écoute » ouvre (Dynamic Island, écran verrouillé).
//
//  Sur certaines installations hors App Store, toucher la Dynamic Island
//  ouvre une autre app (Spotify, fb_mwqgdld9) alors que c'est la nôtre qui
//  joue. Cause exacte non établie ; l'identifiant générique d'un certificat
//  (« ÉQUIPE.* », voir SigningInfo) est soupçonné.
//
//  On nomme donc l'app à iOS, comme WebKit le fait pour l'app qui affiche une
//  page qui joue (MediaSessionManagerCocoa.mm) :
//  MRMediaRemoteSetParentApplication, fonction PRIVÉE de MediaRemote. Elle ne
//  rend rien : demandé ne veut pas dire accepté par iOS.
//
//  Fonction privée : compilée seulement dans l'IPA (TU_SIDELOAD, posé par
//  buildipa.sh). Absente de TestFlight, dont le workflow le vérifie, et de la
//  version Mac.
// ═══════════════════════════════════════════════════════════════════════════
enum NowPlayingApp {
    /// À appeler sur le fil principal, une fois « À l'écoute » publié.
    static func claim() {
        #if TU_SIDELOAD && !targetEnvironment(macCatalyst)
        guard let api, let id = installedIdentifier, let origin = api.localOrigin() else {
            note("indisponible")
            return
        }
        api.setParent(origin, id as CFString)
        note("demandée")
        #endif
    }

    #if TU_SIDELOAD && !targetEnvironment(macCatalyst)
    private typealias LocalOrigin = @convention(c) () -> UnsafeRawPointer?
    private typealias SetParent = @convention(c) (UnsafeRawPointer, CFString) -> Void

    /// Les deux fonctions, cherchées une fois ; nil si cet iOS ne les a pas.
    private static let api: (localOrigin: LocalOrigin, setParent: SetParent)? = {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY),
              let origin = dlsym(lib, "MRMediaRemoteGetLocalOrigin"),
              let parent = dlsym(lib, "MRMediaRemoteSetParentApplication") else { return nil }
        return (unsafeBitCast(origin, to: LocalOrigin.self), unsafeBitCast(parent, to: SetParent.self))
    }()

    /// Identifiant de l'app installée, lu sur le disque à partir du vrai
    /// exécutable : sous LiveContainer, Bundle.main se dit le nôtre alors
    /// qu'iOS ne connaît que l'hôte (HostEnvironment).
    private static let installedIdentifier: String? = {
        if let end = HostEnvironment.processExecutable.range(of: ".app/") {
            let app = URL(fileURLWithPath: String(HostEnvironment.processExecutable[..<end.lowerBound]) + ".app")
            if let data = try? Data(contentsOf: app.appendingPathComponent("Info.plist")),
               let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
               let id = info["CFBundleIdentifier"] as? String { return id }
        }
        return Bundle.main.bundleIdentifier
    }()

    private static var noted: String?
    /// Une ligne au journal par résultat, pas une par mise à jour.
    private static func note(_ result: String) {
        guard noted != result else { return }
        noted = result
        let signature = SigningInfo.applicationIdentifier == nil ? "signature illisible"
            : SigningInfo.signedForOtherIdentifier ? "signée avec un autre identifiant" : "signée avec son identifiant"
        logger.info("LECTEUR", "App de la Dynamic Island : \(result)",
                    "\(installedIdentifier ?? "?") · \(signature)")
    }
    #endif
}
