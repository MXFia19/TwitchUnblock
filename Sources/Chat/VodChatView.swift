import SwiftUI

// MARK: – Chat de VOD (lecture seule, synchronisé à la position de lecture)
struct VodChatView: View {
    let videoId: String
    /// Position de lecture (secondes) fournie par le lecteur.
    let playbackTime: Double
    /// Présentation : plein cadre, colonne étroite, ou calque sur l'image.
    var style: ChatStyle = .standard
    /// VOD téléchargée : le chat gardé avec elle (chat.json), lu sans réseau.
    var offlineFile: URL? = nil
    /// « Voir la chaîne » dans la fiche d'une emote. Faux en multi-live : la
    /// mosaïque est plein écran, la page s'ouvrirait dessous.
    var opensChannelPages = true

    @EnvironmentObject private var store: AppStore
    @StateObject private var vod = VodChatService()

    @State private var autoScroll      = true
    @State private var sentinelVisible = true
    @State private var isDragging      = false
    /// Bas mesuré et dernier coup de doigt (VodChatProbe), hors de l'état de la vue.
    @State private var probe = VodChatProbe()
    /// Emote ou badge touché : sa fiche (nom exact, source).
    @State private var infoItem: ChatInfoItem? = nil

    private let bottomAnchor = "vod_chat_bottom"
    /// Doigt sur la liste, ou élan d'un coup de doigt vers les anciens
    /// messages (ChatFollow.momentum) : pas de retour en bas pendant ce temps.
    private var userScrolling: Bool {
        isDragging || Date().timeIntervalSince(probe.flungOlderAt) < ChatFollow.momentum
    }

