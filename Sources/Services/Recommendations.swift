import SwiftUI

// ═══════════════════════════════════════════════════════════════════════════
//  Recommandations de Twitch, comme sur twitch.tv :
//   - « Chaînes live pour toi », sous les suivies de l'accueil : celles du
//     compte avec la session web, sinon 10 directs génériques dans la langue
//     de l'app (Twitch suit Accept-Language) ;
//   - « Les spectateurs de X regardent aussi » : 5 directs proches d'une
//     chaîne (sa page, la fiche du direct dans le lecteur), sans compte.
//  Requête GQL personalSections : document anonyme, sans operationName ni
//  jeton d'intégrité. X-Device-Id obligatoire : sans lui, Twitch rend une
//  liste mondiale sans rapport (POPULAR_SECTION).
//  Liste vide ou demande en échec : la section reste cachée, jamais d'erreur
//  affichée. Réglages → Général → Recommandations les coupe partout.
//  Fichier propre à l'app iPhone, iPad et Mac : l'Apple TV n'a pas ces vues.
// ═══════════════════════════════════════════════════════════════════════════

/// Un direct recommandé : de quoi faire une ligne (photo, nom, catégorie,
/// spectateurs) et l'ouvrir.
struct RecommendedLive: Identifiable, Equatable {
    var id: String { login }
    let login: String
    let name: String
    let avatar: String
    let title: String
    let game: String
    let gameId: String
    let viewers: Int
    let tags: [String]
    let startedAt: Date?
    let thumbnail: String

    /// Le direct sous la forme des listes : règles de masquage (chaîne,
    /// catégorie, tags) et menus du multi-live.
    var stream: TwitchStream {
        TwitchStream(id: login, userLogin: login, userName: name, title: title, gameName: game,
                     viewerCount: viewers, thumbnailURL: thumbnail, tags: tags, gameId: gameId,
                     startedAt: startedAt)
    }
}

@MainActor
final class Recommendations: ObservableObject {
    static let shared = Recommendations()
    private init() {}

    /// Listes gardées 5 min : Twitch les renouvelle peu, et l'accueil se
    /// relit toutes les 3 min.
    static let ttl: TimeInterval = 300

    /// « Chaînes live pour toi », telles que Twitch les donne (les suivies
    /// et les masquées sont écartées à l'affichage : elles changent sans lui).
    @Published private(set) var forYou: [RecommendedLive] = []
    /// Pour qui et dans quelle langue `forYou` a été lue (session web
    /// comprise, gardée en mémoire seulement).
    private var forYouKey = ""
    private var forYouAt = Date.distantPast
    private var forYouTask: (key: String, task: Task<Void, Never>)?

    /// « Regardent aussi », par chaîne et par langue (« fr|<login> »).
    @Published private(set) var similarLists: [String: [RecommendedLive]] = [:]
    private var similarAt: [String: Date] = [:]
    private var similarTasks: [String: Task<Void, Never>] = [:]

    // MARK: Chaînes live pour toi

    /// Relit la liste si elle a plus de 5 min, ou si la session web ou la
    /// langue a changé (l'ancienne liste disparaît aussitôt : elle était
    /// celle d'un autre compte). En cas d'échec, la liste d'avant reste.
    func refreshForYou(webToken: String?, lang: Lang) async {
        let token = webToken.flatMap { $0.isEmpty ? nil : $0 }
        let key = "\(lang.rawValue)|\(token ?? "")"
        if key == forYouKey, Date().timeIntervalSince(forYouAt) < Self.ttl { return }
        if let running = forYouTask, running.key == key { await running.task.value; return }
        if key != forYouKey {
            forYou = []
            forYouKey = key
            forYouAt = .distantPast
        }
        let task = Task { [weak self] in
            let list = await fetchRecommendedLives(.forYou, webToken: token, lang: lang)
            guard let self, self.forYouKey == key, let list else { return }
            self.forYou = list
            self.forYouAt = Date()
        }
        forYouTask = (key, task)
        await task.value
        if forYouTask?.key == key { forYouTask = nil }
    }

    // MARK: Les spectateurs de X regardent aussi

