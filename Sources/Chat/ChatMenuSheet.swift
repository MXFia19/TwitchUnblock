import SwiftUI

// ═══════════════════════════════════════════════════════════════════════════
//  Menu « … » de la barre du chat : les actions qui n'ont pas leur place en
//  permanence à l'écran mais qu'on cherche à portée de pouce pendant un direct.
// ═══════════════════════════════════════════════════════════════════════════

struct ChatMenuSheet: View {
    let channelName: String
    /// Peut-on agir sur le compte (couleur du pseudo) ?
    let isAuthenticated: Bool
    @Binding var chatOnly: Bool
    var allowsChatOnly = true
    /// Service IRC : personnes qui ont écrit, modérateur ou non (liste « Dans le chat »).
    @ObservedObject var chat: ChatService

    var onReloadEmotes: () -> Void
    var onReconnect:    () -> Void
    /// Commande de bot choisie : mise dans le champ du chat (nil = copiée).
    var onUseCommand: ((String) -> Void)? = nil
    /// Points de la chaîne, quand leur couronne n'est pas sous le champ
    /// (masquée, chat en colonne) : le chat ouvre leur feuille une fois ce
    /// menu refermé. nil : pas de ligne.
    var onOpenPoints: (() -> Void)? = nil

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var showChatters = false
    @State private var showBotCommands = false
    @State private var showColors   = false
    @State private var busyLabel: String? = nil

