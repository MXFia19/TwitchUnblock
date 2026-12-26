import SwiftUI

// ═══════════════════════════════════════════════════════════════════════════
//  Recherche dans les Réglages : un champ en haut du menu, qui cherche dans
//  le titre et l'explication de chaque réglage, dans la langue de l'app. Un
//  résultat ouvre sa page, à sa hauteur (`anchor`).
//  Un réglage ajouté à SettingsView s'ajoute aussi ici.
// ═══════════════════════════════════════════════════════════════════════════

struct SettingsSearchEntry: Identifiable {
    let page: SettingsView.Page
    let titleKey: String
    /// Explication affichée sous le réglage ; vide s'il n'en a pas.
    let subtitleKey: String
    /// Clé du titre où s'arrêter dans la page (toggleRow, label) : celle du
    /// réglage, ou celle de sa carte pour ce qui n'est pas un interrupteur.
    let anchorKey: String

    var id: String { "\(page)/\(titleKey)" }

    /// Interrupteur (toggleRow) : son explication suit la même clé.
    fileprivate static func toggle(_ page: SettingsView.Page, _ keys: String...) -> [SettingsSearchEntry] {
        keys.map { SettingsSearchEntry(page: page, titleKey: $0, subtitleKey: $0 + "_sub", anchorKey: $0) }
    }

    /// Reste d'une carte : on s'arrête à son titre. `(clé, explication)`.
    fileprivate static func card(_ page: SettingsView.Page, _ anchor: String,
                                 _ rows: (String, String)...) -> [SettingsSearchEntry] {
        rows.map { SettingsSearchEntry(page: page, titleKey: $0.0, subtitleKey: $0.1, anchorKey: anchor) }
    }

    /// Une liste de listes : une somme de trente tableaux est trop longue à
    /// vérifier pour le compilateur.
    private static let groups: [[SettingsSearchEntry]] = [
        card(.account, "twitch_account", ("account_api", "account_api_sub"), ("switch_account", "switch_account_sub"),
             ("account_web", "account_web_sub"), ("tvpair_title", "")),
        toggle(.account, "cfg_sync_settings"),
        card(.general, "language", ("app_language", ""), ("text_size", "text_size_sub"), ("top_lang", "top_lang_sub")),
        toggle(.general, "home_list", "show_recent", "cfg_recommendations", "discover_reco"),
        card(.general, "cust_title", ("cust_title", "cust_sub")),
        card(.general, "hidden_title", ("hidden_title", "hidden_sub")),
        card(.general, "appearance", ("accent_color", ""), ("background_theme", ""), ("app_icon", "app_icon_sub"),
               ("liquid_glass", "liquid_glass_sub")),
        card(.general, "auto_claim", ("auto_claim", "auto_claim_sub")),
        card(.general, "sleep_timer", ("sleep_timer", "sleep_timer_sub")),
        card(.general, "history", ("history", "")),
        card(.general, "backup", ("backup", "backup_sub"), ("transfer_send", "transfer_sub")),
        card(.general, "cache_section", ("cache_clear", "")),
        toggle(.general, "cache_auto"),
        toggle(.player, "immersive_player", "pip_on_leave", "cfg_edge_swipe", "cfg_live_dtap", "cfg_player_swipes",
                 "low_latency", "fill_screen", "blur_bars", "restore_muted", "dl_wifi_only", "multi_chat",
                 "multi_split_chat", "audio_comp", "live_activity", "dbg_latency", "discover_autoplay",
                 "channel_live_preview", "sub_adfree", "ad_backup"),
        card(.player, "player_section", ("pref_quality", "pref_quality_sub"), ("cellular_quality", "cellular_quality_sub"),
               ("bg_playback", "bg_playback_sub"), ("spatial_audio", "spatial_audio_sub")),
        card(.player, "ad_backup", ("higher_qualities", "higher_qualities_sub"), ("live_source_order", "live_source_order_sub")),
        toggle(.chat, "cfg_chat_off", "cfg_chat_input", "cfg_recent", "cfg_autocomplete", "cfg_kbd_suggest",
                 "cfg_return_sends", "cfg_deleted", "hide_bots", "hide_gift_subs", "hide_watch_streaks",
                 "plain_highlights", "hide_commands", "cfg_chat_sync", "cfg_pinned", "cfg_drops_notice", "cfg_follow",
                 "cfg_streak", "cfg_events", "cfg_raids", "cfg_land_notices", "cfg_timestamps"),
        card(.chat, "cfg_chat_sync", ("muted_words", "muted_words_sub"), ("highlight_words", "highlight_words_sub")),
        card(.chat, "cfg_timestamps", ("cfg_time_format", "cfg_time_format_sub"), ("cfg_font_size", ""),
               ("cfg_msg_spacing", ""), ("cfg_badge_scale", ""), ("cfg_emote_scale", ""),
               ("cfg_chat_width", "cfg_chat_width_sub"), ("cfg_chat_overlay_pos", "cfg_chat_overlay_pos_sub")),
        card(.chat, "chat_sizing", ("cfg_chat_alt", "cfg_chat_alt_sub")),
        toggle(.labs, "show_live_mini_player", "notif_live", "native_tabs"),
        card(.labs, "notif_live", ("notif_channels", ""), ("notif_pwa_title", "notif_pwa_sub")),
        toggle(.other, "usage_share", "cfg_update_alerts"),
        card(.other, "about", ("ob_replay", ""), ("show_logs", ""), ("credits_contributors", "")),
        card(.other, "expert", ("expert_worker", "expert_worker_sub"), ("expert_all", "expert_all_sub")),
    ]
    private static let pages: [SettingsView.Page] = [.drops, .points, .recap, .changelog]
    static let all: [SettingsSearchEntry] = groups.flatMap { $0 } + pages.map {
        SettingsSearchEntry(page: $0, titleKey: $0.titleKey, subtitleKey: $0.subtitleKey, anchorKey: "")
    }