    var body: some View {
        VStack(spacing: 0) {

            // ── Barre de statut ─────────────────────────────────────
            if style.showsChrome {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.tPurple)
                    Text(store.t("vod_chat"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.tMuted)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(VodChatService.formatOffset(playbackTime))
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundColor(.tPurple)
                        .lineLimit(1).fixedSize()
                    if !vod.channelLogin.isEmpty {
                        Text("#\(vod.channelLogin)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.tPrimary)
                            .lineLimit(1).fixedSize()
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.tCard)
                .overlay(Divider().background(Color.tBorder), alignment: .bottom)
            }

            // ── Messages ────────────────────────────────────────────
            GeometryReader { geo in
                ScrollViewReader { proxy in
                    ZStack(alignment: .bottomTrailing) {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                // Mêmes filtres que le chat du direct (mots, pseudos masqués).
                                ForEach(vod.messages.reversed().filter { !store.isChatFiltered($0) }) { msg in
                                    ChatMessageRow(message: msg, availableWidth: geo.size.width, style: style,
                                                   stripe: msg.alt ? style.altTint : nil)
                                        .id(msg.id)
                                }
                                // Sentinelle de bas de liste : sa position mesurée dit si
                                // l'on est en bas (ChatFollow), pas son apparition.
                                Color.clear
                                    .frame(height: 1)
                                    .id(bottomAnchor)
                                    .background(GeometryReader { g in
                                        Color.clear.preference(key: ChatBottomKey.self,
                                                               value: g.frame(in: .named("vodChatList")).minY)
                                    })
                                    .onAppear    { sentinelVisible = true }
                                    .onDisappear { sentinelVisible = false }
                            }
                            .frame(width: geo.size.width, alignment: .leading)
                            .padding(.vertical, 4)
                            .frame(minHeight: geo.size.height, alignment: .bottom)
                        }
                        .coordinateSpace(name: "vodChatList")
                        // Mode lecture d'après la position du bas, comme le chat du
                        // direct (ChatView) : remonter un peu ou d'un coup de doigt
                        // rapide laissait le chat suivre, et il redescendait.
                        .onPreferenceChange(ChatBottomKey.self) { y in
                            probe.y = y
                            if !autoScroll {
                                if ChatFollow.isBack(y, height: geo.size.height) { autoScroll = true }
                            } else if Date().timeIntervalSince(probe.flungOlderAt) < ChatFollow.momentum,
                                      ChatFollow.isAway(y, height: geo.size.height) {
                                autoScroll = false
                            }
                        }
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 10)
                                .onChanged { v in
                                    if !isDragging {
                                        isDragging = true
                                        probe.flungOlderAt = .distantPast
                                    }
                                    guard autoScroll else { return }
                                    // Le doigt tire vers les anciens messages et le bas est
                                    // à plus de 40 pt sous l'écran : mode lecture.
                                    if !sentinelVisible
                                        || (v.translation.height > 20 && ChatFollow.isAway(probe.y, height: geo.size.height)) {
                                        autoScroll = false
                                    }
                                }
                                .onEnded { v in
                                    isDragging = false
                                    // Élan vers les anciens messages : jugé tant qu'il dure.
                                    if v.predictedEndTranslation.height - v.translation.height > 40 {
                                        probe.flungOlderAt = Date()
                                    }
                                }
                        )
                        .onChange(of: vod.messages.first?.id) { _ in
                            guard autoScroll, !userScrolling else { return }
                            proxy.scrollTo(bottomAnchor, anchor: .bottom)
                        }
                        // Mode lecture : plus de purge des anciens messages, qui
                        // faisait glisser la vue (VodChatService.pauseTrim).
                        .onChange(of: autoScroll) { vod.pauseTrim = !$0 }

                        // État vide / chargement
                        if vod.messages.isEmpty {
                            VStack(spacing: 8) {
                                if vod.isLoading || !vod.ready {
                                    ProgressView().tint(.tPrimary)
                                    Text(store.t("vod_chat_loading"))
                                        .font(.system(size: 12)).foregroundColor(.tMuted)
                                } else if let err = vod.errorMsg {
                                    Image(systemName: "exclamationmark.triangle")
                                        .font(.system(size: 26)).foregroundColor(.tDanger)
                                    // Codes du service traduits (« chat », « network » s'affichaient tels quels).
                                    Text(store.t(["chat": "vod_chat_err_file", "network": "vod_chat_err_network"][err] ?? "vod_chat_err_twitch"))
                                        .font(.system(size: 11)).foregroundColor(.tDanger)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 20)
                                } else {
                                    Image(systemName: "bubble.left.and.bubble.right")
                                        .font(.system(size: 26)).foregroundColor(.tMuted)
                                    Text(store.t("vod_chat_empty"))
                                        .font(.system(size: 12)).foregroundColor(.tMuted)
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .frame(width: geo.size.width, height: geo.size.height)
                        }

                        if !autoScroll {
                            Button {
                                autoScroll = true
                                probe.flungOlderAt = .distantPast
                                proxy.scrollTo(bottomAnchor, anchor: .bottom)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.down")
                                    Text(store.t("chat_follow"))
                                        .font(.system(size: 11, weight: .bold))
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Color.tPrimary)
                                .cornerRadius(20)
                            }
                            .padding(10)
                        }
                    }
                }
            }
        }
        .background {
            if style.translucent {
                LinearGradient(colors: [.black.opacity(0.0), .black.opacity(0.55)],
                               startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
            } else {
                Color.tDark
            }
        }
        .task(id: videoId) {
            // Fond alterné : seules les lignes affichées comptent.
            vod.isShown = { [weak store] m in !(store?.isChatFiltered(m) ?? false) }
            if let offlineFile { await vod.startOffline(file: offlineFile) }
            else { await vod.start(videoId: videoId) }
        }
        // La position de lecture pilote la libération des messages.
        .onChange(of: playbackTime) { t in
            Task { await vod.update(offset: t) }
        }
        .onChange(of: vod.ready) { ready in
            guard ready else { return }
            Task { await vod.update(offset: playbackTime) }
        }
        .onDisappear { vod.stop() }
        .sheet(item: $infoItem) { item in
            ChatInfoSheet(item: item, channelId: vod.channelId,
                          onOpenChannel: opensChannelPages ? { (login: String) in
                              // La fiche se ferme d'abord : une seule feuille à la fois.
                              infoItem = nil
                              DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                  store.openChannelPage(login)
                              }
                          } : nil)
                .environmentObject(store)
        }
        .environment(\.chatInfoAction, { infoItem = $0 })
    }
}

/// Bas de la liste mesuré (ChatBottomKey) et dernier coup de doigt lâché avec
/// de l'élan vers les anciens messages (voir ChatFollow) : hors de l'état de
/// la vue, relevés à chaque image d'un défilement sans la faire recalculer.
private final class VodChatProbe {
    var y: CGFloat?
    var flungOlderAt = Date.distantPast
}
