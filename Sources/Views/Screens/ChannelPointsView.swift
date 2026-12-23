import SwiftUI

// MARK: – Bouton déclencheur (dans la barre de chat)
struct ChannelPointsButton: View {
    @ObservedObject var service: ChannelPointsService
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            ZStack {
                // Fond : vert si bonus dispo, violet sinon
                Circle()
                    .fill(service.pendingClaimId != nil ? Color.tSuccess : Color(hex: "1f1f23"))
                    .frame(width: 40, height: 40)
                    .overlay(Circle().stroke(
                        service.pendingClaimId != nil ? Color.tSuccess : Color.tBorder,
                        lineWidth: 1.5
                    ))
                    // Pulse animé quand coffre dispo
                    .shadow(color: service.pendingClaimId != nil
                            ? Color.tSuccess.opacity(0.6) : .clear,
                            radius: 6)

                // Couronne parfaitement centrée dans le cercle
                Image(systemName: "crown.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(service.pendingClaimId != nil ? .white : .tPrimary)
            }
            // Point blanc (bonus dispo) en haut-droite, sans décentrer la couronne
            .overlay(alignment: .topTrailing) {
                if service.pendingClaimId != nil {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 9, height: 9)
                        .offset(x: 1, y: -1)
                }
            }
            .overlay(alignment: .top) {
                // Badge "+X pts" qui apparaît brièvement après un gain
                if service.lastBalanceChange > 0 {
                    Text("+\(service.lastBalanceChange)")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(.white)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Color.tSuccess)
                        .cornerRadius(8)
                        .offset(y: -14)
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity),
                            removal:   .move(edge: .top).combined(with: .opacity)
                        ))
                }
            }
        }
        .frame(width: 40, height: 44)
    }
}

// MARK: – Sheet principale
struct ChannelPointsSheet: View {
    @ObservedObject var service: ChannelPointsService
    /// Chat en mode abonnés (réglages du chat, puis ROOMSTATE) : « Envoyer
    /// un message en mode abonnés » n'est proposé que là.
    var subsOnly = false
    /// Badges du compte dans le salon (USERSTATE) ; nil : pas connus.
    var roomBadges: Set<String>? = nil
    var onConnect: () -> Void = {}
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var rewardForInput: ChannelReward? = nil   // récompense nécessitant du texte
    @State private var userInput      = ""
    @State private var isRedeeming    = false
    @State private var redeemResult:  RedeemResult? = nil
    @State private var resultTask:    Task<Void, Never>? = nil
    /// Appui sur « Réclamer le bonus » pris en compte (avant même que la
    /// réclamation démarre) : les appuis suivants sont ignorés.
    @State private var claimTapped    = false

    enum RedeemResult { case success(String); case failure(String) }

    /// Coffre en cours de réclamation : roue, bouton grisé et inactif.
    private var claimBusy: Bool { claimTapped || service.isClaiming }

    /// Badges qui laissent écrire en mode abonnés : le message payant ne
    /// leur sert à rien.
    private static let subsModeBadges: Set<String> = [
        "subscriber", "founder", "moderator", "lead_moderator", "vip", "broadcaster"
    ]

    /// Abonné à la chaîne : badges du chat, sinon la session web ; nil : pas su.
    private var isSubscriber: Bool? {
        if let b = roomBadges { return b.contains("subscriber") || b.contains("founder") }
        return service.isSubscriber
    }

    /// Peut écrire malgré le mode abonnés (abonné, modo, VIP, la chaîne) ;
    /// sans les badges du chat, seul l'abonnement (session web) est connu.
    private var bypassesSubsMode: Bool? {
        if let b = roomBadges { return !b.isDisjoint(with: Self.subsModeBadges) }
        return service.isSubscriber
    }

    /// Récompenses montrées : celles de la chaîne, « Mettre mon message en
    /// évidence », et le message en mode abonnés seulement quand le chat
    /// l'est et que le compte ne peut pas y écrire. Statut pas su : proposé
    /// sans session web (le rachat demande alors de la connecter), caché sinon.
    private var shownRewards: [ChannelReward] {
        service.rewards.filter { r in
            if r.isHiddenForSubs && isSubscriber == true { return false }
            guard r.kind == .subMode else { return true }
            guard subsOnly else { return false }
            if let bypasses = bypassesSubsMode { return !bypasses }
            return service.needsWebLogin
        }
    }

