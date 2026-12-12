import SwiftUI

// MARK: – Filtre par tag des listes de lives
/// Ligne sous le bouton « Tag » des catégories (fb_mxcjo3rd) et du top de
/// l'accueil : tags exigés (✕ pour en retirer un), champ pour en ajouter
/// (séparés par des espaces), puis les tags les plus courants des lives
/// chargés, à toucher pour les ajouter. Twitch exige tous les tags à la
/// fois, sans tenir compte de la casse.
struct TagFilterBar: View {
    @EnvironmentObject private var store: AppStore
    /// Tags exigés.
    let tags: [String]
    /// Lives chargés : leurs tags sont proposés.
    let streams: [TwitchStream]
    @Binding var draft: String
    var focused: FocusState<Bool>.Binding
    /// Nouvelle liste de tags : la vue recharge ses lives.
    let onChange: ([String]) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: TSpace.sm) {
                ForEach(tags, id: \.self) { tag in
                    TChip(title: tag, icon: "xmark", isOn: true) { onChange(tags.filter { $0 != tag }) }
                }
                if tags.count < TagFilter.limit {
                    TextField(store.t("cat_tag_ph"), text: $draft)
                        .font(.tLabel)
                        .foregroundColor(.tText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .focused(focused)
                        .onSubmit { add(draft) }
                        .padding(.horizontal, TSpace.md)
                        .frame(width: 140)
                        .frame(minHeight: 32)
                        .background(Color.tSurface)
                        .cornerRadius(TRadius.chip)
                        .accessibilityLabel(store.t("cat_tag"))
                        .accessibilityHint(store.t("cat_tag_sub"))
                    ForEach(TagFilter.suggestions(from: streams, chosen: tags, typed: draft), id: \.self) { tag in
                        TChip(title: tag, icon: "plus", isOn: false) { add(tag) }
                    }
                }
            }
            .padding(.horizontal, TSpace.lg)
        }
        .padding(.bottom, TSpace.md)
    }

    private func add(_ raw: String) {
        let out = TagFilter.adding(raw, to: tags)
        draft = ""
        onChange(out)
    }
}

enum TagFilter {
    /// Tags exigés au plus, comme sur twitch.tv.
    static let limit = 5

    /// Les tags les plus courants des lives chargés (12 au plus), sans ceux
    /// déjà choisis ; ceux qui commencent par ce qu'on tape, s'il y en a.
    static func suggestions(from streams: [TwitchStream], chosen: [String], typed draft: String) -> [String] {
        let chosen = Set(chosen.map { $0.lowercased() })
        let typed = draft.trimmingCharacters(in: .whitespaces).drop(while: { $0 == "#" }).lowercased()
        var counts: [String: (name: String, n: Int)] = [:]
        for stream in streams {
            for t in stream.tags {
                let k = t.lowercased()
                guard !chosen.contains(k), typed.isEmpty || k.hasPrefix(typed) else { continue }
                counts[k, default: (name: t, n: 0)].n += 1
            }
        }
        return counts.values
            .sorted { $0.n != $1.n ? $0.n > $1.n : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .prefix(12)
            .map(\.name)
    }

    /// Tags tapés ou touchés, ajoutés à `tags` : séparés par des espaces ou
    /// des virgules, « # » enlevé ; lettres et chiffres seulement, 25
    /// caractères au plus (comme sur Twitch). La casse tapée est gardée,
    /// sans doublon ; `limit` au plus.
    static func adding(_ raw: String, to tags: [String]) -> [String] {
        var out = tags
        for word in raw.split(whereSeparator: { $0 == " " || $0 == "," || $0.isNewline }) {
            let v = String(word.drop(while: { $0 == "#" }))
            guard (1...25).contains(v.count), v.allSatisfy({ $0.isLetter || $0.isNumber }),
                  !out.contains(where: { $0.caseInsensitiveCompare(v) == .orderedSame }) else { continue }
            out.append(v)
        }
        return Array(out.prefix(limit))
    }
}
