import SwiftUI

// ═══════════════════════════════════════════════════════════════════════════
//  En-tête : le titre de l'écran courant, Discord, Ko-fi, « Signaler un bug »
//  et l'avatar qui ouvre les réglages.
//
//  L'ancien bandeau affichait le nom de l'app et un drapeau de langue sur
//  toute la largeur — beaucoup de place pour rien. On y met maintenant le
//  repère utile (où suis-je) et l'accès au compte, comme sur Twitch.
// ═══════════════════════════════════════════════════════════════════════════

struct HeaderView: View {
    let title: String
    let onOpenSettings: () -> Void
    /// Signaler un bug ou proposer une idée : en vue sur tous les onglets.
    var onFeedback: (() -> Void)? = nil
    /// Marge de l'encoche ou de la Dynamic Island, suivie par MainTabView
    /// (lue ici une fois, elle restait celle d'avant une rotation).
    var safeTop: CGFloat = HeaderView.windowSafeTop

    @EnvironmentObject private var store: AppStore
    @Environment(\.openURL) private var openURL

    /// Discord ou Ko-fi en attente de confirmation : un toucher par mégarde
    /// (pastilles collées au bouton bug et à l'avatar) n'ouvre plus rien.
    /// Gardé après la fermeture, pour que le titre ne se vide pas pendant
    /// l'animation.
    @State private var confirmLink: (name: String, url: URL)?
    @State private var confirmShown = false