    /// Abonnement à lire avec la session web : le chat ne le sait pas et une
    /// récompense en dépend.
    private var needsSubscription: Bool {
        roomBadges == nil && service.isSubscriber == nil && !service.needsWebLogin && !service.isLoading
            && service.rewards.contains { r in r.kind == .subMode ? subsOnly : r.isHiddenForSubs }
    }

    var body: some View {
        VStack(spacing: 0) {

            // ── Handle + header ─────────────────────────────────────
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.tBorder)
                .frame(width: 40, height: 4)
                .padding(.top, 10)
                .padding(.bottom, 14)

            HStack(spacing: 10) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.tPrimary)

                Text(store.t("points_title"))
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundColor(.tText)

                Spacer()

                // Balance (masquée tant que le compte n'est pas connecté pour les points)
                if !service.isLoading && !service.needsWebLogin {
                    HStack(spacing: 4) {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.tPrimary)
                        Text(service.balanceKnown ? service.formatted(service.balance) : "—")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.tText)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.tSurface)
                    .cornerRadius(20)
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.tBorder, lineWidth: 1))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            // ── Message de retour (succès / erreur) ──────────────────
            if let result = redeemResult {
                HStack(spacing: 8) {
                    switch result {
                    case .success(let msg):
                        Image(systemName: "checkmark.circle.fill").foregroundColor(.tSuccess)
                        Text(msg).foregroundColor(.tSuccess)
                    case .failure(let msg):
                        Image(systemName: "xmark.circle.fill").foregroundColor(.tDanger)
                        Text(msg).foregroundColor(.tDanger)
                    }
                }
                .font(.system(size: 13, weight: .semibold))
                .padding(10)
                .frame(maxWidth: .infinity)
                .background(Color.tSurface)
                .cornerRadius(10)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            Divider().background(Color.tBorder)

            // ── Bandeau connexion (token web manquant/expiré) ────────
            if service.needsWebLogin {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.circle.fill")
                            .font(.system(size: 22))
                            .foregroundColor(.tPrimary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.t("points_connect_title"))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.tText)
                            Text(store.t("points_connect_desc"))
                                .font(.system(size: 11))
                                .foregroundColor(.tMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    Button(action: onConnect) {
                        HStack(spacing: 8) {
                            Image(systemName: "person.crop.circle.badge.checkmark")
                            Text(store.t("points_connect_btn")).font(.system(size: 14, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.tPrimary)
                        .cornerRadius(12)
                    }
                }
                .padding(14)
                .background(Color.tCard)
                .cornerRadius(14)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.tBorder, lineWidth: 1))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }

            // ── Bouton "Réclamer le bonus" (indépendant des récompenses) ─
            if service.pendingClaimId != nil && !service.isLoading {
                claimBonusButton
            }

            // ── Contenu ──────────────────────────────────────────────
            if service.isLoading {
                Spacer()
                VStack(spacing: 12) {
                    ProgressView().tint(.tPrimary).scaleEffect(1.2)
                    Text(store.t("points_loading"))
                        .font(.system(size: 13))
                        .foregroundColor(.tMuted)
                }
                Spacer()

            } else if shownRewards.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "crown")
                        .font(.system(size: 40))
                        .foregroundColor(.tMuted)
                    Text(store.t("points_none"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.tMuted)
                }
                Spacer()

            } else {
                ScrollView {
                    VStack(spacing: 0) {

                        // ── Liste des récompenses ─────────────────────
                        LazyVStack(spacing: 1) {
                            ForEach(shownRewards) { reward in
                                RewardRow(
                                    reward:    reward,
                                    // Solde inconnu : pas de « Insuff. » sur tout.
                                    canAfford: !service.balanceKnown || service.balance >= reward.cost,
                                    service:   service,
                                    isRedeeming: isRedeeming
                                ) { result in
                                    showResult(result)
                                } onNeedsInput: {
                                    rewardForInput = reward
                                    userInput = ""
                                }
                            }
                        }
                        .padding(.bottom, 24)
                    }
                }
            }
        }
        .background(Color.tDark)
        // Abonnement lu avec la session web quand le chat ne le sait pas.
        .task(id: needsSubscription) {
            if needsSubscription { await service.loadSubscription() }
        }
        // ── Sheet saisie texte ──────────────────────────────────────
        .sheet(item: $rewardForInput) { reward in
            UserInputSheet(
                reward: reward,
                userInput: $userInput,
                isRedeeming: $isRedeeming
            ) {
                Task {
                    isRedeeming = true
                    let ok = await service.redeem(reward: reward, userInput: userInput)
                    isRedeeming = false
                    rewardForInput = nil
                    showResult(ok
                        ? .success("« \(reward.displayTitle(store)) » " + store.t("points_redeemed"))
                        : .failure(service.errorMsg ?? store.t("points_error")))
                }
            }
        }
    }

    /// Résultat affiché quelques secondes ; un nouveau remplace le précédent
    /// (la minuterie de l'ancien effaçait le nouveau trop tôt).
    private func showResult(_ result: RedeemResult, seconds: Double = 3) {
        resultTask?.cancel()
        withAnimation { redeemResult = result }
        resultTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation { redeemResult = nil }
        }
    }

    // MARK: – Bouton "Réclamer le bonus" (coffre)
    @ViewBuilder
    private var claimBonusButton: some View {
        Button {
            // Rien ne montrait que la demande était partie, et un 2e appui
            // pendant qu'elle tournait affichait « Erreur » (claimBonus refuse
            // une réclamation en parallèle) : un seul appui compte.
            guard !claimBusy else { return }
            claimTapped = true
            Task {
                let ok = await service.claimBonus()
                claimTapped = false
                // Refusé parce qu'une réclamation automatique tournait déjà :
                // pas d'« Erreur », le bouton suit son résultat.
                if !ok && service.isClaiming { return }
                showResult(ok ? .success(store.t("points_bonus_claimed")) : .failure(store.t("points_error")),
                           seconds: 2.5)
            }
        } label: {
            HStack(spacing: 10) {
                if claimBusy {
                    ProgressView()
                        .tint(.white)
                        .frame(width: 22, height: 22)
                } else {
                    Image(systemName: "gift.fill")
                        .font(.system(size: 18))
                        .frame(width: 22, height: 22)
                }
                Text(store.t("points_claim_bonus"))
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.7))
            }
            .foregroundColor(.white.opacity(claimBusy ? 0.75 : 1))
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(claimBusy ? Color.gray.opacity(0.45) : Color.tSuccess)
            .cornerRadius(12)
            .animation(.easeInOut(duration: 0.15), value: claimBusy)
        }
        .disabled(claimBusy)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: – Ligne de récompense
