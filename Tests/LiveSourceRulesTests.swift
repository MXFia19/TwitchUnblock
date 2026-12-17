import Foundation

// Mêmes cas que tools/sources-check.mjs du site.
@main
enum LiveSourceRulesTests {
    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else { fatalError(message) }
    }

    static func main() {
        let ro: [String: Any] = ["id": "xro", "url": "https://ro.twitchunblock.tech", "country": "RO", "name": "Romania"]
        let twitch = LiveSourceItem(id: "twitch")
        expect(LiveSourceRules.clean([ro]) == [LiveSourceItem(id: "xro", url: "https://ro.twitchunblock.tech", country: "RO", name: "Romania"), twitch],
               "Official Twitch is always there")
        for url in ["https://evil.example", "http://ro.twitchunblock.tech", "https://ro.twitchunblock.tech.evil.example", "https://twitchunblock.tech",
                    "https://a@ro.twitchunblock.tech", "https://ro.twitchunblock.tech/x", "https://ro.twitchunblock.tech:8443",
                    "https://eviltwitchunblock.tech", "https://ro.twitchunblock.tech\n"] {
            var bad = ro
            bad["url"] = url
            expect(LiveSourceRules.clean([bad]) == [twitch], "Refused address: \(url)")
        }
        for id in ["custom", "proxy2", "account", "auto", "eu", "X1", "a", "../x"] {
            var bad = ro
            bad["id"] = id
            expect(LiveSourceRules.clean([bad]) == [twitch], "Refused id: \(id)")
        }
        expect(LiveSourceRules.clean(nil) == nil, "No list")
        expect(LiveSourceRules.clean([Any]()) == nil, "Empty list")
        expect(LiveSourceRules.clean("x") == nil, "Not a list")

        // Enregistré, ordre automatique, sources perso réglées, attendu.
        let cases: [([String], [String], [String], [String])] = [
            ([], ["xro", "bg", "twitch"], [], ["xro", "bg", "twitch"]),
            (["auto"], ["bg", "twitch"], [], ["bg", "twitch"]),
            (["bg", "twitch"], ["xro", "bg", "twitch"], [], ["xro", "bg", "twitch"]),
            (["bg", "twitch"], ["xro", "twitch"], [], ["xro", "twitch"]),
            (["custom", "bg", "twitch"], ["xro", "twitch"], ["custom"], ["custom", "xro", "twitch"]),
            (["custom", "bg", "twitch"], ["bg", "twitch"], [], ["bg", "twitch"]),
            (["twitch", "bg"], ["xro", "bg", "twitch"], [], ["twitch", "xro", "bg"]),
            (["twitch"], ["bg", "twitch"], [], ["twitch", "bg"]),
            (["bg", "xro", "twitch"], ["xro", "xhu", "bg", "twitch"], [], ["bg", "xro", "xhu", "twitch"]),
            (["custom"], ["bg", "twitch"], ["custom"], ["custom", "bg", "twitch"]),
            (["bg", "twitch", "mine"], ["twitch", "bg"], [], ["bg", "twitch"]),
            (["bg", "bg", "nope", "twitch"], ["bg", "twitch"], [], ["bg", "twitch"]),
            (["bg", "twitch"], ["twitch"], [], ["twitch"])
        ]
        for (saved, ids, known, want) in cases {
            let got = LiveSourceRules.complete(saved, ids: ids, known: { known.contains($0) })
            expect(got == want, "\(saved) / \(ids): \(got)")
        }

        let ids = ["xro", "bg", "twitch"]
        expect(LiveSourceRules.toSave(ids, ids: ids) == ["bg", "twitch"], "Automatic order")
        expect(LiveSourceRules.toSave(["custom"] + ids, ids: ids) == ["custom", "bg", "twitch"], "Automatic order behind a personal source")
        expect(LiveSourceRules.toSave(["bg", "twitch"], ids: ["twitch", "bg"]) == ["bg", "twitch", "mine"], "A real choice")
        expect(LiveSourceRules.toSave(["bg", "twitch"], ids: ["bg", "twitch"]) == ["bg", "twitch"], "Same as the automatic order")
        let orders = [ids, ["bg", "xro", "twitch"], ["twitch", "bg", "xro"], ["custom", "twitch", "xro", "bg"]]
        for order in orders {
            let back = LiveSourceRules.complete(LiveSourceRules.toSave(order, ids: ids), ids: ids, known: { _ in true })
            expect(back == order, "Round trip: \(order)")
        }
        print("Live source rules: OK")
    }
}
