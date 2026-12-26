import SwiftUI

// MARK: – Main Chat View
struct ChatView: View {
    let channelName: String
    let channelId: String?
    let token: String?
    let login: String?
    /// Chat du lecteur principal : les messages reçus attendent que l'image
    /// les rejoigne (ChatSync). Faux en multi-live.
    var syncsWithPlayer = false
    /// Mode « chat seul » : la vidéo est masquée, le parent en a besoin.
    @Binding var chatOnly: Bool
    /// Présentation : plein cadre, colonne étroite, ou calque sur l'image.
    var style: ChatStyle = .standard
    /// Raid → bascule vers une autre chaîne. nil (multi-live) : pas de bascule,
    /// et la détection des raids continue (elle se coupait avant un no-op).
    var onJoinChannel: ((String) -> Void)? = nil
    /// « Voir la chaîne » dans la fiche d'une emote. Faux en multi-live : la
    /// mosaïque est plein écran, la page s'ouvrirait dessous.
    var opensChannelPages = true
    /// « Chat seul » dans le menu du chat. Faux en multi-live : il n'y a pas
    /// de lecteur à couper, l'interrupteur ne faisait rien.
    var allowsChatOnly = true

    @EnvironmentObject private var store: AppStore
    @StateObject private var chat          = ChatService()
    @StateObject private var pointsService = ChannelPointsService()
    @StateObject private var pubsub        = ChatPubSub()
    @StateObject private var dropsNotice   = ChannelDropsNotice()
    @StateObject private var follow        = FollowService()
    @StateObject private var events        = LiveEventsService()
    @StateObject private var raidService   = RaidService()

    @State private var autoScroll       = true
    @State private var messageText      = ""
    @State private var showEmotePicker  = false
    @State private var showChatMenu     = false
    /// Règles du chat à accepter avant le premier message, et ce message en attente.
    @State private var showRules        = false
    @State private var pendingMessage: String? = nil
    @State private var showPointsSheet  = false
    /// Points demandés depuis le menu ⋯ : leur feuille s'ouvre une fois le
    /// menu refermé (une seule feuille à la fois).
    @State private var pointsAfterMenu  = false
    @State private var showWebLogin     = false
    @State private var webLoginClear    = false   // true = re-login forcé (token web expiré)
    @State private var threadRoot: ChatMessage? = nil   // fil de discussion ouvert
    /// Réponse dont on a touché « En réponse à » : l'historique de sa conversation.
    @State private var conversationOf: ChatMessage? = nil
    @State private var pinnedExpanded   = false   // bandeau épinglé déplié
    @State private var dismissedPinId: String? = nil   // épingle réduite en pastille
    /// Sondages, prédictions et hype trains fermés (×), par `noticeKey` :
    /// gardés tant que ce chat vit (mini-lecteur, rotation compris).
    @State private var closedNotices: Set<String> = []
    /// « Ne plus suivre » touché : on demande d'abord confirmation.
    @State private var confirmUnfollow = false
    /// Emote ou badge touché : sa fiche (nom exact, source, copier).
    @State private var infoItem: ChatInfoItem? = nil
    @State private var chromeWidth: CGFloat = 320
    @State private var isSetup          = false   // chat/points déjà initialisés
    @State private var teardownWork: DispatchWorkItem? = nil   // anti-rebond plein écran
    /// Mise en place en cours : annulée au démontage, sans quoi les services
    /// lancés après ses attentes (PubSub, drops, événements, raid) restaient
    /// actifs pour une vue déjà fermée.
    @State private var setupTask: Task<Void, Never>? = nil
    /// Suite de la mise en place (points, épinglés, drops, suivi, événements,
    /// raid) quand l'id de la chaîne n'arrive qu'avec l'IRC.
    @State private var roomServicesTask: Task<Void, Never>? = nil
    @FocusState private var isInputFocused: Bool
    /// Clavier fermé par un toucher du chat : le même toucher n'ouvre ni le
    /// fil d'un message ni la fiche d'une emote ou d'un badge (les gestes
    /// arrivent dans un ordre variable, d'où ce délai).
    @State private var keyboardClosedAt = Date.distantPast

    @State private var emoteMatches: [TwitchEmote] = []   // autocomplétion en cours
    @State private var sentinelVisible = true   // le bas de la liste est-il visible ?
    @State private var isDragging      = false  // l'utilisateur fait-il défiler à la main ?
    /// Haut de la sentinelle dans la zone visible (voir checkBottomShown).
    /// Hors de l'état de la vue : relevé à chaque image d'un défilement, il
    /// ferait sinon recalculer tout le chat à chaque image.
    @State private var bottomProbe = ChatBottomProbe()
    /// Change pour reconstruire la liste, comme le fait une rotation.
    @State private var listID = 0
    @State private var lastListRebuild = Date.distantPast
    /// Reconstructions d'affilée sans que le bas ne revienne (voir checkBottomShown).
    @State private var rebuildStreak = 0

    private let bottomAnchor = "chat_bottom_anchor"   // sentinelle de bas de liste
    /// Doigt sur la liste, ou élan d'un coup de doigt vers les anciens
    /// messages (ChatFollow.momentum) : pas de retour en bas pendant ce temps.
    private var userScrolling: Bool {
        isDragging || Date().timeIntervalSince(bottomProbe.flungOlderAt) < ChatFollow.momentum
    }

    /// Faux aussi en lecture seule (compte banni de ce chat) : plus de champ,
    /// de sélecteur d'emotes, de réponse ni de commandes.
    private var canSendMessages: Bool { token != nil && login != nil && !chat.readOnly }
    /// Zone d'envoi affichée (Réglages → Chat) et compte qui peut écrire : de
    /// quoi y mettre une emote, une commande ou une mention. Masquée, ces
    /// raccourcis écrivaient dans un champ qu'on ne voit pas.
    private var canType: Bool { canSendMessages && store.chatShowInput }
    /// Points de la chaîne dans le menu ⋯ quand la couronne n'est pas à
    /// l'écran : masquée (Réglages → Personnaliser), ou chat en colonne où
    /// elle cède sa place au champ. Avec un compte qui peut écrire, comme elle.
    private var pointsInMenu: Bool { canSendMessages && !(style.showsChrome && store.showChatPoints) }
    private var canSend: Bool {
        chat.isConnected && chat.isAuthenticated &&
        !messageText.trimmingCharacters(in: .whitespaces).isEmpty &&
        messageText.count <= 500
    }

    /// « En réponse à @untel » touché dans la liste : l'historique de la
    /// conversation (ConversationSheet), plutôt que de remonter au message.
    private var openConversation: (ChatMessage) -> Void {
        { msg in
            // Clavier ouvert : ce toucher le ferme, sans plus.
            if closesKeyboard() { return }
            conversationOf = msg
        }
    }