    /// Directs proches de `login` déjà lus (vide s'ils ne le sont pas encore).
    func similar(to login: String, lang: Lang) -> [RecommendedLive] {
        similarLists[Self.similarKey(login, lang)] ?? []
    }

    /// Lit les directs proches de `login` (5 min de cache par chaîne).
    func loadSimilar(to login: String, lang: Lang) async {
        let l = login.lowercased()
        guard isTwitchLogin(l) else { return }
        let key = Self.similarKey(l, lang)
        if let at = similarAt[key], Date().timeIntervalSince(at) < Self.ttl { return }
        if let running = similarTasks[key] { await running.value; return }
        let task = Task { [weak self] in
            let list = await fetchRecommendedLives(.similar(l), webToken: nil, lang: lang)
            guard let self, let list else { return }
            self.prune()
            self.similarLists[key] = list
            self.similarAt[key] = Date()
        }
        similarTasks[key] = task
        await task.value
        similarTasks[key] = nil
    }

    private static func similarKey(_ login: String, _ lang: Lang) -> String {
        "\(lang.rawValue)|\(login.lowercased())"
    }

    /// Au plus 40 chaînes gardées : les plus anciennes partent.
    private func prune() {
        guard similarAt.count >= 40 else { return }
        for (key, _) in similarAt.sorted(by: { $0.value < $1.value }).prefix(similarAt.count - 30) {
            similarAt[key] = nil
            similarLists[key] = nil
        }
    }
}

// MARK: – Requête GQL

enum RecommendationKind {
    /// « Chaînes live pour toi » (RECOMMENDED_SECTION).
    case forYou
    /// « Les spectateurs de <login> regardent aussi » (SIMILAR_SECTION).
    case similar(String)
}

/// Pseudo Twitch valide, avant de l'écrire dans le texte d'une requête.
func isTwitchLogin(_ login: String) -> Bool {
    login.range(of: "^[a-z0-9_]{1,25}$", options: .regularExpression) != nil
}

/// Langue demandée à Twitch : celle de l'app.
private func recommendationLanguage(_ lang: Lang) -> String {
    switch lang {
    case .fr: return "fr-FR"
    case .en: return "en-US"
    case .es: return "es-ES"
    case .ru: return "ru-RU"
    case .it: return "it-IT"
    case .ja: return "ja-JP"
    case .ar: return "ar"
    case .zhHant: return "zh-TW"
    }
}

private func recommendationQuery(_ kind: RecommendationKind) -> String? {
    let context = "platform:\"web\", clientApp:\"twilight\", referrerDomain:\"\", viewportHeight:900, viewportWidth:1400"
    let input: String
    switch kind {
    case .forYou:
        input = "sectionInputs:[RECOMMENDED_SECTION], recommendationContext:{\(context), location:\"home\"}"
    case .similar(let login):
        guard isTwitchLogin(login) else { return nil }
        input = "sectionInputs:[SIMILAR_SECTION], recommendationContext:{\(context), location:\"channel\", "
            + "channelName:\"\(login)\"}, contextChannelName:\"\(login)\""
    }
    return "query { personalSections(input:{\(input)}) { type items { __typename "
        + "... on PersonalSectionChannel { user { id login displayName profileImageURL(width: 70) } "
        + "content { __typename ... on Stream { id title viewersCount previewImageURL(width: 440, height: 248) "
        + "createdAt game { id displayName } freeformTags { name } } } } } } }"
}

/// Recommandations de Twitch. Avec la session web, la liste du compte ;
/// refusée (session expirée), la liste générique plutôt que rien. nil :
/// pas de réponse utilisable (la section reste cachée).
func fetchRecommendedLives(_ kind: RecommendationKind, webToken: String?, lang: Lang) async -> [RecommendedLive]? {
    if let webToken, !webToken.isEmpty,
       let list = await personalSections(kind, webToken: webToken, lang: lang) {
        return list
    }
    return await personalSections(kind, webToken: nil, lang: lang)
}

