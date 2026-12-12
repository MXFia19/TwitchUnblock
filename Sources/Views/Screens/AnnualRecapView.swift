import SwiftUI

// ═══════════════════════════════════════════════════════════════════════════
//  Réglages → Rétrospective Twitch : l'année du compte sur Twitch, comme
//  twitch.tv/annual-recap (AnnualRecap.swift, session web). La dernière
//  année vient seule, les autres se choisissent ; une chaîne touchée ouvre
//  sa page. Même écran sur le site (extension TwitchUnblock Connect 0.7.0)
//  et dans l'app Android.
// ═══════════════════════════════════════════════════════════════════════════

struct AnnualRecapPanel: View {
    /// Ouvre la connexion à la session web (gérée par SettingsView).
    var onLogin: () -> Void = {}

    @EnvironmentObject private var store: AppStore
    @Environment(\.openURL) private var openURL
    @State private var page: AnnualRecapPage?
    @State private var loading = false
    @State private var errorKey: String?

    private var webToken: String? {
        guard let t = store.twitchWebToken, !t.isEmpty else { return nil }
        return t
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(store.t("recap_intro"))
                .font(.tMeta).foregroundColor(.tMuted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
            if webToken != nil { content } else { loginCard }
        }
        .task { await load(nil) }
        .onChange(of: store.twitchWebToken) { _ in
            page = nil
            errorKey = nil
            Task { await load(nil) }
        }
    }