    /// « Sa chaîne » dans la fiche d'une personne : la feuille se ferme
    /// d'abord (une seule à la fois), puis la page s'ouvre (le lecteur se
    /// réduit). Pas en multi-live : la mosaïque plein écran la cacherait.
    private var openChannelFromThread: ((String) -> Void)? {
        guard opensChannelPages else { return nil }
        return { login in
            threadRoot = nil
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 400_000_000)
                store.openChannelPage(login)
            }
        }
    }

    /// Chaîne suivie (compte ou appareil), pour la cloche des notifications.
    /// Le statut lu sur Twitch (session web) fait foi quand il est connu ;
    /// sinon, la liste des suivis du compte lue au lancement.
    private var channelFollowed: Bool {
        let l = channelName.lowercased()
        if store.isLocallyFollowed(l) { return true }
        if follow.localStore == nil, let on = follow.isFollowing { return on }
        return store.accountFollowLogins.contains(l)
    }

    /// Barre de statut au-dessus des messages : connexion, synchro, suivre,
    /// épingle réduite. En paysage la colonne est étroite et elle lui
    /// mangeait la hauteur utile — d'où `ChatStyle.showsChrome`. Les bandeaux
    /// (épinglé, drops, sondages, raid) sont à part : voir `notices`.
    @ViewBuilder private var chrome: some View {
        VStack(spacing: 0) {

            // ── Barre de statut ─────────────────────────────────────
            HStack(spacing: 6) {
                // Seul le point dit l'état de la connexion : la place va aux
                // pastilles utiles (synchro, série, suivre, épinglé).
                Circle()
                    .fill(chat.readOnly ? Color.tWarning : (chat.isConnected ? Color.tSuccess : Color.tDanger))
                    .frame(width: 7, height: 7)
                    .accessibilityLabel(chat.readOnly ? store.t("chat_ban_banner")
                                        : chat.isConnected ? store.t("chat_connected") : store.t("chat_connecting"))
                Spacer(minLength: 4)
                // Synchro avec la vidéo : retard appliqué au chat. Un toucher
                // la coupe ou la rallume, un appui long la retouche d'une
                // seconde. Vue à part : elle seule se redessine avec la mesure.
                if syncsWithPlayer {
                    ChatSyncBadge()
                }
                // Série de visionnage
                if store.showWatchStreak, events.watchStreak > 0 {
                    HStack(spacing: 2) {
                        Text("🔥").font(.system(size: 10))
                        Text("\(events.watchStreak)").font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(.tWarning)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Color.tWarning.opacity(0.15)).cornerRadius(6)
                }
                // Bouton Suivre / Ne plus suivre. Juste sous la vidéo en
                // portrait, à portée de pouce : ne plus suivre se confirme
                // (sur Twitch avec la session web, et les notifications avec).
                if store.showFollowButton, !store.isOwnChannel(channelName), let following = follow.isFollowing {
                    Button {
                        if follow.isFollowing == true {
                            confirmUnfollow = true
                            return
                        }
                        Task { @MainActor in
                            await follow.toggle(token: store.twitchWebToken)
                            // Suivie (aussi sur Twitch) : plus masquée des listes.
                            if follow.isFollowing == true { store.unhideChannel(channelName) }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: following ? "heart.fill" : "heart")
                            Text(following ? store.t("following") : store.t("follow"))
                                .font(.system(size: 10, weight: .bold))
                                .lineLimit(1)
                        }
                        .fixedSize()
                        .foregroundColor(following ? .tDanger : .tPrimary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background((following ? Color.tDanger : Color.tPrimary).opacity(0.15))
                        .cornerRadius(6)
                        .overlay(RoundedRectangle(cornerRadius: 6)
                            .stroke(following ? Color.tDanger : Color.tPrimary, lineWidth: 1))
                    }
                    .disabled(follow.busy)
                    .opacity(follow.busy ? 0.5 : 1)
                    .confirmationDialog(
                        store.t("unfollow_confirm").replacingOccurrences(of: "{c}", with: channelName),
                        isPresented: $confirmUnfollow, titleVisibility: .visible
                    ) {
                        // Action explicite, jamais une bascule : un statut relu
                        // entre-temps ne peut pas la changer en abonnement.
                        Button(store.t("unfollow"), role: .destructive) {
                            Task { @MainActor in await follow.unfollow(token: store.twitchWebToken) }
                        }
                        Button(store.t("follow_hide_button")) {
                            store.showFollowButton = false
                            logger.settingChanged("Bouton suivre", value: "désactivé")
                        }
                        Button(store.t("cancel"), role: .cancel) {}
                    } message: {
                        Text(store.t("follow_hide_hint"))
                    }
                }
                // Cloche : notifications de live de cette chaîne seulement
                // (affichée si elles sont activées et la chaîne suivie).
                // Masquable (Réglages → Personnaliser) : la page de la chaîne
                // garde la sienne.
                if store.showChatBell {
                    NotifBellButton(login: channelName, followed: channelFollowed, compact: true)
                }
                // Épingle réduite : une pastille la rouvre.
                if store.showPinnedMessages, let pin = pubsub.pinned, pin.id == dismissedPinId {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { dismissedPinId = nil }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "pin.fill").font(.system(size: 9))
                            Text(store.t("pinned_short")).font(.system(size: 10, weight: .bold))
                        }
                        .foregroundColor(.tPurple)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.tPurple.opacity(0.15)).cornerRadius(6)
                    }
                    .fixedSize()
                }
                // Bandeaux fermés (×) : une seule pastille les rouvre tous.
                if !closedKinds.isEmpty {
                    ClosedNoticesChip(kinds: closedKinds, pollEnds: pollEnds,
                                      predictionEnds: predictionEnds,
                                      hypeEnds: hypeEnds) { reopenClosedNotices() }
                }
            }
            // Hauteur stable même quand seul le point est affiché.
            .frame(minHeight: 22)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { chromeWidth = g.size.width }
                    .onChange(of: g.size.width) { chromeWidth = $0 }
            })
            .background(Color.tCard)
            .overlay(Divider().background(Color.tBorder), alignment: .bottom)
        }
    }

    /// Bandeaux du salon : message épinglé, drops de la chaîne, sondages,
    /// prédictions, raid. Affichés aussi sans la barre de statut (chat en
    /// paysage, posé sur l'image) : avant, ils disparaissaient avec elle.
    @ViewBuilder private var notices: some View {
        VStack(spacing: 0) {
            // ── Message épinglé ─────────────────────────────────────
            // Replié, il garde sa place ; déplié, il s'affiche par-dessus le chat
            // au lieu de le pousser : le chat ne bouge pas et continue de défiler.
            if store.showPinnedMessages, let pin = pubsub.pinned, pin.id != dismissedPinId {
                PinnedBanner(pin: pin, width: chromeWidth, expanded: $pinnedExpanded, layoutOnly: true,
                             translucent: style.translucent) {
                    withAnimation(.easeInOut(duration: 0.18)) { dismissedPinId = pin.id }
                }
                // La version dépliée est dessinée à la racine du chat (voir
                // `body`), calée sur cette ancre : un simple overlay restait
                // sous la liste du chat (vue UIKit).
                .anchorPreference(key: PinnedSlotKey.self, value: .bounds) { $0 }
                .transition(.opacity)
            }

            // ── Drops de la chaîne (carte à fermer) ─────────────────
            if let campaign = dropsCampaign {
                DropsNoticeCard(campaign: campaign, translucent: style.translucent) {
                    withAnimation(.easeInOut(duration: 0.18)) { dropsNotice.dismiss(campaign) }
                }
                .transition(.opacity)
            }

            // ── Événements live (sondage / prédiction / hype train) ─
            if store.showLiveEvents {
                LiveEventsBanner(events: events, points: pointsService, closed: closedNotices) { key in
                    withAnimation(.easeInOut(duration: 0.18)) { _ = closedNotices.insert(key) }
                }
            }

            // ── Raid sortant ────────────────────────────────────────
            if store.enableRaids, let r = raidService.raid {
                Button {
                    onJoinChannel?(r.targetLogin)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "figure.run").font(.system(size: 13, weight: .bold))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("🚀 \(store.t("raid_to")) \(r.targetName)")
                                .font(.system(size: 12, weight: .bold)).foregroundColor(.tText)
                            if r.viewers > 0 {
                                Text("\(r.viewers) \(store.tn("viewers", r.viewers))")
                                    .font(.system(size: 10)).foregroundColor(.tMuted)
                            }
                            // Raid rejoint avec la session web (JoinRaid
                            // accepté) : bonus de points, comme sur twitch.tv.
                            if raidService.bonusRaidID == r.id {
                                HStack(spacing: 3) {
                                    Image(systemName: "checkmark.seal.fill").font(.system(size: 9, weight: .bold))
                                    Text(store.t("raid_bonus")).font(.system(size: 10, weight: .semibold))
                                }
                                .foregroundColor(.tPrimary)
                            }
                        }
                        Spacer(minLength: 0)
                        // Sans lecteur à basculer (multi-live, chat hors ligne) :
                        // le bandeau seul, sans « Rejoindre » qui ne faisait rien.
                        if onJoinChannel != nil {
                            Text(store.t("join")).font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Color.tPrimary).clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color.tPrimary.opacity(0.12))
                    .overlay(Divider().background(Color.tBorder), alignment: .bottom)
                }
                .buttonStyle(.plain)
                .disabled(onJoinChannel == nil)
            }

        }
    }

    /// Carte des drops à montrer (Réglages → Personnaliser) : aucune sans les
    /// drops de la chaîne ; sans « Special Events », pas celles des campagnes
    /// de Twitch rangées dans cette catégorie — la suivante passe alors.
    private var dropsCampaign: DropsCampaignNotice? {
        guard store.showDropsNotice else { return nil }
        return dropsNotice.campaigns.first { store.showSpecialEvents || !$0.specialEvent }
    }

    /// Bandeaux présents, dans l'ordre d'affichage (épingle réduite comprise).
    private var activeNotices: [ChatNoticeKind] {
        var kinds: [ChatNoticeKind] = []
        if store.showPinnedMessages, pubsub.pinned != nil { kinds.append(.pinned) }
        if dropsCampaign != nil { kinds.append(.drops) }
        if store.showLiveEvents {
            if store.showPolls, events.poll != nil { kinds.append(.poll) }
            if store.showPredictions, events.prediction != nil { kinds.append(.prediction) }
            if store.showHypeTrain, events.hype != nil { kinds.append(.hype) }
        }
        if store.enableRaids, raidService.raid != nil { kinds.append(.raid) }
        return kinds
    }

    /// Événements présents dont le bandeau a été fermé (×) : leur pastille.
    private var closedKinds: [ChatNoticeKind] {
        guard store.showLiveEvents, !closedNotices.isEmpty else { return [] }
        var kinds: [ChatNoticeKind] = []
        if store.showPolls, let p = events.poll, closedNotices.contains(p.noticeKey) { kinds.append(.poll) }
        if store.showPredictions, let p = events.prediction, closedNotices.contains(p.noticeKey) { kinds.append(.prediction) }
        if store.showHypeTrain, let h = events.hype, closedNotices.contains(h.noticeKey) { kinds.append(.hype) }
        return kinds
    }

    /// Fin d'un sondage ou d'une prédiction encore ouverts (comptes à rebours
    /// des icônes).
    private var pollEnds: Date? { events.poll.flatMap { $0.isActive ? $0.endsAt : nil } }
    private var predictionEnds: Date? {
        events.prediction.flatMap { $0.locked || $0.winnerId != nil ? nil : $0.closesAt }
    }
    /// Fin de l'approche ou du niveau en cours (nil sur l'écran de fin).
    private var hypeEnds: Date? { events.hype?.endsAt }

    /// Clés des événements présents (sondage, prédiction, hype train).
    private var liveNoticeKeys: Set<String> {
        var keys: Set<String> = []
        if let p = events.poll { keys.insert(p.noticeKey) }
        if let p = events.prediction { keys.insert(p.noticeKey) }
        if let h = events.hype { keys.insert(h.noticeKey) }
        return keys
    }

    private func reopenClosedNotices() {
        withAnimation(.easeInOut(duration: 0.18)) { closedNotices = [] }
    }

    /// Les bandeaux, et en paysage (sans barre de statut) de quoi les replier :
    /// la colonne est étroite, un sondage et une prédiction la remplissaient.
    /// Repliés, ils tiennent sur une ligne d'icônes qui les rouvre ; le choix
    /// est retenu (Réglages → Personnaliser).
    @ViewBuilder private var noticesArea: some View {
        if style.showsChrome {
            notices
        } else if !activeNotices.isEmpty {
            if store.landscapeNoticesHidden {
                CollapsedNoticesBar(
                    kinds: activeNotices,
                    pollEnds: pollEnds,
                    predictionEnds: predictionEnds,
                    hypeEnds: hypeEnds,
                    translucent: style.translucent
                ) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        dismissedPinId = nil
                        closedNotices = []
                        store.landscapeNoticesHidden = false
                    }
                }
                .transition(.opacity)
            } else {
                notices
                NoticesHideStrip(
                    // Sa pastille vit dans la barre de statut, absente ici.
                    showPinChip: pubsub.pinned.map { $0.id == dismissedPinId } ?? false,
                    onReopenPin: { withAnimation(.easeInOut(duration: 0.18)) { dismissedPinId = nil } },
                    closedKinds: closedKinds,
                    pollEnds: pollEnds,
                    predictionEnds: predictionEnds,
                    hypeEnds: hypeEnds,
                    onReopenClosed: { reopenClosedNotices() },
                    translucent: style.translucent,
                    onHide: {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            pinnedExpanded = false
                            store.landscapeNoticesHidden = true
                        }
                    })
            }
        }
    }

    var body: some View {
        content
            // Message épinglé déplié : par-dessus tout le chat, à la place exacte
            // du bandeau replié, sans rien pousser.
            .overlayPreferenceValue(PinnedSlotKey.self) { anchor in
                GeometryReader { geo in
                    if pinnedExpanded, let anchor, store.showPinnedMessages,
                       let pin = pubsub.pinned, pin.id != dismissedPinId {
                        let r = geo[anchor]
                        PinnedBanner(pin: pin, width: r.width, expanded: $pinnedExpanded) {
                            withAnimation(.easeInOut(duration: 0.18)) { dismissedPinId = pin.id }
                        }
                        .frame(width: r.width)
                        .fixedSize(horizontal: false, vertical: true)
                        .shadow(color: .black.opacity(0.45), radius: 10, y: 6)
                        .offset(x: r.minX, y: r.minY)
                        .transition(.opacity)
                    }
                }
            }
            .sheet(item: $infoItem) { item in
                ChatInfoSheet(item: item, channelId: roomId,
                              onInsert: canType ? { (e: TwitchEmote) in insertEmote(e); infoItem = nil } : nil,
                              onOpenChannel: opensChannelPages ? { (login: String) in
                                  // Une seule feuille à la fois : la fiche se ferme
                                  // avant que la page s'ouvre (le lecteur se réduit).
                                  infoItem = nil
                                  DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                      store.openChannelPage(login)
                                  }
                              } : nil)
                    .environmentObject(store)
                    .inAppNoticeHost()
            }
            // Toucher une emote ou un badge (messages, épinglé) : sa fiche.
            .environment(\.chatInfoAction, { item in
                if closesKeyboard() { return }
                infoItem = item
            })
    }

    private var content: some View {
        VStack(spacing: 0) {

            if style.showsChrome { chrome }
            noticesArea

            // ── Zone principale ─────────────────────────────────────
            if showEmotePicker && canType {
                // Appui long sur une emote : sa fiche (le sélecteur est dans la
                // vue, pas dans une feuille : aucun conflit).
                EmotePickerView(channelId: roomId,
                                onSelect: { emote in insertEmote(emote) },
                                onInfo: { emote in infoItem = .emote(emote) })
                .transition(.asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity),
                    removal:   .move(edge: .bottom).combined(with: .opacity)
                ))
            } else {
                GeometryReader { geo in
                    ScrollViewReader { proxy in
                        ZStack(alignment: .bottomTrailing) {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 0) {
                                    ForEach(chat.messages.reversed().filter { !store.isChatFiltered($0) }) { msg in
                                        ChatMessageRow(
                                            message: msg,
                                            availableWidth: geo.size.width,
                                            style: style,
                                            onOpenChannel: onJoinChannel ?? { _ in },
                                            stripe: msg.alt ? style.altTint : nil
                                        )
                                        // « En réponse à @untel » : l'historique de la conversation.
                                        .environment(\.chatReplyAction, openConversation)
                                        .id(msg.id)
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            // Clavier ouvert : ce toucher le ferme, sans plus.
                                            if closesKeyboard() { return }
                                            guard msg.userId != "system" else { return }
                                            threadRoot = msg
                                        }
                                    }
                                    // Sentinelle de bas de liste. Sa position mesurée
                                    // (onPreferenceChange) dit si l'on est en bas : la
                                    // liste paresseuse la dessine déjà, puis la garde,
                                    // un peu sous le bord de l'écran — son apparition
                                    // relançait le suivi trop tôt.
                                    Color.clear
                                        .frame(height: 1)
                                        .id(bottomAnchor)
                                        .background(GeometryReader { g in
                                            Color.clear.preference(key: ChatBottomKey.self,
                                                                   value: g.frame(in: .named("chatList")).minY)
                                        })
                                        .onAppear { sentinelVisible = true }
                                        .onDisappear {
                                            sentinelVisible = false
                                            // On NE coupe PAS le suivi ici : sinon une rafale
                                            // de messages (qui pousse brièvement la sentinelle
                                            // hors champ) l'activerait à tort. C'est le geste
                                            // de défilement manuel qui coupe le suivi.
                                        }
                                }
                                .frame(width: geo.size.width, alignment: .leading)
                                .padding(.vertical, 4)
                                // Peu de messages : ils se collent en bas comme
                                // sur Twitch, au lieu de flotter en haut d'un
                                // grand vide — criant posé sur l'image.
                                .frame(minHeight: geo.size.height, alignment: .bottom)
                            }
                            .coordinateSpace(name: "chatList")
                            .onPreferenceChange(ChatBottomKey.self) { y in
                                bottomProbe.y = y
                                if !autoScroll {
                                    // Revenu tout en bas (à la main, ou liste plus
                                    // courte que la zone) : on suit à nouveau.
                                    if ChatFollow.isBack(y, height: geo.size.height) { autoScroll = true }
                                } else if Date().timeIntervalSince(bottomProbe.flungOlderAt) < ChatFollow.momentum,
                                          ChatFollow.isAway(y, height: geo.size.height) {
                                    // Élan d'un coup de doigt vers les anciens messages,
                                    // et le bas s'éloigne : mode lecture (voir le geste).
                                    autoScroll = false
                                }
                            }
                            // Défilement manuel de l'utilisateur → on arrête de le ramener en bas.
                            .simultaneousGesture(
                                DragGesture(minimumDistance: 10)
                                    .onChanged { v in
                                        if !isDragging {
                                            isDragging = true
                                            // Clavier ouvert : ce geste le referme
                                            // (plus bas) et le chat redescend
                                            // à sa fermeture, comme avant — pas de mode
                                            // lecture pour lui, sauf s'il emmène le bas très
                                            // loin (sentinelle plus dessinée).
                                            bottomProbe.dragFromKeyboard = isInputFocused
                                            bottomProbe.flungOlderAt = .distantPast
                                        }
                                        // Clavier ouvert, doigt tiré vers le bas : fermé
                                        // d'un coup (voir scrollDismissesKeyboard).
                                        if bottomProbe.dragFromKeyboard, isInputFocused, v.translation.height > 24 {
                                            _ = closesKeyboard()
                                        }
                                        guard autoScroll else { return }
                                        // Le doigt tire vers les anciens messages et le bas
                                        // est à plus de 40 pt sous l'écran : mode lecture
                                        // jusqu'à « Suivre » ou au retour en bas. Jugé sur la
                                        // position, plus sur la disparition de la sentinelle
                                        // (qui tarde) : remonter un peu laissait le chat
                                        // suivre, et chaque message le ramenait en bas
                                        // (signalement du 05/12). Un doigt presque immobile pendant
                                        // une rafale (bas poussé par les messages) ne compte pas.
                                        if !sentinelVisible
                                            || (!bottomProbe.dragFromKeyboard && v.translation.height > 20
                                                && ChatFollow.isAway(bottomProbe.y, height: geo.size.height)) {
                                            autoScroll = false
                                        }
                                    }
                                    .onEnded { v in
                                        isDragging = false
                                        // Geste de l'utilisateur : le garde-fou repart (checkBottomShown).
                                        rebuildStreak = 0
                                        // Lâché avec de l'élan vers les anciens messages (un
                                        // coup de doigt rapide ne laisse pas au doigt le temps
                                        // d'éloigner le bas) : la liste défile encore un moment
                                        // sans être ramenée en bas, et passe en mode lecture si
                                        // le bas s'éloigne (onPreferenceChange).
                                        if !bottomProbe.dragFromKeyboard,
                                           v.predictedEndTranslation.height - v.translation.height > 40 {
                                            bottomProbe.flungOlderAt = Date()
                                        }
                                    }
                            )
                            // Clavier ouvert : faire glisser le chat vers le bas ou
                            // le toucher le referme, sans envoyer (Entrée était le
                            // seul moyen, au risque d'envoyer un brouillon).
                            // Le glissé est à nous (DragGesture ci-dessus), pas à
                            // iOS (.interactively) : son clavier suit le doigt, la
                            // zone du chat change de hauteur à chaque image, et le
                            // recalage en bas coupait le geste en route — le
                            // clavier restait bloqué à l'écran (1.7.5).
                            .scrollDismissesKeyboard(.never)
                            .simultaneousGesture(TapGesture().onEnded {
                                _ = closesKeyboard()
                            })
                            .onChange(of: chat.messages.first?.id) { _ in
                                // Suit les nouveaux messages seulement si en bas et hors défilement
                                // manuel (doigt sur la liste, ou élan d'un coup de doigt). Sans
                                // animation → re-cale instantané, la sentinelle reste visible même
                                // en rafale (n'active plus le mode lecture par erreur).
                                guard autoScroll, !userScrolling else { return }
                                proxy.scrollTo(bottomAnchor, anchor: .bottom)
                                checkBottomShown(height: geo.size.height)
                            }
                            // En mode lecture (remonté), on met en pause la purge des vieux
                            // messages : sinon retirer les plus anciens (en haut) fait « descendre »
                            // la vue pendant qu'on lit l'historique.
                            .onChange(of: autoScroll) { chat.pauseTrim = !$0 }
                            // La zone du chat change de hauteur (clavier, rotation…) : on
                            // reste calé en bas si on suivait, sinon
                            // le bas sort de l'écran et le suivi semble s'arrêter.
                            .onChange(of: geo.size.height) { h in
                                rebuildStreak = 0   // autre taille : le garde-fou repart
                                // … mais ne jugera qu'une taille stable (checkBottomShown).
                                bottomProbe.height = h
                                bottomProbe.sizeChangedAt = Date()
                                bottomProbe.rescrollTried = false
                                guard autoScroll else { return }
                                DispatchQueue.main.async { proxy.scrollTo(bottomAnchor, anchor: .bottom) }
                            }
                            // Recréée à la fermeture du sélecteur d'emotes : elle
                            // repartait du haut (les plus vieux messages).
                            .onAppear {
                                // Liste (re)dessinée : sa mise en page se pose.
                                bottomProbe.height = geo.size.height
                                bottomProbe.sizeChangedAt = Date()
                                // Recalage du garde-fou (checkBottomShown) : par
                                // le lecteur de défilement de cette liste-ci.
                                bottomProbe.scrollToBottom = { proxy.scrollTo(bottomAnchor, anchor: .bottom) }
                                guard autoScroll else { return }
                                DispatchQueue.main.async { proxy.scrollTo(bottomAnchor, anchor: .bottom) }
                            }
                            // Reconstruite par checkBottomShown, comme par une
                            // rotation (et recalée en bas par le onAppear).
                            .id(listID)

                            // « Suivre » quand on a remonté le chat ; zone
                            // d'envoi masquée : les points et le menu ⋯, posés
                            // sur le chat sans lui prendre de place.
                            if !autoScroll || !store.chatShowInput {
                                HStack(spacing: 8) {
                                    if !autoScroll {
                                        Button {
                                            autoScroll = true
                                            isDragging = false
                                            bottomProbe.flungOlderAt = .distantPast
                                            proxy.scrollTo(bottomAnchor, anchor: .bottom)
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "arrow.down")
                                                Text(store.t("chat_follow")).font(.system(size: 11, weight: .bold))
                                            }
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 10).padding(.vertical, 6)
                                            .background(Color.tPrimary)
                                            .cornerRadius(20)
                                        }
                                    }
                                    if !store.chatShowInput { hiddenInputButtons }
                                }
                                .padding(10)
                            }
                        }
                    }
                }
                .transition(.asymmetric(
                    insertion: .move(edge: .top).combined(with: .opacity),
                    removal:   .move(edge: .top).combined(with: .opacity)
                ))
            }

            // ── Barre d'envoi ───────────────────────────────────────
            // Compte banni de ce chat : un bandeau à la place du champ.
            // Masquée (Réglages → Chat) : rien, la place va aux messages.
            if store.chatShowInput {
                if chat.readOnly { readOnlyBar } else if canSendMessages { inputBar } else { anonymousBar }
            }
        }
        .task(id: messageText) { await refreshEmoteSuggestions() }
        // Zone d'envoi masquée pendant le direct : clavier et sélecteur
        // d'emotes se ferment avec elle.
        .onChange(of: store.chatShowInput) { shown in
            guard !shown else { return }
            isInputFocused = false
            showEmotePicker = false
        }
        // Superposé à l'image : pas de fond opaque, mais un dégradé qui assombrit
        // le bas de l'image, là où les messages s'accumulent. Sans lui, du texte
        // blanc sur une scène claire devient illisible.
        .background {
            if style.translucent {
                LinearGradient(colors: [.black.opacity(0.0), .black.opacity(0.55)],
                               startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
            } else {
                Color.tDark
            }
        }
        // ── Fil de discussion (répondre) ─────────────────────────────
        .sheet(item: $threadRoot) { root in
            MessageSheet(message: root, chat: chat,
                         canSend: canSendMessages,
                         canMention: canType,
                         style: store.chatStyle(chrome: false, translucent: false),
                         onMention: { name in
                             messageText += (messageText.isEmpty || messageText.hasSuffix(" ")
                                             ? "" : " ") + "@\(name) "
                             isInputFocused = true
                         },
                         onOpenChannel: openChannelFromThread)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .inAppNoticeHost()
        }
        // ── Historique d'une conversation (« En réponse à » touché) ──
        .sheet(item: $conversationOf) { msg in
            ConversationSheet(message: msg, chat: chat,
                              style: store.chatStyle(chrome: false, translucent: false),
                              onOpenMessage: { m in
                                  // Une feuille à la fois : celle de la conversation
                                  // se ferme, puis la fiche du message s'ouvre.
                                  conversationOf = nil
                                  Task { @MainActor in
                                      try? await Task.sleep(nanoseconds: 400_000_000)
                                      threadRoot = m
                                  }
                              })
                .environmentObject(store)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        // ── Menu « … » du chat ───────────────────────────────────────
        .sheet(isPresented: $showRules) {
            ChatRulesSheet(channel: chat.channelName, rules: chat.rules) { closeRules(accepted: $0) }
                .environmentObject(store)
                .inAppNoticeHost()
        }
        .sheet(isPresented: $showChatMenu, onDismiss: {
            guard pointsAfterMenu else { return }
            pointsAfterMenu = false
            showEmotePicker = false
            showPointsSheet = true
        }) {
            ChatMenuSheet(
                channelName: channelName,
                isAuthenticated: chat.isAuthenticated,
                chatOnly: $chatOnly,
                allowsChatOnly: allowsChatOnly,
                chat: chat,
                onReloadEmotes: { Task { await reloadEmotesAndBadges() } },
                onReconnect: {
                    chat.reconnect(token: token, login: login)
                },
                onUseCommand: canType ? { cmd in
                    messageText = cmd + " "
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { isInputFocused = true }
                } : nil,
                onOpenPoints: pointsInMenu ? { pointsAfterMenu = true } : nil
            )
            .presentationDetents([.medium, .large])
            .inAppNoticeHost()
        }
        // ── Sheet points ─────────────────────────────────────────────
        .sheet(isPresented: $showPointsSheet) {
            // Mode abonnés et badges du compte : « Envoyer un message en
            // mode abonnés » n'est proposé qu'à qui ne peut pas y écrire.
            ChannelPointsSheet(service: pointsService,
                               subsOnly: chat.roomModes.subsOnly,
                               roomBadges: chat.roomBadges) {
                // L'utilisateur demande à connecter son compte pour les points.
                // Session refusée (expirée, autre compte) : cookies effacés,
                // sinon la page reprenait aussitôt l'ancienne session.
                webLoginClear   = (pointsService.needsWebLogin && store.twitchWebToken != nil)
                    || store.webSessionExpired || store.webSessionMismatch != nil
                showPointsSheet = false
                // Délai : éviter le conflit « fermeture + ouverture » de sheets simultanées.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    showWebLogin = true
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.hidden)
            .inAppNoticeHost()
        }
        // ── Login web Twitch (capture du cookie auth-token) ──────────
        .sheet(isPresented: $showWebLogin) {
            TwitchWebLoginSheet(
                clearSession: webLoginClear,
                expectedLogin: store.twitchLogin,
                onComplete: { webToken, webLogin in
                    showWebLogin = false
                    // → déclenche onChange ci-dessous (refusée si autre compte)
                    Task { await store.adoptWebToken(webToken, login: webLogin) }
                },
                onCancel: { showWebLogin = false }
            )
            .inAppNoticeHost()
        }
        // ── Token web mis à jour → recharge les points et le suivi ───
        .onChange(of: store.twitchWebToken) { newWebToken in
            guard let cid = roomId else { return }
            logger.info("POINTS", "Token web mis à jour → rechargement points",
                        String((newWebToken ?? "").prefix(8)) + "…")
            Task {
                await pointsService.load(
                    channelLogin: channelName,
                    channelId:   cid,
                    token:       newWebToken ?? "",
                    userLogin:   store.twitchLogin,
                    viewerId:    store.twitchUserId
                )
            }
            // Sans ça, le bouton gardait le mode d'avant (appareil ou compte)
            // et ne faisait plus rien, en silence.
            // Bouton masqué : statut oublié, relu quand on le réactive.
            if store.showFollowButton { Task { await loadFollow() } } else { follow.reset() }
            // Pronostics, sondages, série et raid gardaient le jeton du
            // démarrage : parier répondait « connecte ta session ».
            if store.showWatchStreak || store.showLiveEvents {
                events.start(login: channelName, channelId: cid, token: newWebToken,
                             viewerId: store.twitchUserId ?? "", hype: store.showLiveEvents && store.showHypeTrain)
            }
            if store.enableRaids {
                raidService.connect(channelId: cid, token: newWebToken ?? "", joinsRaids: onJoinChannel != nil)
            }
        }
        // Bouton Suivre réactivé pendant le live : il revient tout de suite.
        .onChange(of: store.showFollowButton) { show in
            guard show, follow.isFollowing == nil else { return }
            Task { await loadFollow() }
        }
        // Événement terminé : sa fermeture (×) est oubliée, le suivant
        // s'affiche même s'il reprend la même clé (id absent).
        .onChange(of: liveNoticeKeys) { keys in
            closedNotices.formIntersection(keys)
        }
        // Événements masqués ou réaffichés pendant le live : le relevé du
        // hype train (toutes les 5 s pendant une approche) suit. Série et
        // événements coupés tous deux à l'ouverture du chat : le service
        // n'avait pas démarré, il démarre au premier réactivé.
        .onChange(of: store.showLiveEvents) { on in
            if on, !events.running { startEvents() } else { events.setHypeEnabled(on && store.showHypeTrain) }
            // Série et événements coupés tous deux : le relevé (toutes les
            // 15 s) s'arrête aussi, il continuait jusqu'à la fin du direct.
            if !on, !store.showWatchStreak { events.stop() }
        }
        .onChange(of: store.showWatchStreak) { on in
            if on, !events.running { startEvents() }
            if !on, !store.showLiveEvents { events.stop() }
        }
        // Épinglés, drops et raids réglés pendant le direct : appliqués tout
        // de suite (ils n'étaient lus qu'à l'ouverture du chat).
        .onChange(of: store.showPinnedMessages) { on in
            guard isSetup, let cid = roomId else { return }
            if on { pubsub.connect(channelId: cid) } else { pubsub.disconnect() }
        }
        .onChange(of: store.showDropsNotice) { on in
            guard isSetup, let cid = roomId else { return }
            if on { dropsNotice.start(channelId: cid) } else { dropsNotice.stop() }
        }
        .onChange(of: store.enableRaids) { on in
            guard isSetup, let cid = roomId else { return }
            if on {
                raidService.connect(channelId: cid, token: store.twitchWebToken ?? "",
                                    joinsRaids: onJoinChannel != nil)
            } else {
                raidService.disconnect()
            }
        }
        .onChange(of: store.showHypeTrain) { events.setHypeEnabled($0 && store.showLiveEvents) }
        // ── Compte changé → reconnecte uniquement l'IRC ───────────────
        // Jeton et login arrivent l'un après l'autre : on attend les deux
        // (la reconnexion partait sans login, en anonyme, champ grisé). À la
        // déconnexion, retour en anonyme (il restait sous l'ancien pseudo).
        .onChange(of: "\(store.twitchToken ?? "")|\(store.twitchLogin ?? "")") { _ in
            guard let tok = store.twitchToken else {
                logger.info("CHAT", "Compte déconnecté → chat en anonyme", nil)
                chat.connect(channel: channelName, token: nil, login: nil)
                return
            }
            guard let login = store.twitchLogin, !login.isEmpty else { return }
            logger.info("CHAT", "Token OAuth mis à jour → reconnexion IRC",
                        String(tok.prefix(8)) + "…")
            chat.connect(channel: channelName, token: tok, login: login)
        }
        .onChange(of: store.autoClaimChest) { pointsService.autoClaim = $0 }
        .onChange(of: store.chatSync) { chat.syncEnabled = $0 }
        .onChange(of: store.chatSyncNudge) { chat.syncNudge = $0 }
        .onChange(of: raidService.joinTarget) { target in
            // Raid parti → on suit automatiquement vers la chaîne raidée.
            guard let target = target, store.enableRaids, let join = onJoinChannel else { return }
            raidService.disconnect()
            join(target)
        }
        // Chat ouvert sans l'id de la chaîne : il vient d'arriver avec l'IRC
        // (ROOMSTATE), la suite de la mise en place part maintenant. Points,
        // épinglés, drops, suivi, événements et raid ne démarraient jamais.
        .onChange(of: chat.channelId) { id in
            guard channelId == nil, isSetup, id != nil else { return }
            roomServicesTask?.cancel()
            roomServicesTask = Task { await startRoomServices() }
        }
        .onAppear {
            // Annule un éventuel teardown différé (retour de plein écran).
            teardownWork?.cancel(); teardownWork = nil
            guard !isSetup else { return }   // déjà initialisé → pas de double connexion
            isSetup = true
            ImageCache.shared.chatOpened()
            setupTask = Task { await setupChat() }
        }
        .onDisappear { scheduleTeardown(after: 0.6) }
    }

    /// Le passage en plein écran (AVPlayerViewController) ou en PiP déclenche
    /// un onDisappear transitoire : on ne coupe rien tant qu'il dure (le retour
    /// annule ce démontage, voir onAppear). Mais on attend sa fin au lieu
    /// d'abandonner — une vue vraiment détruite pendant le PiP (raid suivi)
    /// gardait IRC, points et minuteries jusqu'à la fermeture de l'app.
    private func scheduleTeardown(after delay: Double, fullscreenSeen: Bool = false) {
        let work = DispatchWorkItem {
            // Plein écran ou image dans l'image (montrée, ou demandée en
            // quittant le lecteur) : rien n'est coupé tant qu'ils durent. Le
            // PiP n'était pas vérifié : 0,6 s après son départ, le chat était
            // démonté, puis se reconnectait et rechargeait son historique au
            // retour — l'écran « clignotait » (fb_mx6aeaqa, iPad en portrait).
            if PlayerFullscreen.isActive || PlayerPiP.shared.keepsPlayerAlive {
                scheduleTeardown(after: 1, fullscreenSeen: true); return
            }
            // Plein écran fini : une vue qui revient réapparaît d'abord
            // (onAppear annule ce démontage) — on lui en laisse le temps.
            if fullscreenSeen { scheduleTeardown(after: 0.8); return }
            setupTask?.cancel(); setupTask = nil
            roomServicesTask?.cancel(); roomServicesTask = nil
            let cid = roomId
            chat.disconnect()
            pubsub.disconnect()
            dropsNotice.stop()
            if let cid { Task { await BTTVLive.shared.leave(channelId: cid) } }
            events.stop()
            raidService.disconnect()
            pointsService.stopPolling()
            // Cache emotes/badges : purge en quittant le live (si l'option est
            // active), une fois le dernier chat fermé.
            ImageCache.shared.chatClosed()
            ImageCache.shared.purgeIfNeeded()
            isSetup = false
        }
        teardownWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Chat qui suit le direct, mais dont le bas n'est plus à l'écran une
    /// demi-seconde après s'y être calé : la liste « paresseuse » de SwiftUI
    /// s'est trompée dans ses mesures (colonne étroite du paysage, hauteurs
    /// de messages très variables) et montre un vide. Le chat « disparaissait »
    /// jusqu'à une rotation, qui la remesure (dave, rykozin). Elle est
    /// reconstruite de la même façon.
    /// Une reconstruction qui ne ramène pas le bas n'est retentée qu'après
    /// 30 s, puis 2 min, puis plus jusqu'au prochain geste ou changement de
    /// taille. Toutes les 5 s sans fin (1.7.2), quand la mesure ne remontait
    /// pas : « sentinelle absente » ~80 fois en 11 min chez un iPhone 17
    /// sous iOS 27, chat qui saute, app qui finissait par geler.
    private static let rebuildWaits: [TimeInterval] = [5, 30, 120]

    /// Taille de la zone du chat stable depuis au moins ce temps avant de
    /// juger que le bas a disparu. Pendant une animation (panneau des emotes,
    /// clavier, retour de l'image dans l'image, rotation), chaque image
    /// changeait la hauteur, relançait le garde-fou, et la sentinelle passait
    /// un instant hors champ : liste reconstruite pour rien, chat vide une
    /// seconde et affichage qui saute (Dani974, iPad en portrait, vidéos du
    /// 02/12 ; « liste reconstruite » une douzaine de fois par heure).
    private static let stableSize: TimeInterval = 1.5

    private func checkBottomShown(height: CGFloat) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            // Arrière-plan (écran verrouillé, autre app) : rien n'est dessiné,
            // la liste n'a pas de bas à montrer ; la reconstruire usait le
            // processeur pour rien (fb_mxtgzor5).
            guard UIApplication.shared.applicationState == .active else { return }
            guard autoScroll, !userScrolling, height > 40 else { return }
            // Taille qui change encore, ou changée depuis l'appel : jugée une
            // fois stable (une seule vérification reportée à la fois).
            let since = Date().timeIntervalSince(bottomProbe.sizeChangedAt)
            if since < Self.stableSize || abs(bottomProbe.height - height) > 1 {
                guard !bottomProbe.recheckPending else { return }
                bottomProbe.recheckPending = true
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0.1, Self.stableSize - since)) {
                    bottomProbe.recheckPending = false
                    checkBottomShown(height: bottomProbe.height)
                }
                return
            }
            let y = bottomProbe.y
            let shown = y.map { $0 > -40 && $0 < height + 40 } ?? false
            if shown {
                if bottomProbe.rescrollTried {
                    bottomProbe.rescrollTried = false
                    logger.trace("CHAT", "Bas du chat retrouvé par un recalage", "liste gardée, pas reconstruite")
                }
                rebuildStreak = 0
                return
            }
            // Journal détaillé : de quoi dire pourquoi le bas manquait.
            let state = "hauteur \(Int(height)) pt · bas à \(y.map { String(format: "%.0f pt", $0) } ?? "sentinelle absente")"
                + " · \(chat.messages.count) messages · taille stable depuis \(String(format: "%.1f", since)) s"
            // D'abord un recalage tout en bas, sans reconstruire : la liste
            // paresseuse s'est souvent seulement trompée de position (une ligne
            // élargie par une emote chargée après coup, plus large que le
            // carré réservé). Reconstruite, elle se vidait une image et
            // l'affichage sautait (Dani974, iPad en portrait, 02/12).
            if !bottomProbe.rescrollTried, let rescroll = bottomProbe.scrollToBottom {
                bottomProbe.rescrollTried = true
                logger.trace("CHAT", "Bas du chat hors de l'écran : recalage tout en bas", state)
                rescroll()
                checkBottomShown(height: height)
                return
            }
            bottomProbe.rescrollTried = false
            let waits = Self.rebuildWaits
            guard rebuildStreak < waits.count,
                  Date().timeIntervalSince(lastListRebuild) > waits[rebuildStreak] else {
                logger.trace("CHAT", "Bas du chat hors de l'écran : rien fait",
                             state + (rebuildStreak < waits.count ? " · garde-fou en attente" : " · garde-fou en pause"))
                return
            }
            rebuildStreak += 1
            lastListRebuild = Date()
            listID += 1
            logger.trace("CHAT", "Bas du chat hors de l'écran : liste reconstruite (n° \(rebuildStreak))", state)
            if rebuildStreak == 1 {
                logger.warn("CHAT", "Bas du chat hors de l'écran : liste reconstruite",
                            y.map { String(format: "%.0f pt", $0) } ?? "sentinelle absente")
            } else if rebuildStreak == waits.count {
                logger.info("CHAT", "Reconstruction du chat sans effet : garde-fou en pause",
                            "jusqu'au prochain geste ou changement de taille")
            }
        }
    }

    /// Mise en place toujours voulue : pas démontée entre-temps (tâche annulée).
    private var setupWanted: Bool { isSetup && !Task.isCancelled }

    /// Id de la chaîne : celui donné à l'ouverture, sinon celui que l'IRC
    /// a annoncé (ROOMSTATE).
    private var roomId: String? { channelId ?? chat.channelId }

    // MARK: – Setup initial
    private func setupChat() async {
        // Emotes (globales, de la chaîne) et badges en parallèle avant la
        // connexion : les messages sont découpés en emotes à la réception, le
        // premier et l'historique doivent les trouver. Mais 3,5 s au plus :
        // l'un après l'autre et sans délai propre, un service lent ou bloqué
        // laissait le champ sur « Connecting… ». Le reste arrive derrière.
        let cid = channelId, name = channelName, tok = token
        // Salon déjà refusé à ce compte pendant la séance : bandeau d'emblée.
        chat.prepare(channel: channelName, login: login)
        let assets = Task {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await EmoteService.shared.loadGlobals() }
                // Sans compte : BadgeService passe par la requête GQL publique.
                group.addTask { await BadgeService.shared.loadGlobal(token: tok) }
                if let cid {
                    group.addTask { await EmoteService.shared.loadChannel(channelId: cid, channelName: name) }
                    group.addTask { await BadgeService.shared.loadChannel(channelId: cid, token: tok) }
                }
            }
        }
        // Emotes Twitch de la chaîne, pour le sélecteur (avec un compte
        // seulement : sans, on ne peut pas écrire). À part : le chat ne les
        // attend pas pour se connecter.
        if let cid, tok != nil {
            Task { await EmoteService.shared.loadTwitchChannel(channelId: cid) }
        }
        let ready = await finishes(assets, within: 3.5)
        if !ready { logger.warn("CHAT", "Emotes et badges encore en chargement après 3,5 s", "connexion sans les attendre") }
        // Chat refermé pendant l'attente : pas de connexion orpheline (de même
        // après chaque attente ci-dessous).
        guard setupWanted else { return }
        pointsService.autoClaim = store.autoClaimChest
        chat.channelId = channelId
        chat.syncsWithPlayer = syncsWithPlayer
        chat.syncEnabled = store.chatSync
        chat.syncNudge = store.chatSyncNudge
        // Réglés AVANT la connexion : c'est elle qui déclenche le rejeu de
        // l'historique, et la modération peut frapper dès les premières secondes.
        chat.loadRecent  = store.chatLoadRecent
        chat.keepDeleted = store.chatShowDeleted
        // Fond alterné : seules les lignes affichées comptent (filtres).
        chat.isShown = { [weak store] m in !(store?.isChatFiltered(m) ?? false) }
        chat.connect(channel: channelName, token: token, login: login)
        // Id de la chaîne inconnu à l'ouverture : la suite part à l'arrivée
        // du ROOMSTATE de l'IRC (onChange de chat.channelId).
        guard roomId != nil else { return }
        await startRoomServices()
    }

    /// Ce qui demande l'id de la chaîne : BTTV en direct, points, épinglés,
    /// drops, suivi, événements, raid.
    private func startRoomServices() async {
        if let cid = roomId {
            // BTTV en direct : emotes personnelles (Pro), emotes ajoutées en live.
            await BTTVLive.shared.join(channelId: cid)
            // Démonté pendant l'attente : son départ (leave) est passé avant
            // l'arrivée — la chaîne n'était jamais quittée.
            guard setupWanted else { await BTTVLive.shared.leave(channelId: cid); return }
            // Points : on utilise le token de session web (cookie auth-token), pas l'OAuth.
            // Si absent, load() affiche quand même les récompenses et signale needsWebLogin.
            await pointsService.load(
                channelLogin: channelName,
                channelId:   cid,
                token:       store.twitchWebToken ?? "",
                userLogin:   login,
                viewerId:    store.twitchUserId
            )
            guard setupWanted else { pointsService.stopPolling(); return }
        }

        // Les services ci-dessous sont conditionnés par les réglages de personnalisation :
        // on n'ouvre pas de sondage/websocket inutile si l'option est désactivée.
        // Messages épinglés (PubSub) — nécessite un token + l'ID du canal.
        // Lecture publique : plus besoin d'être connecté pour les voir.
        if store.showPinnedMessages, let cid = roomId {
            pubsub.connect(channelId: cid)
        }
        // Drops de la chaîne : lecture publique, une carte à fermer.
        if store.showDropsNotice, let cid = roomId {
            dropsNotice.start(channelId: cid)
        }
        if let cid = roomId {
            // Statut de suivi (nécessite le token web pour le champ self.follower)
            if store.showFollowButton { await loadFollow() }
            guard setupWanted else { pubsub.disconnect(); dropsNotice.stop(); return }
            // Événements live (série de visionnage, sondage, prédiction, hype train)
            if store.showWatchStreak || store.showLiveEvents {
                events.start(login: channelName, channelId: cid,
                             token: store.twitchWebToken,
                             viewerId: store.twitchUserId ?? "",
                             hype: store.showLiveEvents && store.showHypeTrain)
            }
            // Raid sortant (auto-bascule vers la chaîne raidée). Lecteur
            // principal (raid suivi, pas en multi-live) : le raid annoncé est
            // aussi rejoint, pour son bonus de points.
            if store.enableRaids {
                raidService.connect(channelId: cid, token: store.twitchWebToken ?? "",
                                    joinsRaids: onJoinChannel != nil)
            }
        }
    }

    /// Série de visionnage et événements du live (sondage, prédiction, hype
    /// train), réactivés pendant le direct alors qu'ils étaient tous coupés.
    private func startEvents() {
        guard isSetup, let cid = roomId else { return }
        events.start(login: channelName, channelId: cid,
                     token: store.twitchWebToken,
                     viewerId: store.twitchUserId ?? "",
                     hype: store.showLiveEvents && store.showHypeTrain)
    }

    /// Statut de suivi : celui du compte avec la session web (champ
    /// self.follower), sinon le suivi gardé sur cet appareil.
    private func loadFollow() async {
        guard let cid = roomId else { return }
        if store.twitchWebToken == nil {
            follow.loadLocal(login: channelName, store: store)
        } else {
            await follow.load(login: channelName, channelId: cid, token: store.twitchWebToken)
        }
    }

    /// Vide puis recharge emotes et badges du canal (menu du chat).
    private func reloadEmotesAndBadges() async {
        // Cette chaîne et les globales seulement : les autres chats du
        // multi-live gardent les leurs.
        await EmoteService.shared.reset(channelId: roomId)
        await BadgeService.shared.reset(channelId: roomId)
        ImageCache.shared.purgeUnlessShared()
        await EmoteService.shared.loadGlobals()
        if let cid = roomId {
            await EmoteService.shared.loadChannel(channelId: cid, channelName: channelName)
        }
        // Sans compte : BadgeService passe par la requête GQL publique.
        await BadgeService.shared.loadGlobal(token: token)
        if let cid = roomId {
            await BadgeService.shared.loadChannel(channelId: cid, token: token)
        }
        logger.success("CHAT", "Emotes et badges rechargés", "#\(channelName)")
    }

    // MARK: – Autocomplétion
    /// Dernier mot en cours de frappe. `@pseudo` cherche parmi les gens du chat,
    /// tout le reste parmi les emotes.
    private var currentWord: String {
        messageText.components(separatedBy: " ").last ?? ""
    }

    private var mentionSuggestions: [String] {
        let word = currentWord
        guard word.hasPrefix("@"), word.count > 1 else { return [] }
        let kw = String(word.dropFirst()).lowercased()
        // Les gens qui viennent d'écrire d'abord : c'est à eux qu'on répond.
        var seen = Set<String>()
        var out: [String] = []
        for m in chat.messages where !m.userName.isEmpty {
            if m.userName.lowercased().hasPrefix(kw), seen.insert(m.userName).inserted {
                out.append(m.displayName.lowercased() == m.userName.lowercased() ? m.displayName : m.userName)
            }
            if out.count == 12 { break }
        }
        for login in chat.presentUsers.sorted() where out.count < 12 {
            if login.hasPrefix(kw), seen.insert(login).inserted { out.append(login) }
        }
        return out
    }

    /// EmoteService est un acteur : la recherche ne peut pas se faire dans le
    /// corps de la vue. On la relance à chaque frappe et on garde le résultat.
    private func refreshEmoteSuggestions() async {
        let word = currentWord
        guard store.chatAutocomplete, !word.hasPrefix("@"), word.count >= 2 else {
            emoteMatches = []
            return
        }
        emoteMatches = await EmoteService.shared.suggest(prefix: word, channelId: roomId)
    }

    @ViewBuilder
    private var autocompleteBar: some View {
        if store.chatAutocomplete, isInputFocused, !showEmotePicker {
            let emotes   = emoteMatches
            let mentions = mentionSuggestions
            if !emotes.isEmpty || !mentions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(mentions, id: \.self) { name in
                            suggestionChip { complete(with: "@" + name) } content: {
                                Text("@\(name)")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.tPrimary)
                            }
                        }
                        ForEach(emotes) { emote in
                            suggestionChip { complete(with: emote.name) } content: {
                                HStack(spacing: 5) {
                                    // animated: false — une rangée qui s'anime
                                    // pendant la frappe distrait plus qu'elle n'aide.
                                    CachedEmoteImage(url: emote.url, name: "", height: 20,
                                                     showsNameFallback: false, animated: false)
                                    Text(emote.name)
                                        .font(.system(size: 12)).foregroundColor(.tText)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                }
                .background(style.translucent ? Color.black.opacity(0.55) : Color.tSurface)
            }
        }
    }

    @ViewBuilder
    private func suggestionChip<C: View>(action: @escaping () -> Void,
                                         @ViewBuilder content: () -> C) -> some View {
        Button(action: action) {
            content()
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(height: 30)
                .background(Color.tCard)
                .cornerRadius(TRadius.chip)
        }
        .buttonStyle(.plain)
    }

    /// Remplace le mot en cours par la proposition retenue.
    private func complete(with replacement: String) {
        var words = messageText.components(separatedBy: " ")
        guard !words.isEmpty else { return }
        words[words.count - 1] = replacement
        messageText = words.joined(separator: " ") + " "
    }

    // MARK: – Input bar
    /// Zone d'envoi masquée (Réglages → Chat) : ce qui ne doit pas disparaître
    /// avec elle, en petits boutons posés en bas à droite du chat — les points
    /// de la chaîne (plein cadre seulement, comme dans la barre), et le menu ⋯
    /// (chat seul, reconnecter, commandes…).
    @ViewBuilder
    private var hiddenInputButtons: some View {
        if canSendMessages && style.showsChrome && store.showChatPoints {
            ChannelPointsButton(service: pointsService) {
                showEmotePicker = false
                showPointsSheet = true
            }
        }
        Button {
            showChatMenu = true
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.black.opacity(0.55)))
                .overlay(Circle().stroke(Color.white.opacity(0.15), lineWidth: 1))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    /// Sans compte : une fine barre avec le menu ⋯ (chat seul, recharger les
    /// emotes, reconnecter, commandes) — il n'existait qu'avec un compte.
    private var anonymousBar: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            Button {
                showChatMenu = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.tMuted)
                    .frame(width: 44, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 6)
        .background(style.translucent ? Color.black.opacity(0.45) : Color.tCard)
    }

    private var inputBar: some View {
        VStack(spacing: 0) {
            autocompleteBar
            if !style.translucent { Divider().background(Color.tBorder) }
            VStack(spacing: 4) {
                roomModesLine
                HStack(spacing: 6) {

                    // 🎁 Points de chaîne — le jeton prend de la place et n'a rien
                    // d'urgent : en colonne étroite il cède le pas au champ texte.
                    // Masquable (Réglages → Personnaliser) ; sans lui, les
                    // points sont dans le menu ⋯ (voir pointsInMenu).
                    if style.showsChrome && store.showChatPoints {
                        ChannelPointsButton(service: pointsService) {
                            showEmotePicker = false
                            showPointsSheet = true
                        }
                    }

                    // 😊 Emote picker
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            if showEmotePicker {
                                showEmotePicker = false
                                // Retour au clavier, comme l'icône le promet.
                                isInputFocused = true
                            } else {
                                isInputFocused  = false
                                showEmotePicker = true
                            }
                        }
                    } label: {
                        Image(systemName: showEmotePicker ? "keyboard" : "face.smiling")
                            .font(.system(size: 20))
                            .foregroundColor(showEmotePicker ? .tPrimary : .tMuted)
                            .frame(width: 32, height: 44)
                    }

                    // Champ texte
                    TextField(
                        chat.authFailed ? store.t("chat_auth_failed_ph")
                            : chat.isConnected ? store.t("chat_send_ph") : store.t("chat_connecting_ph"),
                        text: $messageText
                    )
                    .focused($isInputFocused)
                    // Suggestions et correction d'iOS : la barre de mots
                    // proposés n'apparaît qu'avec elles (réglage du chat).
                    .autocorrectionDisabled(!store.chatKeyboardSuggestions)
                    .autocapitalization(.sentences)
                    .foregroundColor(.tText)
                    // Entrée ferme le clavier, le bouton ➤ envoie (réglage
                    // « Entrée envoie le message » pour l'inverse).
                    .submitLabel(store.chatReturnSends ? .send : .done)
                    .onSubmit {
                        if store.chatReturnSends { sendMessage() } else { isInputFocused = false }
                    }
                    .disabled(!chat.isConnected || !chat.isAuthenticated)
                    .onChange(of: isInputFocused) { focused in
                        if focused && showEmotePicker {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                showEmotePicker = false
                            }
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(Color.tSurface)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(isInputFocused ? Color.tPrimary : Color.tBorder, lineWidth: 1))

                    // Bouton envoyer
                    Button(action: sendMessage) {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(canSend ? Color.tPrimary : Color.tMuted.opacity(0.35))
                            .cornerRadius(10)
                    }
                    .disabled(!canSend)

                    // Menu « … » : actions du chat
                    Button {
                        isInputFocused = false
                        showChatMenu = true
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.tMuted)
                            // 44 pt : la cible tactile minimale d'Apple. À 32
                            // de large, coincé dans le coin, on le rate une fois sur deux.
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if messageText.count > 400 {
                    HStack {
                        Spacer()
                        Text("\(messageText.count)/500")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(messageText.count > 480 ? .tDanger : .tWarning)
                    }
                }
            }
            .padding(.horizontal, style.showsChrome ? 12 : 8)
            .padding(.top, style.showsChrome ? 8 : 4)
            .padding(.bottom, style.showsChrome ? 10 : 6)
            .background(style.translucent ? Color.black.opacity(0.45) : Color.tCard)
        }
    }

    /// Lecture seule : Twitch refuse le compte dans ce chat (banni), le chat
    /// continue sans lui. Twitch ne prévient pas d'un déban sur l'IRC, d'où
    /// le bouton qui retente avec le compte. Le menu « … » reste à portée.
    private var readOnlyBar: some View {
        VStack(spacing: 0) {
            if !style.translucent { Divider().background(Color.tBorder) }
            HStack(spacing: 8) {
                Image(systemName: "nosign").font(.system(size: 12, weight: .bold))
                Text(store.t("chat_ban_banner"))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    chat.reconnect(token: token, login: login)
                } label: {
                    Text(store.t("chat_ban_retry"))
                        .font(.system(size: 12, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color.tWarning.opacity(0.18))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                Button {
                    showChatMenu = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.tMuted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .foregroundColor(.tWarning)
            .padding(.leading, style.showsChrome ? 12 : 8)
            .padding(.trailing, style.showsChrome ? 4 : 2)
            .padding(.vertical, 2)
            .background(Color.tWarning.opacity(0.14))
            .accessibilityElement(children: .contain)
            .background(style.translucent ? Color.black.opacity(0.45) : Color.tCard)
        }
    }

    /// Modes du salon qui limitent qui peut écrire, au-dessus du champ : on le
    /// sait avant d'écrire, plutôt qu'en voyant son message refusé. Masquables
    /// (Réglages → Personnaliser) : un refus dit toujours pourquoi dans le chat.
    @ViewBuilder private var roomModesLine: some View {
        let m = chat.roomModes
        if store.showChatModes, !m.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if let minutes = m.followersMinutes {
                        modeChip("person.2.fill", minutes > 0
                                 ? store.t("chat_mode_followers_min")
                                     .replacingOccurrences(of: "{d}", with: ChatRoomModes.duration(minutes, lang: store.lang))
                                 : store.t("chat_mode_followers"))
                    }
                    if m.subsOnly { modeChip("star.fill", store.t("chat_mode_subs")) }
                    if m.emoteOnly { modeChip("face.smiling", store.t("chat_mode_emotes")) }
                    if m.slowSeconds > 0 {
                        modeChip("tortoise.fill", store.t("chat_mode_slow").replacingOccurrences(of: "{s}", with: "\(m.slowSeconds)"))
                    }
                    if m.uniqueChat { modeChip("square.on.square", store.t("chat_mode_unique")) }
                    if m.verifiedOnly { modeChip("checkmark.seal.fill", store.t("chat_mode_verified")) }
                }
            }
        }
    }

    private func modeChip(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold))
            Text(text).font(.system(size: 11, weight: .semibold)).lineLimit(1)
        }
        .foregroundColor(.tWarning)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Color.tWarning.opacity(0.14))
        .clipShape(Capsule())
    }

    // MARK: – Actions
    /// Ferme le clavier s'il était ouvert, ou s'il vient de l'être par ce
    /// même toucher. Vrai : le toucher n'a rien d'autre à faire.
    private func closesKeyboard() -> Bool {
        if isInputFocused {
            isInputFocused = false
            keyboardClosedAt = Date()
            return true
        }
        return Date().timeIntervalSince(keyboardClosedAt) < 0.35
    }

    private func sendMessage() {
        let trimmed = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 500 else { return }
        // Règles du chat pas encore acceptées (comme sur Twitch) : elles
        // d'abord, le message part une fois acceptées.
        if !chat.rules.isEmpty, !ChatRules.accepted(chat.channelName, rules: chat.rules) {
            pendingMessage = trimmed
            isInputFocused = false
            showRules = true
            return
        }
        send(trimmed)
    }

    private func closeRules(accepted: Bool) {
        showRules = false
        defer { pendingMessage = nil }
        guard accepted, let text = pendingMessage else { return }
        ChatRules.accept(chat.channelName, rules: chat.rules)
        send(text)
    }

    /// Champ vidé, puis le message part. Pas parti (connexion tombée entre
    /// la frappe et l'envoi) : il revient dans le champ, s'il est resté vide,
    /// au lieu d'être perdu sans un mot ; l'état du chat (« Connexion… »)
    /// dit pourquoi.
    private func send(_ text: String) {
        messageText = ""; autoScroll = true; bottomProbe.flungOlderAt = .distantPast
        Task {
            let sent = await chat.sendMessage(text)
            if !sent, messageText.isEmpty { messageText = text }
        }
    }

    private func insertEmote(_ emote: TwitchEmote) {
        messageText += (messageText.isEmpty || messageText.hasSuffix(" ") ? "" : " ")
            + emote.name + " "
    }

    /// Transforme les URLs d'un texte en liens tappables (message épinglé).
    private func linkified(_ s: String) -> AttributedString {
        var att = AttributedString(s)
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let ns = s as NSString
            for m in detector.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                guard let url = m.url,
                      let r = Range(m.range, in: s),
                      let attRange = att.range(of: String(s[r])) else { continue }
                att[attRange].link = url
                att[attRange].underlineStyle = .single
                att[attRange].foregroundColor = .tOutplayer
            }
        }
        return att
    }
}