private func personalSections(_ kind: RecommendationKind, webToken: String?, lang: Lang) async -> [RecommendedLive]? {
    let wanted: String
    switch kind {
    case .forYou:  wanted = "RECOMMENDED_SECTION"
    case .similar: wanted = "SIMILAR_SECTION"
    }
    guard let url = URL(string: "https://gql.twitch.tv/gql"),
          let query = recommendationQuery(kind),
          let body = try? JSONSerialization.data(withJSONObject: ["query": query]) else { return nil }
    var req = URLRequest(url: url, timeoutInterval: 10)
    req.httpMethod = "POST"
    req.setValue(kGQLClientID, forHTTPHeaderField: "Client-Id")
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue(recommendationLanguage(lang), forHTTPHeaderField: "Accept-Language")
    // Celui des requêtes au nom du compte : stable pour cette installation.
    req.setValue(twitchWebDeviceId(), forHTTPHeaderField: "X-Device-Id")
    if let webToken { req.setValue("OAuth \(webToken)", forHTTPHeaderField: "Authorization") }
    req.httpBody = body
    guard let (data, resp) = try? await URLSession.shared.tracedData(for: req) else {
        logger.warn("GQL", "Recommandations indisponibles", "\(wanted) · réseau")
        return nil
    }
    let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
    guard status == 200, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        logger.warn("GQL", "Recommandations indisponibles", "\(wanted) · HTTP \(status)")
        return nil
    }
    guard let sections = (json["data"] as? [String: Any])?["personalSections"] as? [[String: Any]] else {
        logger.warn("GQL", "Recommandations indisponibles", "\(wanted) · \(gqlErrorSummary(json))")
        return nil
    }
    // La section demandée ; pour « pour toi », la liste populaire en repli.
    // « Regardent aussi » n'en prend pas d'autre : une liste sans rapport
    // avec la chaîne porterait un titre faux.
    let accepted: [String]
    switch kind {
    case .forYou:  accepted = ["RECOMMENDED_SECTION", "POPULAR_SECTION"]
    case .similar: accepted = ["SIMILAR_SECTION"]
    }
    guard let section = accepted.lazy.compactMap({ name in sections.first { $0["type"] as? String == name } }).first else {
        return []
    }
    var seen = Set<String>()
    return (section["items"] as? [[String: Any]] ?? []).compactMap { item -> RecommendedLive? in
        guard item["__typename"] as? String == "PersonalSectionChannel",
              let user = item["user"] as? [String: Any],
              let login = (user["login"] as? String)?.lowercased(), !login.isEmpty,
              let stream = item["content"] as? [String: Any],
              stream["__typename"] as? String == "Stream",
              seen.insert(login).inserted else { return nil }
        let game = stream["game"] as? [String: Any]
        return RecommendedLive(
            login: login,
            name: user["displayName"] as? String ?? login,
            avatar: user["profileImageURL"] as? String ?? "",
            title: stream["title"] as? String ?? "",
            game: game?["displayName"] as? String ?? "",
            gameId: game?["id"] as? String ?? "",
            viewers: stream["viewersCount"] as? Int ?? 0,
            tags: (stream["freeformTags"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String },
            startedAt: parseTwitchDate(stream["createdAt"] as? String),
            thumbnail: stream["previewImageURL"] as? String ?? "")
    }
}

// MARK: – Vues

/// Une ligne, comme celles des suivies : photo, nom, catégorie, spectateurs.
/// Un toucher ouvre le direct ; l'appui long, sa chaîne, le multi-live ou le
/// masquage.
struct RecommendedLiveRow: View {
    let live: RecommendedLive
    /// Faux dans la fiche du lecteur : une page de chaîne ouverte de là ne
    /// passerait pas par-dessus la feuille.
    var menu = true
    let onPlay: () -> Void

    var body: some View {
        if menu {
            row.contextMenu { RecommendedMenu(live: live) }
        } else {
            row
        }
    }

