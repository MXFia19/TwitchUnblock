# Tests

Checks that need no Twitch account and no network. CI runs each one on its own when the code it covers changes; the full app builds (`build.yml`, `build-tvos.yml`) stay the compilation checks.

| Check | Run it | Workflow |
|---|---|---|
| VOD silence probe | `sh tools/test-vod-silence.sh` | `test-vod-silence.yml` |
| Live playlists (parser, ad filtering), live source list rules | `sh tools/test-live-playlists.sh` | `test-live-playlists.yml` |
| Proxy session token (never sent to another server, redirects included) | `sh tools/test-proxy-token.sh` | `test-proxy-token.yml` |
| Stream without ads during a break (switch, return, ads on every source) | `sh tools/test-ad-backup.sh` | `test-ad-backup.yml` |
| Native playback (AVPlayer, macOS) | manual | `test-native-playback.yml`: see [NativePlayback](NativePlayback/README.md) |
| Playback geometry (iPhone simulator) | manual | `test-ios-playback.yml` |

Swift 5.9 or newer, on macOS.

## VOD silence probe

Compiles `Sources/Services/VodSilence.swift` with `VodSilenceTests.swift`:
- TS and fMP4 segments built in the test (silent 6-byte frames, sound, Twitch's 5-sample fMP4 fragments, partial reads, two-track fMP4);
- the 10/50/90 % segment choice around muted parts;
- 300 rounds of randomly damaged bytes (no crash, no endless loop).

The website's copy of the probe has its own checks: `node tools/silence-check.mjs` in the web repo.

## Proxy session token

Compiles `Sources/Services/ProxyToken.swift` with `ProxyTokenTests.swift` and `ProxyTokenSupport.swift` (stand-ins for the app's constants and logged requests). `ProxyTokenServer.py` starts two local servers, "home" (the personal Worker) and "elsewhere", which records everything it receives. Needs `python3`.
- which addresses get the token: our servers and the personal Worker only, each with its own; lookalike hosts, plain `http`, other paths never;
- redirects: a token sent to one server never reaches another, and a token received through a redirect to another server isn't kept;
- playback: a playlist whose address carries the token is read by the app, not by AVPlayer, which follows any redirect (the script also refuses an `AVPlayerItem(url:)` outside `VodUnmute.swift`).

## Stream without ads during a break

Compiles `Sources/Services/AdBackup.swift` with `AdBackupTests.swift` and `AdBackupSupport.swift` (stand-ins for the app's models and log), on a simulated clock:
- the order of the streams tried, the return to the usual source, and how long the stay lasts when ads come back to back;
- ads on every source at once: sessions already open are read again, and the first free one is taken;
- streams that can't be reached or fail, a paused player, the setting turned off, a closed player.

It covers the decisions, not AVPlayer itself. The iPhone's main player shares the search (`AdFreeFinder`) but has its own switch in `MainTabView`.

## Live playlists

The fixtures exercise the production parser and rewriter. CI also typechecks the loader and monitor against the real AVFoundation and Combine on macOS. It runs when the parser, loader, monitor, their tests, the script or the workflow change.

<details>
<summary><b>How ads are filtered</b></summary>

The ad markers follow [Streamlink's Twitch plugin](https://github.com/streamlink/streamlink/blob/master/src/streamlink/plugins/twitch.py): `twitch-stitched-ad` classes, `stitched-ad-` IDs, and `Amazon` EXTINF titles. The Swift implementation uses HLS `EXT-X-GAP` instead of Streamlink's progressive output filtering ([Apple documents GAP handling](https://developer.apple.com/videos/play/wwdc2017/514/) for temporary segment unavailability). Sequence numbers, durations, byte ranges, keys and discontinuities stay intact; the next clean segment keeps its original initialization map. Twitch prefetch entries are removed before playback.

Filtering doesn't recover video Twitch replaced with ads: during a break the player may hold its last frame or buffer until clean media arrives. There's no Streamlink prefetch downloader, and switching to a stream without ads is a separate step (`AdBackup.swift`).

</details>

<details>
<summary><b>Device checks before a release</b></summary>

Parser fixtures can't prove AVPlayer's buffering, background, PiP or AirPlay behavior. Before a release, check:

- Start during an all-ad preroll, wait through a long midroll, and confirm the live video resumes. Check MPEG-TS and fMP4 streams, and watch the segment requests to confirm GAP-marked media isn't downloaded.
- Repeat with low latency on and off, audio only, the native and custom players, multi-live and Apple TV. A known multi-live preroll gets up to 220 seconds before its startup watchdog retries; stale or failed playlist requests get no grace.
- Pause, change quality or channel, and close during a break. No cancelled request should finish into the old player; a paused player must stay paused.
- During a break, check that a multi-live tile, the vertical picture and the Apple TV player switch to a stream without ads, then come back in the same quality with the sound as it was.
- Test the higher-quality account fallback and the return once the account playlist's startup window is clear. Buffered clean video must not trigger an early switch just because a future ad is announced.
- Enter AirPlay: the receiver uses the original CDN playlist, so local GAP filtering isn't available. This fallback is logged and the original signed URL is kept; the ad banner and muting still work locally.

</details>