// MARK: – Single Message Row
struct ChatMessageRow: View {
    let message: ChatMessage
    let availableWidth: CGFloat
    var style: ChatStyle = .standard
    /// Fourni par la liste du chat : « En réponse à » ouvre la conversation.
    @Environment(\.chatReplyAction) private var replyAction
    /// Raid entrant : ouvrir la chaîne d'où vient le raid.
    var onOpenChannel: (String) -> Void = { _ in }
    /// Fond alterné : teinte posée par la liste (une ligne sur deux), nil
    /// ailleurs (conversation, fiche d'un message).
    var stripe: Color? = nil
    @EnvironmentObject private var store: AppStore

    /// Fond de la ligne : annonce, mention, message mis en avant, premier
    /// message ; sinon la teinte du fond alterné.
    private var rowBackground: Color {
        if let accent = message.accent { return accent.opacity(0.16) }
        if isMention { return Color.tPrimary.opacity(0.14) }
        if showsHighlight { return Color.tWarning.opacity(0.08) }
        if message.isFirstMessage { return Color.tPrimary.opacity(0.05) }
        return stripe ?? .clear
    }

    /// Mis en avant (abonnement, annonce, « Mettre mon message en
    /// évidence »), sauf ce dernier quand le réglage les veut sans couleur.
    private var showsHighlight: Bool {
        message.isHighlight && !(store.chatPlainHighlights && message.isHighlightedMessage)
    }

