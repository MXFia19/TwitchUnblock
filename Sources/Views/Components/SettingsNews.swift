import SwiftUI

// ═══════════════════════════════════════════════════════════════════════════
//  Réglages nouveaux ou modifiés : un point sur leur page dans le menu des
//  Réglages, une pastille « Nouveau » ou « Modifié » à côté de leur titre,
//  jusqu'à ce que le réglage soit passé à l'écran (retour
//  fb_mxnkqrg9_9a138bd7).
//
//  Un réglage ajouté ou changé : un cas de plus ici (sa page, nouveau ou
//  modifié), et `news:` à sa ligne. Changé une fois de plus : un autre
//  identifiant (« ad_backup.3 »), l'ancien est déjà vu. Retirer ceux des
//  sorties d'avant la dernière : qui met à jour de loin n'a pas besoin de
//  points partout.
// ═══════════════════════════════════════════════════════════════════════════
enum SettingsNews: String, CaseIterable {
    /// Pendant les pubs : autre source ou 360p (c'était 360p seulement).
    case adBackup = "ad_backup.2"
    /// Icône « Twitch ».
    case appIcon = "app_icon.twitch"
    /// Fond flou au lieu des bandes noires (lecteur).
    case blurBars = "blur_bars"
    /// Recommandations de Twitch : pour toi, regardent aussi (général).
    case recommendations = "recommendations"

    var page: SettingsView.Page {
        switch self {
        case .adBackup: return .player
        case .appIcon:  return .general
        case .blurBars: return .player
        case .recommendations: return .general
        }
    }
    var changed: Bool { self == .adBackup }

    /// Réglage montré avec cette installation : le point d'un réglage absent
    /// ne partirait jamais.
    @MainActor private var offered: Bool {
        switch self {
        case .adBackup: return true
        case .appIcon:  return !AppIconChoice.blocked && AppIconChoice.offered.contains(.twitch)
        case .blurBars: return true
        case .recommendations: return true
        }
    }

    private static let key = "settings_news_seen"
    @MainActor private static var seen = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])

    @MainActor var isNew: Bool { !Self.seen.contains(rawValue) && offered }

    /// Un réglage pas encore vu sur cette page, ou sur une de ses sous-pages ?
    @MainActor static func any(on page: SettingsView.Page) -> Bool {
        allCases.contains { ($0.page == page || $0.page.parent == page) && $0.isNew }
    }

    @MainActor func markSeen() {
        guard Self.seen.insert(rawValue).inserted else { return }
        UserDefaults.standard.set(Self.seen.sorted(), forKey: Self.key)
    }

    /// Première installation : tout est nouveau, rien n'est à signaler.
    @MainActor static func skipAll() {
        seen = Set(allCases.map(\.rawValue))
        UserDefaults.standard.set(seen.sorted(), forKey: key)
    }
}

/// Titre d'un réglage, avec sa pastille s'il est nouveau ou modifié.
struct SettingTitle: View {
    let text: String
    var news: SettingsNews? = nil
    var color: Color = .tText

    var body: some View {
        if let news {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                title
                SettingNewsBadge(news: news)
            }
        } else {
            title
        }
    }

    private var title: some View {
        Text(text).font(.tCardTitle).foregroundColor(color)
    }
}

/// « Nouveau » ou « Modifié ». Vu dès qu'elle passe à l'écran (pas dès que sa
/// page s'ouvre : elle peut être tout en bas), elle reste jusqu'à ce qu'on
/// quitte la page.
@MainActor
private struct SettingNewsBadge: View {
    @EnvironmentObject private var store: AppStore
    let news: SettingsNews
    /// Décidé à l'ouverture de la page : vue, la pastille ne s'efface pas
    /// sous les yeux.
    @State private var visible: Bool

    init(news: SettingsNews) {
        self.news = news
        _visible = State(initialValue: news.isNew)
    }

    var body: some View {
        if visible {
            Text(store.t(news.changed ? "badge_changed" : "badge_new"))
                .font(.tBadge)
                .foregroundColor(.tPrimary)
                .fixedSize()
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.tPrimary.opacity(0.18))
                .clipShape(Capsule())
                .background {
                    GeometryReader { box in
                        let y = box.frame(in: .global).midY
                        Color.clear
                            .onAppear { look(y) }
                            .onChange(of: y) { look($0) }
                    }
                }
        }
    }

    /// À l'écran (hauteur de la fenêtre, sans le bord du haut ni du bas) ?
    private func look(_ y: CGFloat) {
        let height = UIApplication.shared.connectedScenes.lazy
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.bounds.height ?? .infinity
        if y > 60, y < height - 30 { news.markSeen() }
    }
}

/// Titre d'une page dans le menu : un point tant qu'un de ses réglages
/// nouveaux n'a pas été vu. `dot` vient du menu, refait au retour d'une page :
/// lu ici, le point restait après la visite.
struct SettingsMenuTitle: View {
    @EnvironmentObject private var store: AppStore
    let page: SettingsView.Page
    let dot: Bool

    var body: some View {
        HStack(spacing: 7) {
            Text(store.t(page.titleKey))
                .font(.tCardTitle).foregroundColor(.tText)
            if dot {
                Circle()
                    .fill(Color.tPrimary)
                    .frame(width: 8, height: 8)
                    .accessibilityLabel(store.t("badge_new"))
            }
        }
    }
}
