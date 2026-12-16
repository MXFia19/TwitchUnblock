import SwiftUI
import UIKit
import UserNotifications

// ═══════════════════════════════════════════════════════════════════════════
//  Téléchargement d'une VOD (ou d'un passage) pour la regarder hors ligne :
//  la feuille de choix (menu ⋯ du lecteur) et la ligne de « Mes VODs ».
// ═══════════════════════════════════════════════════════════════════════════

/// « 1:02:03 », ou « 2:03 » sous l'heure.
func dlClock(_ seconds: Double) -> String {
    let t = max(0, Int(seconds.rounded()))
    let h = t / 3600, m = (t % 3600) / 60, s = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

private func dlBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

// MARK: – Choix du passage
struct VodDownloadSheet: View {
    let context: VodDownloadContext

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var quality = ""
    @State private var vodDuration: Double = 0
    @State private var bytesPerSecond: Double? = nil
    @State private var loading = false
    @State private var failed = false
    @State private var start: Double = 0
    @State private var end: Double = 0
    @State private var restore = true
    @State private var withChat = true
    /// Passage tel que l'ont laissé les chapitres ; un curseur ou un
    /// raccourci l'a changé depuis : le prochain chapitre touché repart seul.
    @State private var chapterRange: [Double]? = nil
    /// Espace libre sur l'appareil (nil : inconnu), relu à chaque qualité.
    @State private var freeBytes: Int64? = nil
    /// En données mobiles (NetworkStatus), suivi tant que la feuille est ouverte.
    @State private var onCellular = NetworkStatus.shared.isCellular

    private var qualities: [String] { sortQualities(Array(context.links.keys), variants: context.variants) }

    /// Taille estimée du passage choisi (débit × durée), nil si le débit
    /// est inconnu.
    private var estimatedBytes: Int64? {
        bytesPerSecond.map { Int64($0 * max(0, end - start)) }
    }

    /// Plus assez de place pour le passage choisi : le téléchargement est
    /// refusé (rien n'est dit tant que la taille ou l'espace sont inconnus).
    private var lacksSpace: Bool {
        guard let need = estimatedBytes, let free = freeBytes else { return false }
        return need > free
    }

    /// « Wi-Fi seulement » en données mobiles : refusé aussi.
    private var waitsForWifi: Bool { store.downloadWifiOnly && onCellular }

    /// La qualité préférée (ou la plus proche en dessous), comme à la
    /// lecture, mais 720p au plus et jamais l'audio seul : « Source » (le
    /// réglage par défaut) pèse 2 à 3 fois plus lourd, et un « Audio seul »
    /// choisi une fois dans le lecteur téléchargeait la VOD sans image.
    private var defaultQuality: String {
        let pref = String(min(Int(store.preferredQuality) ?? 720, 720))
        return preferredQualityKey(qualities, pref: pref, variants: context.variants)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(store.t("dl_title")).font(.tSection).foregroundColor(.tText)
                Spacer()
                TIconButton(icon: "xmark") { dismiss() }
            }
            .padding(TSpace.lg)

            Divider().background(Color.tBorder)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(context.title)
                        .font(.tCardTitle).foregroundColor(.tText)
                        .lineLimit(2)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(store.t("quality")).font(.tMeta).foregroundColor(.tMuted)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: TSpace.sm) {
                                ForEach(qualities, id: \.self) { q in
                                    TChip(title: label(q), isOn: q == quality) { quality = q }
                                }
                            }
                        }
                    }

                    if loading {
                        ProgressView().tint(.tPrimary).frame(maxWidth: .infinity)
                    } else if failed {
                        Text(store.t("dl_error")).font(.tMeta).foregroundColor(.tLive)
                    } else if vodDuration >= 20 {
                        chapterControls
                        rangeControls
                        summary
                        Toggle(isOn: $restore) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.t("dl_restore")).font(.tCardTitle).foregroundColor(.tText)
                                Text(store.t("dl_restore_sub"))
                                    .font(.tMeta).foregroundColor(.tMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(.tPrimary)

                        // Une VOD supprimée retrouvée n'a plus de chat.
                        if VodDownloads.hasChat(context.vodId) {
                            Toggle(isOn: $withChat) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(store.t("dl_chat")).font(.tCardTitle).foregroundColor(.tText)
                                    Text(store.t("dl_chat_sub"))
                                        .font(.tMeta).foregroundColor(.tMuted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .tint(.tPrimary)
                        }

                        // Même réglage que Réglages → Lecteur.
                        Toggle(isOn: wifiOnly) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.t("dl_wifi_only")).font(.tCardTitle).foregroundColor(.tText)
                                Text(store.t("dl_wifi_only_sub"))
                                    .font(.tMeta).foregroundColor(.tMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(.tPrimary)

                        // Refus expliqué : pas assez de place, ou pas de Wi-Fi.
                        if let refusal {
                            Label(refusal, systemImage: "exclamationmark.triangle.fill")
                                .font(.tMeta).foregroundColor(.tDanger)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        TPrimaryButton(title: store.t("dl_download"), icon: "arrow.down.circle.fill", fullWidth: true) {
                            guard refusal == nil else { return }
                            VodDownloads.shared.start(context, quality: quality, start: start.rounded(.down),
                                                      end: end.rounded(.up),
                                                      whole: start == 0 && end == vodDuration,
                                                      restoreAudio: restore, withChat: withChat)
                            // Prévenir à la fin du téléchargement.
                            Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) }
                            dismiss()
                        }
                        .disabled(refusal != nil)
                        .opacity(refusal == nil ? 1 : 0.4)
                    }

                    Text(store.t("dl_note").replacingOccurrences(of: "{tab}", with: store.t("tab_library")))
                        .font(.tMeta).foregroundColor(.tMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(TSpace.lg)
            }
        }
        .background(Color.tDark)
        .onAppear { if quality.isEmpty { quality = defaultQuality } }
        .task(id: quality) { await loadInfo() }
        .onReceive(NotificationCenter.default.publisher(for: .tuNetworkChanged)) { _ in
            onCellular = NetworkStatus.shared.isCellular
        }
    }

    /// « Wi-Fi seulement », noté dans le journal comme dans les Réglages.
    private var wifiOnly: Binding<Bool> {
        Binding(get: { store.downloadWifiOnly },
                set: { on in
                    logger.settingChanged("Téléchargements en Wi-Fi seulement", value: on ? "activé" : "désactivé")
                    store.downloadWifiOnly = on
                })
    }

    /// Pourquoi le téléchargement est refusé, nil s'il peut partir.
    private var refusal: String? {
        if waitsForWifi { return store.t("dl_wifi_needed") }
        if lacksSpace, let need = estimatedBytes, let free = freeBytes {
            return store.t("dl_no_space")
                .replacingOccurrences(of: "{s}", with: dlBytes(need))
                .replacingOccurrences(of: "{f}", with: dlBytes(free))
        }
        return nil
    }

    // MARK: Chapitres
    /// Passage de chaque chapitre (changement de jeu) : jusqu'au suivant, le
    /// dernier jusqu'à la fin.
    private var chapterSpans: [(title: String, start: Double, end: Double)] {
        let list = context.chapters.filter { $0.start < vodDuration - 10 }
        return list.indices.map { i in
            (list[i].title, list[i].start.rounded(.down),
             i + 1 < list.count ? list[i + 1].start.rounded(.down) : vodDuration)
        }
    }

    private func inside(_ c: (title: String, start: Double, end: Double)) -> Bool {
        c.start >= start - 1 && c.end <= end + 1
    }

    /// Chapitres de la VOD (fb_mvzd7r2q), cochés quand le passage les couvre.
    @ViewBuilder private var chapterControls: some View {
        let spans = chapterSpans
        if spans.count > 1 {
            VStack(alignment: .leading, spacing: 6) {
                Text(store.t("chapters")).font(.tMeta).foregroundColor(.tMuted)
                ForEach(spans.indices, id: \.self) { i in
                    let on = inside(spans[i])
                    Button { pickChapter(i) } label: {
                        HStack(spacing: TSpace.sm) {
                            Text(dlClock(spans[i].start))
                                .font(.tMeta.monospacedDigit())
                                .foregroundColor(on ? .tPurple : .tMuted)
                                .frame(minWidth: 56, alignment: .leading)
                            Text(spans[i].title)
                                .font(.tCardTitle).foregroundColor(.tText)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(on ? .tPrimary : .tMuted)
                        }
                        .padding(.horizontal, TSpace.md).padding(.vertical, 8)
                        .background(on ? Color.tPrimary.opacity(0.14) : Color.tCard)
                        .cornerRadius(TRadius.control)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                Text(store.t("dl_chapters_sub"))
                    .font(.tMeta).foregroundColor(.tMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Un chapitre touché : seul gardé au premier choix (le passage venait
    /// des curseurs ou des raccourcis) ; ensuite, ajouté avec ceux d'entre
    /// les deux, retiré s'il est au bord du passage, seul gardé s'il est au
    /// milieu. Le passage reste d'un seul tenant, comme sur le site.
    private func pickChapter(_ i: Int) {
        let spans = chapterSpans
        guard spans.indices.contains(i), vodDuration > 0 else { return }
        let c = spans[i]
        let on = spans.map { inside($0) }
        let first = on.firstIndex(of: true), last = on.lastIndex(of: true)
        var s = start, e = end
        if chapterRange != [start, end] || first == nil { s = c.start; e = c.end }
        else if !on[i] { s = min(s, c.start); e = max(e, c.end) }
        else if first == last { return }
        else if i == first { s = spans[i + 1].start }
        else if i == last { e = spans[i - 1].end }
        else { s = c.start; e = c.end }
        if e - s < 10 { e = min(vodDuration, s + 10) }
        start = s
        end = e
        chapterRange = [s, e]
    }

    // MARK: Passage
    /// Au moins 10 s entre le début et la fin : déplacer l'un pousse l'autre.
    @ViewBuilder private var rangeControls: some View {
        timeRow(store.t("dl_start"), value: $start, range: 0 ... vodDuration - 10)
            .onChange(of: start) { s in if end < s + 10 { end = min(vodDuration, s + 10) } }
        timeRow(store.t("dl_end"), value: $end, range: 10 ... vodDuration)
            .onChange(of: end) { e in if start > e - 10 { start = max(0, e - 10) } }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: TSpace.sm) {
                TChip(title: store.t("dl_all"), isOn: start == 0 && end == vodDuration) {
                    start = 0
                    end = vodDuration
                }
                TChip(title: store.t("dl_from_here"), isOn: false) {
                    start = min(context.position, max(0, vodDuration - 10))
                    end = vodDuration
                }
                TChip(title: store.t("dl_ten_min"), isOn: false) {
                    start = min(context.position, max(0, vodDuration - 10))
                    end = min(vodDuration, start + 600)
                }
            }
        }
    }

    private func timeRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: TSpace.md) {
                Text(title).font(.tMeta).foregroundColor(.tMuted)
                Spacer()
                Button(store.t("dl_minus_min")) { value.wrappedValue = max(range.lowerBound, value.wrappedValue - 60) }
                    .font(.tMeta).foregroundColor(.tPrimary)
                Text(dlClock(value.wrappedValue))
                    .font(.tCardTitle.monospacedDigit()).foregroundColor(.tText)
                Button(store.t("dl_plus_min")) { value.wrappedValue = min(range.upperBound, value.wrappedValue + 60) }
                    .font(.tMeta).foregroundColor(.tPrimary)
            }
            .buttonStyle(.plain)
            Slider(value: value, in: range).tint(.tPrimary)
        }
    }

    /// Durée et taille estimée du passage, puis l'espace libre.
    private var summary: some View {
        let length = max(0, end - start)
        let size = estimatedBytes.map { dlBytes($0) } ?? "?"
        return VStack(alignment: .leading, spacing: 2) {
            Text(store.t("dl_summary")
                    .replacingOccurrences(of: "{d}", with: dlClock(length))
                    .replacingOccurrences(of: "{s}", with: size))
                .font(.tCardTitle).foregroundColor(.tText)
            if let free = freeBytes {
                Text(store.t("dl_free_space").replacingOccurrences(of: "{f}", with: dlBytes(free)))
                    .font(.tMeta).foregroundColor(lacksSpace ? .tDanger : .tMuted)
            }
        }
    }

    private func label(_ q: String) -> String { qualityText(q, store.lang, variants: context.variants) }

    /// Durée de la VOD (playlist de la qualité choisie), débit de cette
    /// qualité (annoncé par la playlist principale, sinon estimé d'après la
    /// taille du premier segment) et espace libre.
    private func loadInfo() async {
        guard let link = context.links[quality], let url = URL(string: link) else { return }
        loading = true
        failed = false
        freeBytes = VodDownloads.freeSpace()
        let text = await VodDownloadPlan.fetch(url)
        // Autre qualité choisie entre-temps : c'est sa propre lecture qui compte.
        guard !Task.isCancelled else { return }
        loading = false
        guard let text else { failed = true; return }
        let plan = VodDownloadPlan.make(text, base: url, from: 0, to: 0)
        guard plan.vodDuration >= 20 else { failed = true; return }
        let firstTime = vodDuration == 0
        vodDuration = plan.vodDuration
        if firstTime {
            // Par défaut : de là où l'on en est jusqu'à la fin.
            start = context.position >= 10 ? min(context.position, max(0, vodDuration - 10)) : 0
            end = vodDuration
        } else {
            // Playlist de l'autre qualité un peu plus courte : le début est
            // d'abord ramené dans la nouvelle durée, sinon le passage
            // pouvait faire moins de 10 s, voire commencer après la fin.
            start = min(start, max(0, vodDuration - 10))
            end = min(max(end, start + 10), vodDuration)
        }
        bytesPerSecond = nil
        if let bandwidth = context.variants[quality]?.bandwidth, bandwidth > 0 {
            // BANDWIDTH : bits par seconde.
            bytesPerSecond = Double(bandwidth) / 8
        } else if let first = plan.segments.first, first.duration > 0 {
            var req = URLRequest(url: first.url, timeoutInterval: 8)
            req.httpMethod = "HEAD"
            if let (_, resp) = try? await URLSession.shared.tracedData(for: req),
               let length = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Length"),
               let n = Double(length) {
                bytesPerSecond = n / first.duration
            }
        }
    }
}

// MARK: – Ligne de « Mes VODs »
struct DownloadRow: View {
    let item: VodDownload
    let onPlay: (VodDownload) -> Void

    @EnvironmentObject private var store: AppStore
    @ObservedObject private var downloads = VodDownloads.shared
    @State private var confirmDelete = false
    @State private var exporting = false

    private var detail: String {
        var parts = ["\(dlClock(item.start)) → \(dlClock(item.end))", dlBytes(item.bytes)]
        switch item.state {
        case .paused:
            // Arrêté par « Wi-Fi seulement » : il repartira seul en Wi-Fi.
            parts.append(store.t(item.reason == VodDownloadFailure.wifi ? "dl_waiting_wifi" : "dl_paused"))
        case .failed: parts.append(failure)
        case .downloading:
            if item.total == 0 {
                parts.append(store.t("dl_preparing"))
            } else {
                parts.append("\(Int(item.progress * 100)) %")
                parts.append("\(item.done)/\(item.total)")
            }
        case .done:
            if item.restored > 0 { parts.append(store.t("dl_restored").replacingOccurrences(of: "{d}", with: dlClock(item.restored))) }
            if item.muted > 0 { parts.append(store.t("dl_muted").replacingOccurrences(of: "{d}", with: dlClock(item.muted))) }
        }
        if item.withChat == true {
            parts.append(item.chatCount.map { store.tn("dl_chat_count", $0).replacingOccurrences(of: "{n}", with: "\($0)") }
                         ?? store.t("dl_chat_pending"))
        }
        return parts.joined(separator: " · ")
    }

    /// Pourquoi il s'est arrêté, quand on le sait.
    private var failure: String {
        let reason = item.reason ?? ""
        switch reason {
        case VodDownloadFailure.network: return store.t("dl_failed_network")
        case VodDownloadFailure.space: return store.t("dl_failed_space")
        case VodDownloadFailure.playlist: return store.t("dl_failed_playlist")
        default:
            guard reason.hasPrefix("http:") else { return store.t("dl_failed") }
            return store.t("dl_failed_refused")
                .replacingOccurrences(of: "{c}", with: "HTTP " + String(reason.dropFirst(5)))
        }
    }

    /// Part déjà vue, au bas de la vignette comme sur les autres VODs.
    @ViewBuilder private var watchedBar: some View {
        let watched = item.state == .done ? store.getVodProgress(item.resumeKey) : 0
        if watched > 1, item.duration > 0 {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Color.black.opacity(0.5)
                    Color.tPrimary.frame(width: geo.size.width * min(1, watched / item.duration))
                }
            }
            .frame(height: 3)
        }
    }

    /// Un seul fichier, proposé à la feuille de partage (Fichiers, AirDrop,
    /// VLC…), effacé une fois partagé.
    private func export() {
        exporting = true
        Task { @MainActor in
            let url = await downloads.export(item)
            exporting = false
            guard let url else { return }
            ShareSheet.present(url) { try? FileManager.default.removeItem(at: url) }
        }
    }

    var body: some View {
        HStack(spacing: TSpace.md) {
            HStack(spacing: TSpace.md) {
                ZStack {
                    AsyncImage(url: URL(string: item.thumbnail)) { img in
                        img.resizable().aspectRatio(16/9, contentMode: .fill)
                    } placeholder: {
                        Rectangle().fill(Color.tSurface)
                            .overlay(Image(systemName: "arrow.down.circle")
                                .font(.system(size: 16)).foregroundColor(.tMuted))
                    }
                    if item.state == .done {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 26)).foregroundColor(.white.opacity(0.9))
                            .shadow(radius: 3)
                    }
                }
                .frame(width: 116, height: 65)
                .overlay(alignment: .bottom) { watchedBar }
                .clipped()
                .cornerRadius(TRadius.chip)

                VStack(alignment: .leading, spacing: TSpace.xs) {
                    Text(item.title)
                        .font(.tCardTitle).foregroundColor(.tText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text([item.streamer, item.quality.isEmpty ? ""
                            : qualityText(item.quality, store.lang, variants: item.variants)]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.tMeta).foregroundColor(.tPurple).lineLimit(1)
                    Text(detail)
                        .font(.tMeta).foregroundColor(item.state == .failed ? .tDanger : .tMuted).lineLimit(3)
                    if item.state != .done {
                        ProgressView(value: item.progress).tint(.tPrimary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture { if item.state == .done { onPlay(item) } }

            switch item.state {
            case .downloading:
                TIconButton(icon: "pause.fill") { downloads.pause(item.id) }
            // En pause : « Reprendre » ; en échec : « Réessayer ».
            case .paused:
                TIconButton(icon: "play.fill") { downloads.resume(item.id) }
                    .accessibilityLabel(store.t("dl_resume"))
            case .failed:
                TIconButton(icon: "arrow.clockwise") { downloads.resume(item.id) }
                    .accessibilityLabel(store.t("retry"))
            case .done:
                if exporting {
                    ProgressView().tint(.tPrimary).frame(width: 34, height: 34)
                } else {
                    TIconButton(icon: "square.and.arrow.up") { export() }
                }
            }
            TIconButton(icon: "trash", tint: .tDanger) { confirmDelete = true }
        }
        .padding(.horizontal, TSpace.lg)
        .alert(store.t("dl_delete_confirm"), isPresented: $confirmDelete) {
            Button(store.t("cancel"), role: .cancel) {}
            Button(store.t("erase"), role: .destructive) { downloads.delete(item.id) }
        }
    }
}

// MARK: – Partage
/// Feuille de partage d'iOS pour un fichier (Enregistrer dans Fichiers,
/// AirDrop, ouvrir dans VLC…).
enum ShareSheet {
    @MainActor
    static func present(_ url: URL, completion: @escaping () -> Void) {
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, _, _, _ in completion() }
        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else {
            completion()
            return
        }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        // iPad : la feuille s'ouvre au centre, sans flèche.
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        top.present(sheet, animated: true)
    }
}