private struct RewardRow: View {
    let reward:    ChannelReward
    let canAfford: Bool
    let service:   ChannelPointsService
    let isRedeeming: Bool
    let onResult:  (ChannelPointsSheet.RedeemResult) -> Void
    let onNeedsInput: () -> Void

    @EnvironmentObject private var store: AppStore
    @State private var localRedeeming = false

    var body: some View {
        HStack(spacing: 12) {

            // ── Icône / image de la récompense ──────────────────────
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(hex: reward.backgroundColor).opacity(0.25))
                    .frame(width: 48, height: 48)

                if let imgURL = reward.imageURL, let url = URL(string: imgURL) {
                    AsyncImage(url: url) { phase in
                        if let img = phase.image {
                            img.resizable().scaledToFit().padding(6)
                        } else {
                            rewardFallbackIcon
                        }
                    }
                    .frame(width: 48, height: 48)
                } else {
                    rewardFallbackIcon
                }
            }

            // ── Titre + prompt ───────────────────────────────────────
            VStack(alignment: .leading, spacing: 3) {
                Text(reward.displayTitle(store))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(reward.canRedeem && canAfford ? .tText : .tMuted)
                    .lineLimit(2)

                if let prompt = reward.displayPrompt(store), !prompt.isEmpty {
                    Text(prompt)
                        .font(.system(size: 11))
                        .foregroundColor(.tMuted)
                        // Ligne de l'app (mode abonnés) : longue dans certaines langues.
                        .lineLimit(reward.isAutomatic ? 2 : 1)
                }

                if !reward.isInStock {
                    Text(store.t("points_out_of_stock"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.tDanger)
                } else if reward.isPaused {
                    Text(store.t("points_paused"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.tWarning)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // ── Coût + bouton ────────────────────────────────────────
            VStack(spacing: 6) {
                HStack(spacing: 3) {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 9, weight: .bold))
                    Text(service.formatted(reward.cost))
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(canAfford ? .tPrimary : .tMuted)

                if reward.canRedeem {
                    Button {
                        if reward.isUserInputRequired {
                            onNeedsInput()
                        } else {
                            Task {
                                localRedeeming = true
                                let ok = await service.redeem(reward: reward)
                                localRedeeming = false
                                onResult(ok
                                    ? .success("« \(reward.displayTitle(store)) » " + store.t("points_redeemed"))
                                    : .failure(service.errorMsg ?? store.t("points_error"))
                                )
                            }
                        }
                    } label: {
                        Group {
                            if localRedeeming {
                                ProgressView().tint(.white).scaleEffect(0.7)
                            } else {
                                Text(canAfford ? store.t("points_redeem") : store.t("points_insufficient"))
                                    .font(.system(size: 11, weight: .bold))
                            }
                        }
                        .frame(width: 68, height: 28)
                        .background(canAfford ? Color.tPrimary : Color.tSurface)
                        .foregroundColor(canAfford ? .white : .tMuted)
                        .cornerRadius(14)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(canAfford ? Color.clear : Color.tBorder, lineWidth: 1)
                        )
                    }
                    .disabled(localRedeeming || isRedeeming || !canAfford)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.tCard)
    }

    private var rewardFallbackIcon: some View {
        Image(systemName: "crown.fill")
            .font(.system(size: 20))
            .foregroundColor(Color(hex: reward.backgroundColor))
    }
}

// MARK: – Textes affichés
private extension ChannelReward {
    /// Nom : celui de la chaîne, ou le texte de l'app pour les récompenses
    /// automatiques de Twitch (mêmes mots que le site et l'app Android).
    func displayTitle(_ store: AppStore) -> String {
        kind.titleKey.map { store.t($0) } ?? title
    }
    /// Ligne sous le nom : l'invite de la chaîne, ou celle de l'app.
    func displayPrompt(_ store: AppStore) -> String? {
        kind.descKey.map { store.t($0) } ?? prompt
    }
}

// MARK: – Sheet saisie texte (pour les récompenses avec input)
private struct UserInputSheet: View {
    let reward: ChannelReward
    @Binding var userInput: String
    @Binding var isRedeeming: Bool
    let onConfirm: () -> Void

    @EnvironmentObject private var store: AppStore
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    /// Message envoyable : récompense automatique, une fois replié en une
    /// ligne ; sinon du texte autre que des espaces.
    private var canSend: Bool {
        reward.isAutomatic
            ? !ChannelReward.cleanMessage(userInput).isEmpty
            : !userInput.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            // Handle
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.tBorder)
                .frame(width: 40, height: 4)
                .padding(.top, 10)
                .padding(.bottom, 20)

            // Titre
            Text(reward.displayTitle(store))
                .font(.system(size: 18, weight: .heavy))
                .foregroundColor(.tText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            if let prompt = reward.displayPrompt(store), !prompt.isEmpty {
                Text(prompt)
                    .font(.system(size: 13))
                    .foregroundColor(.tMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.top, 6)
            }

            // Coût
            HStack(spacing: 4) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 13, weight: .bold))
                Text("\(reward.cost) \(store.tn("points_unit", reward.cost))")
                    .font(.system(size: 14, weight: .bold))
            }
            .foregroundColor(.tPrimary)
            .padding(.top, 10)