    var body: some View {
        VStack(spacing: 0) {

            // ── En-tête ─────────────────────────────────────────────
            HStack(spacing: TSpace.sm) {
                Text("#\(channelName)")
                    .font(.tSection).foregroundColor(.tPrimary)
                Spacer()
                TIconButton(icon: "xmark") { dismiss() }
            }
            .padding(.horizontal, TSpace.lg)
            .padding(.top, TSpace.lg)
            .padding(.bottom, TSpace.md)

            Divider().background(Color.tBorder)

            ScrollView {
                VStack(spacing: 0) {

                    // Une seule vue pour les deux premières lignes : la VStack
                    // a déjà dix vues, le maximum d'un ViewBuilder avant iOS 17.
                    Group {
                        // Points de la chaîne, sans leur couronne à l'écran.
                        if let onOpenPoints {
                            row(icon: "crown.fill",
                                title: store.t("points_title"),
                                subtitle: store.t("menu_points_sub"),
                                trailing: .chevron) {
                                onOpenPoints()
                                dismiss()
                            }

                            divider
                        }

                        // Chat seul : coupe la vidéo, garde la conversation.
                        if allowsChatOnly {
                            row(icon: chatOnly ? "bubble.left.fill" : "bubble.left",
                                title: store.t("menu_chat_only"),
                                subtitle: store.t("menu_chat_only_sub"),
                                trailing: .toggle($chatOnly))

                            divider
                        }
                    }

                    row(icon: "arrow.triangle.2.circlepath",
                        title: store.t("menu_reload_emotes"),
                        subtitle: store.t("menu_reload_emotes_sub")) {
                        busyLabel = store.t("menu_reload_emotes")
                        onReloadEmotes()
                        finish()
                    }

                    divider

                    row(icon: "wifi.exclamationmark",
                        title: store.t("menu_reconnect"),
                        subtitle: store.t("menu_reconnect_sub")) {
                        busyLabel = store.t("menu_reconnect")
                        onReconnect()
                        finish()
                    }

                    divider

                    // Sans compte Twitch : pas de ligne grisée « connexion
                    // requise ».
                    if isAuthenticated || !store.accountHidden {
                        row(icon: "paintpalette.fill",
                            title: store.t("menu_color"),
                            subtitle: isAuthenticated ? store.t("menu_color_sub")
                                                      : store.t("menu_needs_login"),
                            trailing: .chevron) {
                            guard isAuthenticated else { return }
                            showColors = true
                        }
                        .disabled(!isAuthenticated)
                        .opacity(isAuthenticated ? 1 : 0.5)

                        divider
                    }

                    row(icon: "person.2.fill",
                        title: store.t("menu_chatters"),
                        subtitle: store.t("menu_chatters_sub"),
                        trailing: .chevron) {
                        showChatters = true
                    }

                    divider

                    // Commandes des bots, sans écrire « !commands » dans le chat.
                    row(icon: "terminal.fill",
                        title: store.t("bot_commands"),
                        subtitle: store.t("bot_commands_sub"),
                        trailing: .chevron) {
                        showBotCommands = true
                    }
                }
                .padding(.vertical, TSpace.sm)
            }
        }
        .background(Color.tDark)
        .overlay(alignment: .bottom) {
            if let busy = busyLabel {
                Text("\(busy) ✓")
                    .font(.tLabel).foregroundColor(.white)
                    .padding(.horizontal, TSpace.lg).padding(.vertical, TSpace.sm)
                    .background(Color.tPrimary).clipShape(Capsule())
                    .padding(.bottom, TSpace.xl)
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: $showChatters) {
            ChattersSheet(chat: chat)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showBotCommands) {
            BotCommandsSheet(channelName: channelName, onUse: onUseCommand.map { use in
                { (cmd: String) in use(cmd); dismiss() }
            })
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showColors) {
            UsernameColorSheet(current: chat.localColorHex) { color in
                // Depuis 2023 la commande IRC `/color` renvoie « Unrecognized
                // command » : Twitch impose l'API Helix (scope
                // user:manage:chat_color).
                guard let token = store.twitchToken, let uid = store.twitchUserId else {
                    return "color_needs_relogin"
                }
                return await setChatColor(token: token, userId: uid, color: color)
            }
            .presentationDetents([.medium, .large])
        }
    }

    /// Confirme l'action puis referme la feuille.
    private func finish() {
        Task {
            try? await Task.sleep(nanoseconds: 900_000_000)
            await MainActor.run { busyLabel = nil; dismiss() }
        }
    }

    // MARK: – Briques
    private var divider: some View {
        Divider().background(Color.tBorder).padding(.leading, 56)
    }

    private enum RowTrailing {
        case none, chevron
        case toggle(Binding<Bool>)
    }

    @ViewBuilder
    private func row(icon: String, title: String, subtitle: String? = nil,
                     trailing: RowTrailing = .none,
                     action: (() -> Void)? = nil) -> some View {
        let content = HStack(spacing: TSpace.md) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundColor(.tPrimary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.tCardTitle).foregroundColor(.tText)
                if let subtitle {
                    Text(subtitle).font(.tMeta).foregroundColor(.tMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            switch trailing {
            case .none:
                EmptyView()
            case .chevron:
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(.tMuted)
            case .toggle(let binding):
                Toggle("", isOn: binding).labelsHidden().tint(.tPrimary)
            }
        }
        .padding(.horizontal, TSpace.lg)
        .padding(.vertical, TSpace.md)
        .contentShape(Rectangle())

        if let action {
            Button(action: action) { content }.buttonStyle(.plain)
        } else {
            content
        }
    }
}

// MARK: – Couleur du pseudo
/// Les couleurs nommées sont acceptées pour tous les comptes ; les teintes
/// libres (hex) restent réservées aux abonnés Turbo/Prime.
struct UsernameColorSheet: View {
    /// Couleur actuelle du pseudo (USERSTATE, « FF0000 »), cochée à
    /// l'ouverture ; nil inconnue.
    var current: String? = nil
    /// Applique la couleur et renvoie une clé d'erreur traduisible, ou nil.
    let apply: (String) async -> String?

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var pending:  String? = nil
    @State private var applied:  String? = nil
    @State private var errorKey: String? = nil

    private let colors: [(name: String, hex: String)] = [
        ("blue", "0000FF"),          ("blue_violet", "8A2BE2"),
        ("cadet_blue", "5F9EA0"),    ("chocolate", "D2691E"),
        ("coral", "FF7F50"),         ("dodger_blue", "1E90FF"),
        ("firebrick", "B22222"),     ("golden_rod", "DAA520"),
        ("green", "008000"),         ("hot_pink", "FF69B4"),
        ("orange_red", "FF4500"),    ("red", "FF0000"),
        ("sea_green", "2E8B57"),     ("spring_green", "00FF7F"),
        ("yellow_green", "9ACD32"),
    ]

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: TSpace.sm)]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(store.t("menu_color")).font(.tSection).foregroundColor(.tText)
                Spacer()
                TIconButton(icon: "xmark") { dismiss() }
            }
            .padding(TSpace.lg)

            Divider().background(Color.tBorder)

            ScrollView {
                LazyVGrid(columns: columns, spacing: TSpace.sm) {
                    ForEach(colors, id: \.name) { c in
                        Button { pick(c.name) } label: {
                            HStack(spacing: TSpace.sm) {
                                Circle().fill(Color(hex: c.hex))
                                    .frame(width: 14, height: 14)
                                Text(store.t("color_\(c.name)"))
                                    .font(.tMeta)
                                    .foregroundColor(.tText)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                if pending == c.name {
                                    ProgressView().scaleEffect(0.6).tint(.tMuted)
                                } else if applied == c.name {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.tSuccess)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, TSpace.md)
                            .frame(minHeight: 38)
                            .background(Color.tSurface)
                            .cornerRadius(TRadius.chip)
                        }
                        .buttonStyle(.plain)
                        .disabled(pending != nil)
                    }
                }
                .padding(TSpace.lg)
            }

            if let errorKey {
                Text(store.t(errorKey))
                    .font(.tMeta).foregroundColor(.tWarning)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.horizontal, TSpace.lg)
                    .padding(.bottom, TSpace.lg)
            }
        }
        .background(Color.tDark)
        // Couleur actuelle cochée (avant : aucune, jusqu'à un choix).
        .onAppear {
            guard applied == nil, let current else { return }
            applied = colors.first { $0.hex.caseInsensitiveCompare(current) == .orderedSame }?.name
        }
    }

    private func pick(_ name: String) {
        guard pending == nil else { return }
        pending = name; errorKey = nil
        Task {
            let err = await apply(name)
            await MainActor.run {
                pending = nil
                errorKey = err
                if err == nil { applied = name }
            }
        }
    }
}

