import Foundation

/// A stitched break, in the broadcast's program-date-time clock.
struct AdBreak: Equatable {
    let id: String
    let start: Date
    let end: Date
    /// X-TV-TWITCH-AD-ROLL-TYPE : « pre » (pré-roll de Twitch à l'ouverture),
    /// « mid » (pause de la chaîne, lancée par le streamer ou son planning),
    /// vide si la playlist ne le dit pas (flux du compte réécrit, titres).
    var roll: String = ""
    /// Fin prévue du bloc entier (X-TV-TWITCH-AD-POD-*) : Twitch n'annonce
    /// chaque pub qu'à son début, le compte à rebours repartait à chacune.
    /// Pour l'affichage seulement ; le filtrage s'en tient à `end`.
    var podEnd: Date? = nil
    var countdownEnd: Date { max(end, podEnd ?? end) }

    /// Bloc de pubs qui se suivent (1 s de jeu : dates arrondies), sous
    /// l'identifiant de la première ; nil si `next` commence après un trou.
    func merged(with next: AdBreak) -> AdBreak? {
        guard next.start <= end.addingTimeInterval(1) else { return nil }
        return AdBreak(id: id, start: start, end: max(end, next.end), roll: roll.isEmpty ? next.roll : roll,
                       podEnd: max(countdownEnd, next.countdownEnd))
    }
}

/// Twitch-specific classification, independent of AVPlayer. Recognizes the same
/// markers as Streamlink's Twitch plugin (class, ID prefix and EXTINF title).
/// Overlay ads such as twitch-maf-ad are deliberately not treated as media ads.
struct TwitchAdPlaylist {
    static let adClass = "twitch-stitched-ad"
    static let maxAdLength: TimeInterval = 200

    struct Segment {
        let line: Int
        let duration: TimeInterval
        var start: Date?
        let title: String
        var ad = false
        var end: Date? { start?.addingTimeInterval(duration) }
    }

    let lines: [String]
    let segments: [Segment]
    let breaks: [AdBreak]

    static func isAd(className: String?, id: String?) -> Bool {
        className == adClass || (id?.hasPrefix("stitched-ad-") ?? false)
    }

    /// Type de pause d'après X-TV-TWITCH-AD-ROLL-TYPE (PREROLL, MIDROLL).
    static func roll(_ value: String?) -> String {
        switch value?.uppercased() {
        case "PREROLL": return "pre"
        case "MIDROLL": return "mid"
        default: return ""
        }
    }

