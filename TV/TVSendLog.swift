import SwiftUI

// ═══════════════════════════════════════════════════════════════════════════
//  Apple TV : journal envoyé au développeur (Réglages → Journal). L'Apple TV
//  n'a pas de formulaire de signalement : un mot sur ce qui s'est passé, les
//  erreurs récentes (comme un signalement de l'iPhone) et, réglage « Journal
//  détaillé » actif, ses 400 dernières lignes. Même route que les
//  signalements (/api/feedback, plateforme « tvos ») ; la réponse du
//  développeur ne peut pas s'y lire, il répond sur Discord.
// ═══════════════════════════════════════════════════════════════════════════
struct TVSendLogView: View {
    @EnvironmentObject private var session: TVSession
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var appLogger = AppLogger.shared
    @State private var text = ""
    @State private var state = SendState.idle

    enum SendState { case idle, sending, sent, failed }

    private var message: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 36) {
            Text(session.t("tv_send_log")).font(.title2.bold())
            Text(session.t(appLogger.detailed ? "tv_send_log_hint_detailed" : "tv_send_log_hint"))
                .foregroundColor(.secondary)
            TextField(session.t("tv_send_log_ph"), text: $text)
            HStack(spacing: 32) {
                Button(session.t(state == .sending ? "tv_send_log_sending" : "tv_send_log_send")) {
                    Task { await send() }
                }
                .disabled(state == .sending || state == .sent || message.count < 5)
                Button(session.t(state == .sent ? "tv_send_log_close" : "cancel")) { dismiss() }
            }
            switch state {
            case .sent:   Text(session.t("tv_send_log_sent")).foregroundColor(.green)
            case .failed: Text(session.t("tv_send_log_failed")).foregroundColor(.red)
            default:      EmptyView()
            }
        }
        .padding(80)
    }

    private func send() async {
        guard message.count >= 5, let url = URL(string: "\(APIConfig.base)/api/feedback") else { return }
        state = .sending
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Erreurs et alertes récentes, en anglais comme celles de l'iPhone
        // (elles se lisent sur Discord et dans /stats).
        let errors = appLogger.logs.filter { $0.level == .error || $0.level == .warn }.prefix(20).map { e in
            "\(e.timestamp) · \(LogTranslator.category(e.category, .en)) · \(LogTranslator.translate(e.message, .en))"
                + (e.detail.map { " — \(LogTranslator.translate($0, .en))" } ?? "")
                + (e.repeats > 1 ? " ×\(e.repeats)" : "")
        }
        var body: [String: Any] = [
            "kind": "bug",
            "message": String(message.prefix(2000)),
            "platform": "tvos",
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?",
            "info": ["device": Self.deviceModel, "ios": UIDevice.current.systemVersion,
                     "build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?",
                     "lang": session.lang.rawValue],
            "errors": Array(errors),
        ]
        if appLogger.detailed { body["journal"] = appLogger.journalForReport() }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let code = ((try? await URLSession.shared.tracedData(for: req))?.1 as? HTTPURLResponse)?.statusCode ?? 0
        state = code == 200 ? .sent : .failed
        if code == 200 {
            logger.success("FEEDBACK", "Retour envoyé", "Apple TV")
        } else {
            logger.warn("FEEDBACK", "Retour refusé", "HTTP \(code)")
        }
    }

    /// Modèle exact de l'Apple TV (« AppleTV14,1 »).
    private static var deviceModel: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