    /// Réglages dont le titre ou l'explication contient tous les mots tapés,
    /// sans tenir compte des accents ni des majuscules ; ceux trouvés par leur
    /// titre d'abord. `accountHidden` : sans compte Twitch, ses pages aussi
    /// quittent le menu (le partage d'utilisation reste, dans « Autres »).
    static func matches(_ query: String, accountHidden: Bool, translate t: (String) -> String) -> [SettingsSearchEntry] {
        func fold(_ s: String) -> String {
            s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        }
        let words = fold(query).split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return [] }
        let gone: Set<SettingsView.Page> = accountHidden ? [.account, .drops, .points, .recap] : []
        var byTitle: [SettingsSearchEntry] = []
        var byText: [SettingsSearchEntry] = []
        for e in all where !gone.contains(e.page) && !(accountHidden && e.titleKey == "auto_claim") {
            let title = fold(t(e.titleKey))
            if words.allSatisfy({ title.contains($0) }) {
                byTitle.append(e)
            } else {
                let text = title + " " + (e.subtitleKey.isEmpty ? "" : fold(t(e.subtitleKey))) + " " + fold(t(e.page.titleKey))
                if words.allSatisfy({ text.contains($0) }) { byText.append(e) }
            }
        }
        return byTitle + byText
    }
}

/// Champ de recherche, en haut du menu des Réglages.
struct SettingsSearchField: View {
    @Binding var text: String
    @EnvironmentObject private var store: AppStore

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.tSystem(size: 14, weight: .semibold)).foregroundColor(.tMuted)
            TextField(store.t("settings_search"), text: $text)
                .font(.tBody).foregroundColor(.tText)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.tSystem(size: 15)).foregroundColor(.tMuted)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(store.t("clear"))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color.tSurface)
        .cornerRadius(10)
    }
}

/// Résultats, à la place du menu pendant une recherche.
struct SettingsSearchResults: View {
    let query: String
    let onOpen: (SettingsSearchEntry) -> Void
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let found = SettingsSearchEntry.matches(query, accountHidden: store.accountHidden) { store.t($0) }
        if found.isEmpty {
            Text(store.t("settings_search_none"))
                .font(.tBody).foregroundColor(.tMuted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(found) { e in
                    Button { onOpen(e) } label: { row(e) }
                        .buttonStyle(.plain)
                    if e.id != found.last?.id {
                        Divider().background(Color.tBorder).padding(.leading, 62)
                    }
                }
            }
            .tCard()
        }
    }

    private func row(_ e: SettingsSearchEntry) -> some View {
        HStack(spacing: TSpace.md) {
            RoundedRectangle(cornerRadius: 9)
                .fill(e.page.tint.opacity(0.18))
                .frame(width: 34, height: 34)
                .overlay {
                    Image(systemName: e.page.icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(e.page.tint)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(store.t(e.titleKey))
                    .font(.tCardTitle).foregroundColor(.tText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(store.t(e.page.titleKey))
                    .font(.tMeta).foregroundColor(.tMuted)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.tSystem(size: 13, weight: .semibold))
                .foregroundColor(.tMuted.opacity(0.7))
        }
        .padding(.horizontal, TSpace.lg)
        .padding(.vertical, TSpace.md)
        .contentShape(Rectangle())
    }
}
