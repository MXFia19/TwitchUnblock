import SwiftUI
import UIKit

// ═══════════════════════════════════════════════════════════════════════════
//  Retour (bug, idée, autre) envoyé au Worker, qui le range (base D1) et le
//  transmet sur Discord. Ce qui part est affiché avant l'envoi : le message,
//  les captures jointes, le contact s'il est rempli, le nom joint (compte
//  Twitch si l'interrupteur « Signer » reste allumé, sinon un pseudo
//  facultatif), le modèle d'iPhone, la version d'iOS et de l'app, la langue.
//  Jamais d'identifiant d'installation. Le Worker rend un jeton : la
//  discussion se suit ensuite dans « Mes signalements » (MyFeedbackView).
// ═══════════════════════════════════════════════════════════════════════════

struct FeedbackSheet: View {
    enum Kind: String, CaseIterable, Identifiable {
        case bug, idea, other
        var id: String { rawValue }
        var label: String { "fb_\(rawValue)" }
        var placeholder: String { "fb_ph_\(rawValue)" }
    }

    /// Ce qui se lisait (« live xqc », « vod xqc 2893568220 ») quand le
    /// formulaire a été ouvert depuis le lecteur.
    let context: String?

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var kind: Kind
    @State private var message = ""
    @State private var contact = ""
    /// Nom joint, pour que le développeur reconnaisse qui revient : le compte
    /// Twitch (allumé d'office), sinon un pseudo ; retenus sur l'appareil.
    @AppStorage("fb_sign_twitch") private var signWithTwitch = true
    @AppStorage("fb_pseudo") private var pseudo = ""
    @State private var sending = false
    @State private var failure: String? = nil
    @State private var sent = false
    @State private var followUp = false
    @State private var images: [UIImage] = []
    @State private var showMine = false
    @ObservedObject private var inbox = FeedbackStore.shared
    @FocusState private var messageFocused: Bool

    init(initialKind: Kind = .bug, context: String? = nil) {
        self.context = context
        _kind = State(initialValue: initialKind)
    }

    private var trimmed: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Compte Twitch connecté, proposé pour signer.
    private var signLogin: String? {
        guard store.twitchToken != nil || store.twitchWebToken != nil,
              let login = store.twitchLogin, !login.isEmpty else { return nil }
        return login
    }

    /// Nom joint : le compte Twitch si l'interrupteur est allumé, sinon le pseudo écrit.
    private var signedName: (value: String, source: String)? {
        if let login = signLogin { return signWithTwitch ? (login, "twitch") : nil }
        let p = pseudo.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return p.isEmpty ? nil : (p, "pseudo")
    }