    static func attribute(_ line: String, _ name: String) -> String? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        // A quoted client attribute can contain commas and text such as
        // DURATION=180. Only split at actual attribute boundaries.
        var quoted = false
        let fields = line[line.index(after: colon)...].split(omittingEmptySubsequences: false) { character in
            if character == "\"" { quoted.toggle() }
            return character == "," && !quoted
        }
        guard !quoted, let field = fields.first(where: { $0.hasPrefix(name + "=") }) else { return nil }
        var value = field.dropFirst(name.count + 1)
        if value.hasPrefix("\"") { value = value.dropFirst().dropLast() }
        return String(value)
    }

    init(_ text: String) {
        lines = text.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        func date(_ value: String) -> Date? { precise.date(from: value) ?? plain.date(from: value) }
        func number(_ value: String?) -> Double? {
            guard let value, let n = Double(value), n.isFinite, n >= 0 else { return nil }
            return n
        }

        // Date-range updates may follow their segments, or split their start
        // and end across two tags with the same ID. Read all of them first.
        var attributes: [String: [String: String]] = [:]
        for line in lines where line.hasPrefix("#EXT-X-DATERANGE:") {
            guard let id = Self.attribute(line, "ID") else { continue }
            for key in ["CLASS", "START-DATE", "END-DATE", "DURATION", "PLANNED-DURATION", "END-ON-NEXT",
                        "X-TV-TWITCH-AD-ROLL-TYPE", "X-TV-TWITCH-AD-POD-LENGTH", "X-TV-TWITCH-AD-POD-POSITION"] {
                if let value = Self.attribute(line, key) { attributes[id, default: [:]][key] = value }
            }
        }
        var ranges: [AdBreak] = []
        for (id, values) in attributes where Self.isAd(className: values["CLASS"], id: id) {
            guard let start = values["START-DATE"].flatMap(date) else { continue }
            var followingStart: Date?
            if values["END-ON-NEXT"] == "YES" {
                // RFC 8216: the earliest later range with the same CLASS
                // supplies the end, regardless of tag order or planned length.
                guard let className = values["CLASS"], values["DURATION"] == nil,
                      values["END-DATE"] == nil else { continue }
                followingStart = attributes.values.filter { $0["CLASS"] == className }
                    .compactMap { $0["START-DATE"].flatMap(date) }
                    .filter { $0 > start }.min()
            }
            let duration = number(values["DURATION"]) ?? number(values["PLANNED-DURATION"])
            let end = followingStart ?? values["END-DATE"].flatMap(date)
                ?? start.addingTimeInterval(duration ?? Self.maxAdLength)
            let capped = min(end, start.addingTimeInterval(Self.maxAdLength))
            if capped > start {
                // Pubs restantes du bloc, supposées de la durée de celle-ci.
                var podEnd: Date?
                if let length = number(values["X-TV-TWITCH-AD-POD-LENGTH"]),
                   let position = number(values["X-TV-TWITCH-AD-POD-POSITION"]), length > position {
                    podEnd = start.addingTimeInterval(min((length - position) * capped.timeIntervalSince(start),
                                                          Self.maxAdLength))
                }
                ranges.append(AdBreak(id: id, start: start, end: capped,
                                      roll: Self.roll(values["X-TV-TWITCH-AD-ROLL-TYPE"]), podEnd: podEnd))
            }
        }

        var parsed: [Segment] = []
        var nextDate: Date?
        var duration: Double?
        var title = ""
        var epochStart = 0
        for (index, line) in lines.enumerated() {
            if line == "#EXT-X-DISCONTINUITY" {
                // Decoder timestamps reset; the program-date-time clock does
                // not. Keep extrapolating until an explicit date overrides it.
                epochStart = parsed.count
            } else if line.hasPrefix("#EXT-X-PROGRAM-DATE-TIME:") {
                nextDate = date(String(line.dropFirst("#EXT-X-PROGRAM-DATE-TIME:".count)))
                // HLS permits the first timestamp to occur after earlier
                // segments. Extrapolate backwards, but never across a reset.
                if var cursor = nextDate {
                    for i in (epochStart..<parsed.count).reversed() {
                        if parsed[i].start != nil { break }
                        cursor = cursor.addingTimeInterval(-parsed[i].duration)
                        parsed[i].start = cursor
                    }
                }
            } else if line.hasPrefix("#EXTINF:") {
                let fields = line.dropFirst(8).split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
                duration = number(fields.first.map(String.init))
                title = fields.count > 1 ? String(fields[1]) : ""
            } else if !line.isEmpty, !line.hasPrefix("#"), let length = duration {
                parsed.append(Segment(line: index, duration: length, start: nextDate, title: title))
                nextDate = nextDate?.addingTimeInterval(length)
                duration = nil
                title = ""
            }
        }
        for i in parsed.indices {
            let segment = parsed[i]
            let titledAd = segment.title.contains("Amazon")
            parsed[i].ad = titledAd || ranges.contains { range in
                guard let start = segment.start, let end = segment.end else { return false }
                return start < range.end && end > range.start
            }
            if titledAd, let start = segment.start, let end = segment.end {
                ranges.append(AdBreak(id: "tu-title-\(start.timeIntervalSince1970)", start: start, end: end))
            }
        }
        segments = parsed
        breaks = ranges.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    /// Keep duration, sequence numbers, encryption IVs, byte ranges and fMP4
    /// map/discontinuity transitions intact. GAP means unavailable media, not a
    /// shorter broadcast. It also gives an all-ad playlist a valid timeline.
    func filteringAds() -> String {
        let ads = Set(segments.filter(\.ad).map(\.line))
        guard !ads.isEmpty else { return lines.joined(separator: "\n") }
        var out: [String] = []
        var gap = false
        var hasVersion = false
        for (index, line) in lines.enumerated() {
            if line.hasPrefix("#EXT-X-VERSION:") {
                hasVersion = true
                out.append("#EXT-X-VERSION:\(max(8, Int(line.dropFirst(15)) ?? 8))")
                continue
            }
            if line == "#EXT-X-GAP" { gap = true }
            if ads.contains(index), !gap { out.append("#EXT-X-GAP") }
            out.append(line)
            if !line.isEmpty, !line.hasPrefix("#") { gap = false }
        }
        if !hasVersion { out.insert("#EXT-X-VERSION:8", at: min(1, out.count)) }
        return out.joined(separator: "\n")
    }

    /// VOD : segments de pub retirés pour de bon (fb_mxsa8iie : des pubs
    /// cousues dans chaque VOD, vu au Japon). Une VOD n'a pas de bord à
    /// attendre : sans eux, la lecture va de l'émission à l'émission, et les
    /// minutes du chat, des chapitres et de la reprise restent celles de la
    /// VOD. Leurs DATERANGE partent aussi (plus de son coupé ni de compte à
    /// rebours). Un #EXT-X-MAP ou #EXT-X-KEY qui ne sert qu'à des pubs part
    /// avec elles ; deux #EXT-X-DISCONTINUITY de suite n'en font plus qu'une.
    /// nil si aucun segment n'est reconnu comme pub.
    func removingAds() -> String? {
        let ads = Set(segments.filter(\.ad).map(\.line))
        guard !ads.isEmpty, ads.count < segments.count else { return nil }
        let perSegment = ["#EXTINF:", "#EXT-X-BYTERANGE:", "#EXT-X-PROGRAM-DATE-TIME:", "#EXT-X-GAP", "#EXT-X-BITRATE:"]
        var drop = Set<Int>()
        var previous = -1
        for segment in segments {
            if ads.contains(segment.line) {
                drop.insert(segment.line)
                for i in (previous + 1)..<segment.line where perSegment.contains(where: { lines[i].hasPrefix($0) }) {
                    drop.insert(i)
                }
            }
            previous = segment.line
        }
        for (i, line) in lines.enumerated() where line.hasPrefix("#EXT-X-DATERANGE:") {
            if Self.isAd(className: Self.attribute(line, "CLASS"), id: Self.attribute(line, "ID")) { drop.insert(i) }
        }
        for tag in ["#EXT-X-MAP:", "#EXT-X-KEY:"] {
            let at = lines.indices.filter { lines[$0].hasPrefix(tag) }
            for (n, start) in at.enumerated() {
                let end = n + 1 < at.count ? at[n + 1] : lines.count
                let scoped = segments.filter { $0.line > start && $0.line < end }
                if !scoped.isEmpty, scoped.allSatisfy({ ads.contains($0.line) }) { drop.insert(start) }
            }
        }
        var out: [String] = []
        for (i, line) in lines.enumerated() where !drop.contains(i) {
            if line == "#EXT-X-DISCONTINUITY", out.last == "#EXT-X-DISCONTINUITY" { continue }
            out.append(line)
        }
        return out.joined(separator: "\n")
    }

    func adWait(window: TimeInterval) -> TimeInterval {
        guard let edge = segments.last?.end else {
            // A title still identifies an ad without timestamps. Never claim
            // that such a playlist is clean when deciding to switch back.
            return segments.contains(where: \.ad) ? Self.maxAdLength + window : 0
        }
        guard let end = breaks.map(\.end).max() else { return 0 }
        return max(0, end.addingTimeInterval(window).timeIntervalSince(edge))
    }

    /// While GAPs stall playback, currentDate can stay on the last clean frame
    /// (or be nil during preroll). Only report a break once the buffer has run
    /// out next to it; never interrupt clean content that is still buffered.
    func waitingBreak(after date: Date?, knownBreaks: [AdBreak] = []) -> AdBreak? {
        guard let last = segments.last, last.ad, let edge = last.end else { return nil }
        let tail = segments.reversed().prefix { $0.ad }
        guard let first = tail.last, let start = first.start else { return nil }
        var blocks: [AdBreak] = []
        // Title-only markers describe individual segments. The monitor keeps
        // earlier markers after they leave the window, so a held clean frame
        // can still be associated with the same continuous break.
        for next in (breaks + knownBreaks).sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            if let block = blocks.last?.merged(with: next) {
                blocks[blocks.count - 1] = block
            } else {
                blocks.append(next)
            }
        }
        let brk = blocks.first { $0.start < edge && $0.end >= edge }
            ?? AdBreak(id: "tu-wait-\(start.timeIntervalSince1970)", start: start, end: edge)
        if let date {
            guard date >= brk.start.addingTimeInterval(-max(1, first.duration)), date <= edge else { return nil }
        } else if segments.contains(where: { !$0.ad }) {
            return nil
        }
        return brk
    }
}