    /// Mentionné (avec ou sans @) ou mot surveillé (réglages) : surligné.
    private var isMention: Bool {
        guard message.systemMsg == nil, message.userId != "system" else { return false }
        let me = store.twitchLogin?.lowercased() ?? ""
        guard message.userName.lowercased() != me || me.isEmpty else { return false }
        let words = store.chatHighlightWords
        guard !me.isEmpty || !words.isEmpty else { return false }
        if !me.isEmpty {
            for token in message.tokens {
                switch token {
                case .mention(let m):
                    // « @pseudo, » : la ponctuation collée restait dans le nom.
                    let w = m.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@.,!?:;"))
                    if w == me { return true }
                case .text(let t):
                    let w = t.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@.,!?:;"))
                    if w == me { return true }
                default: break
                }
            }
        }
        guard !words.isEmpty else { return false }
        // Mots surveillés : cherchés dans tout le message, noms d'emotes
        // compris, entre frontières de mots — un mot de plusieurs mots
        // (« giveaway gratuit ») ou une emote (« KEKW ») ne déclenchait jamais.
        let flat = Self.normalized(message.tokens.map { token -> String in
            switch token {
            case .text(let t):    return t
            case .emote(let e):   return e.name
            case .mention(let m): return m
            case .link(let l):    return l
            case .gif:            return ""
            }
        }.joined(separator: " "))
        return words.contains { w in
            let n = Self.normalized(w)
            return !n.isEmpty && " \(flat) ".contains(" \(n) ")
        }
    }