    /// Infos techniques jointes : de quoi reproduire un bug, rien de plus.
    private var info: [String: String] {
        var sys = utsname()
        uname(&sys)
        var machine = sys.machine
        let model = withUnsafeBytes(of: &machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        var out: [String: String] = [
            "device": model,
            "ios": UIDevice.current.systemVersion,
            "build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?",
            "lang": store.lang.rawValue,
        ]
        if let context, !context.isEmpty { out["watching"] = context }
        // App lancée dans une autre (LiveContainer…) : écran verrouillé et
        // Dynamic Island ouvrent l'hôte, PiP limité — à savoir pour comprendre.
        if let host = HostEnvironment.hostName { out["host"] = host }
        return out
    }

    /// Erreurs et alertes récentes du journal (20 au plus), jointes au retour :
    /// le bug arrive avec sa trace (dite dans le résumé ci-dessous). Avec les
    /// pauses pub vues (« PUB », simples infos) : une image figée sur l'encart
    /// violet de Twitch s'y reconnaît (fb_mwee5bt4, « je ne vois qu'une
    /// image », sans rien d'autre au journal).
    /// En anglais, quelle que soit la langue de l'app (demande du 12/11) :
    /// le journal est écrit en français, LogTranslator le traduit ; les
    /// signalements se lisent en anglais (Discord, /stats).
    private var recentErrors: [String] {
        AppLogger.shared.logs.filter { $0.level == .error || $0.level == .warn || $0.category == "PUB" }.prefix(20).map { e in
            "\(e.timestamp) · \(LogTranslator.category(e.category, .en)) · \(LogTranslator.translate(e.message, .en))"
                + (e.detail.map { " — \(LogTranslator.translate($0, .en))" } ?? "")
                + (e.repeats > 1 ? " ×\(e.repeats)" : "")
        }
    }

    private var infoSummary: String {
        let i = info
        var base = "\(i["device"] ?? "?") · iOS \(i["ios"] ?? "?") · \(UsageService.shared.appVersion) (\(i["build"] ?? "?")) · \(i["lang"] ?? "")"
        if let watching = i["watching"] { base += " · " + watching }
        let errors = recentErrors.count
        if errors > 0 { base += " · " + store.t("fb_errors_attached").replacingOccurrences(of: "{n}", with: "\(errors)") }
        if AppLogger.shared.detailed {
            let lines = min(400, AppLogger.shared.logs.count + AppLogger.shared.traceLogs.count)
            base += " · " + store.t("fb_journal_attached").replacingOccurrences(of: "{n}", with: "\(lines)")
        }
        return base
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(store.t("feedback"))
                    .font(.tSection).foregroundColor(.tText)
                    .lineLimit(2)
                Spacer(minLength: TSpace.sm)
                // Retours déjà envoyés : réponses et état.
                if !inbox.reports.isEmpty {
                    Button { showMine = true } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "tray.full.fill").font(.system(size: 13, weight: .semibold))
                            Text(store.t("fb_mine")).font(.tLabel).lineLimit(1)
                            if inbox.unreadCount > 0 {
                                Text("\(inbox.unreadCount)")
                                    .font(.system(size: 11, weight: .heavy))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 18)
                                    .background(Color.tLive).clipShape(Capsule())
                            }
                        }
                        .foregroundColor(.tPrimary)
                        .padding(.horizontal, 10).frame(minHeight: 32)
                        .background(Color.tPrimary.opacity(0.12))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                TIconButton(icon: "xmark") { dismiss() }
            }
            .padding(TSpace.lg)

            ScrollView {
                VStack(alignment: .leading, spacing: TSpace.md) {
                    Picker("", selection: $kind) {
                        ForEach(Kind.allCases) { k in Text(store.t(k.label)).tag(k) }
                    }
                    .pickerStyle(.segmented)

                    ZStack(alignment: .topLeading) {
                        if message.isEmpty {
                            Text(store.t(kind.placeholder))
                                .font(.tBody).foregroundColor(.tMuted)
                                .padding(.horizontal, 13).padding(.vertical, 12)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: $message)
                            .font(.tBody).foregroundColor(.tText)
                            .scrollContentBackground(.hidden)
                            .focused($messageFocused)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .onChange(of: message) { v in
                                if v.count > 2000 { message = String(v.prefix(2000)) }
                            }
                    }
                    .frame(minHeight: 150)
                    .background(Color.tSurface)
                    .cornerRadius(TRadius.control)

                    // Captures d'écran : 3 au plus, réduites avant l'envoi.
                    FeedbackPhotoPicker(images: $images)

                    if let login = signLogin {
                        Toggle(isOn: $signWithTwitch) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.t("fb_sign")).font(.tBody).foregroundColor(.tText)
                                Text(store.t("fb_sign_sub").replacingOccurrences(of: "{login}", with: login))
                                    .font(.tMeta).foregroundColor(.tMuted)
                            }
                        }
                        .tint(.tPrimary)
                        .padding(.horizontal, TSpace.md)
                        .padding(.vertical, TSpace.sm)
                        .frame(minHeight: 44)
                        .background(Color.tSurface)
                        .cornerRadius(TRadius.control)
                    } else {
                        TextField(store.t("fb_name_ph"), text: $pseudo)
                            .font(.tBody).foregroundColor(.tText)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .padding(.horizontal, TSpace.md)
                            .frame(minHeight: 44)
                            .background(Color.tSurface)
                            .cornerRadius(TRadius.control)
                            .onChange(of: pseudo) { v in
                                if v.count > 30 { pseudo = String(v.prefix(30)) }
                            }
                    }

                    TextField(store.t("fb_contact_ph"), text: $contact)
                        .font(.tBody).foregroundColor(.tText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .padding(.horizontal, TSpace.md)
                        .frame(minHeight: 44)
                        .background(Color.tSurface)
                        .cornerRadius(TRadius.control)
                        .onChange(of: contact) { v in
                            if v.count > 100 { contact = String(v.prefix(100)) }
                        }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.t("fb_info")).font(.tMeta).foregroundColor(.tMuted)
                        Text(infoSummary).font(.tMeta).foregroundColor(.tText.opacity(0.75))
                    }

                    if let failure {
                        Text(failure).font(.tMeta).foregroundColor(.tDanger)
                    }

                    if sent {
                        Label(store.t(followUp ? "fb_thanks_follow" : "fb_thanks"), systemImage: "checkmark.circle.fill")
                            .font(.tLabel).foregroundColor(.tSuccess)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Button { Task { await send() } } label: {
                            HStack(spacing: TSpace.sm) {
                                if sending {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "paperplane.fill").font(.system(size: 13, weight: .bold))
                                    Text(store.t("fb_send")).font(.tLabel)
                                }
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .background(trimmed.count >= 5 ? Color.tPrimary : Color.tMuted.opacity(0.5))
                            .cornerRadius(TRadius.control)
                        }
                        .buttonStyle(.plain)
                        .disabled(sending || trimmed.count < 5)
                    }
                }
                .padding(.horizontal, TSpace.lg)
                .padding(.bottom, TSpace.xl)
            }
        }
        .background(Color.tDark.ignoresSafeArea())
        .onAppear { messageFocused = true }
        .task {
            // Retours signés ailleurs avec le compte : le bouton « Mes
            // signalements » apparaît s'il y en a.
            await inbox.recoverFromAccount(token: store.twitchToken, userId: store.twitchUserId)
            await inbox.refresh()
        }
        .sheet(isPresented: $showMine) {
            NavigationStack { MyFeedbackList() }
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }

    private func send() async {
        guard trimmed.count >= 5, let url = URL(string: "\(APIConfig.base)/api/feedback") else { return }
        sending = true
        failure = nil
        defer { sending = false }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [
            "kind": kind.rawValue,
            "message": trimmed,
            "contact": contact.trimmingCharacters(in: .whitespacesAndNewlines),
            "platform": "ios",
            "version": UsageService.shared.appVersion,
            "info": info,
            "errors": recentErrors,
            "photos": images.compactMap { $0.feedbackJPEG()?.base64EncodedString() },
        ]
        if let name = signedName {
            body["name"] = name.value
            body["nameSource"] = name.source
            // Signé avec le compte : son jeton OAuth part avec (jamais la
            // session web), le Worker vérifie le login et rattache le retour
            // au compte — retrouvé après une réinstallation, ou ailleurs.
            if name.source == "twitch", let token = store.twitchToken, !token.isEmpty {
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
        }
        // Réglage « Journal détaillé » actif : ses 400 dernières lignes (dit
        // dans le résumé ci-dessous, avant l'envoi).
        if AppLogger.shared.detailed {
            body["journal"] = AppLogger.shared.journalForReport()
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, resp) = try await URLSession.shared.tracedData(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else {
                failure = store.t(code == 429 ? "fb_too_many" : "fb_failed")
                logger.warn("FEEDBACK", "Retour refusé", "HTTP \(code)")
                return
            }
            // Jeton du retour : la discussion se suit dans « Mes signalements ».
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let id = json["id"] as? String, let token = json["token"] as? String {
                inbox.add(id: id, token: token, kind: kind.rawValue, text: trimmed)
                followUp = true
            }
            logger.success("FEEDBACK", "Retour envoyé", kind.rawValue)
            withAnimation { sent = true }
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            dismiss()
        } catch {
            failure = store.t("fb_failed")
            logger.warn("FEEDBACK", "Envoi impossible", error.localizedDescription)
        }
    }
}
