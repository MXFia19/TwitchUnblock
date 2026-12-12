import SwiftUI

// ═══════════════════════════════════════════════════════════════════════════
//  Feuille ouverte en touchant un message.
//
//  Elle est centrée sur la personne, pas sur le message : seul, hors contexte,
//  un message ne dit pas grand-chose. En tête, sa fiche (badges, âge du
//  compte, suivi de la chaîne, mentionner, masquer, ouvrir sa chaîne) ; puis
//  ses derniers messages dans ce qu'on a en mémoire, et le fil de réponses
//  dessous. Répondre et copier s'appliquent au message touché.
// ═══════════════════════════════════════════════════════════════════════════

struct MessageSheet: View {
    let message: ChatMessage
    @ObservedObject var chat: ChatService
    let canSend: Bool
    /// « Mentionner » : faux quand la zone d'envoi du chat est masquée
    /// (Réglages → Chat), la mention irait dans un champ invisible. Répondre
    /// reste possible, le champ est dans cette feuille.
    var canMention = true
    var style: ChatStyle = .standard
    /// Insère « @pseudo » dans la barre d'envoi du chat et referme.
    var onMention: (String) -> Void = { _ in }
    /// Page de la chaîne de la personne (la feuille se ferme d'abord). nil :
    /// pas de page à ouvrir d'ici (multi-live, plein écran).
    var onOpenChannel: ((String) -> Void)? = nil

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var avatar: String? = nil
    /// Fiche : création du compte, et depuis quand la personne suit la chaîne
    /// (quand Twitch le dit sans compte).
    @State private var createdAt: Date? = nil
    @State private var followedAt: Date? = nil
    @State private var replying = false
    @State private var replyText = ""
    /// Raison d'une réponse non partie (trop longue, chat pas connecté).
    @State private var replyFailed: String? = nil
    /// Réponse en route : un 2e toucher (ou Entrée) ne la renvoie pas.
    @State private var sendingReply = false
    @State private var copied = false
    /// Emote ou badge touché dans le fil : sa fiche, par-dessus cette feuille.
    @State private var infoItem: ChatInfoItem? = nil
    @FocusState private var focused: Bool
    /// Modération : appel en cours, bannissement à confirmer, message retiré,
    /// et le résultat affiché en haut (erreur en rouge).
    @State private var modBusy = false
    @State private var confirmBan = false
    @State private var messageRemoved = false
    @State private var modNotice: String? = nil
    @State private var modNoticeIsError = false

    /// Fiche ouverte depuis la liste « Dans le chat » sans message gardé de
    /// la personne : ni répondre, ni copier, ni retirer.
    private var isPerson: Bool { message.id.hasPrefix("person-") }