    /// Minuscules, ponctuation changée en espaces, espaces simples :
    /// « Giveaway, GRATUIT ! » → « giveaway gratuit ».
    private static func normalized(_ s: String) -> String {
        let mapped = String(s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " })
        return mapped.split(separator: " ").joined(separator: " ")
    }

    /// Heure du message, 12 h ou 24 h (Réglages → Chat, « auto » : l'appareil).
    private static let time24: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = ClockFormat.pattern(twelve: false); return f
    }()
    private static let time12: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = ClockFormat.pattern(twelve: true); return f
    }()
    private var timeString: String {
        message.vodOffsetLabel ?? (store.clock12h ? Self.time12 : Self.time24).string(from: message.timestamp)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            if message.isFirstMessage {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles").font(.system(size: 10, weight: .bold))
                    Text(store.t("chat_first_message")).font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(.tPurple)
                .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 4)
                .frame(width: availableWidth, alignment: .leading)
            }

            // Raid entrant : carte avec un lien vers la chaîne qui arrive.
            if message.noticeKind == "raid", let sys = message.systemMsg {
                HStack(spacing: 8) {
                    Image(systemName: "person.3.fill").font(.system(size: 11)).foregroundColor(.tPurple)
                    Text(sys).font(.system(size: 12, weight: .semibold)).foregroundColor(.tText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if let raider = message.raider {
                        Button { onOpenChannel(raider) } label: {
                            Text(store.t("see_channel")).font(.system(size: 11, weight: .bold))
                                .foregroundColor(.tPurple)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color.tPurple.opacity(0.18)).cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(Color.tPurple.opacity(0.14))
                .cornerRadius(8)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .frame(width: availableWidth, alignment: .leading)
            }
            // Bannière USERNOTICE (abonnement, série de visionnage…)
            else if let sys = message.systemMsg {
                HStack(spacing: 6) {
                    Image(systemName: "star.fill").font(.system(size: 10, weight: .bold))
                    Text(sys).font(.system(size: 11, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundColor(.tWarning)
                .padding(.horizontal, 12).padding(.top, 6)
                .padding(.bottom, message.tokens.isEmpty ? 6 : 2)
                .frame(width: availableWidth, alignment: .leading)
            }

            if let replyUser = message.replyTo {
                HStack(spacing: 0) {
                    Color.tPrimary.opacity(0.5).frame(width: 2).padding(.leading, 12)
                    HStack(spacing: 5) {
                        Image(systemName: "arrowshape.turn.up.left.fill")
                            .font(.system(size: 9)).foregroundColor(.tMuted)
                        (
                            Text("@\(replyUser)").fontWeight(.bold).foregroundColor(.tMuted)
                            + Text(message.replyBody.map { ": \($0)" } ?? "")
                                .foregroundColor(.tMuted.opacity(0.75))
                        )
                        .font(.system(size: 11)).lineLimit(1)
                    }
                    .padding(.leading, 8)
                    Spacer()
                }
                .padding(.top, 5).padding(.bottom, 3)
                .frame(width: availableWidth, alignment: .leading)
                // Touché : l'historique de la conversation (liste du chat seulement).
                .modifier(ReplyTapModifier(action: replyAction.map { action in { action(message) } }))
            }

            // Ligne du message (masquée si USERNOTICE sans texte écrit)
            if message.systemMsg == nil || !message.tokens.isEmpty {
                HStack(alignment: .top, spacing: 0) {
                    if let accent = message.accent { Rectangle().fill(accent).frame(width: 3) }
                    else if isMention { Rectangle().fill(Color.tPrimary).frame(width: 3) }
                    else if showsHighlight { Rectangle().fill(Color.tWarning).frame(width: 3) }
                    WrappingHStack(message: message, timeString: timeString,
                                   availableWidth: availableWidth - 24,
                                   style: style)
                        .padding(.horizontal, 12)
                        .padding(.vertical, style.rowPadding)
                }
                .frame(width: availableWidth, alignment: .leading)
            }
        }
        .frame(width: availableWidth, alignment: .leading)
        .background(rowBackground)
        // Supprimé mais conservé : barré et estompé. Le texte reste lisible —
        // c'est tout l'intérêt du réglage — mais on voit qu'il a été retiré.
        .strikethrough(message.isDeleted, color: .tDanger.opacity(0.8))
        .opacity(message.isDeleted ? 0.55 : 1)
        // Sur l'image, une ombre portée fait tenir le texte clair au-dessus
        // d'une scène claire sans avoir à assombrir toute la vidéo.
        .shadow(color: .black.opacity(style.translucent ? 0.95 : 0), radius: 2, x: 0, y: 1)
    }
}

// MARK: – Wrapping HStack
struct WrappingHStack: View {
    let message: ChatMessage
    let timeString: String
    let availableWidth: CGFloat
    var style: ChatStyle = .standard
    /// Fiche d'une emote ou d'un badge touché (fournie par le chat).
    @Environment(\.chatInfoAction) private var infoAction
    /// Emotes masquées (Réglages → Chat) : affichées comme le mot tapé.
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let blocks = message.tokens.enumerated().map { i, t in TokenBlock(id: i, content: t) }
        let size = style.fontSize
        // Badges et emotes suivent le texte : à 11 pt ils ne doivent pas rester
        // à leur hauteur d'origine, sinon la ligne reste aussi haute qu'avant.
        let emoteHeight = style.emoteHeight
        MessageFlowLayout(spacing: 4, lineSpacing: 4, width: availableWidth) {
            if style.showsTimestamp {
                Text(timeString).font(.system(size: size - 2)).foregroundColor(.tMuted)
            }
            // Repêché dans l'historique : sans ce repère on croit avoir vu la
            // conversation se dérouler alors qu'elle a eu lieu avant l'arrivée.
            if message.isHistorical {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: size - 3)).foregroundColor(.tMuted)
            }
            ForEach(message.badges) { badge in
                CachedEmoteImage(url: badge.url, name: "", height: style.badgeHeight,
                                 showsNameFallback: false)
                    .chatInfoTap(infoAction, .badge(badge))
            }
            Text(message.displayName + ":")
                .font(.system(size: size, weight: .bold)).foregroundColor(message.color)
            ForEach(blocks) { block in
                switch block.content {
                case .text(let t):
                    Text(t).font(.system(size: size))
                        .foregroundColor(message.isAction ? message.color : .tText)
                case .emote(let e):
                    // Masquée : le mot tapé, comme un texte ; un toucher ouvre
                    // toujours sa fiche (de quoi la réafficher), un appui long
                    // la masque ou la réaffiche.
                    if store.hidesEmote(e.name) {
                        Text(e.name).font(.system(size: size))
                            .foregroundColor(message.isAction ? message.color : .tText)
                            .chatInfoTap(infoAction, .emote(e))
                            .modifier(EmoteHideMenu(code: e.name))
                    } else {
                        CachedEmoteImage(url: e.url, name: e.name, height: emoteHeight)
                            .chatInfoTap(infoAction, .emote(e))
                            .modifier(EmoteHideMenu(code: e.name))
                    }
                case .mention(let m):
                    Text("@\(m)").font(.system(size: size, weight: .semibold)).foregroundColor(.tPrimary)
                case .link(let l):
                    Text(l).font(.system(size: size))
                        .foregroundColor(.tOutplayer).underline()
                        .lineLimit(1).truncationMode(.middle)
                        .onTapGesture { openLink(l) }
                case .gif(let url, let alt):
                    // GIF du clavier GIF de Twitch : sur sa propre ligne,
                    // comme dans l'app Twitch (son texte, s'il ne charge pas).
                    // Un toucher ouvre sa fiche, comme pour une emote.
                    CachedEmoteImage(url: url, name: alt, height: min(140, availableWidth * 0.45),
                                     maxWidth: availableWidth)
                        .chatInfoTap(infoAction, .gif(url: url, alt: alt))
                        .frame(width: availableWidth, alignment: .leading)
                }
            }
        }
        .frame(width: availableWidth, alignment: .leading)
    }

    private func openLink(_ raw: String) {
        var s = raw
        // Ponctuation finale (« discord.gg/abc. », « …/a) ») : hors de
        // l'adresse ouverte, comme sur le site (l'invitation était invalide).
        while let last = s.last, ".,;:!?)]}'\"".contains(last) { s.removeLast() }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") { s = "https://" + s }
        if let url = URL(string: s) { UIApplication.shared.open(url) }
    }
}

