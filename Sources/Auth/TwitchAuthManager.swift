import Foundation
import AuthenticationServices

final class TwitchAuthManager: NSObject, ASWebAuthenticationPresentationContextProviding {

    static let shared = TwitchAuthManager()
    private override init() {}

    private var session: ASWebAuthenticationSession?
    /// Connexion en cours (login) : une seconde est refusée.
    private var loggingIn = false

    /// Posé à la première déconnexion, jamais retiré : dès lors, chaque
    /// connexion se fait dans une session privée, sans les cookies de Safari.
    /// Twitch s'y souvient du compte et reconnectait aussitôt le même — se
    /// déconnecter pour passer sur un autre compte ramenait au premier.
    /// Gardé ensuite : une reconnexion ordinaire repasserait sinon par Safari,
    /// toujours connecté à l'ancien compte.
    static let privateSessionKey = "auth_private_session"

    /// Posé quand une connexion a accordé les outils de modération du chat
    /// (kModScopes) : les connexions suivantes les redemandent, sinon se
    /// reconnecter les perdait. Retiré à la déconnexion (AppStore.logout).
    static let modToolsKey = "auth_mod_tools"

    /// Ouvre le flow OAuth Twitch et retourne le token si succès.
    /// - Parameter forceVerify: false = silencieux si déjà connecté dans Safari (< 1s)
    ///                          true  = re-login visible garanti (token fraîchement émis)
    /// - Parameter chooseAccount: session privée, identifiants demandés
    ///                            (changement de compte).
    /// - Parameter mod: droits de modération en plus (« Activer les outils
    ///                  de modération » du chat), jamais à la connexion ordinaire.
    func login(forceVerify: Bool = false, chooseAccount: Bool = false, mod: Bool = false) async -> String? {
        // Une connexion à la fois : une seconde remplaçait la session de la
        // première, dont l'attente ne finissait jamais.
        guard !loggingIn else { return nil }
        loggingIn = true
        defer { loggingIn = false }
        let isPrivate = chooseAccount || UserDefaults.standard.bool(forKey: Self.privateSessionKey)
        if chooseAccount { UserDefaults.standard.set(true, forKey: Self.privateSessionKey) }
        let forceVerify = forceVerify || isPrivate
        let withMod = mod || UserDefaults.standard.bool(forKey: Self.modToolsKey)
        let expectedState = UUID().uuidString
        var comps = URLComponents(string: "https://id.twitch.tv/oauth2/authorize")!
        comps.queryItems = [
            .init(name: "client_id",     value: kHelixClientID),
            .init(name: "redirect_uri",  value: kRedirectURI),
            .init(name: "response_type", value: "token"),
            // user:manage:chat_color : Twitch a retiré les commandes /color de l'IRC
            // en 2023, la couleur passe désormais par l'API Helix.
            .init(name: "scope",         value: "user:read:follows chat:read chat:edit user:manage:chat_color"
                                                + (withMod ? " " + kModScopes : "")),
            .init(name: "force_verify",  value: forceVerify ? "true" : "false"),
            // Valeur aléatoire vérifiée au retour : seul le retour de CETTE
            // demande de connexion est accepté.
            .init(name: "state",         value: expectedState),
        ]
        guard let authURL = comps.url else { return nil }

        logger.info("AUTH", forceVerify ? "Login Twitch (force_verify: true)…"
                                        : "Login Twitch silencieux (force_verify: false)…",
                    isPrivate ? "session privée" : nil)

        return await withCheckedContinuation { (reply: CheckedContinuation<String?, Never>) in
            // Une seule réponse, quoi qu'iOS appelle (session refusée au
            // démarrage puis rappel quand même) : reprise deux fois, l'attente
            // ferait planter l'app.
            let continuation = SingleReply(reply)
            let s = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: "twitchunblock"
            ) { callbackURL, error in
                guard error == nil,
                      let url = callbackURL else {
                    logger.warn("AUTH", "OAuth annulé ou erreur",
                                error?.localizedDescription ?? "callbackURL nil")
                    continuation.resume(returning: nil)
                    return
                }

                // Paramètres lus proprement, dans le fragment (#access_token=…)
                // ou la query (?access_token=…). L'ancien découpage par texte
                // prenait l'adresse entière pour un jeton quand il manquait
                // (par ex. « twitchunblock://auth?error=… »).
                var fragmentComps = URLComponents()
                fragmentComps.query = url.fragment
                let items: [URLQueryItem] =
                    (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
                    + (fragmentComps.queryItems ?? [])
                func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
                if let token = value("access_token"), !token.isEmpty,
                   token.allSatisfy({ $0.isLetter || $0.isNumber }),
                   // Absent : ancienne page auth.html encore en cache, qui ne
                   // le transmettait pas. Présent, il doit correspondre.
                   value("state") == nil || value("state") == expectedState {
                    logger.debug("AUTH", "Token reçu", withMod ? "outils de modération compris" : nil)
                    // Twitch ne donne le jeton qu'avec tous les droits demandés.
                    if withMod { UserDefaults.standard.set(true, forKey: Self.modToolsKey) }
                    continuation.resume(returning: token)
                    return
                }

                // Autorisation refusée sur Twitch (« Annuler ») : auth.html
                // renvoie maintenant l'erreur à l'app, qui ferme la page.
                if let err = value("error") {
                    logger.warn("AUTH", "Connexion refusée sur Twitch",
                                value("error_description") ?? err)
                } else {
                    logger.error("AUTH", "Token absent ou state invalide", nil)
                }
                continuation.resume(returning: nil)
            }
            s.presentationContextProvider = self
            // false = partage la session Safari (l'utilisateur reste connecté
            // entre les logins) ; true après une déconnexion, voir plus haut.
            s.prefersEphemeralWebBrowserSession = isPrivate
            self.session = s
            // Session qui ne démarre pas (une autre affichée, pas de fenêtre) :
            // son rappel ne viendra jamais — l'attente restait sans fin, roue
            // et boutons « Se connecter » bloqués.
            DispatchQueue.main.async {
                if !s.start() {
                    logger.warn("AUTH", "OAuth : la page de connexion n'a pas pu s'ouvrir", nil)
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    // MARK: – ASWebAuthenticationPresentationContextProviding
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}

/// Réponse d'une attente, donnée une fois : les suivantes sont ignorées.
private final class SingleReply {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<String?, Never>?

    init(_ continuation: CheckedContinuation<String?, Never>) { self.continuation = continuation }

    func resume(returning value: String?) {
        lock.lock()
        let waiting = continuation
        continuation = nil
        lock.unlock()
        waiting?.resume(returning: value)
    }
}