    private var rootId: String { message.threadRootId ?? message.id }
    private var canReply: Bool { !replyText.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Fil de réponses du message touché (vide s'il n'y en a pas).
    private var thread: [ChatMessage] {
        let thread = chat.threadMessages(rootId: rootId)
        return thread.count > 1 ? thread : []
    }

    /// Derniers messages de la personne dans ce chat (en mémoire). Avec un
    /// fil, les cinq derniers seulement : le fil reste dessous.
    private func recentMessages(withThread: Bool) -> [ChatMessage] {
        let mine = chat.messagesFrom(userName: message.userName)
        let list = mine.isEmpty ? (isPerson ? [] : [message]) : mine
        return withThread ? Array(list.suffix(5)) : list
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().background(Color.tBorder)
            messageList
            if replying, canSend { replyBar }
        }
        .background(Color.tDark)
        .overlay(alignment: .top) {
            if copied {
                Text(store.t("msg_copied"))
                    .font(.tLabel).foregroundColor(.white)
                    .padding(.horizontal, TSpace.lg).padding(.vertical, TSpace.sm)
                    .background(Color.tPrimary).clipShape(Capsule())
                    .padding(.top, TSpace.md)
                    .transition(.opacity)
            } else if let modNotice {
                Text(modNotice)
                    .font(.tLabel).foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, TSpace.lg).padding(.vertical, TSpace.sm)
                    .background(modNoticeIsError ? Color.tDanger : Color.tPrimary)
                    .clipShape(Capsule())
                    .padding(.top, TSpace.md).padding(.horizontal, TSpace.lg)
                    .transition(.opacity)
            }
        }
        // Bannir : confirmé d'abord (exclure, retirer et débannir ne le sont
        // pas, comme sur Twitch).
        .confirmationDialog(store.t("mod_ban_confirm_title").replacingOccurrences(of: "{u}", with: message.displayName),
                            isPresented: $confirmBan, titleVisibility: .visible) {
            Button(store.t("mod_ban"), role: .destructive) { moderate(.ban) }
            Button(store.t("cancel"), role: .cancel) {}
        }
        // Fiche présentée depuis cette feuille : celle du chat, en dessous, ne
        // peut pas s'afficher tant que le fil est ouvert (elle surgissait à sa
        // fermeture). Ni « Ajouter au message » ni « Voir la chaîne » ici :
        // il faudrait fermer deux feuilles l'une après l'autre.
        .sheet(item: $infoItem) { item in
            ChatInfoSheet(item: item, channelId: chat.channelId, onInsert: nil)
                .environmentObject(store)
        }
        .task {
            // Le chat IRC ne transporte pas les photos de profil : une requête
            // Helix, mise en cache pour la session (voir AvatarCache).
            avatar = await AvatarCache.shared.avatar(login: message.userName,
                                                     token: store.twitchToken)
        }
        .task {
            // Fiche : âge du compte et suivi de la chaîne (API publique), en
            // parallèle — l'un peut manquer sans l'autre.
            let user = message.userName, channel = chat.channelName
            guard !user.isEmpty else { return }
            async let created = getUserCreatedAt(login: user)
            async let followed = getFollowedAt(login: user, channel: channel)
            createdAt = await created
            followedAt = await followed
        }
    }

    // MARK: – Fiche : qui parle, et que faire
    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: TSpace.md) {
            HStack(alignment: .top, spacing: TSpace.md) {
                AsyncImage(url: URL(string: avatar ?? "")) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    // Repli sur l'initiale : la photo peut manquer (compte supprimé,
                    // pas de jeton), et un rond vide n'aide personne.
                    ZStack {
                        Circle().fill(message.color.opacity(0.25))
                        Text(String(message.displayName.prefix(1)).uppercased())
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(message.color)
                    }
                }
                .frame(width: 46, height: 46)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 3) {
                    // Badges portés dans ce chat (touchés : leur fiche), puis le nom.
                    HStack(spacing: 4) {
                        ForEach(message.badges) { badge in
                            CachedEmoteImage(url: badge.url, name: "", height: 18,
                                             showsNameFallback: false)
                                .chatInfoTap({ infoItem = $0 }, .badge(badge))
                        }
                        Text(message.displayName)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(message.color)
                            .lineLimit(1)
                    }
                    // Pseudo différent du nom affiché (caractères non latins).
                    if !message.userName.isEmpty,
                       message.displayName.lowercased() != message.userName.lowercased() {
                        Text("@" + message.userName)
                            .font(.tMeta).foregroundColor(.tMuted).lineLimit(1)
                    }
                    if let createdAt {
                        infoLine(icon: "calendar",
                                 text: store.t("user_created").replacingOccurrences(of: "{d}", with: day(createdAt)))
                    }
                    if let followedAt {
                        infoLine(icon: "heart.fill",
                                 text: store.t("user_followed").replacingOccurrences(of: "{d}", with: day(followedAt)))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if canSend, !isPerson, !message.id.hasPrefix("local-") {
                    actionButton(icon: "arrowshape.turn.up.left.fill") {
                        replying = true
                        focused  = true
                    }
                }
                if !isPerson {
                    actionButton(icon: "doc.on.doc") {
                        UIPasteboard.general.string = plainText
                        withAnimation { copied = true }
                        Task {
                            try? await Task.sleep(nanoseconds: 900_000_000)
                            withAnimation { copied = false }
                        }
                    }
                    .accessibilityLabel(store.t("copy_message"))
                }
            }

            // Mentionner, masquer (dans ce chat, sur cet appareil), sa chaîne.
            if !message.userName.isEmpty {
                HStack(spacing: TSpace.sm) {
                    if canSend, canMention {
                        cardButton(icon: "at", title: store.t("mention_user")) {
                            onMention(message.displayName.lowercased() == message.userName.lowercased()
                                      ? message.displayName : message.userName)
                            dismiss()
                        }
                    }
                    let hidden = store.chatBlockedUsers.contains(message.userName.lowercased())
                    cardButton(icon: hidden ? "eye" : "eye.slash",
                               title: store.t(hidden ? "unhide_user" : "hide_user"),
                               tint: hidden ? .tText : .tDanger) {
                        store.toggleBlocked(message.userName)
                        dismiss()
                    }
                    if let onOpenChannel {
                        cardButton(icon: "person.crop.square", title: store.t("user_channel")) {
                            onOpenChannel(message.userName.lowercased())
                        }
                    }
                }
                // Même hauteur pour tous, libellé sur deux lignes compris.
                .fixedSize(horizontal: false, vertical: true)
            }

            if showsModeration { moderation }
        }
        .padding(.horizontal, TSpace.lg)
        .padding(.vertical, TSpace.md)
    }

    // MARK: – Modération (modérateurs du chat)
    /// Pour un modérateur de ce chat, sur quelqu'un d'autre que lui-même et
    /// que la chaîne.
    private var showsModeration: Bool {
        let login = message.userName.lowercased()
        return chat.isModerator && !login.isEmpty && login != chat.channelName
            && login != (store.twitchLogin ?? "").lowercased()
    }

    private var canDeleteMessage: Bool {
        !isPerson && !messageRemoved && !message.isDeleted && message.systemMsg == nil
            && !message.id.hasPrefix("local-")
    }

    /// Droits pas encore accordés : le bouton qui les demande. Sinon retirer
    /// le message, bannir, débannir, puis les exclusions.
    @ViewBuilder private var moderation: some View {
        VStack(alignment: .leading, spacing: TSpace.sm) {
            Text(store.t("mod_title").uppercased())
                .font(.tBadge).foregroundColor(.tMuted)
            if !store.modToolsGranted {
                cardButton(icon: "shield.fill", title: store.t("cu_mod_enable")) {
                    guard !modBusy else { return }
                    modBusy = true
                    Task { @MainActor in
                        _ = await store.enableModTools()
                        modBusy = false
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: TSpace.sm) {
                    if canDeleteMessage {
                        cardButton(icon: "trash", title: store.t("mod_delete"), tint: .tDanger) { moderate(.delete) }
                    }
                    cardButton(icon: "nosign", title: store.t("mod_ban"), tint: .tDanger) { confirmBan = true }
                    cardButton(icon: "arrow.uturn.backward", title: store.t("mod_unban")) { moderate(.unban) }
                }
                .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: TSpace.sm) {
                    ForEach([60, 600, 3600, 86400], id: \.self) { s in
                        cardButton(icon: "clock", title: durationText(s)) { moderate(.timeout(s)) }
                            .accessibilityLabel(store.t("mod_timeout_for").replacingOccurrences(of: "{d}", with: durationText(s)))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .disabled(modBusy)
        .opacity(modBusy ? 0.6 : 1)
    }

    private enum ModAction { case delete, timeout(Int), ban, unban }

    /// « 10 min », « 1 h », « 1 j » dans la langue de l'app.
    private func durationText(_ seconds: Int) -> String {
        let f = DateComponentsFormatter()
        f.unitsStyle = .abbreviated
        f.allowedUnits = seconds >= 86400 ? [.day] : seconds >= 3600 ? [.hour] : [.minute]
        var cal = Calendar.current
        cal.locale = Locale(identifier: store.lang.rawValue)
        f.calendar = cal
        return f.string(from: TimeInterval(seconds)) ?? "\(seconds) s"
    }

    /// Par Helix, au nom du compte modérateur ; le chat montre ensuite
    /// l'effet comme pour toute modération (CLEARMSG, CLEARCHAT).
    private func moderate(_ action: ModAction) {
        guard !modBusy else { return }
        guard let token = store.twitchToken, let me = store.twitchUserId, !me.isEmpty else {
            showModNotice(store.t("mod_err_scope"), error: true)
            return
        }
        modBusy = true
        Task { @MainActor in
            var broadcaster = chat.channelId ?? ""
            if broadcaster.isEmpty { broadcaster = await getTwitchUserId(login: chat.channelName) ?? "" }
            var target = message.userId
            if target.isEmpty || target == "system" { target = await getTwitchUserId(login: message.userName) ?? "" }
            let name = message.displayName
            var result = HelixResult(status: 0, message: "")
            var done = ""
            if !broadcaster.isEmpty {
                switch action {
                case .delete:
                    result = await deleteChatMessage(broadcasterId: broadcaster, moderatorId: me,
                                                     messageId: message.id, token: token)
                    done = store.t("mod_done_delete")
                case .timeout(let s) where !target.isEmpty:
                    result = await banChatUser(broadcasterId: broadcaster, moderatorId: me, userId: target,
                                               seconds: s, token: token)
                    done = store.t("mod_done_timeout").replacingOccurrences(of: "{u}", with: name)
                        .replacingOccurrences(of: "{d}", with: durationText(s))
                case .ban where !target.isEmpty:
                    result = await banChatUser(broadcasterId: broadcaster, moderatorId: me, userId: target,
                                               seconds: nil, token: token)
                    done = store.t("mod_done_ban").replacingOccurrences(of: "{u}", with: name)
                case .unban where !target.isEmpty:
                    result = await unbanChatUser(broadcasterId: broadcaster, moderatorId: me, userId: target,
                                                 token: token)
                    done = store.t("mod_done_unban").replacingOccurrences(of: "{u}", with: name)
                default:
                    break
                }
            }
            modBusy = false
            if result.ok {
                if case .delete = action { messageRemoved = true }
                showModNotice(done, error: false)
            } else {
                showModNotice(store.t(result.errorKey).replacingOccurrences(of: "{m}", with: result.detail), error: true)
            }
        }
    }

    private func showModNotice(_ text: String, error: Bool) {
        modNoticeIsError = error
        withAnimation { modNotice = text }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: error ? 4_000_000_000 : 2_000_000_000)
            if modNotice == text { withAnimation { modNotice = nil } }
        }
    }

    /// Ligne de la fiche (création du compte, suivi de la chaîne).
    private func infoLine(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold))
            Text(text).font(.tMeta).lineLimit(1).minimumScaleFactor(0.85)
        }
        .foregroundColor(.tMuted)
    }

    /// « 12 mars 2016 », dans la langue de l'app.
    private func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: store.lang.rawValue)))
    }

    /// Bouton de la fiche : icône au-dessus du libellé, en colonnes égales.
    private func cardButton(icon: String, title: String, tint: Color = .tText,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                Text(title).font(.tMeta)
                    .multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.85)
            }
            .foregroundColor(tint)
            .padding(.horizontal, TSpace.xs)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, TSpace.sm)
            .background(Color.tSurface)
            .cornerRadius(TRadius.control)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func actionButton(icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(.tText)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: – Messages : les siens, puis le fil
    @ViewBuilder private var messageList: some View {
        let thread = self.thread
        let recent = recentMessages(withThread: !thread.isEmpty)
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        sectionTitle(store.t("user_recent"))
                        if recent.isEmpty {
                            // Fiche ouverte depuis « Dans le chat » : rien d'écrit
                            // encore gardé.
                            Text("—").font(.tMeta).foregroundColor(.tMuted)
                                .padding(.horizontal, TSpace.lg).padding(.vertical, TSpace.xs)
                        }
                        ForEach(recent) { m in
                            messageRow(m, width: geo.size.width)
                                // Avec un fil, le message touché est repéré dans
                                // le fil : son id va là-bas.
                                .id(thread.isEmpty ? m.id : "recent-" + m.id)
                        }
                        if !thread.isEmpty {
                            sectionTitle(store.t("thread_title"))
                            ForEach(thread) { m in
                                messageRow(m, width: geo.size.width)
                                    .id(m.id)
                            }
                        }
                    }
                    .frame(width: geo.size.width, alignment: .leading)
                    .padding(.vertical, TSpace.xs)
                }
                .onAppear { proxy.scrollTo(message.id, anchor: .center) }
            }
        }
        // Remplace l'action héritée du chat, qui ouvrait la fiche sous le fil.
        .environment(\.chatInfoAction, { infoItem = $0 })
    }

    private func messageRow(_ m: ChatMessage, width: CGFloat) -> some View {
        ChatMessageRow(message: m, availableWidth: width, style: style)
            // Le message d'où l'on vient reste repérable au milieu des autres.
            .background(m.id == message.id ? Color.tPrimary.opacity(0.12) : Color.clear)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.tBadge).foregroundColor(.tMuted)
            .padding(.horizontal, TSpace.lg)
            .padding(.top, TSpace.sm).padding(.bottom, TSpace.xs)
    }

    // MARK: – Réponse
    @ViewBuilder private var replyBar: some View {
        Divider().background(Color.tBorder)
        HStack(spacing: TSpace.sm) {
            TextField("\(store.t("thread_reply_to")) @\(message.displayName)",
                      text: $replyText)
                .focused($focused)
                .foregroundColor(.tText)
                .autocorrectionDisabled(!store.chatKeyboardSuggestions)
                .padding(.horizontal, TSpace.md).padding(.vertical, 10)
                .background(Color.tSurface).cornerRadius(TRadius.control)
                .overlay(RoundedRectangle(cornerRadius: TRadius.control)
                    .stroke(focused ? Color.tPrimary : Color.tBorder, lineWidth: 1))
                // Comme le chat : Entrée ferme le clavier, sauf réglage contraire.
                .submitLabel(store.chatReturnSends ? .send : .done)
                .onSubmit { if store.chatReturnSends { sendReply() } else { focused = false } }

            Button(action: sendReply) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(canReply ? Color.tPrimary : Color.tMuted.opacity(0.35))
                    .cornerRadius(TRadius.control)
            }
            .disabled(!canReply || sendingReply)
        }
        .padding(.horizontal, TSpace.md).padding(.vertical, TSpace.sm)
        .background(Color.tCard)
        if let replyFailed {
            Text(replyFailed)
                .font(.tMeta).foregroundColor(.tDanger)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, TSpace.md).padding(.bottom, TSpace.sm)
                .background(Color.tCard)
        }
    }

    /// Texte brut du message, emotes remplacées par leur nom (c'est ce qu'on
    /// colle ailleurs de toute façon).
    private var plainText: String {
        message.tokens.map { token in
            switch token {
            case .text(let t):    return t
            case .emote(let e):   return e.name
            case .mention(let m): return "@\(m)"
            case .link(let l):    return l
            case .gif(let u, _):  return u
            }
        }.joined(separator: " ")
    }

    /// La feuille ne se ferme que si la réponse est partie : trop longue
    /// (500 caractères) ou chat pas connecté, elle était perdue sans un mot.
    private func sendReply() {
        let t = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !sendingReply else { return }
        // Règles du chat pas encore acceptées : elles passent d'abord, comme
        // depuis le champ du chat (la fiche les contournait).
        if !chat.rules.isEmpty, !ChatRules.accepted(chat.channelName, rules: chat.rules) {
            replyFailed = store.t("reply_rules_first")
            return
        }
        replyFailed = nil
        sendingReply = true
        Task {
            let sent = await chat.sendMessage(t, replyParentId: message.id,
                                              replyRootId: rootId,
                                              replyToName: message.displayName)
            sendingReply = false
            if sent {
                replyText = ""
                dismiss()
            } else {
                replyFailed = store.t(t.count > 500 ? "reply_too_long" : "reply_not_connected")
            }
        }
    }
}