// MARK: – Personnes dans le chat
/// Comme l'onglet Communauté de Twitch : la chaîne, ses modérateurs, ses VIP
/// puis les autres, chacun par ordre alphabétique. Twitch ne donne la liste
/// entière qu'aux modérateurs (Helix, outils de modération activés) ; pour
/// les autres, les personnes qui ont écrit depuis l'ouverture du chat
/// (historique compris), rangées d'après leurs badges — l'IRC (`membership`)
/// n'annonce plus que nous-mêmes. Toucher quelqu'un ouvre sa fiche.
struct ChattersSheet: View {
    @ObservedObject var chat: ChatService

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var filter = ""
    @State private var people: [Person] = []
    @State private var total = 0
    /// Liste donnée par Twitch (modérateur) plutôt que tirée du chat.
    @State private var fromTwitch = false
    @State private var loading = false
    @State private var errorText: String? = nil
    @State private var enabling = false
    /// Fiche ouverte : le dernier message de la personne, ou une fiche sans
    /// message (« person-… ») si elle n'a rien écrit d'encore gardé.
    @State private var selected: ChatMessage? = nil

    enum Role: Int, CaseIterable { case broadcaster, mod, vip, viewer }

    struct Person: Identifiable {
        let login: String
        let name: String
        let userId: String
        let role: Role
        let color: Color?
        var id: String { login }
    }