    /// Marge haute de la fenêtre, lue dans UIKit (repli : 47).
    static var windowSafeTop: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets.top ?? 47
    }

    var body: some View {
        HStack(spacing: TSpace.md) {
            Text(title)
                .font(.tScreenTitle)
                .foregroundColor(.tText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Spacer(minLength: TSpace.sm)

            HStack(spacing: TSpace.sm) {
                // Discord et Ko-fi à côté de « Signaler un bug », comme dans la
                // barre du haut du site.
                // Chacun masquable (Réglages → Personnaliser → En-tête).
                if store.customization.shows(header: "discord") {
                    headerLink(kDiscordURL, name: "Discord", label: store.t("discord_join")) {
                        DiscordGlyph()
                            .stroke(Color.tPrimary,
                                    style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                            .frame(width: 18, height: 18)
                    }
                }
                if store.customization.shows(header: "kofi") {
                    headerLink(kKofiURL, name: "Ko-fi", label: store.t("kofi_support")) {
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.tPrimary)
                    }
                }

                if let onFeedback, store.customization.shows(header: "feedback") {
                    Button(action: onFeedback) {
                        Image(systemName: "ladybug.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.tPrimary)
                            .frame(width: 34, height: 34)
                            .tGlass(in: Circle(), fallback: Color.tPrimary.opacity(0.15))
                            // Réponse du développeur à un retour : on le voit d'ici.
                            .overlay(alignment: .topTrailing) {
                                FeedbackUnreadBadge().offset(x: 5, y: -5)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(store.t("feedback"))
                }
            }

            Button(action: onOpenSettings) {
                avatar
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.t("settings"))
            .tourAnchor(.settings)
        }
        .padding(.horizontal, TSpace.lg)
        // Pas de marge haute (iPhone Duo, barre d'état en colonne sur le
        // côté) : le titre collait au bord de l'écran (fb_mvwsyucv).
        .padding(.top, max(safeTop, 20) + 4)
        .padding(.bottom, TSpace.md)
        .background(Color.tDark)
        .alert(store.t("open_link_confirm").replacingOccurrences(of: "{c}", with: confirmLink?.name ?? ""),
               isPresented: $confirmShown) {
            Button(store.t("open_link_go")) {
                if let url = confirmLink?.url { openURL(url) }
            }
            Button(store.t("cancel"), role: .cancel) {}
        } message: {
            // Où mène le lien (discord.gg/…, ko-fi.com/…).
            Text(confirmLink.map { ($0.url.host ?? "") + $0.url.path } ?? "")
        }
    }

    /// Lien rond de l'en-tête (Discord, Ko-fi) : même pastille que le bouton
    /// « Signaler un bug ». Demande confirmation avant d'ouvrir.
    private func headerLink<Icon: View>(_ url: String, name: String, label: String,
                                        @ViewBuilder icon: () -> Icon) -> some View {
        Button {
            guard let parsed = URL(string: url) else { return }
            confirmLink = (name, parsed)
            confirmShown = true
        } label: {
            icon()
                .frame(width: 34, height: 34)
                .tGlass(in: Circle(), fallback: Color.tPrimary.opacity(0.15))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Photo de profil Twitch si on est connecté, silhouette sinon.
    /// Un liseré violet signale que la session est active.
    @ViewBuilder private var avatar: some View {
        Group {
            if let url = store.twitchAvatar, let parsed = URL(string: url) {
                AsyncImage(url: parsed) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    Circle().fill(Color.tSurface)
                }
            } else {
                Circle().fill(Color.tSurface)
                    .overlay(Image(systemName: "person.fill")
                        .font(.system(size: 15))
                        .foregroundColor(.tMuted))
            }
        }
        .frame(width: 34, height: 34)
        .clipShape(Circle())
        .overlay(Circle().stroke(store.twitchToken != nil ? Color.tPrimary : Color.tBorder,
                                 lineWidth: 2))
    }
}

/// Logo de Discord au trait, même dessin que l'icône du site (grille de 24,
/// à tracer avec un trait d'environ 2/24 de la taille).
struct DiscordGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        let ox = rect.midX - 12 * s, oy = rect.midY - 12 * s
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        var path = Path()
        // Front et menton.
        path.move(to: p(8.5, 7.5))
        path.addCurve(to: p(15.5, 7.5), control1: p(10.8, 6.8), control2: p(13.2, 6.8))
        path.move(to: p(7.5, 16.5))
        path.addCurve(to: p(16.5, 16.5), control1: p(10.3, 17.5), control2: p(13.7, 17.5))
        // Côté droit, puis côté gauche (symétrique).
        path.move(to: p(15.5, 17.5))
        path.addLine(to: p(16.5, 19.5))
        path.addCurve(to: p(21.5, 16), control1: p(19, 18.7), control2: p(20.5, 17.5))
        path.addCurve(to: p(18.5, 5.5), control1: p(21.5, 12), control2: p(20.5, 8.5))
        path.addCurve(to: p(14.5, 4.3), control1: p(17.2, 4.9), control2: p(15.9, 4.5))
        path.addLine(to: p(13.9, 5.5))
        path.move(to: p(8.5, 17.5))
        path.addLine(to: p(7.5, 19.5))
        path.addCurve(to: p(2.5, 16), control1: p(5, 18.7), control2: p(3.5, 17.5))
        path.addCurve(to: p(5.5, 5.5), control1: p(2.5, 12), control2: p(3.5, 8.5))
        path.addCurve(to: p(9.5, 4.3), control1: p(6.8, 4.9), control2: p(8.1, 4.5))
        path.addLine(to: p(10.1, 5.5))
        // Les yeux (le trait les remplit).
        path.addEllipse(in: CGRect(x: ox + 7.8 * s, y: oy + 11.3 * s, width: 2.4 * s, height: 2.4 * s))
        path.addEllipse(in: CGRect(x: ox + 13.8 * s, y: oy + 11.3 * s, width: 2.4 * s, height: 2.4 * s))
        return path
    }
}

/// Pastille « nouvelle réponse » d'un retour (FeedbackStore).
struct FeedbackUnreadBadge: View {
    @ObservedObject private var inbox = FeedbackStore.shared
    var body: some View {
        if inbox.unreadCount > 0 {
            Text(inbox.unreadCount > 9 ? "9+" : String(inbox.unreadCount))
                .font(.system(size: 10, weight: .heavy))
                .foregroundColor(.white)
                .padding(.horizontal, 5)
                .frame(minWidth: 17, minHeight: 17)
                .background(Color.tLive)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.tDark, lineWidth: 1.5))
                .accessibilityHidden(true)
        }
    }
}
