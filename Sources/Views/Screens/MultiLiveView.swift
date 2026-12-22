import SwiftUI
import Combine

// ═══════════════════════════════════════════════════════════════════════════
//  Multi-live : la mosaïque (plein écran), et ce qui sert à la composer —
//  l'appui long sur une carte de direct ou de VOD, le « + » des cartes de
//  direct une fois une première vidéo choisie.
// ═══════════════════════════════════════════════════════════════════════════

struct MultiLiveView: View {
    /// Ouvrir une vidéo dans le lecteur (avec le chat) : la mosaïque se ferme.
    /// Une VOD y reprend à la position de sa tuile (nil : tuile pas encore
    /// partie ou en échec, la progression enregistrée reste).
    let onWatch: (MultiLiveEntry, Double?) -> Void

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    /// Large (iPad, grand iPhone en paysage) : chat toujours à côté de la
    /// mosaïque. Étroit (iPhone) : à côté en paysage, dessous en portrait.
    @Environment(\.horizontalSizeClass) private var widthClass
    /// Arrière-plan : positions des VODs enregistrées, lecteurs relancés au retour.
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var multi = MultiLive.shared
    @StateObject private var session = MultiLiveSession()
    @State private var showAdd = false
    @State private var addName = ""
    /// Saisie du « + » refusée : le message à afficher.
    @State private var addError: String? = nil
    /// Onglet du chat choisi (identifiant d'une vidéo) ; nil : le chat suit
    /// la vidéo qui a le son. Toucher une vidéo de la mosaïque y revient.
    @State private var chatPick: String? = nil
    /// Zone de la mosaïque plus large que haute (lue dans son GeometryReader) :
    /// le bouton « un chat sous chaque vidéo » n'a de sens qu'à ce moment-là.
    @State private var wide = false

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { geo in
                // Zone entière (taille + marges), comme le lecteur : clavier du
                // chat ouvert, un petit iPhone en portrait passait pour du
                // paysage, le chat changeait de branche (donc recréé) et le
                // clavier se refermait aussitôt.
                let insets = geo.safeAreaInsets
                let landscape = geo.size.width + insets.leading + insets.trailing
                    > geo.size.height + insets.top + insets.bottom
                Group {
                    if splitChat(geo.size) {
                        splitLayout(geo.size)
                    } else if let model = chatModel, widthClass == .regular || landscape {
                        // À côté de la mosaïque (iPad, iPhone en paysage).
                        let chatWidth = min(360, geo.size.width * 0.32)
                        HStack(spacing: 0) {
                            layout(portrait: geo.size.height > geo.size.width - chatWidth)
                                .padding(4)
                            Rectangle().fill(Color.tBorder).frame(width: 1)
                            chatColumn(model)
                                .frame(width: chatWidth - 1)
                        }
                    } else if let model = chatModel {
                        // iPhone en portrait : la mosaïque en haut, le chat
                        // dessous (fb_mwwd2snq : rien sur un iPhone de taille
                        // normale, seulement l'iPad et les grands en paysage).
                        let chatHeight = max(220, geo.size.height * 0.42)
                        VStack(spacing: 0) {
                            layout(portrait: geo.size.height - chatHeight > geo.size.width)
                                .padding(4)
                            Rectangle().fill(Color.tBorder).frame(height: 1)
                            chatColumn(model)
                                .frame(height: chatHeight - 1)
                        }
                    } else {
                        layout(portrait: geo.size.height > geo.size.width)
                            .padding(4)
                    }
                }
                // En paysage, comme le lecteur : l'indicateur d'accueil
                // s'efface au bout de quelques secondes.
                .persistentSystemOverlays(landscape ? .hidden : .automatic)
                .onAppear { wide = geo.size.width > geo.size.height }
                .onChange(of: geo.size.width > geo.size.height) { wide = $0 }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear {
            // Le son passe à l'app, rendu aux autres apps à la fermeture.
            PlaybackAudio.shared.claim("multi")
            // Abonné sans pub : chaque direct passe par le compte (AppStore).
            session.accountToken = { [store] in store.accountPlaybackWebToken(for: $0) }
            // VODs : reprise et progression comme dans le lecteur ; au premier
            // démarrage d'une tuile, sa chaîne et son titre, et l'historique.
            session.configure(
                resume: { [store] in store.getVodProgress($0) },
                save: { [store] id, t in store.setVodProgress(id, time: t) },
                onStarted: { [store] id, meta in Self.vodStarted(id, meta, store: store) })
            session.sync(multi.entries)
            ScreenAwake.set("multi", session.keepsScreenOn)
        }
        .onChange(of: multi.entries) { list in
            if list.isEmpty { dismiss() } else { session.sync(list) }
        }
        // Autre vidéo touchée dans la mosaïque : le chat la suit de nouveau.
        .onChange(of: session.audible) { _ in chatPick = nil }
        // Écran allumé seulement si une tuile joue (ou va jouer) : il l'était
        // dès l'ouverture, même toutes en pause, hors ligne ou en échec.
        .onChange(of: session.keepsScreenOn) { ScreenAwake.set("multi", $0) }
        .onChange(of: scenePhase) { session.sceneChanged($0) }
        // Réseau revenu après une coupure : les tuiles en échec repartent.
        .onReceive(NotificationCenter.default.publisher(for: .tuNetworkRestored)) { _ in
            session.networkRestored()
        }
        // Minuteur de veille écoulé : la mosaïque s'arrête et se ferme, comme
        // le lecteur — sans réveiller la musique d'une autre app. Seul l'écran
        // du lecteur l'écoutait, et il est fermé pendant le multi-live : les
        // directs tournaient toute la nuit. Le compteur seul (pas tout le
        // service, dont le compte à rebours change chaque seconde).
        .onReceive(SleepTimerService.shared.$fireCount.dropFirst()) { _ in
            logger.info("SLEEP", "Arrêt du multi-live par le minuteur de veille", nil)
            session.stopAll()
            PlaybackAudio.shared.release("multi", notifyOthers: false)
            dismiss()
        }
        .onDisappear {
            session.stopAll()
            PlaybackAudio.shared.release("multi")
            // Fin de visionnage : la progression des VODs part maintenant,
            // comme à la fermeture du lecteur.
            store.flushToCloud(force: true)
            ScreenAwake.set("multi", false)
        }
        .alert(store.t("multi_add_channel"), isPresented: $showAdd) {
            TextField(store.t("multi_add_ph"), text: $addName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(store.t("cancel"), role: .cancel) { addName = "" }
            Button(store.t("multi_add_ok")) { addFromInput() }
        }
    }

    /// VOD lancée pour la première fois dans sa tuile : ce que Twitch en dit
    /// complète l'entrée, et elle entre dans l'historique (sans quoi sa
    /// progression ne partirait pas dans la synchro).
    @MainActor private static func vodStarted(_ id: String, _ meta: VodMeta?, store: AppStore) {
        let multi = MultiLive.shared
        if let meta {
            multi.updateVod(id: id, login: meta.login,
                            name: meta.login.isEmpty ? "" : meta.streamer,
                            title: meta.title, thumb: meta.thumb)
        }
        let entry = multi.entries.first { $0.vodId == id }
        let thumb = meta.map(\.thumb).flatMap { $0.isEmpty ? nil : $0 } ?? entry?.thumb
        // Nom affiché d'abord (« xQc »), comme le reste de l'historique ; le
        // login (« xqc ») seulement en dernier recours.
        let streamer = meta.flatMap { $0.streamer.isEmpty ? nil : $0.streamer }
            ?? entry.flatMap { !$0.name.isEmpty ? $0.name : ($0.login.isEmpty ? nil : $0.login) }
        store.saveToHistory(HistoryItem(
            term: id, type: .vod,
            display: meta?.title ?? entry?.title ?? "VOD \(id)",
            thumb: thumb, streamer: streamer,
            addedAt: Date().timeIntervalSince1970 * 1000
        ))
    }

    /// « + » : une VOD (lien ou ID), sinon une chaîne (nom, « @nom » ou lien).
    private func addFromInput() {
        let raw = addName.trimmingCharacters(in: .whitespaces)
        addName = ""
        guard !raw.isEmpty else { return }
        var error: String? = nil
        if isVodInput(raw) {
            // Titre et chaîne : complétés au démarrage de la tuile.
            if let id = extractVodId(raw) { multi.addVod(id: id, name: "") }
            else { error = store.t("err_bad_vod") }
        } else {
            let login = loginFromInput(raw)
            guard isValidLogin(login) else {
                // Format refusé : « introuvable » laissait croire à une
                // chaîne qui n'existe pas.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { addError = store.t("err_bad_login") }
                return
            }
            // Chaîne vérifiée avant d'être ajoutée : un nom qui n'existe pas
            // donnait une tuile « hors ligne » pour toujours. Twitch muet
            // (réseau) : ajoutée quand même, comme avant.
            let notFound = store.t("not_found")
            Task { @MainActor in
                let found = await getChannelsGQL(logins: [login])
                if let found, !found.contains(where: { $0.login.lowercased() == login.lowercased() }) {
                    addError = notFound
                    return
                }
                let name = found?.first?.name ?? login
                multi.add(login, name: name.isEmpty ? login : name)
            }
        }
        // Après la fermeture de la saisie : une alerte n'en remplace pas une
        // autre en train de partir.
        if let message = error {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { addError = message }
        }
    }

    private var header: some View {
        HStack(spacing: TSpace.md) {
            Image(systemName: "square.grid.2x2.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.tPurple)
            VStack(alignment: .leading, spacing: 1) {
                Text(store.t("multi_title")).font(.tSection).foregroundColor(.tText)
                Text(store.t("multi_hint")).font(.tMeta).foregroundColor(.tMuted).lineLimit(1)
            }
            Spacer(minLength: TSpace.sm)
            TIconButton(icon: store.multiLiveChat ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right",
                        tint: store.multiLiveChat ? .tPurple : .tMuted) {
                store.multiLiveChat.toggle()
            }
            // Un chat sous chaque vidéo : seulement quand ça s'applique.
            if store.multiLiveChat, multi.entries.count == 2, wide {
                TIconButton(icon: store.multiLiveSplitChat ? "rectangle.split.2x1.fill" : "rectangle.split.2x1",
                            tint: store.multiLiveSplitChat ? .tPurple : .tMuted) {
                    store.multiLiveSplitChat.toggle()
                    logger.info("MULTI", store.multiLiveSplitChat ? "Un chat sous chaque vidéo" : "Un seul chat à côté de la mosaïque", nil)
                }
                .accessibilityLabel(store.t("multi_split_chat"))
            }
            if !multi.isFull {
                TIconButton(icon: "plus") { showAdd = true }
            }
            TIconButton(icon: "xmark") { dismiss() }
        }
        .padding(.horizontal, TSpace.lg)
        .padding(.vertical, TSpace.sm)
        .background(Color.tDark)
        .alert(addError ?? "", isPresented: Binding(get: { addError != nil },
                                                   set: { if !$0 { addError = nil } })) {
            Button("OK", role: .cancel) { addError = nil }
        }
    }

    /// Vidéo dont le chat s'affiche : l'onglet choisi, sinon celle qui a le son.
    private var chatShownId: String? {
        if let pick = chatPick, multi.entries.contains(where: { $0.id == pick }) { return pick }
        return session.audible
    }

    private var chatModel: MultiTileModel? {
        guard store.multiLiveChat, let id = chatShownId else { return nil }
        return session.tiles[id]
    }

    /// « Un chat sous chaque vidéo » : réglage allumé, chat du multi-live
    /// allumé, deux vidéos exactement et une zone plus large que haute.
    private func splitChat(_ size: CGSize) -> Bool {
        store.multiLiveChat && store.multiLiveSplitChat
            && multi.entries.count == 2 && size.width > size.height
    }

    /// Deux colonnes : chaque vidéo en haut (16:9, au plus 60 % de la
    /// hauteur), son propre chat dessous (rejoué pour une VOD), sans onglets.
    /// Toucher une vidéo lui donne toujours le son.
    private func splitLayout(_ size: CGSize) -> some View {
        let column = max(0, (size.width - 12) / 2)
        let videoHeight = min(column * 9 / 16, size.height * 0.6)
        return HStack(spacing: 4) {
            ForEach(multi.entries) { entry in
                VStack(spacing: 0) {
                    tile(entry)
                        .frame(height: videoHeight)
                    Rectangle().fill(Color.tBorder).frame(height: 1)
                    if let model = session.tiles[entry.id] {
                        MultiLiveChatPane(model: model)
                    } else {
                        Color.black
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(4)
    }

    /// Le chat, sous ses onglets (une vidéo par onglet, dès deux vidéos).
    private func chatColumn(_ model: MultiTileModel) -> some View {
        VStack(spacing: 0) {
            if multi.entries.count > 1, let shown = chatShownId {
                MultiLiveChatTabs(entries: multi.entries, shown: shown, audible: session.audible) { id in
                    chatPick = id == session.audible ? nil : id
                }
                Rectangle().fill(Color.tBorder).frame(height: 1)
            }
            MultiLiveChatPane(model: model)
        }
    }

    /// Côte à côte en largeur (le premier en grand à trois, 2 × 2 à quatre),
    /// les uns sous les autres en hauteur.
    @ViewBuilder private func layout(portrait: Bool) -> some View {
        let list = multi.entries
        if list.count == 2 && !portrait {
            HStack(spacing: 4) { tile(list[0]); tile(list[1]) }
        } else if list.count == 3 && !portrait {
            HStack(spacing: 4) {
                tile(list[0])
                VStack(spacing: 4) { tile(list[1]); tile(list[2]) }
            }
        } else if list.count == 4 && !portrait {
            VStack(spacing: 4) {
                HStack(spacing: 4) { tile(list[0]); tile(list[1]) }
                HStack(spacing: 4) { tile(list[2]); tile(list[3]) }
            }
        } else {
            VStack(spacing: 4) { ForEach(list) { tile($0) } }
        }
    }

    @ViewBuilder private func tile(_ entry: MultiLiveEntry) -> some View {
        if let model = session.tiles[entry.id] {
            MultiLiveTile(entry: entry, model: model,
                          audible: session.audible == entry.id,
                          soundOn: session.soundOn.contains(entry.id),
                          volume: session.volumes[entry.id] ?? 1,
                          others: multi.entries.filter { $0.id != entry.id },
                          onTap: { session.select(entry.id) },
                          onToggleSound: { session.toggleSound(entry.id) },
                          onVolume: { session.setVolume(entry.id, $0) },
                          onAudioOnly: { session.toggleAudioOnly(entry.id) },
                          onResume: { session.resumeStopped() },
                          onRemove: { multi.remove(id: entry.id) },
                          onSwap: { other in withAnimation(.easeInOut(duration: 0.2)) { multi.swap(entry.id, other) } },
                          onWatch: { onWatch(entry, model.handOff()) })
        } else {
            Color.black
        }
    }
}

// MARK: – Onglets du chat
/// Une vidéo par onglet (son nom), celle qui a le son marquée d'un
/// haut-parleur. Toucher un onglet montre son chat sans changer le son
/// (idée de fb_mwwd2snq) ; toucher une vidéo de la mosaïque y ramène le chat.
private struct MultiLiveChatTabs: View {
    let entries: [MultiLiveEntry]
    let shown: String
    let audible: String?
    let onPick: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(entries) { entry in
                    let on = entry.id == shown
                    Button { onPick(entry.id) } label: {
                        HStack(spacing: 4) {
                            if entry.id == audible {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 10, weight: .bold))
                            } else if entry.isVod {
                                Image(systemName: "play.rectangle")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            Text(entry.displayName.isEmpty ? entry.login : entry.displayName)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundColor(on ? .white : .tMuted)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Capsule().fill(on ? Color.tPrimary : Color.tCard))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .background(Color.tDark)
    }
}

// MARK: – Chat d'une vidéo de la mosaïque
private struct MultiLiveChatPane: View {
    @ObservedObject var model: MultiTileModel
    @EnvironmentObject private var store: AppStore

    var body: some View {
        if let vodId = model.vodId {
            // VOD : son chat rejoué, à la position de la tuile.
            VodChatView(videoId: vodId, playbackTime: model.position,
                        style: store.chatStyle(chrome: true, translucent: false),
                        // Comme le chat d'un direct : pas de page de chaîne
                        // ouverte sous la mosaïque.
                        opensChannelPages: false)
                .id("vod-\(vodId)")
        } else {
            ChatView(channelName: model.login, channelId: model.channelId,
                     token: store.twitchToken, login: store.twitchLogin,
                     chatOnly: .constant(false),
                     style: store.chatStyle(chrome: true, translucent: false),
                     // Mosaïque plein écran : la page d'une chaîne s'ouvrirait
                     // dessous, sans qu'on la voie.
                     opensChannelPages: false,
                     allowsChatOnly: false)
                // Autre direct, ou identifiant arrivé : chat reconstruit à neuf.
                .id("\(model.login)-\(model.channelId ?? "")")
        }
    }
}

// MARK: – Une tuile
struct MultiLiveTile: View {
    let entry: MultiLiveEntry
    @ObservedObject var model: MultiTileModel
    /// Tuile principale (cadre, commandes de VOD, chat suivi par défaut).
    let audible: Bool
    /// A le son (la principale par défaut ; d'autres par leur haut-parleur),
    /// et à quel volume.
    let soundOn: Bool
    let volume: Float
    /// Les autres vidéos de la mosaïque : de quoi changer de place avec l'une d'elles.
    let others: [MultiLiveEntry]
    /// Toucher la tuile : la principale, seule à avoir le son.
    let onTap: () -> Void
    /// Haut-parleur : son ajouté aux autres ou coupé (toucher), volume
    /// (appui long).
    let onToggleSound: () -> Void
    let onVolume: (Float) -> Void
    /// « Son seul » (tuile qui a le son), ou l'image de retour.
    let onAudioOnly: () -> Void
    /// « Lecture » sur une tuile arrêtée par iOS (voir `heldBySystem`).
    let onResume: () -> Void
    let onRemove: () -> Void
    /// Échange de place avec cette autre vidéo (son identifiant).
    let onSwap: (String) -> Void
    let onWatch: () -> Void

    @EnvironmentObject private var store: AppStore
    /// iOS met aussi les tuiles en pause en arrière-plan, et la mosaïque les
    /// relance au retour : « Lecture » n'apparaît qu'une fois l'app active,
    /// pas le temps du retour.
    @Environment(\.scenePhase) private var scenePhase
    /// Position glissée sur la barre d'une VOD, cherchée au lâcher.
    @State private var scrub: Double? = nil
    @State private var scrubbing = false

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            PlayerLayerView(player: model.player)
            if model.audioOnly { audioOnlyBackground }
            state
            AdBreakBanner(watcher: model.adBreaks, compact: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(8)
            if model.isVod {
                vodBottom
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            bar
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .stroke(audible ? Color.tPrimary : Color.clear, lineWidth: 2))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }

    @ViewBuilder private var state: some View {
        switch model.phase {
        case .loading:
            ProgressView().tint(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .offline, .failed:
            VStack(spacing: 10) {
                Text(store.t(model.isVod ? "multi_vod_failed"
                             : model.phase == .offline ? "multi_offline" : "multi_failed"))
                    .font(.tMeta).foregroundColor(.tMuted)
                    .multilineTextAlignment(.center)
                stateButton("multi_retry", icon: "arrow.clockwise") { model.retry() }
            }
            .padding(TSpace.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ended:
            VStack(spacing: 10) {
                Text(store.t("multi_vod_ended"))
                    .font(.tMeta).foregroundColor(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                stateButton("multi_replay", icon: "arrow.counterclockwise") { model.replay() }
            }
            .padding(TSpace.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.55))
        case .playing:
            // Lecture bloquée faute de données : une roue légère (la tuile
            // passait pour « en lecture », image figée).
            if model.buffering && !model.userPaused {
                ProgressView().tint(.white)
                    .scaleEffect(0.8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            // VOD en pause sans le son : rien ne le dirait autrement.
            if model.isVod && model.userPaused && !audible {
                Image(systemName: "pause.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.black.opacity(0.55)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel(store.t("multi_pause"))
            } else if model.heldBySystem && scenePhase == .active {
                // Arrêtée par iOS (appel, son d'une autre app qu'on ne coupe
                // pas seul) : un direct n'a pas d'autre commande pour repartir.
                stateButton("multi_play", icon: "play.fill", action: onResume)
                    .padding(TSpace.md)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.55))
            }
        }
    }

    private func stateButton(_ key: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(store.t(key), systemImage: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.tText)
                .padding(.horizontal, 12).frame(height: 32)
                .background(Capsule().stroke(Color.tBorder, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// Haut-parleur : coupé, ou ondes selon le volume.
    private var soundIcon: String {
        guard soundOn else { return "speaker.slash.fill" }
        if volume >= 0.99 { return "speaker.wave.2.fill" }
        return volume >= 0.5 ? "speaker.wave.1.fill" : "speaker.fill"
    }

    /// Toucher : entendre aussi cette vidéo, ou la couper — plusieurs sons à
    /// la fois. Appui long : son volume. Toucher la tuile, elle, la rend seule
    /// à avoir le son (comme avant).
    private var soundButton: some View {
        Menu {
            Section(store.t("multi_volume")) {
                ForEach([1, 0.75, 0.5, 0.25] as [Float], id: \.self) { level in
                    Button { onVolume(level) } label: {
                        let title = Double(level).formatted(.percent.locale(Locale(identifier: store.lang.rawValue)))
                        if soundOn && abs(volume - level) < 0.01 {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
            }
        } label: {
            tileIcon(soundIcon)
        } primaryAction: {
            onToggleSound()
        }
        .accessibilityLabel(store.t(soundOn ? "multi_sound_off" : "multi_sound_on"))
    }

    /// « Son seul », sur une tuile qui a le son (et lit, ou va lire) : moins
    /// de données et de batterie. Allumé, le même bouton remet l'image.
    @ViewBuilder private var audioOnlyButton: some View {
        let playable = model.phase == .playing || model.phase == .loading
        if model.audioOnly || (soundOn && playable) {
            Button(action: onAudioOnly) {
                Image(systemName: "headphones")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(model.audioOnly ? Color.tPrimary : Color.black.opacity(0.5)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.t(model.audioOnly ? "multi_audio_only_off" : "multi_audio_only"))
        }
    }

    /// Son seul : un fond à la place de l'image (l'élément n'en a plus). La
    /// roue du chargement et les messages d'état passent par-dessus.
    private var audioOnlyBackground: some View {
        ZStack {
            LinearGradient(colors: [Color.tPurple.opacity(0.45), Color.black],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if model.phase == .playing {
                VStack(spacing: 6) {
                    Image(systemName: "waveform")
                        .font(.system(size: 26, weight: .semibold))
                    Text(store.t("multi_audio_only"))
                        .font(.system(size: 13, weight: .bold))
                    Text(store.t("multi_audio_only_sub"))
                        .font(.tMeta)
                        .foregroundColor(.white.opacity(0.7))
                }
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .padding(TSpace.md)
            }
        }
    }

    private var bar: some View {
        HStack(spacing: 8) {
            soundButton
            audioOnlyButton
            if entry.isVod {
                Text("VOD")
                    .font(.system(size: 10, weight: .heavy))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.tPurple))
            }
            Text(entry.displayName).lineLimit(1)
            Spacer(minLength: 4)
            // Changer de place : avec la première, la vidéo passe en grand (à trois).
            if !others.isEmpty {
                Menu {
                    ForEach(others) { other in
                        Button { onSwap(other.id) } label: {
                            Label(store.t("multi_swap").replacingOccurrences(of: "{n}", with: other.displayName),
                                  systemImage: "arrow.left.arrow.right")
                        }
                    }
                } label: {
                    tileIcon("arrow.left.arrow.right")
                }
                .accessibilityLabel(store.t("multi_move"))
            }
            tileButton("arrow.up.left.and.arrow.down.right", action: onWatch)
            tileButton("xmark", action: onRemove)
        }
        .font(.system(size: 13, weight: .bold))
        .foregroundColor(.white)
        .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 6)
        .padding(.bottom, 10)
        .background(LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
    }

    private func tileButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { tileIcon(icon) }
            .buttonStyle(.plain)
    }

    private func tileIcon(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(.white)
            .frame(width: 30, height: 30)
            .background(Circle().fill(Color.black.opacity(0.5)))
    }

    // MARK: VOD
    /// Tuile qui a le son : la barre de commandes, toujours visible (comme la
    /// barre du haut). Les autres : un trait de progression.
    @ViewBuilder private var vodBottom: some View {
        if audible {
            vodControls
        } else if model.duration > 0 {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Color.black.opacity(0.5)
                    Color.tPrimary.frame(width: geo.size.width * min(1, model.position / model.duration))
                }
            }
            .frame(height: 3)
        }
    }

    private var vodControls: some View {
        let shown = scrub ?? model.position
        let end = max(1, model.duration)
        // Arrêtée par iOS : « lecture », pas « pause » (toucher la relance).
        let paused = model.userPaused || model.phase == .ended || model.heldBySystem
        return HStack(spacing: 0) {
            controlButton("gobackward.10", label: "multi_back10") { model.seek(by: -10) }
            controlButton(model.phase == .ended ? "arrow.counterclockwise" : paused ? "play.fill" : "pause.fill",
                          label: model.phase == .ended ? "multi_replay" : paused ? "multi_play" : "multi_pause") {
                model.togglePlay()
            }
            controlButton("goforward.10", label: "multi_fwd10") { model.seek(by: 10) }
            Slider(value: Binding(get: { min(shown, end) },
                                  set: { v in
                                      scrub = v
                                      // Réglée sans glisser (VoiceOver) : cherchée tout de suite.
                                      if !scrubbing { model.seek(to: v); scrub = nil }
                                  }),
                   in: 0...end,
                   onEditingChanged: { editing in
                       scrubbing = editing
                       guard !editing, let s = scrub else { return }
                       model.seek(to: s)
                       scrub = nil
                   })
                .tint(.tPrimary)
                .disabled(model.duration <= 0)
                .padding(.horizontal, 4)
            Text("\(VodChatService.formatOffset(shown)) / \(VodChatService.formatOffset(model.duration))")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundColor(.white)
                .lineLimit(1).fixedSize()
                .padding(.trailing, 8)
        }
        .padding(.top, 14)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
    }

    /// Bouton de la barre d'une VOD : 44 pt de zone tactile, libellé VoiceOver.
    private func controlButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.t(label))
    }
}

// MARK: – Composer le multi-live
/// Appui long sur une carte de direct : l'ajouter au multi-live, ou l'en retirer.
struct MultiLiveMenuButton: View {
    let login: String
    let name: String

    @EnvironmentObject private var store: AppStore
    @ObservedObject private var multi = MultiLive.shared

    var body: some View {
        if multi.contains(login) {
            Button(role: .destructive) { multi.remove(login) } label: {
                Label(store.t("multi_remove"), systemImage: "minus.square")
            }
        } else {
            Button { multi.add(login, name: name) } label: {
                Label(multi.isFull ? store.t("multi_full") : store.t("multi_add"), systemImage: "square.grid.2x2")
            }
            .disabled(multi.isFull)
        }
    }
}

/// Appui long sur une VOD (cartes d'une chaîne, Mes VODs) : l'ajouter au
/// multi-live, ou l'en retirer. `login` : la chaîne si on la connaît (sinon
/// la tuile la complète à son démarrage).
struct MultiVodMenuButton: View {
    let vodId: String
    let title: String?
    let thumb: String?
    let name: String
    var login: String = ""

    @EnvironmentObject private var store: AppStore
    @ObservedObject private var multi = MultiLive.shared

    var body: some View {
        if multi.containsVod(vodId) {
            Button(role: .destructive) { multi.remove(id: "vod:\(vodId)") } label: {
                Label(store.t("multi_remove"), systemImage: "minus.square")
            }
        } else {
            Button { multi.addVod(id: vodId, name: name, title: title, thumb: thumb, login: login) } label: {
                Label(multi.isFull ? store.t("multi_full") : store.t("multi_add"), systemImage: "square.grid.2x2")
            }
            .disabled(multi.isFull)
        }
    }
}

/// « + » / « ✓ » sur une carte de direct, dès qu'une première vidéo est
/// choisie (la première se choisit par appui long, ou depuis le lecteur).
struct MultiLiveCardToggle: View {
    let login: String
    let name: String

    @ObservedObject private var multi = MultiLive.shared

    var body: some View {
        if !multi.entries.isEmpty {
            let on = multi.contains(login)
            Button {
                multi.toggle(login, name: name)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Image(systemName: on ? "checkmark" : "plus")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(on ? Color.tPrimary : Color.black.opacity(0.65)))
            }
            .buttonStyle(.plain)
            .disabled(!on && multi.isFull)
        }
    }
}