    private var row: some View {
        Button(action: onPlay) {
            HStack(spacing: TSpace.md) {
                RecommendedAvatar(url: live.avatar, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(live.name)
                        .font(.tSystem(size: 15, weight: .semibold))
                        .foregroundColor(.tText)
                        .lineLimit(1)
                    if !live.game.isEmpty {
                        Text(live.game)
                            .font(.tSystem(size: 12))
                            .foregroundColor(.tMuted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: TSpace.sm)
                RecommendedViewers(count: live.viewers)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// Carte étroite pour la rangée qui défile de côté (page d'une chaîne) :
/// les mêmes informations qu'une ligne.
struct RecommendedLiveChip: View {
    let live: RecommendedLive
    let onPlay: () -> Void

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: TSpace.sm) {
                RecommendedAvatar(url: live.avatar, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(live.name)
                        .font(.tSystem(size: 14, weight: .semibold))
                        .foregroundColor(.tText)
                        .lineLimit(1)
                    if !live.game.isEmpty {
                        Text(live.game)
                            .font(.tSystem(size: 11))
                            .foregroundColor(.tMuted)
                            .lineLimit(1)
                    }
                    RecommendedViewers(count: live.viewers)
                }
            }
            .padding(.horizontal, TSpace.md)
            .padding(.vertical, TSpace.sm)
            .frame(width: TType.isAccessibility ? 240 : 176, alignment: .leading)
            .background(Color.tCard)
            .cornerRadius(TRadius.chip)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .contextMenu { RecommendedMenu(live: live) }
    }
}

private struct RecommendedAvatar: View {
    let url: String
    let size: CGFloat

    var body: some View {
        AsyncImage(url: URL(string: url)) { img in
            img.resizable().scaledToFill()
        } placeholder: {
            Circle().fill(Color.tSurface)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.tLive, lineWidth: 1.5))
    }
}

private struct RecommendedViewers: View {
    let count: Int

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(Color.tLive).frame(width: 7, height: 7)
            Text(formatViewers(count))
                .font(.tSystem(size: 12, weight: .semibold).monospacedDigit())
                .foregroundColor(.tMuted)
        }
        .fixedSize()
    }
}

/// Appui long : la chaîne, le multi-live, masquer la chaîne ou sa catégorie.
private struct RecommendedMenu: View {
    let live: RecommendedLive
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Button { store.openChannelPage(live.login) } label: {
            Label(store.t("see_channel"), systemImage: "person.crop.square")
        }
        MultiLiveMenuButton(login: live.login, name: live.name)
        HideMenuButtons(stream: live.stream)
    }
}

/// « Les spectateurs de X regardent aussi » sur la page d'une chaîne : une
/// rangée qui défile de côté, sous l'aperçu du direct. Rien tant que la
/// liste est vide (la page la demande, voir SearchView).
struct SimilarLivesRow: View {
    let login: String
    let onPlay: (String) -> Void
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var recs = Recommendations.shared

    var body: some View {
        let lives = shownSimilarLives(recs, store, login)
        if !lives.isEmpty {
            VStack(alignment: .leading, spacing: TSpace.sm) {
                TSectionHeader(store.t("recs_also_watch").replacingOccurrences(of: "{c}", with: login),
                               icon: "person.2.fill")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: TSpace.sm) {
                        ForEach(lives) { live in
                            RecommendedLiveChip(live: live) { onPlay(live.login) }
                        }
                    }
                    .padding(.horizontal, TSpace.lg)
                }
            }
        }
    }
}

/// La même liste dans la fiche du direct du lecteur (une section de List).
struct SimilarLivesSection: View {
    let login: String
    let channelName: String
    let onPlay: (String) -> Void
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var recs = Recommendations.shared

    var body: some View {
        let lives = shownSimilarLives(recs, store, login)
        if !lives.isEmpty {
            Section {
                ForEach(lives) { live in
                    RecommendedLiveRow(live: live, menu: false) { onPlay(live.login) }
                }
            } header: {
                Text(store.t("recs_also_watch").replacingOccurrences(of: "{c}", with: channelName))
            }
            .listRowBackground(Color.tCard)
        }
    }
}

/// Directs proches à montrer : sans la chaîne elle-même ni les masqués, et
/// rien si les recommandations sont coupées.
@MainActor
private func shownSimilarLives(_ recs: Recommendations, _ store: AppStore, _ login: String) -> [RecommendedLive] {
    guard store.showRecommendations else { return [] }
    let own = login.lowercased()
    return Array(recs.similar(to: own, lang: store.lang)
        .filter { $0.login != own && store.showsStream($0.stream) }
        .prefix(5))
}