    @MainActor
    private func load(_ year: Int?) async {
        guard let token = webToken, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let p = try await AnnualRecapService.load(year: year, token: token)
            guard store.twitchWebToken == token else { return }
            page = p
            errorKey = nil
            // Année vue ici : la carte de l'accueil ne l'annonce plus.
            if let y = p.year { RecapAnnouncer.shared.markSeen(y) }
        } catch AnnualRecapError.session {
            errorKey = "recap_session"
        } catch {
            errorKey = "recap_error"
        }
    }

    // MARK: Contenu

    @ViewBuilder private var content: some View {
        if let page {
            if page.years.count > 1 { yearChips(page) }
            if let errorKey { messageCard(store.t(errorKey), warn: true) }
            if let recap = page.recap, recap.viewer?.hasContent == true || recap.creator?.hasContent == true {
                if let v = recap.viewer, v.hasContent { viewerCards(v) }
                if let c = recap.creator, c.hasContent { creatorCards(c) }
            } else {
                messageCard(page.year.map { store.t("recap_empty").replacingOccurrences(of: "{y}", with: String($0)) }
                            ?? store.t("recap_none"))
            }
            footer
        } else if let errorKey, !loading {
            VStack(alignment: .leading, spacing: TSpace.md) {
                Text(store.t(errorKey))
                    .font(.tMeta.weight(.semibold)).foregroundColor(.tLive)
                    .fixedSize(horizontal: false, vertical: true)
                TSecondaryButton(title: store.t("retry"), icon: "arrow.clockwise") { Task { await load(nil) } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .tCard()
        } else {
            HStack(spacing: TSpace.sm) {
                ProgressView().tint(.tPrimary)
                Text(store.t("loading")).font(.tMeta).foregroundColor(.tMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .tCard()
        }
    }

    private func yearChips(_ page: AnnualRecapPage) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: TSpace.sm) {
                ForEach(page.years, id: \.self) { y in
                    TChip(title: String(y), isOn: y == page.year) {
                        guard !loading, y != page.year else { return }
                        Task { await load(y) }
                    }
                }
                if loading { ProgressView().tint(.tPrimary) }
            }
            .padding(.horizontal, 4)
        }
    }

    @ViewBuilder private func viewerCards(_ v: ViewerRecap) -> some View {
        statGrid([
            stat(v.hoursWatched, "recap_hours", "clock.fill"),
            stat(v.daysWatched, "recap_days", "calendar"),
            stat(v.chats, "recap_chats", "bubble.left.fill"),
            stat(v.subsGifted, "recap_subs_gifted", "gift.fill"),
            stat(v.hypeTrains, "recap_hype_trains", "tram.fill"),
            stat(v.clips, "recap_clips", "scissors"),
        ])
        if !v.channels.isEmpty { channelsCard(v.channels) }
        if !v.categories.isEmpty { categoriesCard(v.categories, title: "recap_top_categories") }
        if !v.emotes.isEmpty { emotesCard(v.emotes) }
    }

    @ViewBuilder private func creatorCards(_ c: CreatorRecap) -> some View {
        VStack(alignment: .leading, spacing: TSpace.sm) {
            Text(store.t("recap_creator")).font(.tSection).foregroundColor(.tText)
            if c.newAffiliate { badge("recap_new_affiliate") }
            if c.newPartner { badge("recap_new_partner") }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .padding(.top, 6)
        statGrid([
            stat(c.hoursStreamed, "recap_hours_streamed", "dot.radiowaves.left.and.right"),
            stat(c.streams, "recap_streams", "video.fill"),
            stat(c.peakViewers, "recap_peak", "eye.fill"),
            stat(c.hoursWatchedByViewers, "recap_hours_viewers", "clock.fill"),
            stat(c.newFollowers, "recap_new_followers", "heart.fill"),
            stat(c.newSubs, "recap_new_subs", "star.fill"),
            stat(c.chatMessages, "recap_chat_messages", "bubble.left.fill"),
            stat(c.clips, "recap_channel_clips", "scissors"),
            stat(c.hypeTrains, "recap_hype_trains", "tram.fill"),
        ])
        if !c.categories.isEmpty { categoriesCard(c.categories, title: "recap_top_streamed") }
    }

    // MARK: Briques

    private struct Stat: Identifiable {
        let key: String
        let value: Double
        let icon: String
        var id: String { key }
    }

    private func stat(_ v: Double?, _ key: String, _ icon: String) -> Stat? {
        guard let v, v > 0 else { return nil }
        return Stat(key: key, value: v, icon: icon)
    }

    @ViewBuilder private func statGrid(_ stats: [Stat?]) -> some View {
        let list = stats.compactMap { $0 }
        if !list.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: TSpace.sm)], spacing: TSpace.sm) {
                ForEach(list) { s in
                    VStack(alignment: .leading, spacing: 2) {
                        Image(systemName: s.icon)
                            .font(.system(size: 14, weight: .semibold)).foregroundColor(.tPurple)
                        Text(format(s.value))
                            .font(.tSystem(size: 22, weight: .bold).monospacedDigit()).foregroundColor(.tText)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(store.t(s.key))
                            .font(.tMeta).foregroundColor(.tMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(TSpace.md)
                    .background(Color.tSurface)
                    .cornerRadius(TRadius.control)
                }
            }
        }
    }

    private func sectionTitle(_ key: String) -> some View {
        Text(store.t(key)).font(.tCardTitle).foregroundColor(.tText)
    }

    private func channelsCard(_ list: [RecapChannel]) -> some View {
        VStack(alignment: .leading, spacing: TSpace.sm) {
            sectionTitle("recap_top_channels")
            ForEach(Array(list.enumerated()), id: \.element.id) { i, ch in
                Button { store.openChannelPage(ch.login) } label: {
                    HStack(spacing: TSpace.md) {
                        Text(verbatim: String(i + 1))
                            .font(.tLabel.monospacedDigit()).foregroundColor(.tMuted)
                            .frame(width: 20, alignment: .trailing)
                        AsyncImage(url: ch.avatar) { img in
                            img.resizable().scaledToFill()
                        } placeholder: {
                            ZStack {
                                Circle().fill(Color.tSurface)
                                Image(systemName: "person.fill").font(.system(size: 13)).foregroundColor(.tMuted)
                            }
                        }
                        .frame(width: 32, height: 32)
                        .clipShape(Circle())
                        Text(ch.name).font(.tCardTitle).foregroundColor(.tText).lineLimit(1)
                        Spacer(minLength: TSpace.sm)
                        if let h = ch.hours, h > 0 {
                            Text(store.t("recap_hours_short").replacingOccurrences(of: "{n}", with: format(h)))
                                .font(.tMeta.monospacedDigit()).foregroundColor(.tMuted)
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold)).foregroundColor(.tMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tCard()
    }

    private func categoriesCard(_ list: [RecapCategory], title: String) -> some View {
        VStack(alignment: .leading, spacing: TSpace.sm) {
            sectionTitle(title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: TSpace.sm) {
                    ForEach(Array(list.enumerated()), id: \.offset) { _, c in
                        VStack(alignment: .leading, spacing: 4) {
                            AsyncImage(url: c.boxArt) { img in
                                img.resizable().scaledToFill()
                            } placeholder: {
                                ZStack {
                                    Color.tSurface
                                    Image(systemName: "gamecontroller.fill").foregroundColor(.tMuted)
                                }
                            }
                            .frame(width: 72, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            Text(c.name)
                                .font(.tMeta.weight(.semibold)).foregroundColor(.tText)
                                .lineLimit(2).frame(width: 72, alignment: .leading)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tCard()
    }

    private func emotesCard(_ list: [RecapEmote]) -> some View {
        VStack(alignment: .leading, spacing: TSpace.sm) {
            sectionTitle("recap_top_emotes")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: TSpace.sm, alignment: .leading)],
                      alignment: .leading, spacing: TSpace.sm) {
                ForEach(list) { e in
                    HStack(spacing: 6) {
                        AsyncImage(url: URL(string: "https://static-cdn.jtvnw.net/emoticons/v2/\(e.id)/default/dark/2.0")) { img in
                            img.resizable().scaledToFit()
                        } placeholder: {
                            Color.clear
                        }
                        .frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(e.text).font(.tMeta.weight(.semibold)).foregroundColor(.tText).lineLimit(1)
                            if let n = e.count, n > 0 {
                                Text(store.t("recap_times").replacingOccurrences(of: "{n}", with: format(n)))
                                    .font(.tMeta).foregroundColor(.tMuted).lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tCard()
    }

    private func badge(_ key: String) -> some View {
        Text(store.t(key))
            .font(.tMeta.weight(.bold)).foregroundColor(.tPurple)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.tPurple.opacity(0.15))
            .clipShape(Capsule())
    }

    private func messageCard(_ text: String, warn: Bool = false) -> some View {
        Text(text)
            .font(warn ? Font.tMeta.weight(.semibold) : Font.tMeta)
            .foregroundColor(warn ? .tLive : .tMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .tCard()
    }

    private var footer: some View {
        Button {
            if let u = URL(string: "https://www.twitch.tv/annual-recap") { openURL(u) }
        } label: {
            HStack(spacing: 6) {
                Text(store.t("recap_full")).font(.tMeta.weight(.semibold))
                Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
            }
            .foregroundColor(.tPrimary)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private var loginCard: some View {
        VStack(alignment: .leading, spacing: TSpace.md) {
            // Session web d'un autre compte : refusée, à reconnecter.
            Text(store.webSessionMismatch.map {
                    store.t("web_mismatch_sub")
                        .replacingOccurrences(of: "{w}", with: $0)
                        .replacingOccurrences(of: "{a}", with: store.twitchLogin ?? "?")
                 } ?? store.t("recap_login"))
                .font(.tMeta).foregroundColor(.tMuted)
                .fixedSize(horizontal: false, vertical: true)
            TPrimaryButton(title: store.t("web_banner_btn")) { onLogin() }
        }
        .tCard()
    }

    /// Nombre groupé dans la langue de l'app, à 0,1 près sous 10.
    private func format(_ v: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: store.lang.rawValue)
        f.maximumFractionDigits = v < 10 ? 1 : 0
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }
}
