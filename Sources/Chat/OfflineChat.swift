import SwiftUI

// ═══════════════════════════════════════════════════════════════════════════
//  Chat d'une chaîne hors ligne (to-do du 05/11 : « pas d'option de chat »).
//
//  Twitch garde le chat ouvert hors direct : on y lit et on y écrit comme
//  pendant un live. La page de la chaîne, hors ligne, l'ouvre dans une
//  feuille, sans lecteur ; ses commandes de bots restent dans le menu ⋯.
//  Sans direct, pas de présence pour les points (ChannelPointsService ne
//  part qu'avec un identifiant de diffusion).
//
//  Chaîne passée en direct pendant qu'on est sur son chat : toutes les 30 s,
//  une petite requête (getLiveBroadcast) regarde si elle l'est ; oui, un
//  bandeau « … est en direct » avec Regarder, qui ferme la feuille et lance
//  le live (pas d'office : on était peut-être en train d'écrire).
// ═══════════════════════════════════════════════════════════════════════════

struct OfflineChatButton: View {
    let channelName: String
    let channelId: String?
    /// Lance le live de la chaîne (page de la chaîne) : bouton Regarder du
    /// bandeau, quand elle passe en direct. nil : pas de vérification.
    var onWatch: (() -> Void)? = nil

    @EnvironmentObject private var store: AppStore
    @State private var showSheet = false

    var body: some View {
        Button {
            showSheet = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                Text(store.t("sec_chat")).font(.tSystem(size: 13, weight: .bold))
            }
            .foregroundColor(.tPrimary)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Color.tPrimary.opacity(0.14))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showSheet) {
            OfflineChatSheet(channelName: channelName, channelId: channelId, onWatch: onWatch)
                .environmentObject(store)
        }
    }
}

struct OfflineChatSheet: View {
    let channelName: String
    let channelId: String?
    var onWatch: (() -> Void)? = nil

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    /// Identifiant de la chaîne : celui de la page, sinon cherché ici. Sans
    /// lui, le chat se lit quand même (emotes et badges de la chaîne en moins).
    @State private var resolvedId: String? = nil
    @State private var ready = false
    /// Passée en direct depuis l'ouverture de la feuille.
    @State private var liveNow = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if liveNow {
                    liveBanner
                        .transition(.move(edge: .top).combined(with: .opacity))
                } else {
                    Text(store.t("chat_offline_open"))
                        .font(.tMeta).foregroundColor(.tMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, TSpace.lg).padding(.vertical, TSpace.sm)
                }
                if ready {
                    ChatView(channelName: channelName, channelId: resolvedId,
                             token: store.twitchToken, login: store.twitchLogin,
                             chatOnly: .constant(false),
                             style: store.chatStyle(chrome: true, translucent: false),
                             // Feuille par-dessus la page : une autre page de
                             // chaîne s'ouvrirait dessous, sans qu'on la voie.
                             opensChannelPages: false,
                             allowsChatOnly: false)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color.tDark.ignoresSafeArea())
            .navigationTitle(channelName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.t("close")) { dismiss() }
                }
            }
        }
        .task {
            var cid = channelId ?? ""
            if cid.isEmpty { cid = await getUserIdGQL(login: channelName) ?? "" }
            resolvedId = cid.isEmpty ? nil : cid
            ready = true
        }
        // En direct ou pas, toutes les 30 s, tant que la feuille est ouverte
        // (la tâche s'arrête avec elle).
        .task {
            guard onWatch != nil else { return }
            while !Task.isCancelled && !liveNow {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if Task.isCancelled { break }
                if await getLiveBroadcast(login: channelName)?.broadcastId != nil {
                    withAnimation(.easeOut(duration: 0.2)) { liveNow = true }
                }
            }
        }
    }

    /// « … est en direct » et Regarder : la feuille se ferme, puis le live se
    /// lance (après l'animation de fermeture).
    private var liveBanner: some View {
        HStack(spacing: TSpace.sm) {
            Circle().fill(Color.tLive).frame(width: 8, height: 8)
            Text(store.t("went_live").replacingOccurrences(of: "{c}", with: channelName))
                .font(.tSystem(size: 14, weight: .semibold))
                .foregroundColor(.tText)
                .lineLimit(1)
            Spacer(minLength: TSpace.sm)
            Button {
                let watch = onWatch
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { watch?() }
            } label: {
                Text(store.t("notif_action_watch"))
                    .font(.tSystem(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Color.tLive)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, TSpace.lg).padding(.vertical, TSpace.sm)
        .background(Color.tLive.opacity(0.12))
    }
}