/// URL routing and rewriting shared by the resource loader and fixture tests.
enum LivePlaylistRewriter {
    static let scheme = "tulive"
    static let bufferedScheme = "tulivebuffered"

    static func isWrapped(_ url: URL) -> Bool {
        url.scheme == scheme || url.scheme == bufferedScheme
    }

    /// Adresse dont le chemin ne finit pas par « .m3u8 » (second relais, source « bg », et
    /// Worker de secours : `…/api/proxy?url=…` pour toutes les qualités ;
    /// sources perso) : un morceau `/__tu<empreinte>.m3u8` est ajouté au
    /// chemin de l'adresse emballée. Chaque qualité a alors un chemin à elle,
    /// terminé par .m3u8, comme les adresses de Twitch. Le même chemin pour
    /// toutes, sans extension, faisait geler iOS au changement de qualité :
    /// services média bloqués 16 s puis redémarrés (-11819), avec le relais
    /// seulement, jamais avec Twitch officiel (fb_mx68b5n8, essai du 02/12).
    /// `unwrap` le retire : le relais reçoit l'adresse d'origine. Même
    /// marqueur pour les VODs à passages coupés (VodUnmuteLoader,
    /// `tuunmute://…/api/proxy?url=…` du Worker) : même gel chez Dani974 sur
    /// les VODs récentes à passages coupés, rien sur une VOD lue en https.
    static let marker = "/__tu"

