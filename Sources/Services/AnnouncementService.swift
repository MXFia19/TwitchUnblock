import Foundation
import SwiftUI

// MARK: – Annonces du développeur
//
// Un message publié depuis /stats (outils développeur) et gardé par le Worker
// jusqu'à expiration. L'app le relit à l'ouverture et au retour au premier
// plan, au plus toutes les 30 min, lancement compris (5 min, et à chaque
// lancement, avant le 23/12/2026 : quota du Worker gratuit), et l'affiche en
// haut de l'accueil, jusqu'à ce qu'on le ferme ou qu'il expire. Entre deux
// lectures, la dernière réponse reçue reste affichée, même après une
// relance de l'app.
@MainActor
final class AnnouncementService: ObservableObject {
    static let shared = AnnouncementService()

    struct Announcement: Equatable, Identifiable {
        let id: String
        let title: String
        let message: String
        let link: URL?
        /// Boutons vers le formulaire de signalement, choisis dans /stats ou
        /// /announce (Worker, cleanAnnounceAction) : « bug », « idea », ou
        /// « feedback » pour les deux.
        let action: String?
        let until: Date

        /// Types du formulaire ouverts par ces boutons, dans l'ordre.
        var feedbackKinds: [FeedbackSheet.Kind] {
            switch action {
            case "bug":      return [.bug]
            case "idea":     return [.idea]
            case "feedback": return [.bug, .idea]
            default:         return []
            }
        }
    }

    @Published private(set) var current: Announcement? = nil

    private let dismissedKey = "announcement_dismissed"
    private let reactedKey = "announcement_reacted"

    /// Réactions proposées (mêmes que sur le site et côté Worker).
    static let reactions = ["👍", "❤️", "🔥", "😂", "👎"]
    /// Réaction de cet appareil, par annonce.
    @Published private(set) var reacted: [String: String] =
        UserDefaults.standard.dictionary(forKey: "announcement_reacted") as? [String: String] ?? [:]
    /// Dernière lecture réussie, pour ce Worker, gardée entre deux lancements.
    private let lastFetch = PullStamp(defaultsKey: "announcement_fetched_at")
    /// Dernière réponse du Worker (JSON brut), affichée entre deux lectures.
    private let cacheKey = "announcement_cache"
    static let refreshEvery: TimeInterval = 30 * 60
    /// Lecture en cours : celle du lancement et celle du passage au premier
    /// plan, presque en même temps, n'en font qu'une.
    private var fetching = false

    private init() {
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            apply(json)
        }
    }

    /// `force` : relue tout de suite (geste de l'utilisateur) ; sinon, au plus
    /// une fois par 30 min.
    func refresh(force: Bool = false) async {
        if !force, fetching || !lastFetch.isStale(for: APIConfig.base, after: Self.refreshEvery) {
            pruneExpired(); return
        }
        // Réserve du quota du Worker (QuotaPause) : l'annonce déjà là reste, sans relecture.
        if QuotaPause.active { pruneExpired(); return }
        guard let url = URL(string: "\(APIConfig.base)/api/announcement") else { return }
        fetching = true
        defer { fetching = false }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, resp) = try? await URLSession.shared.tracedData(for: req) else { return }
        QuotaPause.note(resp)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        lastFetch.set(for: APIConfig.base)
        UserDefaults.standard.set(data, forKey: cacheKey)
        apply(json)
    }

    /// Réponse du Worker ({ announcement: {…} | null }) : l'annonce affichée,
    /// sauf fermée ici ou finie.
    private func apply(_ json: [String: Any]) {
        guard let a = json["announcement"] as? [String: Any],
              let id = a["id"] as? String,
              let untilMs = a["until"] as? Double else { current = nil; return }
        let item = Announcement(
            id: id,
            title: a["title"] as? String ?? "",
            message: a["message"] as? String ?? "",
            link: (a["link"] as? String).flatMap(URL.init(string:)),
            action: a["action"] as? String,
            until: Date(timeIntervalSince1970: untilMs / 1000))
        let dismissed = UserDefaults.standard.stringArray(forKey: dismissedKey) ?? []
        current = (item.until > Date() && !dismissed.contains(item.id)) ? item : nil
        scheduleExpiry()
    }

    /// Retirée à son échéance, même si l'app reste au premier plan (elle ne
    /// l'était qu'au lancement et au retour dans l'app).
    private var expiry: Task<Void, Never>? = nil
    private func scheduleExpiry() {
        expiry?.cancel()
        guard let c = current else { return }
        let delay = max(0, c.until.timeIntervalSinceNow)
        expiry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.pruneExpired()
        }
    }

    /// ✕ : cette annonce ne revient plus (une nouvelle, si).
    func dismiss(_ a: Announcement) {
        var ids = UserDefaults.standard.stringArray(forKey: dismissedKey) ?? []
        ids.append(a.id)
        UserDefaults.standard.set(Array(ids.suffix(20)), forKey: dismissedKey)
        withAnimation { current = nil }
    }

    /// Toucher une réaction : la choisit, ou la retire si c'était déjà elle.
    /// Affichée tout de suite ; annulée si le serveur refuse.
    /// Envois l'un après l'autre, dans l'ordre des touches ; un échec ne revient
    /// en arrière que si aucune autre touche n'a suivi (il effaçait sinon la
    /// réaction suivante, acceptée par le serveur).
    private var reactChain: Task<Void, Never>? = nil
    private var reactSeq = 0

    func react(_ a: Announcement, _ emoji: String) async {
        let prev = reacted[a.id]
        let next: String? = prev == emoji ? nil : emoji
        setReaction(next, for: a.id)
        reactSeq += 1
        let seq = reactSeq
        let before = reactChain
        let task = Task { [weak self] in
            await before?.value
            guard let self else { return }
            let code = await self.sendReaction(a.id, next)
            // Annonce terminée côté serveur : retirée tout de suite, et de la
            // dernière réponse gardée (elle reviendrait au prochain lancement).
            if code == 410, self.current?.id == a.id {
                withAnimation { self.current = nil }
                UserDefaults.standard.removeObject(forKey: self.cacheKey)
            }
            if code != 200, seq == self.reactSeq { self.setReaction(prev, for: a.id) }
        }
        reactChain = task
        await task.value
    }

    private func sendReaction(_ id: String, _ emoji: String?) async -> Int {
        guard let url = URL(string: "\(APIConfig.base)/api/announcement/react") else { return 0 }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "announcementId": id,
            "id": UsageService.shared.installId,
            "emoji": emoji.map { $0 as Any } ?? NSNull(),
        ])
        return ((try? await URLSession.shared.tracedData(for: req))?.1 as? HTTPURLResponse)?.statusCode ?? 0
    }

    private func setReaction(_ emoji: String?, for id: String) {
        var m = reacted
        m[id] = emoji
        // Les 10 dernières annonces suffisent.
        if m.count > 10 { m = Dictionary(uniqueKeysWithValues: m.sorted { $0.key > $1.key }.prefix(10).map { ($0.key, $0.value) }) }
        reacted = m
        UserDefaults.standard.set(m, forKey: reactedKey)
    }

    private func pruneExpired() {
        if let c = current, c.until <= Date() { current = nil }
    }
}

