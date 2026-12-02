import SwiftUI

// ═══════════════════════════════════════════════════════════════════════════
//  Feuille ouverte en touchant « ↩ @untel : … » au-dessus d'une réponse.
//
//  Plutôt que de faire défiler le chat jusqu'au message d'origine (souvent
//  déjà parti), elle montre l'historique de la conversation : le message
//  d'origine puis toutes les réponses du fil encore en mémoire, du plus ancien
//  au plus récent, centrée sur la réponse touchée. Message d'origine sorti de
//  la mémoire : sa ligne est refaite d'après une réponse (auteur et texte que
//  Twitch joint à chaque réponse). Toucher un message ouvre sa fiche
//  (MessageSheet) : y répondre, voir la personne.
// ═══════════════════════════════════════════════════════════════════════════

private struct ChatReplyActionKey: EnvironmentKey {
    static let defaultValue: ((ChatMessage) -> Void)? = nil
}

extension EnvironmentValues {
    /// Fourni par la liste du chat : toucher « En réponse à @untel » ouvre
    /// l'historique de la conversation. Absent ailleurs (fiche d'un message,
    /// conversation elle-même) : la ligne reste un simple rappel.
    var chatReplyAction: ((ChatMessage) -> Void)? {
        get { self[ChatReplyActionKey.self] }
        set { self[ChatReplyActionKey.self] = newValue }
    }
}

/// Toucher « En réponse à » : seulement si la liste fournit l'action ; sinon
/// le toucher va à la ligne entière, comme avant.
struct ReplyTapModifier: ViewModifier {
    let action: (() -> Void)?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let action {
            content.contentShape(Rectangle()).onTapGesture(perform: action)
        } else {
            content
        }
    }
}

struct ConversationSheet: View {
    let message: ChatMessage
    @ObservedObject var chat: ChatService
    var style: ChatStyle = .standard
    /// Fiche d'un message de la conversation (répondre, la personne).
    var onOpenMessage: (ChatMessage) -> Void = { _ in }

    @EnvironmentObject private var store: AppStore

    /// Racine du fil : Twitch la donne avec chaque réponse ; à défaut, le
    /// message auquel on répond.
    private var rootId: String { message.threadRootId ?? message.parentMsgId ?? message.id }

    /// Message d'origine absent de la mémoire : auteur et texte repris d'une
    /// réponse qui lui répond directement, sinon de la réponse touchée (quand
    /// son propre parent manque aussi).
    private func missingOrigin(in thread: [ChatMessage]) -> (name: String, body: String?)? {
        guard !thread.contains(where: { $0.id == rootId }) else { return nil }
        if let direct = thread.first(where: { $0.parentMsgId == rootId }), let name = direct.replyTo {
            return (name, direct.replyBody)
        }
        guard let name = message.replyTo,
              !thread.contains(where: { $0.id == message.parentMsgId }) else { return nil }
        return (name, message.replyBody)
    }

    var body: some View {
        let thread = chat.threadMessages(rootId: rootId)
        let origin = missingOrigin(in: thread)
        VStack(spacing: 0) {
            HStack {
                Text(store.t("conversation_title"))
                    .font(.tBody.weight(.semibold)).foregroundColor(.tText)
                Spacer()
                Text("\(thread.count + (origin == nil ? 0 : 1))")
                    .font(.tMeta).foregroundColor(.tMuted)
            }
            .padding(.horizontal, TSpace.lg).padding(.vertical, TSpace.md)
            Divider().background(Color.tBorder)
            GeometryReader { geo in
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if let origin { originRow(origin) }
                            ForEach(thread) { m in
                                ChatMessageRow(message: m, availableWidth: geo.size.width, style: style)
                                    // La réponse d'où l'on vient reste repérable.
                                    .background(m.id == message.id ? Color.tPrimary.opacity(0.12) : Color.clear)
                                    .contentShape(Rectangle())
                                    .onTapGesture { onOpenMessage(m) }
                                    .id(m.id)
                            }
                        }
                        .frame(width: geo.size.width, alignment: .leading)
                        .padding(.vertical, TSpace.xs)
                    }
                    .onAppear { proxy.scrollTo(message.id, anchor: .center) }
                }
            }
        }
        .background(Color.tDark)
    }

    /// Ligne du message d'origine, refaite d'après une réponse.
    private func originRow(_ origin: (name: String, body: String?)) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(store.t("conversation_origin_gone"))
                .font(.tBadge).foregroundColor(.tMuted)
            (Text(origin.name).fontWeight(.bold)
             + Text(origin.body.map { ": \($0)" } ?? ""))
                .font(.system(size: 13)).foregroundColor(.tText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
