import SwiftUI

/// « Mon proxy » n (Réglages → Lecteur, sous Ma source) : un proxy HTTP à soi
/// pour le jeton et les playlists du direct (LiveProxy, source « proxy »,
/// « proxy2 »…). Gardé en quittant les champs ou avec « OK » du clavier ;
/// « Tester le proxy » dit s'il marche, et le dernier résultat (direct ou
/// test : injoignable, identifiants refusés…) s'affiche dessous. Le texte
/// d'explication n'est que sous le premier.
struct LiveProxyRow: View {
    var slot = 1
    @EnvironmentObject private var store: AppStore
    @State private var address = ""
    @State private var user = ""
    @State private var password = ""
    @State private var refused = false
    @State private var testing = false
    @State private var status: LiveProxy.Status? = nil
    @FocusState private var focused: Field?

    private enum Field: Hashable { case address, user, password }

    private var stored: String { store.liveProxies[slot - 1] }
    private var storedUser: String { store.liveProxyUsers[slot - 1] }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(store.liveSourceName(LiveProxy.id(slot))).font(.tCardTitle).foregroundColor(.tText)
            if slot == 1 {
                Text(store.t("src_proxy_sub"))
                    .font(.tMeta).foregroundColor(.tMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField("proxy.example.com:8080", text: $address)
                .font(.tBody).foregroundColor(.tText)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .focused($focused, equals: .address)
                .onSubmit { apply() }
                .padding(.horizontal, TSpace.md)
                .frame(minHeight: 44)
                .background(Color.tSurface)
                .cornerRadius(TRadius.control)
            // Identifiants : seulement pour un proxy saisi ou réglé.
            if !stored.isEmpty || !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                TextField(store.t("src_proxy_user"), text: $user)
                    .font(.tBody).foregroundColor(.tText)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.done)
                    .focused($focused, equals: .user)
                    .onSubmit { apply() }
                    .padding(.horizontal, TSpace.md)
                    .frame(minHeight: 44)
                    .background(Color.tSurface)
                    .cornerRadius(TRadius.control)
                SecureField(store.t("src_proxy_password"), text: $password)
                    .font(.tBody).foregroundColor(.tText)
                    .submitLabel(.done)
                    .focused($focused, equals: .password)
                    .onSubmit { apply() }
                    .padding(.horizontal, TSpace.md)
                    .frame(minHeight: 44)
                    .background(Color.tSurface)
                    .cornerRadius(TRadius.control)
            }
            if !stored.isEmpty {
                Button { test() } label: {
                    HStack(spacing: 6) {
                        if testing { ProgressView().scaleEffect(0.7) }
                        Text(store.t("src_proxy_test"))
                    }
                }
                .font(.tLabel)
                .buttonStyle(.borderless)
                .disabled(testing)
            }
            if refused {
                Text(store.t("src_proxy_bad")).font(.tMeta).foregroundColor(.tDanger)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let status, !stored.isEmpty, !testing {
                Text(store.t(status.messageKey).replacingOccurrences(of: "{c}", with: status.code))
                    .font(.tMeta).foregroundColor(status == .ok ? .tSuccess : .tDanger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            address = stored
            user = storedUser
            password = stored.isEmpty ? "" : LiveProxy.password(slot)
            status = LiveProxy.lastStatus(slot)
        }
        // Gardé en quittant le dernier champ (pas en passant de l'un à l'autre).
        .onChange(of: focused) { field in
            if field == nil { apply() }
        }
        .onDisappear { apply() }
    }

    /// Proxy saisi : gardé si l'adresse est valable (sinon on le dit, et
    /// l'ancien reste). Rien ne se passe si rien n'a changé.
    private func apply() {
        var raw = address, name = user, secret = password
        // Adresse collée avec ses identifiants (« id:mdp@hôte:port »,
        // « hôte:port:id:mdp ») : chacun remis dans son champ.
        if let pasted = LiveProxy.credentialsSplit(raw) {
            (raw, name) = (pasted.address, pasted.user)
            address = raw
            user = name
            // « id@hôte:port » ne contient pas de mot de passe : celui déjà
            // saisi reste, au lieu d'être effacé.
            if !pasted.password.isEmpty {
                secret = pasted.password
                password = secret
            }
        }
        let wanted = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = wanted.isEmpty ? "" : (LiveProxy.normalized(wanted) ?? wanted)
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let storedPassword = stored.isEmpty ? "" : LiveProxy.password(slot)
        guard normalized != stored || name != storedUser || secret != storedPassword else {
            refused = false
            return
        }
        refused = !store.setLiveProxy(wanted, user: name, password: secret, slot: slot)
        guard !refused else { return }
        address = stored
        user = storedUser
        if stored.isEmpty { password = "" }
        // Résultat d'un autre proxy (ou d'autres identifiants) : périmé.
        status = nil
        logger.settingChanged("Mon proxy", value: stored.isEmpty ? "aucun" : LiveProxy.logLabel(slot))
    }

    /// « Tester le proxy » : ce qui est saisi d'abord gardé, puis une petite
    /// demande à Twitch par lui (LiveProxy.check).
    private func test() {
        apply()
        guard !testing, !refused, !stored.isEmpty else { return }
        focused = nil
        testing = true
        status = nil
        Task { @MainActor in
            let result = await LiveProxy.check(slot)
            testing = false
            status = result
        }
    }
}

/// « Ma source » n (Réglages → Lecteur) : un serveur luminous-ttv à soi,
/// comme sur le site (source « custom », « custom2 »…). Gardée en quittant
/// le champ ou avec « OK » ; une adresse refusée est dite, l'ancienne reste.
/// Le texte d'explication n'est que sous la première.
struct CustomSourceRow: View {
    var slot = 1
    @EnvironmentObject private var store: AppStore
    @State private var draft = ""
    @State private var refused = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(store.liveSourceName(customSourceID(slot))).font(.tCardTitle).foregroundColor(.tText)
            if slot == 1 {
                Text(store.t("src_custom_sub"))
                    .font(.tMeta).foregroundColor(.tMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField("https://…", text: $draft)
                .font(.tBody).foregroundColor(.tText)
                .keyboardType(.URL)
                .textContentType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .focused($focused)
                .onSubmit { apply() }
                .padding(.horizontal, TSpace.md)
                .frame(minHeight: 44)
                .background(Color.tSurface)
                .cornerRadius(TRadius.control)
            if refused {
                Text(store.t("src_custom_bad")).font(.tMeta).foregroundColor(.tDanger)
            }
        }
        .onAppear { draft = store.customSources[slot - 1] }
        .onChange(of: focused) { isFocused in
            if !isFocused { apply() }
        }
    }

    /// Ma source saisie : enregistrée si l'adresse est valable (sinon on le
    /// dit, et l'ancienne reste).
    private func apply() {
        refused = !store.setCustomSource(draft, slot: slot)
        guard !refused else { return }
        let saved = store.customSources[slot - 1]
        draft = saved
        logger.settingChanged("Ma source", value: saved.isEmpty ? "aucune" : saved)
    }
}