/// Bandeau d'annonce, dans le style des autres cartes de l'accueil.
struct AnnouncementBanner: View {
    let announcement: AnnouncementService.Announcement
    let onDismiss: () -> Void
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var service = AnnouncementService.shared

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [Color.tPrimary, Color.tPurple],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 38, height: 38)
                Image(systemName: "megaphone.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 6) {
                if !announcement.title.isEmpty {
                    Text(announcement.title)
                        .font(.tCardTitle).foregroundColor(.tText)
                }
                if !announcement.message.isEmpty {
                    Text(announcement.message)
                        .font(.tSystem(size: 13)).foregroundColor(.tMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // « Signaler un bug », « Proposer une idée » : le formulaire de
                // signalement sur ce type (MainTabView). Côte à côte s'ils
                // tiennent, sinon l'un sous l'autre.
                let kinds = announcement.feedbackKinds
                if !kinds.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { feedbackButtons(kinds) }
                        VStack(alignment: .leading, spacing: 8) { feedbackButtons(kinds) }
                    }
                    .padding(.top, 2)
                }
                if let link = announcement.link {
                    Button { UIApplication.shared.open(link) } label: {
                        HStack(spacing: 4) {
                            Text(store.t("announcement_open"))
                            Image(systemName: "arrow.up.right")
                        }
                        .font(.tSystem(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color.tPrimary)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
                // Réactions : une par appareil, re-toucher la retire.
                HStack(spacing: 6) {
                    ForEach(AnnouncementService.reactions, id: \.self) { emoji in
                        let on = service.reacted[announcement.id] == emoji
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            Task { await service.react(announcement, emoji) }
                        } label: {
                            Text(emoji)
                                .font(.tSystem(size: 16))
                                .frame(minWidth: 40, minHeight: 32)
                                .background(on ? Color.tPrimary.opacity(0.25) : Color.tSurface)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(on ? Color.tPrimary : Color.tBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.tMuted)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Color.tPrimary.opacity(0.10))
        .background(Color.tCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(Color.tPrimary.opacity(0.45), lineWidth: 1))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    /// Le premier plein, les autres en contour.
    @ViewBuilder
    private func feedbackButtons(_ kinds: [FeedbackSheet.Kind]) -> some View {
        ForEach(Array(kinds.enumerated()), id: \.element) { n, kind in
            Button {
                NotificationCenter.default.post(name: .openFeedbackForm, object: kind.rawValue)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: kind == .idea ? "lightbulb.fill" : "ladybug.fill")
                    Text(store.t(kind == .idea ? "announcement_idea" : "announcement_bug"))
                        .lineLimit(1)
                }
                .font(.tSystem(size: 14, weight: .bold))
                .foregroundColor(n == 0 ? .white : .tPrimary)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(n == 0 ? Color.tPrimary : Color.clear)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.tPrimary, lineWidth: n == 0 ? 0 : 1))
                .fixedSize()
            }
            .buttonStyle(.plain)
        }
    }
}