            // Champ texte
            TextField(store.t("points_input_ph"), text: $userInput, axis: .vertical)
                .focused($focused)
                .foregroundColor(.tText)
                .padding(12)
                .background(Color.tSurface)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.tBorder, lineWidth: 1))
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .lineLimit(3...6)
                // Récompense automatique : 500 caractères au plus (points de
                // code, comme Twitch), coupés sans casser un emoji.
                .onChange(of: userInput) { value in
                    guard reward.isAutomatic else { return }
                    let capped = ChannelReward.capped(value)
                    if capped != value { userInput = capped }
                }

            if reward.isAutomatic {
                let count = userInput.unicodeScalars.count
                Text(verbatim: "\(count)/\(ChannelReward.maxMessage)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundColor(count >= ChannelReward.maxMessage ? .tWarning : .tMuted)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 24)
                    .padding(.top, 6)
            }

            // Boutons
            HStack(spacing: 12) {
                Button(store.t("cancel")) { dismiss() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.tMuted)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Color.tSurface).cornerRadius(12)

                Button {
                    focused = false
                    onConfirm()
                } label: {
                    Group {
                        if isRedeeming {
                            ProgressView().tint(.white)
                        } else {
                            Text(store.t("points_redeem"))
                                .font(.system(size: 15, weight: .bold))
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(canSend ? Color.tPrimary : Color.tMuted.opacity(0.4))
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .disabled(!canSend || isRedeeming)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 32)
        }
        .background(Color.tDark)
        .onAppear { focused = true }
    }
}