    static func wrap(_ link: String, lowLatency: Bool) -> String {
        guard let url = URL(string: link) else { return link }
        let plain = unwrap(url).absoluteString
        guard plain.hasPrefix("https://") else { return link }
        return (lowLatency ? scheme : bufferedScheme) + "://" + markPath(plain).dropFirst(8)
    }

    static func unwrap(_ url: URL) -> URL {
        guard isWrapped(url), let s = url.scheme else { return url }
        return URL(string: unmarkPath("https://" + url.absoluteString.dropFirst(s.count + 3))) ?? url
    }

    /// Adresse https dont le chemin (avant « ? » ou « # ») ne finit pas par
    /// .m3u8 : morceau `/__tu<empreinte>.m3u8` ajouté, propre à l'adresse
    /// entière (paramètres compris), donc à chaque qualité. Sinon telle quelle.
    static func markPath(_ plain: String) -> String {
        let end = plain.firstIndex(where: { $0 == "?" || $0 == "#" }) ?? plain.endIndex
        var path = String(plain[..<end])
        guard !path.lowercased().hasSuffix(".m3u8") else { return plain }
        if path.hasSuffix("/") { path.removeLast() }
        return path + "\(marker)\(digest(plain)).m3u8" + plain[end...]
    }

    /// markPath défait : l'adresse d'origine, à demander au serveur.
    static func unmarkPath(_ marked: String) -> String {
        var plain = marked
        if let r = plain.range(of: #"/__tu[0-9a-f]{8}\.m3u8(?=$|[?#])"#, options: .regularExpression) {
            plain.removeSubrange(r)
        }
        return plain
    }