struct TokenBlock: Identifiable { let id: Int; let content: MessageToken }

// MARK: – Flow Layout
struct MessageFlowLayout: Layout {
    var spacing, lineSpacing, width: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { computeLayout(subviews).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let l = computeLayout(subviews)
        for (i, sub) in subviews.enumerated() {
            let p = l.positions[i]; let sz = l.sizes[i]
            sub.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y + max(0,(l.lineHeights[i]-sz.height)/2)),
                      anchor: .topLeading,
                      proposal: ProposedViewSize(width: sz.width, height: sz.height))
        }
    }
    private func computeLayout(_ subviews: Subviews) -> (size: CGSize, positions: [CGPoint], lineHeights: [CGFloat], sizes: [CGSize]) {
        let W = max(width,1); var cx: CGFloat=0, cy: CGFloat=0, mh: CGFloat=0
        var pos=[CGPoint](); var sizes=[CGSize](); var lh=[CGFloat](repeating:0,count:subviews.count); var ls=0
        for (i,s) in subviews.enumerated() {
            var sz = s.sizeThatFits(.unspecified)
            // Capé à la largeur dispo : un token trop large (URL, mot long) est
            // re-mesuré borné pour ne jamais déborder du chat.
            if sz.width > W { sz = s.sizeThatFits(ProposedViewSize(width: W, height: nil)) }
            sizes.append(sz)
            if cx>0 && cx+sz.width>W { for j in ls..<i {lh[j]=mh}; cx=0; cy+=mh+lineSpacing; mh=0; ls=i }
            pos.append(CGPoint(x:cx,y:cy)); mh=max(mh,sz.height); cx+=sz.width+spacing
        }
        for j in ls..<subviews.count {lh[j]=mh}
        return (CGSize(width:W,height:cy+mh),pos,lh,sizes)
    }
}