    /// Lignes dessinées par section : la recherche trouve les autres.
    private let shownPerSection = 500

    private var filtered: [Person] {
        let kw = filter.trimmingCharacters(in: .whitespaces).lowercased()
            .replacingOccurrences(of: "@", with: "")
        return kw.isEmpty ? people : people.filter { $0.login.contains(kw) || $0.name.lowercased().contains(kw) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: TSpace.sm) {
                Text(store.t("chat_users")).font(.tSection).foregroundColor(.tText)
                if total > 0 {
                    Text("\(total)")
                        .font(.tBadge).foregroundColor(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.tPrimary).cornerRadius(8)
                }
                Spacer()
                TIconButton(icon: "arrow.clockwise") { Task { await load() } }
                    .accessibilityLabel(store.t("cu_refresh"))
                TIconButton(icon: "xmark") { dismiss() }
            }
            .padding(TSpace.lg)

            Divider().background(Color.tBorder)

            TSearchField(text: $filter, placeholder: store.t("cu_search_ph"))
                .padding(.horizontal, TSpace.lg)
                .padding(.vertical, TSpace.md)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    note
                    if loading {
                        ProgressView().tint(.tMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, TSpace.xl)
                    } else if filtered.isEmpty {
                        Text(store.t(filter.isEmpty ? "cu_empty" : "no_result"))
                            .font(.tMeta).foregroundColor(.tMuted)
                            .padding(.horizontal, TSpace.lg)
                            .padding(.vertical, TSpace.md)
                    } else {
                        ForEach(Role.allCases, id: \.self) { role in
                            let list = filtered.filter { $0.role == role }
                            if !list.isEmpty {
                                sectionTitle(store.t(sectionKey(role)), count: list.count)
                                ForEach(list.prefix(shownPerSection)) { p in row(p) }
                                if list.count > shownPerSection {
                                    Text(store.t("cu_more").replacingOccurrences(of: "{n}", with: "\(list.count - shownPerSection)"))
                                        .font(.tMeta).foregroundColor(.tMuted)
                                        .padding(.horizontal, TSpace.lg)
                                        .padding(.vertical, TSpace.sm)
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, TSpace.xl)
            }
        }
        .background(Color.tDark)
        .task { await load() }
        // Modérateur reconnu après l'ouverture (USERSTATE) : la liste se refait.
        .onChange(of: chat.isModerator) { _ in Task { await load() } }
        .sheet(item: $selected) { msg in
            MessageSheet(message: msg, chat: chat,
                         canSend: chat.isAuthenticated && !chat.readOnly,
                         canMention: false,
                         style: store.chatStyle(chrome: false, translucent: false))
                .environmentObject(store)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    /// Avis du haut : outils à activer (modérateur), refus de Twitch, liste
    /// tirée du chat.
    @ViewBuilder private var note: some View {
        let needsTools = chat.isModerator && !store.modToolsGranted
        if needsTools || errorText != nil || !fromTwitch {
            VStack(alignment: .leading, spacing: TSpace.sm) {
                if needsTools {
                    Text(store.t("cu_mod_hint"))
                        .font(.tMeta).foregroundColor(.tText)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        Task { @MainActor in
                            enabling = true
                            if await store.enableModTools() { await load() }
                            enabling = false
                        }
                    } label: {
                        HStack(spacing: TSpace.sm) {
                            if enabling { ProgressView().scaleEffect(0.7).tint(.white) }
                            Text(store.t("cu_mod_enable")).font(.tLabel)
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, TSpace.md).padding(.vertical, TSpace.sm)
                        .background(Color.tPrimary).cornerRadius(TRadius.control)
                    }
                    .buttonStyle(.plain)
                    .disabled(enabling)
                }
                if let errorText {
                    Text(errorText)
                        .font(.tMeta).foregroundColor(.tWarning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !fromTwitch && !needsTools {
                    Text(store.t("cu_note"))
                        .font(.tMeta).foregroundColor(.tMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, TSpace.lg)
            .padding(.bottom, TSpace.md)
        }
    }

    private func sectionKey(_ role: Role) -> String {
        switch role {
        case .broadcaster: return "cu_broadcaster"
        case .mod:         return "cu_mods"
        case .vip:         return "cu_vips"
        case .viewer:      return fromTwitch ? "cu_viewers" : "cu_chatters"
        }
    }

    private func sectionTitle(_ title: String, count: Int) -> some View {
        Text("\(title.uppercased()) · \(count)")
            .font(.tBadge).foregroundColor(.tMuted)
            .padding(.horizontal, TSpace.lg)
            .padding(.top, TSpace.md).padding(.bottom, TSpace.xs)
    }

    private func row(_ p: Person) -> some View {
        Button { open(p) } label: {
            HStack(spacing: TSpace.sm) {
                Text(p.name)
                    .font(.tBody.weight(.semibold))
                    .foregroundColor(p.color ?? .tText)
                    .lineLimit(1)
                // Pseudo différent du nom affiché (caractères non latins).
                if p.name.lowercased() != p.login {
                    Text(p.login).font(.tMeta).foregroundColor(.tMuted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, TSpace.lg)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func open(_ p: Person) {
        if let last = chat.messagesFrom(userName: p.login).last {
            selected = last
            return
        }
        selected = ChatMessage(id: "person-" + p.login, userId: p.userId, userName: p.login,
                               displayName: p.name, color: p.color ?? .tPrimary, badges: [],
                               tokens: [], timestamp: Date())
    }

    /// Rôle d'après les badges vus dans le chat, et les VIP (GQL public).
    private func person(login: String, name: String, userId: String,
                        seen: ChatService.Chatter?, vips: Set<String>, channel: String) -> Person {
        let badges = seen?.badgeIds ?? []
        func has(_ set: String) -> Bool { badges.contains { $0.hasPrefix(set + "/") } }
        let role: Role = login == channel || has("broadcaster") ? .broadcaster
            : has("moderator") || has("lead_moderator") ? .mod
            : vips.contains(login) || has("vip") ? .vip : .viewer
        return Person(login: login, name: name.isEmpty ? login : name, userId: userId,
                      role: role, color: seen?.color)
    }

    /// La liste de Twitch pour un modérateur qui a activé les outils, sinon
    /// les personnes qui ont écrit.
    @MainActor private func load() async {
        errorText = nil
        let seen = chat.chatters
        let channel = chat.channelName
        if chat.isModerator, store.modToolsGranted, let token = store.twitchToken,
           let me = store.twitchUserId, !me.isEmpty {
            loading = true
            var broadcaster = chat.channelId ?? ""
            if broadcaster.isEmpty { broadcaster = await getTwitchUserId(login: channel) ?? "" }
            async let vipsTask = getChannelVips(login: channel)
            var users: [HelixChatter] = []
            var count = 0
            var failure: HelixResult? = HelixResult(status: 0, message: "")
            if !broadcaster.isEmpty {
                let r = await getChatters(broadcasterId: broadcaster, moderatorId: me, token: token)
                users = r.users
                count = r.total
                failure = r.error
            }
            let vips = await vipsTask
            loading = false
            if let failure {
                errorText = store.t(failure.errorKey).replacingOccurrences(of: "{m}", with: failure.detail)
            } else {
                fromTwitch = true
                total = count
                people = users
                    .map { person(login: $0.login, name: $0.name, userId: $0.id, seen: seen[$0.login], vips: vips, channel: channel) }
                    .sorted { $0.login < $1.login }
                return
            }
        }
        fromTwitch = false
        people = seen.values
            .map { person(login: $0.login, name: $0.displayName, userId: $0.userId, seen: $0, vips: [], channel: channel) }
            .sorted { $0.login < $1.login }
        total = people.count
    }
}