    /// Playlist demandée au proxy d'un Worker (`…/api/proxy?url=<https…>`) :
    /// son adresse d'origine, sur le CDN ; nil pour toute autre adresse.
    static func proxiedTarget(_ url: URL) -> URL? {
        guard url.path.hasSuffix("/api/proxy"),
              let inner = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                  .queryItems?.first(where: { $0.name == "url" })?.value,
              let target = URL(string: inner), target.scheme == "https" else { return nil }
        return target
    }

    /// Empreinte courte et stable d'une adresse (FNV-1a, 8 chiffres
    /// hexadécimaux) : la même adresse donne toujours le même chemin.
    private static func digest(_ text: String) -> String {
        var hash: UInt32 = 2_166_136_261
        for byte in text.utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 8 - hex.count) + hex
    }

    /// Adresses d'une liste réécrite qui repassent par le chargeur (variantes
    /// et rendus d'une maîtresse), remises en https comme le fait le
    /// chargeur à leur lecture : mêmes textes, mêmes clés.
    static func wrappedChildren(in rewritten: String) -> [URL] {
        var out: [URL] = []
        for raw in rewritten.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            var candidate: String?
            if !line.isEmpty, !line.hasPrefix("#") {
                candidate = line
            } else if let r = line.range(of: #"(?<=URI=")[^"]+"#, options: .regularExpression) {
                candidate = String(line[r])
            }
            guard let candidate, let url = URL(string: candidate), isWrapped(url) else { continue }
            out.append(unwrap(url))
        }
        return out
    }

    static func rewrite(_ text: String, base: URL, lowLatency: Bool) -> String {
        let playlist = TwitchAdPlaylist(text)
        let isMaster = text.contains("#EXT-X-STREAM-INF:") || text.contains("#EXT-X-MEDIA:")
        var out: [String] = []
        var nextIsVariant = false
        for line in playlist.filteringAds().components(separatedBy: "\n") {
            if line.hasPrefix("#EXT-X-TWITCH-PREFETCH") { continue }
            if line.hasPrefix("#EXT-X-STREAM-INF:") { nextIsVariant = true }
            if line.hasPrefix("#"),
               let r = line.range(of: #"(?<=[:,])URI="[^"]+""#, options: .regularExpression) {
                let value = String(line[r].dropFirst(5).dropLast())
                if let absolute = URL(string: value, relativeTo: base)?.absoluteURL.absoluteString {
                    // Alternate audio/video playlists must also be filtered.
                    // Keys and init segments must remain ordinary CDN URLs.
                    let child = line.hasPrefix("#EXT-X-MEDIA:") || line.hasPrefix("#EXT-X-I-FRAME-STREAM-INF:")
                    let uri = child ? wrap(absolute, lowLatency: lowLatency) : absolute
                    out.append(line.replacingCharacters(in: r, with: "URI=\"\(uri)\""))
                    continue
                }
            }
            if !line.isEmpty, !line.hasPrefix("#"),
               let absolute = URL(string: line, relativeTo: base)?.absoluteURL.absoluteString {
                out.append(nextIsVariant ? wrap(absolute, lowLatency: lowLatency) : absolute)
                nextIsVariant = false
            } else {
                out.append(line)
            }
        }
        if lowLatency, !isMaster, let longest = playlist.segments.map(\.duration).max(),
           longest > 0, longest < Double(Int.max) {
            let target = max(1, Int(longest.rounded()))
            out = out.map { $0.hasPrefix("#EXT-X-TARGETDURATION:") ? "#EXT-X-TARGETDURATION:\(target)" : $0 }
        }
        return out.joined(separator: "\n")
    }
}