/// Haut de la sentinelle de bas de liste dans la zone visible du chat (nil :
/// pas dessinée, loin de l'écran). Avec la dernière hauteur de la zone du
/// chat et l'heure de son dernier changement : le garde-fou de
/// checkBottomShown ne juge qu'une taille stable.
private final class ChatBottomProbe {
    var y: CGFloat?
    var height: CGFloat = 0
    var sizeChangedAt = Date.distantPast
    /// Vérification déjà reportée à la fin d'un changement de taille.
    var recheckPending = false
    /// Recalage tout en bas de la liste en place (posé à son apparition).
    var scrollToBottom: (() -> Void)?
    /// Bas manquant : recalage déjà tenté, la prochaine fois on reconstruit.
    var rescrollTried = false
    /// Geste commencé clavier ouvert : il referme le clavier, sans mode lecture.
    var dragFromKeyboard = false
    /// Dernier coup de doigt lâché avec de l'élan vers les anciens messages.
    var flungOlderAt = Date.distantPast
}

/// Haut de la sentinelle de bas de liste dans la zone visible du chat (du
/// direct ou d'une VOD).
struct ChatBottomKey: PreferenceKey {
    static var defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

/// Mode lecture des chats (direct, VOD) d'après la position mesurée du bas
/// de la liste (ChatBottomKey : haut de la sentinelle dans la zone visible),
/// comme le site (40 px) — pas d'après l'apparition de la sentinelle, que la
/// liste paresseuse dessine encore un peu sous le bord de l'écran.
enum ChatFollow {
    /// Bas à plus de 40 pt sous la zone visible, ou plus dessiné du tout.
    static func isAway(_ y: CGFloat?, height: CGFloat) -> Bool {
        guard let y else { return true }
        return y > height + 40
    }
    /// Bas revenu dans la zone visible (à 10 pt près). Écart avec isAway :
    /// « Suivre » ne clignote pas quand le doigt hésite autour du seuil.
    static func isBack(_ y: CGFloat?, height: CGFloat) -> Bool {
        guard let y else { return false }
        return y < height + 10
    }
    /// Élan d'un coup de doigt : la liste défile encore à peu près ce temps.
    static let momentum: TimeInterval = 1.5
}

/// Position du bandeau épinglé replié, pour y caler la version dépliée.
private struct PinnedSlotKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

// MARK: – Règles du chat
/// Règles de la chaîne, à accepter avant d'écrire (comme sur Twitch).
struct ChatRulesSheet: View {
    let channel: String
    let rules: [String]
    let done: (Bool) -> Void
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(store.t("chat_rules_title").replacingOccurrences(of: "{c}", with: channel),
                  systemImage: "list.bullet.rectangle")
                .font(.tSection).foregroundColor(.tText)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(rules.enumerated()), id: \.offset) { _, rule in
                        Text(rule)
                            .font(.tBody).foregroundColor(.tText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack(spacing: 12) {
                Button(store.t("cancel")) { done(false) }
                    .foregroundColor(.tMuted)
                Spacer()
                Button {
                    done(true)
                } label: {
                    Text(store.t("chat_rules_accept"))
                        .font(.tLabel).foregroundColor(.white)
                        .padding(.horizontal, 18).frame(height: 40)
                        .background(Color.tPrimary)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.tDark.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }
}

/// Attend `work` au plus `seconds` secondes ; au-delà, il continue sans nous.
/// true s'il a fini à temps. Aussi pour le chat des VODs (VodChatService).
func finishes(_ work: Task<Void, Never>, within seconds: Double) async -> Bool {
    await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
        let gate = FirstResume(cont)
        Task { await work.value; gate.resume(true) }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            gate.resume(false)
        }
    }
}

/// Reprend une attente une seule fois : le premier arrivé l'emporte.
private final class FirstResume {
    private let lock = NSLock()
    private var cont: CheckedContinuation<Bool, Never>?
    init(_ cont: CheckedContinuation<Bool, Never>) { self.cont = cont }
    func resume(_ value: Bool) {
        lock.lock()
        let c = cont
        cont = nil
        lock.unlock()
        c?.resume(returning: value)
    }
}
