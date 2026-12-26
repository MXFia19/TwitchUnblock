# 🟣 TwitchUnblock — full documentation

Everything about the iPhone, iPad and Apple TV app, in detail. The short
version is the [README](README.md).

**Contents:** [Installation](#-installation) · [Features](#-features)
([Watching](#watching), [Chat](#chat), [Drops](#drops), [Chat layout](#chat-layout),
[Finding things](#finding-things), [Look & feel](#look--feel), [The rest](#the-rest)) ·
[Settings reference](#-settings-reference) · [Apple TV](#-apple-tv-test) · [Web version](#-web-version) ·
[Contributors](#-contributors) · [License](#-license)

---

## 📲 Installation

TwitchUnblock isn't on the App Store, so it has to be sideloaded.

<h3 align="center">
<a href="https://altdirect.app/?url=https://raw.githubusercontent.com/TwitchUnblock/TwitchUnblock/master/apps.json" target="_blank"><img src="https://altdirect.app/assets/png/AltSource_Blue.png" alt="Add AltSource" width="200"></a>
&nbsp;
<a href="https://github.com/TwitchUnblock/TwitchUnblock/releases/latest/download/TwitchUnblock.ipa" target="_blank"><img src="https://altdirect.app/assets/png/Download_Blue.png" alt="Download .ipa" width="200"></a>
</h3>

**Add AltSource** opens the source in AltStore, SideStore, Feather, LiveContainer,
StikStore or TrollApps (automatic nightly builds): install **TwitchUnblock** from
it. It also lists **TU Test**, the test builds (newest features, may be
unstable), installed next to the normal app. **Download .ipa** gets the latest
build, for Sideloadly or TrollStore. Source address, to add it by hand:

```
https://raw.githubusercontent.com/TwitchUnblock/TwitchUnblock/master/apps.json
```

**Apple TV**: see [Apple TV (test)](#-apple-tv-test) below. **No install**: the
[web version](https://twitchunblock-web.pages.dev) runs in any browser.

**Mac (Apple Silicon)**: the iPhone app also runs on Macs with an M1 chip or
newer through [PlayCover](https://playcover.io) (free and open source): install
PlayCover (or `brew install --cask playcover-community`), download the `.ipa`
above and open it with PlayCover. It runs like an iPad app, in a window. The
brightness and volume swipes of the player are turned off on a Mac. I can't
test it on a Mac myself, so tell me what doesn't work. Intel Macs can't run
iPhone apps.

---

## ✨ Features

### Watching

* 🚫 **No subscription required** — watch any VOD or live stream at full quality.
* 🎬 **Immersive player** — custom controls drawn over the picture, the way
  Twitch does it. Play/pause, scrubbing, quality, refresh, a speaker button to
  mute the stream, orientation. Muted, the app no longer takes the sound from
  other apps: a movie playing with sound in another app keeps going while a
  muted live plays in picture in picture (multi-live with every tile muted
  too); unmuted, the sound comes back to the app, which stops theirs like any
  video. 🧪 Only when you mute it yourself: the sound cut during an ad break
  keeps the app as the one playing, so iOS doesn't pause or close it in the
  background. On iPhone the app stays in portrait;
  landscape is for the player opened full size and multi-live, and closing
  or shrinking the player in landscape brings the app back to portrait. The
  player (and multi-live) picks its landscape layout from the whole window,
  margins included, never from the space the keyboard leaves: on an iPad in
  portrait, the chat keyboard left a square space that passed for landscape,
  the player hid the status bar, got 24 pt back, returned to portrait and
  showed the bar again — in a loop, the keyboard opening and closing and the
  chat going blank. Apple's
  native player stays available as a fallback in Settings. Changing quality
  keeps your place, in Apple's player too (a live you rewound keeps its delay);
  a VOD you had finished starts over from the beginning; when the stream drops for good, the
  player says so with **Retry** instead of freezing (a live first reloads
  itself twice, unless you had paused it). When the connection comes back
  after a drop, a player stopped on **Retry** (or on a loading error) and
  failed multi-live tiles start again on their own, once, two seconds later.
* 📱 **Home indicator out of the way** — in landscape, with the player full
  size (app's or Apple's) or in multi-live, the bar at the bottom of the
  screen fades after a few seconds, like in video apps; touch the screen to
  bring it back.
* 🐢 **Playback speed** — 0.25× to 2× on VODs and clips, from the ⋯ menu (or
  Apple's own speed menu in the native player and on Apple TV). The VOD speed
  is remembered from one VOD to the next, shown next to the timer, and synced
  with the website through the backup file; clips start at 1×. A live plays at
  normal speed, except to **catch up**: once you go back in it (−10 s, the
  bar), the app's player plays at the chosen speed (1× to 2×, also in the ⋯
  menu during a live) until the live edge, then back to 1× ("Caught up with
  the live"); the timer only shows the speed while it applies. Catching up with
  a live recording drops back to 1× near its edge (Apple's player too, whose
  menu used to keep showing 2×), and the chosen speed comes back once you
  rewind away from the edge. With Low latency on, catching up used to be
  undone every second (Low latency put 1× back right after the 2×), and the
  player got stuck. A speed the player can't keep (AirPlay, slow
  motion refused, or measured lower than asked once applied again) is
  announced and shown as it really plays, for the current video only. No
  faster than 2×: Twitch publishes no I-frame playlists, and iOS doesn't play
  its streams above 2× (2.25× to 3× were tried in TU Test and removed).
* ⏩ **Double-tap to skip ±10 s** — on the left or right of the picture;
  consecutive taps add up, so three taps read "+30 s" instead of three
  separate "+10 s". In landscape (and in the vertical layout), double-tapping
  the middle of the picture shows or hides the chat, on a VOD too. On a live,
  the sides skip ±10 s the same way, within what the live keeps, never past
  its edge (**Double-tap ±10 s on lives**, Settings → Player, on by default).
  Turned off,
  double-tapping anywhere on a live shows or hides the chat in landscape. Once
  you fall behind (pause, network drop) a red **Live** button with the delay
  brings you back to the edge. Double-tapping works with the controls shown
  too. With **Show latency** on (Settings → Player), tapping the delay brings
  you back to live as well, without reloading the stream.
* ⏩ **Press and hold for 2×** — hold a finger on the picture (app's player)
  and the video plays at 2× until you lift it, then goes back to its speed;
  your chosen VOD speed doesn't change. Works on VODs, clips and a live you
  rewound (it catches up at 2×, up to the edge). A “2× ▶▶” badge shows at the
  top while you hold; a finger that moves (swipe down, volume) doesn't
  trigger it.
* 📺 **Picture-in-Picture** — keep watching while you use other apps, or the
  rest of the app with the player reduced. Closing the player, opening another
  video or switching to chat only ends it, along with its chat connection and
  lock screen activity.
  In LiveContainer's multitasking mode, where it doesn't work, it's turned off
  (no button, no automatic start, a line under « PiP when leaving the
  player ») — that mode runs the app inside an app extension, which the app
  reads from its process's real executable; single-app mode keeps it.
  Starting it shrinks the player out of the way, so you can browse the app right away (no more black full-size player to close). The player fades out where it is while the picture flies into the window, instead of staying black until the window settled and then sliding down as a big black box. The mini player bar stays hidden while the window is open (the window brings you back and closes the video), and comes back when it closes if the player is still reduced.
  The PiP window's expand button brings the player back full size on the same video, without reloading.
  On iOS 16, the app's player removes its controls a moment before it shrinks into the mini player: its seek bar used to stay drawn over the app. Once shrunk, it now moves behind the app: invisible, its video and chat could still take every touch, and the app stopped responding.
  A followed raid or the next VOD of **Play all** keeps playing in the same window: the player only changes what it plays (the window used to close while the sound went on).
* 🌙 **Background playback** — Settings → Player: when the screen locks or you
  switch to another app, the video keeps playing
  (default), switches to **audio only** (much less data; the picture comes
  back, same quality, when you return to the app), or **pauses**. 🧪 With
  **Pause** or **Audio only**, leaving the app no longer starts
  Picture-in-Picture on its own (it used to win over the setting: the video
  went on in the PiP window, and the Dynamic Island didn't show the player);
  a window you opened yourself (PiP button, PiP when leaving the player) still
  works inside the app and closes when you leave it. In full screen, iOS opened it anyway: the app's
  player now only sets Picture-in-Picture up when you ask for it. The native player pauses too, but its
  PiP window can't be closed by the app, and it has no audio only: there the
  video or sound just goes on.
* 🕰️ **Real time in VODs** — on a stream archive, the time of day each moment
  was streamed shows next to the timer and on the scrub bubble (“1:02:03 ·
  10:15 PM”), and ⋯ → **Go to a time of day** jumps straight to it (with the
  day too when the stream ran past midnight).
* ✂️ **Clips: full VOD and download** — ⋯ → **Watch in the VOD** opens the
  original VOD at the moment you're watching in the clip; ⋯ → **Download the
  clip** saves the MP4 in the quality being played, through iOS's share sheet
  (Save Video, Files, AirDrop…). Since December 2026, Twitch gives clips one
  address for every quality, without “.mp4”: the app takes the per-quality
  files from the clip's `assets` (the original first), on Android too. 🧪
* 🎞 **Mini player** — the shrunk player (swipe down, or the back arrow)
  shows the video in small at the bottom, with play/pause and ✕; tap it to
  bring the player back full size. It's the same picture and sound as the
  full player, nothing more to load. With the app's player only (not the
  native one), and not while loading, in audio only or in PiP.
  Settings → Features in testing → **Show live player bar** (on by default,
  kept in the backup; contributed by dwojc6): off, the bar stays hidden while
  a shrunk *live* plays — the sound goes on, and tapping the same channel (or
  the PiP window) brings the player back.
* 🪟 **PiP when leaving the player** — optional, off by default (Settings → Player): swiping a live or VOD down, or the back arrow, opens it in Picture-in-Picture instead of the mini player while it plays (app's player; Apple's player keeps the mini player).
* 🔒 **Lock Screen and Dynamic Island** — the live or VOD you're watching
  (channel, title, playback) as a Live Activity; turn it off in Settings →
  Player → Live Activity if you don't need it. When iOS refuses it because the
  installer rewrote the app's Info.plist (missing `NSSupportsLiveActivities`),
  the app stops asking until its next launch: one line in the log instead of
  one per video.
  It steps aside for other apps: when another app takes the sound (Spotify, a
  video…), the Live Activity ends and the app stops showing as Now Playing, so
  tapping the Dynamic Island opens the app that's actually playing. A video
  left paused in the background ends its Live Activity about 20 seconds later,
  just before iOS suspends the app (the lock screen controls stay, to resume;
  a Picture-in-Picture window keeps the app running, so not while it's open —
  closing it starts those 20 seconds); after 3 minutes paused, Now Playing
  goes too if the app is still running, without getting in the way of a
  resume from the lock screen.
  Everything comes back when playback resumes (the Live Activity as soon as
  you're back in the app if it resumed from the lock screen). Calls and Siri
  don't count: the video picks up after them, Live Activity included.
  🧪 On some sideloaded installs, tapping the Dynamic Island opened another app
  (Spotify) while TwitchUnblock was playing: the app now tells iOS which app to
  open (confirmed on an affected iPhone). The log says whether the request
  could be made.
* 🏷️ **Full title** — tap the title at the top of the player (often cut off)
  to read it in full, with the category, viewers, uptime and a shortcut to the
  channel. VODs, a live's recording and clips have it too: the channel's name
  first, then the title, whose card adds the broadcast date. The @names in it
  (“playing with @name”) open their channel. Closing a channel page opened from the full-size player (name,
  title or chat) brings the player back full size instead of the mini player.
* 👆 **Swipe up for full screen** — in portrait, swipe up on the picture and
  the player turns to landscape, like on YouTube (asked for in a report); it
  does what the rotate button does, even with the rotation locked. Swipe down
  still shrinks it to the mini player. App's player only, not for the
  vertical picture, nor where iOS doesn't let apps turn the screen.
* 👈 **Swipe from the edge to close** (Settings → Player, off by default) —
  swipe in from the left edge of the screen to close the player, like ✕, even
  when the swipe starts over the video or the chat.
* ☀️ **Volume and brightness by swiping** (Settings → Player, off by default) —
  in landscape, in the app's player, swipe up or down on the right third of
  the picture for the phone's volume, on the left third for the screen's
  brightness, like VLC; a small indicator shows the level. The middle third
  keeps the swipe down that minimizes the player (that's why it's off by
  default: on the sides, it takes that swipe's place). Not on Mac or Apple TV.
* 📋 **Streams as a list** (Settings → General, or the button on Home) —
  live streams in a list like on Twitch, thumbnail on the left, on Home, in a
  category and in search results.
* ⏱️ **Stream uptime** on every live card and row (“2h 14min”, refreshed every
  minute), from Helix's `started_at` or GQL's `createdAt`. A category's own
  streams no longer repeat its name under each one.
* 🕘 **Recent streamers** — turned off, the shortcuts disappear from Search and
  the channels you open are no longer remembered.
* 🎵 **Leaves your music alone** — opening the app no longer stops music
  playing in another app: the sound switches over only when a video starts,
  and goes back to that app when you close the player (not when the sleep
  timer stops it).
* 📞 **Picks up after a call** — a call, Siri, an alarm or another app's
  sound pauses the video; once it's over, playback resumes on its own: VODs,
  clips, downloads and a live's recording (DVR) where they left off, live
  streams back at the live edge. A live you had rewound in the app's player
  picks up where you were only while the stream still holds that moment: it
  keeps just its last 30 seconds, so after a short interruption like Siri,
  not a call. When another app's audio stops without telling iOS, the video
  resumes as soon as you come back to the app, provided nothing else is
  playing and you're not on a call; otherwise it waits for you to press play
  (in multi-live, a **Play** button on each tile that stopped). A video you
  paused stays paused, and unplugging headphones pauses without resuming.
  Multi-live and Apple TV too, their live streams always back at the edge.
  A live paused by your earphones or iOS (an AirPod taken out, the
  background setting) and resumed from them, the lock screen or Control
  Center picks up at the live edge too, not where it stopped; one you paused
  in the app's player still picks up where you were (with **Live · −45 s**
  to jump back), and so does a moment you rewound to.
* ⚙️ **Quality selector and preferred quality** — every resolution the channel
  broadcasts, Source included, sorted by height then frame rate. Source shows
  its own resolution when the stream gives it — “1440p (Source)”, “1080p60
  (Source)” — in the player's menus, the download picker, My VODs and on
  Apple TV (plain “Source” otherwise). Pick a preferred quality once
  (Settings → Player: Source, 1080p, 720p, 480p, 360p, 160p or audio only):
  lives, VODs and clips start in it, or in the closest one below when the
  channel doesn't have it. The real height of each quality
  is read from the playlist, so “720p” also finds a channel whose Source is
  720p60. Picking a quality in the player replaces the preference (as on the
  website); backups carry it under the website's name (`qualityPref`).
* 💎 **VODs in 1440p and above, without an account**: Twitch keeps a VOD's
  original quality (its `chunked` folder: 1440p, sometimes 4K, often HEVC,
  from Enhanced Broadcasting), but the playback token without an account
  stops at 1080p (`maximum_resolution` FULL_HD, `QUAD_HD:
  AUTHZ_NOT_LOGGED_IN`; checked on 2026-11-30 on 65 channels streaming in
  1440p). Twitch's list then has no Source, and a channel streaming 1440p
  without a 1080p rendition only reaches 720p. The folder can still be read on
  Twitch's CDN under the same playlist name as the other qualities
  (`index-dvr.m3u8` or `index-muted-….m3u8`, so with the same muted parts):
  the app adds it as “1440p (Source)” (`cdnOriginal` in `TwitchAPI.swift`),
  with its height and codec read from its init segment (`mp4VideoEntry`; an
  H.264 original in TS stays a plain “Source”). An HEVC or AV1 original that
  the device doesn't decode in hardware (same check as Higher qualities:
  older Apple TVs, AV1 before the A17 Pro) is left out, on the CDN fallback
  and through the TwitchUnblock server too. Same as the website and the
  Android app.
* ⏱ **Delay added by the channel** — some streamers delay their stream on
  purpose (against stream sniping). Twitch only publishes each segment after
  that delay, so the playlist's newest segment is as old as the delay (less
  than a second or two without one): from 10 s on, the app says it once per
  channel (« about 30 s, set by the streamer: not TwitchUnblock ») and writes
  it under the qualities (⋯ menu, native player's quality picker, Apple TV's
  quality menu).
* 🎞 **Channels with the Source quality only** — Twitch doesn't transcode every
  channel (often smaller affiliates): there's then nothing below the original
  quality, on twitch.tv too. The quality picker says so (and suggests « Audio
  only ») instead of a one-line list that looked like a bug.
* 🛡 **Live sources, in the order you pick** — lives come from **Moldova**
  (test; called Bulgaria until 15 December 2026) or official Twitch, tried one after the other until one answers,
  without waiting a minute on one that stays silent: the loading screen says
  which one is being tried, and the player can be minimized or closed while
  it loads. **Moldova** is a TwitchUnblock relay on my second server
  (`bg.twitchunblock.tech`, in Chisinau, where Twitch places it in IPv4 as
  in IPv6; until 15 December 2026 it ran in Sofia, as « Bulgaria »): the playback token, the master playlist and the stream's
  playlists are asked from there, the video segments still come straight
  from Twitch's CDN; it is there to measure whether Twitch serves fewer ads
  to an address in that country (/stats counts its ads apart, as « Moldova
  (test) », history from Sofia included). When it doesn't answer, official Twitch takes over, and the app
  leaves it aside for 30 minutes instead of waiting for it at every live.
  When the network refuses it outright (name not found, connection refused:
  often a DNS filter — NextDNS, AdGuard, Pi-hole…), a notice says so once
  per launch, with the address to allow.
  The list of relays comes from my server at launch (🧪 at most once an
  hour), like the announcement: a relay in another country can be added, moved or turned off
  without an app update, and shows under its country's name (see *Live source
  list* below).
  The relay gives every quality the same address (`…/api/proxy?url=…`,
  no `.m3u8`), and switching quality on it froze the app for about 16 s
  before iOS restarted its media services (-11819) — never with official
  Twitch, whose addresses are all different and end in `.m3u8`. So a live
  playlist address without `.m3u8` (relay, backup Worker, custom sources)
  now gets a path of its own when it goes to the player
  (`…/api/proxy/__tu<8 hex>.m3u8?url=…`), removed again before the
  request (`LivePlaylistRewriter`). Same for a recent VOD with muted parts,
  read through the app's own loader (`tuunmute://`) when the Worker serves
  its playlists: it froze the same way, a VOD played straight over https
  never did. The public proxies (Luminous,
  PerfProd, nadeko/TTV.LOL) were removed: they let hundreds of ads a day
  through. An order saved with them goes back to the default one (My source
  and My proxy kept, at the top).
  Reorder them in Settings → Player; picking a source from the player's ⋯
  menu (which also ticks the source in use) moves it to the top, or tries it
  again. **My source** (same place, like on the website): the address of your
  own luminous-ttv server (https://, a domain name, no port or parameters)
  goes to the top of the order; empty it to remove it. Kept in the backup
  under the website's name (`customSource`).
  **My proxy** (same place): your own HTTP proxy —
  `host:port`, with an optional username and password, like the proxies of
  [TTV LOL PRO](https://github.com/younesaassila/ttv-lol-pro) (pasting
  `user:password@host:port` or `host:port:user:password` fills the three
  fields). The playback
  token (GQL), usher's master playlist and the stream's playlists go through
  it (HTTPS through `CONNECT`), so Twitch sees the proxy's address; the video
  segments still come straight from Twitch's CDN, as in the TwitchAdBlock
  tweak. It goes to the top of the order and is only offered once set; when
  it can't be reached, refuses the credentials (407) or Twitch refuses it,
  the log says so, Settings shows it under the proxy (**Test the proxy**
  checks it on demand) and the next source takes over. The address and the
  username are kept in the backup (`customProxy`, `customProxyUser`); the
  password stays in the device's keychain and never goes in the backup.
  Over AirPlay, the receiver reads the playlists itself, without the proxy.
  Its ad breaks are sent to /stats as « proxy ».
  **Up to five of each**: *Add a source* and *Add a proxy* open “My source 2”
  to “My source 5” and “My proxy 2” to “My proxy 5” (sources `custom2`…,
  `proxy2`…), each with its own place in the order, its own credentials and
  its own test result; they're counted in /stats under « custom » and
  « proxy ». In the backup: `customSources` and `customProxies` (address and
  username; the passwords stay in the keychain), next to the first ones.
  Channels that stream with multiple encodes (Enhanced Broadcasting) keep each
  quality's own name on every source. No source escapes the channel's own ad
  breaks: Twitch stitches them into the stream itself. When Twitch's own API
  doesn't answer (filtered network), the sources are still tried; when none of
  them answers, the player says so — not "offline" — with **Retry**.
* ⭐ **Ad-free with your sub** — subscribed to the channel (or Turbo, when the
  channel allows it)? With the web session connected, the live goes through
  your Twitch account and Twitch serves it without ad breaks, just like on
  Twitch (Settings → Player → Watch ad-free with my sub, on by default; Twitch
  then sees your account watching). Never used on a channel where your account
  would get ads (except for Higher qualities, below, with the ad-free source
  taking over during Twitch's ad breaks); if your account's stream doesn't
  answer, the usual sources take over. Picking a source in the ⋯ menu skips
  your account for that channel until the app restarts. If an ad break still
  comes on a usual source (your account's token too slow when the live opened,
  or a sub taken since), the app asks your account once more and, if it's
  ad-free there, reloads the live through it; logged in without the web
  session, it says once how to get there.
* 💎 **Higher qualities (if the channel offers them)** — off by default
  (each of its notices, like the one for a stream played through your
  account, shows only once, then stays quiet)
  (Settings → Player, under Watch ad-free with my sub). Channels on Enhanced
  Broadcasting can send 1440p and above, sometimes in HEVC or AV1; the app
  then tells Twitch which codecs the device decodes (`supported_codecs`: H.264
  always, HEVC and AV1 only when decoded in hardware) and the extra qualities
  show up in the quality picker. Twitch only serves them to a signed-in
  account (an anonymous playback token stops at 1080p), so 1440p goes through
  your account (web session); the mirrors, official Twitch without an account
  and the TwitchUnblock server stay as they are. With a sub or Turbo, nothing
  else changes: the whole stream is ad-free through your account. Without
  them, the app asks for your account's playlist alongside the usual ad-free
  source and only plays through your account when it goes above 1080p and
  your starting quality is above 1080p too (Source by default) — otherwise the
  usual source plays, exactly as before. Twitch puts its ads in your account's
  stream, so during each Twitch ad break (the `twitch-stitched-ad` tags the
  player already reads) the player switches by itself to the usual source in
  1080p without ads (“Twitch ad break: 1080p without ads”), the way it
  switches qualities: no reload, chat and Live Activity stay. When the break
  is over (its announced length plus a margin, and once your account's
  playlist is back to the stream for the last few seconds, which also covers
  an ad announced later), it goes back to your account in 1440p. A pre-roll at
  the start of your account's stream is caught before playback: the stream
  opens on the ad-free source and moves to your account when the ad ends.
  A quality you picked yourself is kept (1080p during the break if yours is
  higher). Ads again right after two returns, an account stream that stops
  working or no longer answers: the app stays on the ad-free source and skips
  your account on that channel until it restarts. If the ad-free source fails
  during a break, the player goes back to your account at once (the ad muted
  and explained, as on the other sources) and reloads the usual source for
  the next break. The source shows as “Your account (higher quality)” in the
  ⋯ menu; picking a source there leaves your account for that channel, as
  with a sub.
* 📱 **Vertical streams (Dual Format)** — some streamers (mobile games like
  Clash Royale, IRL) send Twitch a vertical 9:16 picture next to the usual
  one, which the Twitch app shows when the phone is held upright. Once a live
  has started, the app looks for it (Twitch's v2 playlist with
  `multigroup_video`, the only one that lists the `IVS-GROUPS="portrait"`
  variants; the mirrors never have it) and, when there is one, shows a ▯
  button: in the player's top bar (Apple's player) or next to the bottom
  buttons (the app's player). It swaps the picture the way a quality change
  does — no reload, chat and Live Activity stay. In portrait with the app's
  player, it looks like the Twitch app's “Vertical view”: the picture fills
  the whole player (cropped a little on the sides, as on Twitch) and the chat
  sits on its bottom 40 %, see-through; the controls move up above it, and a
  double tap or the Chat button hides or shows the chat. Apple's player keeps
  its controls at the bottom of the picture, so there the picture becomes a
  9:16 box (at most 62 % of the screen) with the chat below. Never cropped in
  landscape. A source that would one day list the vertical variants with the
  usual ones (`IVS-GROUPS="portrait"`) keeps them out of the quality picker.
  The vertical picture comes straight from
  Twitch (anonymous token), with its ad segments filtered as on the
  other sources; Higher qualities stop until the next launch. The choice is
  remembered: the next streams that have a vertical picture start on it.
* 🌍 **Lives blocked in your country** — when Twitch keeps a live to some
  countries (broadcast rights, “premium content … geo_blocked” in the Twitch
  app) and no source can reach it, the app says so instead of “No source
  answered”. It reads it from the playback token (`geoblock_reason`) or from
  Twitch's refusal; the mirrors are still tried, in case one is in an allowed
  country.
* 📢 **Live ad filtering** — recognized Twitch ad segments are marked as gaps
  before playback, including pre-rolls and channel ad breaks. The player may
  hold its last frame or buffer until the broadcast returns; filtering cannot
  recover video Twitch replaced with ads. The existing countdown and account
  fallback remain in use. Filtering applies with low latency on or off, in the
  app's player, Apple's player, multi-live and on Apple TV. AirPlay receivers
  use the original CDN playlist, so local filtering does not apply there.
  Most ads reach lives that come straight from Twitch (Twitch source, vertical
  picture, Higher qualities through your account); since November 2026 some
  connections get them through the mirrors too, and the same filtering covers
  them. The Twitch source asks for its playback token like Streamlink (embed
  player, no Device-ID), which Twitch serves with far fewer ads (pre-rolls and
  pods of 3–6 ads every few minutes went away in the contributor's
  measurements; the channel's own breaks still come). The countdown runs to
  the end of the whole pod: Twitch announces each ad only as it starts, so it
  used to restart with every ad. Higher qualities still switch to the ad-free source (1080p at
  most) for the length of a break and come back after, as before; filtering
  only covers the moment of the switch, or the whole break when there is no
  ad-free source. Waiting through a break is not counted as a stall, so it no
  longer lowers the quality or pushes the live further from the edge.
  Contributed by [ihavenoface](https://github.com/ihavenoface) (PR #11, #12).
* 📺 **Another source or 360p without ads during ad breaks** — when Twitch puts an ad break,
  or an ad at the start, into the live, the player asks Twitch for its
  preview stream (the “autoplay” player that starts by itself in Twitch’s
  lists: 360p at most, no Device-ID) and, if the edge of its playlist has no
  ad, switches to it for the length of the break, the way it switches
  qualities: no reload, chat and Live Activity stay. When the edge of the
  previous source is free of ads again (break over, and no ad announced
  after it), it goes back, in the quality you had. In measurements on 8 and
  9 December 2026, that stream had no ad during 301 of the 304 ads of an
  embed-player token opened at the same time (night) and 125 of 125
  (afternoon). If it has an ad too, or can’t be reached, the ad stays filtered
  out (last picture, countdown) and the search goes on for as long as
  the break lasts. 🧪 **Ads on every source at once**: the streams found stay
  open and the edge of their playlists is read again every 5 to 10 s, so the
  picture comes back on the first one whose ad ends, without waiting for the
  whole break (a new session each time could start on an opening ad every
  time); the other relays, if any, are asked then too. Until one is free, the
  picture does stay still. An ad on that stream itself sends the live back to its
  source if it is free again, otherwise to the other backup; when ads come
  back within 30 s of a return, the next stay is one minute longer each time
  (5 at most) instead of giving up for the rest of the live, and only a
  backup stream that fails three times stops it. Before that stream, the player tries your **other source in
  your quality**: official Twitch (a token asked from the device) when you
  watch through another source, or the Moldova relay when you already
  watch through official Twitch. Twitch stitches ads per session, so a
  break on one source is often missing on the other; it is only used if the
  edge of its playlist has no ad, its name shows in the player's source
  menu during the break, and the live goes back to your source the same
  way afterwards. Settings → Player → *During ad breaks: another source or
  360p*, on by default. Higher qualities through your
  account keep their own switch to the 1080p ad-free source.
  🧪 **Multi-live, vertical picture and Apple TV** do the same: each
  multi-live tile switches on its own, in the mosaic's quality; the vertical
  picture first tries a new session of itself, then your usual picture (shown
  whole in the vertical frame), then the streams above; on Apple TV, the
  player and the multi-live, with the setting in Account → Settings.
* 🎚️ **A VOD quality the CDN refuses is skipped** — when Twitch's CDN refuses a
  quality of a VOD (HTTP 403/404, “You do not have permission…”), the player
  no longer stops on “Retry”: it sets that quality aside for this VOD and plays
  another one — the quality from before an automatic drop first, then the
  closest one below, then above. Automatic drops after repeated stalls never
  pick a refused quality again. Bug reports also carry the ad breaks seen
  (“Ad break on screen”), so a picture frozen on Twitch's purple ad slate can
  be told apart from a player bug.
* ⏪ **Rewind a live stream (DVR)** — when the channel archives its broadcasts,
  the progress bar covers the *whole* stream, not just the rewindable window.
  Scrub past that window and the recording takes over at that exact moment.
  A **Back to live** button brings you back, and so does dragging to the very
  end of the bar. 🧪 Dragging all the way to the left (0:00) now opens the
  recording at its very start: the live jumped back to its edge instead, since
  the start of the rewindable window slides away every 2 seconds. Rewinding
  inside a live without a recording stops 8 seconds after the start of the
  window, for the same reason.
* ⚡ **Low latency mode** — stays as close to the live edge as the connection
  allows, but never under 4 seconds behind (closer, playback stalls): the
  target follows how long Twitch takes to publish each segment, and skipping
  ahead or **Live** stop there too. It never changes the playback speed
  (speeding up could pull the sound out of sync): the player only makes a
  small jump when it really falls behind, and never undoes a rewind. Turned
  off, official Twitch serves the regular stream (the Moldova relay always
  asks for the low-latency one, like the Worker).
* 🖥 **Fill the screen** — crops the video to remove the black bars in
  landscape. Cuts off the top and bottom: 16:9 in a phone screen can't do both.
  Otherwise the picture never goes under the Dynamic Island or the notch in
  landscape, even when the chat takes a column next to it. The side margins
  it can use without that are part of the picture (the side away from the
  island, the iPhone Duo's status column): it stays centered on the whole
  screen and gets as big as it can. On the Duo's outer screen, narrower than
  16:9, it used to stop at the status column, off-center.
* 🧪 🌫️ **Blurred background instead of black bars** (Settings → Player, off
  by default) — when the picture doesn't fill the screen, a blurred, enlarged
  and slightly dimmed copy of the video fills the bars.
  Immersive player only, on iPhone, iPad and Mac; the same video stream is
  shown twice, nothing more is downloaded. It turns itself off in Picture in
  Picture, in Low Power Mode, in the background, and when there are no bars.
* 🔍 **Pinch to zoom** — in the app's player, like the Twitch app: the zoom
  (up to 4×) starts right where you pinch, and moving both fingers while
  pinching moves the picture around; once zoomed, one finger is enough to
  look around, or two fingers on a trackpad without clicking, like in Photos
  (iPad, Mac 🧪). The picture never leaves its frame; pinch back out, or rotate
  the phone, to see it whole again. Works on every iOS version.
* 🌙 **Sleep timer** — presets or a custom duration, with the countdown shown
  right in the player. It stops multi-live too. The screen only stays awake
  while a video plays on screen: paused, minimized or in audio only, it
  sleeps as usual (the sound goes on).
* 📡 **AirPlay** — send the stream to an Apple TV or a compatible TV. Low
  latency stops jumping to the live edge while AirPlay is on: the TV reloaded
  the stream at each jump and the picture kept freezing.
* 🎧 **Spatial audio (AirPods)** — turn it off in the app, head tracking
  included (Settings → Player). iOS doesn't let apps pick "Fixed" or "Head
  Tracked": that choice stays in Control Center.
* 🧪 🎚️ **Audio compressor** — evens out loud peaks and quiet parts, like
  FrankerFaceZ's (Settings → Player). iOS 27 or later: Apple only lets apps
  process the sound of a stream from that version. Not with AirPlay video, where
  the TV plays the stream itself.
* 🧭 **VOD chapters** — game changes marked on the progress bar; tap the current
  chapter to jump to another (the list opens on the current one).
* 🔇 **Muted parts** — passages Twitch muted for copyrighted music show in orange
  on the progress bar, with a notice and a **Skip** button. For a day or two
  after a stream, Twitch's CDN still serves the original sound: the app puts it
  back automatically (Settings → Player; not over AirPlay). On VODs in the newer
  MP4 format, Twitch often still serves muted parts with their sound: the app
  plays and downloads them as they are instead of swapping in the silent
  version. Muted parts that Twitch lists under a name its CDN refuses are
  fixed on the device when the backend can’t do it, and a VOD that stops on one
  starts again at the same place on its own; **Skip** works even then. Twitch
  now often deletes the original sound within hours: when one the app was
  about to play is refused, the VOD starts again at the same place with that
  VOD’s muted parts kept silent (Apple TV too).
* 🚫 **Ads stitched into VODs** — a viewer in Japan got ads in every VOD
  (`twitch-stitched-ad` in the VOD's playlist; none seen from France). When
  a VOD opens, the app reads its Source playlist once (4 s at most): if it
  finds ad segments (an “Amazon” title, or a segment inside a dated ad
  break), the VOD goes through the app's own loader, which removes them for
  good — with their date ranges, and an init map or key used only by them —
  so the VOD's minutes (chat, chapters, resume) stay right. Otherwise the VOD
  still plays directly, AirPlay included. Apple TV too, and downloads: the
  file has no ads, and its length and start/end times are those of the VOD
  without ads, as the player shows it. 🧪
* 🔕 **VODs with no sound on Twitch** — some channels record only an empty
  audio track in their VODs (most likely OBS's VOD track turned on with no
  source on it): silent from start to end, on twitch.tv too, with nothing to
  recover. A few seconds after a VOD starts, the app reads the start of three
  “Audio only” segments (at 10, 50 and 90 % of the VOD, away from muted parts;
  the source quality if there's no Audio only) and measures their audio
  frames — encoded silence takes 6 bytes a frame, sound 300 to 700. When all
  three are silent, a notice at the top of the player says *This VOD has no
  sound on Twitch* (× closes it); on Apple TV, the notice shows for 12 s. 160p
  and 360p are constant-bitrate, so they're never used for this. TS and fMP4
  VODs (`VodSilence.swift`, same probe as the website; checked by
  `sh tools/test-vod-silence.sh`).
* 🗂 **Unlisted & deleted broadcasts** — streams whose VOD is hidden or was
  deleted show up among the channel's VODs as "Unlisted VOD", rebuilt from
  Twitch's CDN as long as it still has them (stream IDs from `vodvod.top`,
  third party). They resume where you stopped, like other VODs, with the
  progress bar on their card; the position stays on this device.
* ✂️ **Clips** — a Clips tab on every channel (24 h, 7 days, 30 days, all time),
  played with the original chat replayed.
* 📤 **Share & clip the moment** — **Share** in the player's ⋯ menu opens iOS's
  share sheet with the VOD (or the rewound live) at the current time
  (`twitch.tv/videos/<id>?t=1h2m3s`), the channel during a live, or the clip's
  link. **Create a clip** (same menu, during a live) clips the moment on screen
  with your Twitch account, through the web session as for channel points
  (connect it from there if it isn't); the clip's link comes back with **Copy**
  and **Share**. A channel that refuses clips, a stream that has ended or
  Twitch saying no is told plainly (details in the log).
* 📥 **Offline downloads** — download a whole VOD or just a part of it (from one
  time to another, from where you are, the next 10 minutes, or by **chapter**:
  tap one to keep just that part, then others to extend it — the part stays in
  one piece, chapters in between included) in the quality you
  pick (your preferred quality is suggested first), then watch it without a connection from the My VODs tab. With the app
  open, the app downloads the segments itself (four at a time, any error shown
  under the download); when you leave it, what's left goes to iOS's background
  downloads, in batches, and keeps going even with the app closed (resumed if
  you swipe it away). Parts muted for copyrighted music keep their original sound when
  Twitch still has it (a day or two after the stream; on VODs in the MP4
  format, whenever Twitch serves them with their sound). The chat can be kept
  too and is replayed offline, emotes included; a network cut while it's being
  saved resumes where it stopped (new tries after 30 s, 1, 2 and 4 min), and
  if the rest never comes, what was read is kept. Export a download as a single
  file (Files, AirDrop, VLC). Before it starts, the sheet shows the estimated
  size (the quality's bitrate × the length) and the free space, and refuses
  with a clear message when there isn't enough room. **Download on Wi-Fi
  only** (Settings → Player, or right in the sheet; off by default) keeps
  downloads off cellular data: they wait for Wi-Fi, then resume on their own.
  Pause, resume (▶), retry (⟳) and delete from the list. A download
  resumes where you stopped, with the progress bar on its picture: a whole
  VOD shares its position with the online one, a part keeps its own.
* 🧩 **Multi-live** — up to four videos side by side, lives and VODs mixed,
  on iPad as on iPhone: long-press a live or VOD card (a channel's VODs and
  highlights, My VODs), or use the player's ⋯ menu, to add it — a “+” then
  shows on every live card — and tap **Watch** in the bar at the bottom. Tap
  a video to hear it, open any of them in the player (a VOD resumes where its
  tile was), add a channel by name or link, or a VOD by link or ID. A VOD
  tile resumes where you left off; the one you hear has play/pause, ±10 s
  and a seek bar, the others a thin progress line, and “Watch again” at the
  end. Its progress is saved and synced, and it joins your VOD history.
  Side by side in landscape, stacked in portrait; the ⇄ button on a tile
  swaps its place with another video (with three, the first one is the big
  one). The chat of the video you hear shows next to the mosaic (the
  replayed chat for a VOD), or below it on an iPhone in portrait; with two
  videos or more, tabs with their names at the top of the chat show another
  video's chat without changing the sound, and tapping a tile brings the chat
  back to it. A button in the mosaic and Settings → Player turn it on or off.
  🧪 **A chat under each video** (Settings → Player, under the multi-live
  chat, off by default; also the two-column button in the mosaic's bar, shown
  only when it applies): with exactly two videos on a screen wider than tall,
  each video sits at the top of its column with its own chat below (replayed
  for a VOD), both chats visible at once, without tabs. Each tile plays 1080p alone, 720p with two, 480p
  beyond — or your preferred quality when it is lower.
* 🔊 **Several sounds in multi-live** — tapping a tile still makes it the
  only one you hear; tap the speaker on other tiles to hear them too, and
  long-press it for that tile's volume (100 %, 75 %, 50 %, 25 %).
* 🎧 **Audio only in multi-live** — the 🎧 button on a tile you hear switches
  it to the stream's audio-only version, live or VOD: a plain background
  replaces the picture, for less data and battery. The same button brings the
  picture back, and a tile that loses the sound (you tap another one) gets
  its picture back on its own.
* 📉 **Lower quality when the picture keeps stalling** — after repeated
  stalls, the player switches to **Auto** (the quality follows your
  connection), or one step lower when the stream has no Auto, and says
  “Slow connection: automatic quality” for 4 s. Only that video changes: your
  preferred quality stays as it is (Settings → Player → Preferred quality),
  and the player never picks a quality the CDN already refused for that VOD.
  Nothing changes if you're already on Auto or audio only.
* 🎛️ **Lock screen and Control Center controls** — play/pause and ±10 s for
  the live or VOD you're watching. On a VOD you can also drag the progress
  bar; on a live you can't.
* 📚 **Collections** — a channel's **Collections** tab lists its collections of
  VODs, with their title, description and number of videos. **Play all**
  plays the VODs one after the other in the same player (channel page →
  Collections).

### Chat

* 💬 **Full live chat** — read and send, with replies. Emotes and badges get
  3.5 s to load before the chat connects (each request gives up after 10 s),
  so a slow or blocked service no longer leaves it on “Connecting…”; after
  three failed attempts in a row, a line in the chat says so and points to
  **Reconnect chat**. BetterTTV, FFZ and 7TV emotes that arrive later turn
  the words already shown (history, first messages, VOD chat) into emotes; a
  service that didn't answer is tried again 30 s later, then each time the
  chat reopens (once a minute at most) instead of never until the app
  restarts, and its failure goes to the log with the reason. A chat opened
  without the channel's id (Twitch didn't answer when the live opened) takes
  it from the chat room, for the channel's emotes and badges. In landscape,
  when the chat follows the live but its last message is no longer on screen
  (SwiftUI's lazy list measuring wrong in a narrow column: the chat looked
  empty until you rotated the phone), the list is rebuilt like a rotation
  would. A rebuild that doesn't bring the last message back is only tried
  again after 30 s, then 2 minutes, then not until you scroll or the chat
  changes size: in 1.7.2 it could repeat every 5 seconds without end, which
  made the chat jump and could end up freezing the app. The check now waits
  until the chat's size hasn't changed for 1.5 s: while the emote panel, the
  keyboard or a return from Picture in Picture animated it, the last message
  slipped off screen for an instant and the list was rebuilt for nothing —
  the chat went blank for a second and the screen jumped (iPad in
  portrait). And before rebuilding, the app first scrolls the list back to
  the bottom: the lazy list has often only lost its place (a line made wider
  by an emote loaded after it, wider than the square kept for it), and a
  rebuild made the chat blink. It rebuilds only if that didn't bring the
  last message back. The detailed log notes each missed check: chat height,
  where the bottom was, number of messages, how long the size had been
  stable, and what was done. Scrolling up to read older messages now always
  pauses the chat until **Follow** or until you scroll back to the very
  bottom, in the VOD chat too: the pause waited for the list's invisible last
  line to leave the screen, but the lazy list keeps it drawn a little below
  the edge, so scrolling up a little, or with a quick flick, left the chat
  following — each new message pulled it back down, and the check above
  rebuilt it every few seconds. It now goes by where the bottom really is,
  like the site: more than 40 pt below the screen while your finger pulls
  toward older messages, or while a flick's momentum carries the list there.
  A burst of messages under a still finger doesn't pause it, nor does the
  swipe that closes the keyboard. During Picture in Picture (shown, or asked for when leaving the
  player), the chat now stays connected like in fullscreen: it was taken
  down 0.6 s after PiP started, then reconnected and reloaded its history on
  the way back, which made the screen flicker (`PlayerPiP.keepsPlayerAlive`).
* 🚫 **Banned from a chat? Still readable** — when Twitch refuses your account
  in a channel's chat (banned), the chat keeps going read-only without your
  account, with a banner in place of the message box and a **Retry with my
  account** button for when you're unbanned (remembered until the app
  closes). A timeout only adds a line saying for how long.
* 😀 **Emotes** — Twitch, BetterTTV, FrankerFaceZ and 7TV, global and
  per-channel, animated (FrankerFaceZ included) at their real frame timing —
  held frames keep their hold, frames of 10 ms or less play at 100 ms like in
  browsers, very long emotes play from their file instead of dropping frames
  (PR #13 by [ihavenoface](https://github.com/ihavenoface)); GIFs sent with Twitch's GIF
  keyboard show in the chat on their own line. BetterTTV's live connection
  adds the personal emotes of BTTV Pro users (once BTTV announces them, i.e.
  when they open the chat) and the emotes added to the channel during the
  stream. The emote picker is translated; long-press an emote there to open
  its card, add it to your favorites or copy its name. Its channel tab also lists the channel's own
  Twitch emotes (follower, then sub tiers; one public Twitch request per
  channel and session), so channels with only Twitch sub emotes get a tab too.
  Sub emotes your account doesn't have (from the chat's `emote-sets`) are
  greyed out with a lock: tapping one opens its card instead of adding it.
  When you're logged in to the chat, a **Mine** tab comes first: every
  Twitch emote your account can use in any chat — the emotes of the channels
  you're subscribed to, Prime/Turbo and Twitch's global emotes — grouped by
  channel (avatar and name as a heading): the channel you're watching first
  if you have its emotes, then the others alphabetically, then "Twitch"
  (sets without a channel, plus Prime, Turbo, 2FA…). The channel tab still
  opens first; the same emotes can show in both tabs. Read from the chat's
  `emote-sets` with public Twitch requests (15 sets per request, once per
  session; a set that doesn't answer is asked again once, otherwise the tab
  simply doesn't show; nothing is asked without an account). Smileys (`:)`,
  `<3`…, typed as they are) and other channels' follower emotes (usable in
  their own chat only) are left out. Search covers this tab too.
* 🔎 **Tap an emote or a badge** — a card with the image in large, its exact
  name and source (Twitch, BTTV, FFZ, 7TV, personal), copy it or add it to your
  message. BetterTTV, FFZ and 7TV emotes show their scope (global or channel),
  author, original name (7TV), whether they overlay the previous emote (7TV
  zero-width) or are modifiers, and a link to their page. Twitch emotes show
  their type (global, Tier 1/2/3 sub, channel points), the channel they belong
  to (live or not, with "See channel") and a preview of that channel's other
  sub emotes of the same tier — one public Twitch request, no account needed.
  A badge shows its title ("3-Month Subscriber"…) in high resolution. A GIF
  from Twitch's GIF keyboard shows in large with its title and author, where
  it comes from (GIPHY), a link to its GIPHY page and its link to copy. In the
  live chat, the multistream, the pinned message, a message thread and the
  VOD and clip chat; VoiceOver can open it too.
* ⭐ **Favorite emotes** — long-press an emote (in the chat or the picker), or
  **Add to favorites** on its card: the picker's **Favorites** tab, first and
  opened first when it has emotes usable in this chat, keeps them in the order
  you added them (up to 100). The list follows your account, shared with the
  website (`favoriteEmotes`), and is in the backup.
* 🙅 **Hide an emote** — long-press it in the chat, or **Hide this emote** on
  its card: it then shows as the typed word, from any source (Twitch, BTTV,
  FFZ, 7TV), in the live, VOD and multi-live chat. Settings → Chat → Hidden
  emotes lists them (up to 200) to show them again; the list follows your
  account, shared with the website (`hiddenEmotes`).
* 🏅 **Badges** — global and channel-specific, resolved through Helix.
* 🪪 **Chat identity** (Settings → Chat, with the web session) — pick the
  badge shown next to your name, on Twitch too, like twitch.tv's own setting:
  the global one (Prime Gaming, Turbo, an event…), shown in every chat, and,
  for the channel playing (live or VOD, the player can stay minimized), that
  channel's own (subscription, bits…), which replaces it there.
* 🕘 **Recent messages** — Twitch sends nothing from before you join, so the
  last messages are fetched from `recent-messages.robotty.de` (third party) and
  marked with a clock.
* ⌨️ **Autocomplete** — emotes and names suggested as you type. The iOS
  keyboard’s predicted words and autocorrect are on (Settings → Chat →
  Keyboard suggestions, to turn off if iOS corrects your emotes). Swipe the
  chat down or tap it to hide the keyboard without sending; reducing the
  player hides it too. 🧪 The swipe now closes the keyboard at once: following
  the finger, the resizing chat interrupted the gesture halfway and the
  keyboard stayed stuck on screen.
* 🗑 **Deleted messages** — optionally kept struck through instead of vanishing.
* 🎨 **Username colour** — changed through Helix (needs a re-login after the
  permission was added).
* 👤 **Tap a message** — opens the person's card: avatar, name and badges, when
  the account was created and, when Twitch tells, since when they follow the
  channel; **Mention** (adds `@name` to your message), **Hide** (as in the chat
  settings) and **Channel** (opens their page); then their recent messages in
  this chat, with the reply thread below. Reply and copy too.
* 💬 **Conversation history** — tapping the "↩ @someone: …" line above a reply
  opens the whole conversation instead of scrolling back to the original
  message: the original message, then every reply of that thread still in
  memory, oldest first, centered on the reply you tapped. If the original
  message has already left the chat, its line is rebuilt from what Twitch
  sends with each reply (author and text). Tap a message there to open its
  card (reply, the person).
* 📌 **Pinned messages** — compact banner with badges, emotes, who pinned it and
  a countdown; collapse it to a chip. Shown in landscape too, along with polls,
  predictions and raids; there, **Hide** under them folds them all into one
  line of icons (with the poll or prediction countdown) — tap it to bring them
  back. The choice is remembered (Settings → Chat → Customization).
* 🎁 **Drops card** — when the channel runs a drops campaign, a card at the top
  of the chat shows the reward, the watch time it takes, the end date and a
  link to the details, like in the Twitch app; dismissed, it stays away for
  that campaign (Settings → Chat → Customization → Channel drops).
* 🎟 **Special Events** — Twitch's own reward campaigns (category Special
  Events, e.g. "1 Month of Apple TV") hide on their own, the channel's drops
  stay (Settings → General → Customize the app → Chat · banners).
* 📊 **Polls, predictions, hype train** — vote, bet channel points on a
  prediction, see the countdown, the results and the winning outcome. Each
  outcome shows, like the Twitch app, the points bet on it, its return ratio
  (1:1.7), how many people bet and the biggest bet; your bet shows what it
  would win. Once
  betting is closed, a prediction folds down to its title and your bet, and a
  finished poll to its winning choice; tap to see the bars. The hype train is
  shown from the moment it is incoming, like on Twitch: its checkmarks, how many
  more supports it needs and a countdown, then its departure, the time left on
  each level and a bar with the progress of the current level, and a short
  "level complete" / "Hype Train complete" message — no Twitch account needed
  (the time left also shows in the folded icon row). Each banner has a × that tucks it
  into a single chip above the chat (in portrait, landscape and multi-live) —
  tap the chip to bring them back; a new poll or prediction still shows up.
* 🚀 **Raids** — follow the streamer to the raided channel automatically;
  incoming raids shown with a link to the raider. Each of these can be switched off.
* 🔦 **Highlights & filters** — messages mentioning you or containing your words
  stand out; hide bots, `!commands`, muted words or someone in particular.
  **Hide gifted subs** (Settings → Chat, off by default) hides the
  "X gifted a sub to Y" lines, one per person and dozens at once when
  someone gifts a batch; the batch message stays, and the lines already in
  the chat go too. Synced with the website (`hideGiftSubs`) and kept in the
  backup. 🧪 **Hide watch streaks** (off by default) does the same for the
  "X watched N streams in a row" lines (`hideWatchStreaks`), and **Plain
  highlighted messages** (off by default) shows messages sent with
  "Highlight My Message" (Channel Points) like the others, without their
  yellow background and stripe (`plainHighlights`); both synced with the
  website and kept in the backup.
* 🦓 **Alternating line background** (Settings → Chat, off by default) —
  every other line on a tinted background, gray or a color (purple, blue,
  green, orange, red), to follow a busy chat. Only the lines actually shown
  count (hidden ones don't break the pattern); not on the video when the chat
  sits on it. Synced with the website and Android (`chatAltBg`) and kept in
  the backup.
* 🤖 **Bot commands** — a channel's Nightbot, StreamElements, Fossabot and
  Moobot commands without typing `!commands`: from the chat's ⋯ menu, or from
  the channel page, live or offline (tap one to copy it).
* 💬 **Chat of an offline channel** — an offline channel's page has a Chat
  button: Twitch keeps its chat open between streams, so you read and write
  there as during a live (no points without a live). When the channel goes
  live meanwhile (checked every 30 s while the chat is open), a “… is live”
  banner with a **Watch** button closes the chat and starts the live — not
  on its own, you may be typing.
* 🔥 **Watch streak** and a **follow / unfollow** button. Unfollowing, from the
  player or a channel page, asks for confirmation first; from the player, the
  same dialog can hide the button (Settings → Chat → Customization → Follow
  button above the chat).
* 🎁 **Channel Points** — balance, rewards, and automatic bonus chest claiming.
  While a chest is waiting, the points sheet has a "Claim bonus" button: once
  tapped (or while an automatic claim runs), it shows a spinner and stays
  greyed out until Twitch answers; extra taps are ignored.
  🧪 Twitch's own **Highlight My Message** and **Send a Message in Sub-Only
  Mode** sit in the same list, sorted by price with the channel's rewards,
  with Twitch's icon and color, when the channel turned them on and at its
  price (or Twitch's default one): write a message (one line, 500 characters
  at most, with a counter), it's sent with your web session and comes back in
  the chat by itself, highlighted for the first (Settings → Chat → Plain
  highlighted messages applies). The second only shows while the chat is
  subscriber-only, and never to a subscriber, moderator, VIP or the channel
  itself (badges from the chat, otherwise your subscription read with the
  web session); a reward the channel hides from subscribers is hidden from
  them too.
  Raids are joined with your Twitch web session, like on twitch.tv, so the raid
  bonus is earned too (main player; the raid banner shows it).
  Settings → Channel points tracks, like drops, the time watched and the points
  earned by watching (passive points, streaks, chests; not prediction
  winnings): right now, in total and per channel, on this device.
  Passive points need the "minute watched" sent to Twitch's statistics address
  every minute; when an ad blocker or a filtering DNS cuts that address off,
  the minute goes through the TwitchUnblock server instead (your own Worker
  first, if set; 🧪 then the fallback server, the main one last), so it still
  counts. After two failures in a row the server
  is used first, and the direct route is tried again every 15 minutes. When
  the device itself refuses the address — iOS 27.0 answers "bad URL" for
  Twitch's perfectly valid `https://spade.twitch.tv/track`, a filtering DNS
  says the host doesn't exist — the server is used right away and the direct
  route only tried again after 6 hours. A minute that went through the
  server is only an information line in the log (nothing was lost); an error
  is logged, once per session, only when a minute couldn't go at all, or
  when Twitch refused it.
* ⏱ **Chat synced with the video** (Settings → Chat, on by default) — live
  messages arrive almost instantly while the picture is seconds behind, so
  each one waits until the video catches up: your delay behind live as the
  other viewers see it (from the stream's timestamps, so it doesn't drift
  each time the playlist reloads), minus about 2 s for their reaction time,
  60 s at most. The delay follows the player on its own: it grows when the
  video stalls or falls behind, and shrinks when you jump back to live
  (**Live**, the seek bar, catching up) — waiting messages then come out in
  order over a few seconds instead of all at once. Your own messages, the
  app's notices and the banners (pinned, polls, predictions, raids) are never
  delayed, and moderation also applies to waiting messages. Main player's
  live only: not VODs (their chat already follows playback), rewinds through
  the recording, multi-live or chat only. A ⏱ −6 s badge above the chat (in
  portrait) shows the delay — tap it for real-time chat (or to sync again),
  long-press it to nudge it by ±1 s (also in Settings).
* 📼 **Chat replay** — replayed in sync with playback position.
* 📋 **More in the chat's ⋯ menu**:
  * **Chat only** hides the video and gives the chat the whole screen (not
    in an offline channel's chat).
  * **Refresh emotes and badges** empties their cache and fetches
    everything again.
  * **In chat** (*Dans le chat*) lists who's in the chat, like Twitch's
    Community tab — the channel, its moderators, its VIPs, then everyone
    else, alphabetically, with a username search; tapping someone opens
    their card. Twitch only gives the
    full list to moderators (after **Enable moderation tools**); for
    everyone else it lists the people who chatted since the chat opened,
    history included, sorted by their badges.
  * 🛡️ **Moderation tools** — when you
    moderate the channel, a person's card (tap their name, or pick them in
    **In chat**) gets **Delete message**, timeouts (1 min, 10 min, 1 h,
    24 h), **Ban** (asks first) and **Unban**. The first time, **Enable
    moderation tools** (*Activer les outils de modération*) asks Twitch for
    one more permission (see who's in the chat, ban, delete messages); later
    sign-ins ask for it again until you sign out. The app knows you moderate
    from your badge in that chat.
  * **Username color** gives your name one of Twitch's 15 colors, on your
    Twitch account too (signed in only).
* 🔢 **Character counter** — past 400 characters, a counter (“420/500”)
  shows by the message box, and turns red past 480. A message longer than
  500 characters isn't sent.

### Drops

* 🎁 **Drops page** (Settings → Drops) — your campaigns in progress with their
  progress bars, every open campaign (all games) with its rewards, a **Claim**
  button and automatic claiming, a step-by-step guide, and a live status that
  tells you whether the stream you're watching counts.
* 📈 **Progress while you watch** — since October 2026, Twitch only counts drops
  when your own account loads the stream. During a live with drops, the app does
  that with small requests, without downloading the video a second time (not
  needed when the live already plays through your account, ad-free with your
  sub).
* 🔔 **Notifications** — told when a drop is ready to claim, or when the app
  has claimed it for you (Settings → Drops → Notify me). With the app open it's
  a banner inside the app, even if notifications aren't allowed.
* Needs the Twitch web session, like channel points. Game accounts must be
  linked: Twitch no longer grants rewards without it.

### Twitch Recap

* 📅 **Your year on Twitch** (Settings → Twitch Recap) — like
  twitch.tv/annual-recap: hours watched, days, chat messages, gifted subs, hype
  trains, clips, your most watched channels **with their hours** (tap one to
  open it), your categories and emotes, and the streamer side if you stream
  (hours streamed, peak viewers, new followers and subs, new Affiliate or
  Partner). Past years since 2023 are chips at the top.
* 🔄 **Nothing to update each December** — the app finds the newest year on
  its own (the current year as soon as Twitch has it for your account, else
  the year before), and its request adapts to the fields Twitch has that year.
* 📣 **Announced on Home** — when your new recap comes out (checked in
  December, and in January for the year before), a card on Home says so:
  **See my recap** opens it, ✕ hides it until next year. It doesn't show once
  you've opened that year's recap, and you can turn it off in Settings →
  Customize (Home · cards).
* Needs the Twitch web session, like drops. Same screen on the website (with
  the TwitchUnblock Connect extension 0.7.0) and in the Android app.

### Chat layout

* 📐 **Resizable** — drag the small handle between video and chat (no line
  across the picture), from 20 %; the width is remembered. On the side
  away from the Dynamic Island (or notch), the chat also uses the screen's
  safe margin instead of leaving it empty, so the picture gets bigger.
* 🪟 **Three landscape layouts** — a column beside the picture, translucent over
  the picture, or folded away. Left or right (Settings → Chat → Chat position
  in landscape) applies to both: the column then sits on that side and the
  video makes room for it, like "beside the picture" on the website. Over the
  picture, the chat can also go in a corner (top or bottom half), like on
  Apple TV. The player's buttons shift with the chat's width and side so
  nothing is ever covered.
* 🧲 **Drag the chat around** — over the picture, grab the small handle at the
  top of the chat and drag it away from the facecam: when you let go, it snaps
  to the nearest of its six places (the four corners, or the middle of the
  left or right edge at full height), shown while you drag. The place is kept,
  the same setting as Settings → Chat → Chat sizing → **Chat position in
  landscape**.
* 🔠 **Sizing** (Settings → Chat, *Chat sizing* card) — font size, message
  spacing, badge and emote scale, with a live preview.
* 🕒 **Timestamps** (same card, on by default) — the time in front of each
  message: turn it off to hide it. **Time format**: 12 h or 24 h, Auto
  follows the device, or pick one (the log follows it too).
* 📺 **Turn off chat** (Settings → Chat, off by default) — video only, asked
  for on Discord: the chat isn't loaded at all, its button leaves the player
  and double-tapping no longer brings it back, so it can't reopen by
  mistake. In portrait the video takes the whole screen, centred; in
  landscape it plays as with the chat folded. Kept on this device only (not
  in the backup or Sync my settings), like on the website. 🧪
* 🙈 **Hide the message box** (Settings → Chat → Show the message box, on by
  default) — for those who only read: the room goes to the messages, in
  portrait, landscape and multi-live; channel points and the chat's ⋯ menu
  stay as small buttons at the bottom right of the chat.
* 🔕 **Hide the chat's bell, chat mode and crown** (Settings → General →
  Customize the app → Chat · banners) — the notification bell stays on the
  channel page, and channel points move to the chat's ⋯ menu (also there in
  landscape, where the crown never shows).

### Finding things

* 🎞️ **Discover** — a tab with one live per screen to swipe up through, like
  Twitch's feed: top streams in your top language (hidden channels and
  categories left out), each playing a muted preview (360p, 160p on mobile
  data) through the usual live sources. The speaker button turns the sound
  on (it stays on from one page to the next until you leave the tab). **Clips**
  shows the most viewed clips of the last 24 hours from those channels, on a
  loop. Name, title, tags, category, viewers, **Follow**, share, and hide the
  channel or its category; tap the video for the full player (sound, chat), or
  the name or picture for the channel's page. Previews stop as soon as a player
  or multi-live opens, and come back when it closes. Settings → General →
  **Customize the app** hides it. Settings → Player → **Autoplay in
  Discover** (on by default, kept in the backup; also in the Android app):
  off, a page only shows its picture, with ▶︎ to start its preview on demand
  (it stops when you swipe to another page); a tap still opens the live.
  **Following** (between Live and Clips) is the same feed with only the
  channels you follow that are live (Twitch account and this device), most
  watched first; it reloads after 2 minutes, or with Retry when none is live. 🧪
  Settings → General → **Recommended in Discover** (off by default, under
  Recommendations, kept in the backup; also in the Android app) puts the
  channels Twitch recommends to you first in Live, before the top streams;
  the ones you follow are left out, they have their own feed. 🧪
* 📺 **Live preview on a channel page** — a live channel's page plays a muted
  preview of the live over its thumbnail, like on Twitch (360p, 160p on mobile
  data; same speaker button as Discover); a tap on it opens the live. Nothing
  plays under an open player or in the background. Settings → Player → **Live
  preview on a channel page** (on by default, kept in the backup) turns it off. 🧪
* 🏠 **Home** — your followed channels that are live (up to 300 at once), top
  streams (in your top streams language — Settings → General → Top streams,
  your device's by default — or worldwide; without an account, **Load more**
  adds 30 at a time).
* 🧪 ✨ **Live channels for you** — under your live followed channels on Home
  (Following tab), up to 10 lives Twitch recommends, as rows: picture, name,
  category and viewers. A tap opens the live; a long press offers the channel,
  multi-live or hiding it. With the web session they're your account's own
  recommendations, otherwise generic ones in the app's language. Channels you
  follow (Twitch account or this device), pinned or hidden ones are left out.
  The list is reloaded with your followed channels (kept 5 minutes), and
  nothing shows when Twitch has none or doesn't answer.
* 🧪 👥 **…'s viewers also watch** — 5 lives close to a channel, as Twitch shows
  them next to a live: on a channel's page, in a row you swipe sideways under
  the live preview (before the VODs), and in the player, at the bottom of a
  live's card (tap its title). No account needed; the channel itself and
  hidden ones are left out, and nothing shows when the list is empty.
  Settings → General → **Recommendations** (on by default) turns off both
  lists.
* ▶️ **Continue watching** — at the top of Home, the VODs you started (more
  than 30 s watched, not finished), latest first (up to 10), with their
  progress; a tap resumes where you stopped, as from My VODs. Hide it in
  Settings → General → Customize the app.
* ✋ **Continue watching menu** — long-press a video there: **Resume**, or
  **Remove from the list** (its resume point is forgotten; it stays in My VODs).
  When you're logged in, it's forgotten on your account too: your other
  devices and the website no longer bring the old position back. Otherwise
  the account always keeps the furthest position of each VOD.
* 📜 **Long lists without an account** — a channel's VODs and clips, the
  categories and the live channels in a category keep loading past the first
  100 without logging in (the next pages are asked the way Twitch's Android
  app does). If Twitch ever refuses, your Twitch account takes over for
  categories, lives and clips, or a short note says so.
* 📍 **Pinned streamers** — long-press a followed channel (live or offline) →
  **Pin to the top of Following**: pinned ones come first, with a small pin.
  Their live streams are sorted by viewers among themselves (or in the order
  you pinned them: Settings → General → Customize → **Pinned sorted by
  viewers**).
* 🔝 **Most watched first** — Settings → General → Customize
  → **Followed channels order** → **Most watched**: after the pinned ones,
  Following puts first the channels you watch most on this device (lives and
  VODs; the time halves every 30 days, so recent watching counts more), then
  by viewers. Offline follows the same order, then by name. The watch time
  stays on the device (300 channels at most), like on the website.
* 🙈 **Hide channels and categories** — long-press a stream in Top or in a
  category → **Hide this channel** or **Hide the "…" category** (or
  long-press a category card). They leave Top, the category grid and category
  pages; Top tops itself up so it doesn't get shorter. What you follow or pin
  is never hidden, search still finds the channels and categories themselves
  (with **Hidden · Show again**) but leaves out their live streams and VODs,
  and Settings → General lists them to show them again. Kept on the
  device and in the backup file (same format as the website).
* 🏷 **Hidden tags** — in the same list (Settings → General → **Hidden channels and
  categories**, always there, with the tags counted; “N hidden
  here · Manage” under Top, a category or search results opens it too), type
  the tags whose streams you don't want to see (« vtuber », for example),
  separated by commas, or long-press a stream → **Hide the "…" tag** (its
  tags, five at most). Streams carrying one leave Top, category pages and
  search, like a hidden channel; what you follow or pin still shows.
  Compared without case, as Twitch does (letters and digits, no « # »), 100
  at most; synced with your account and the website (« hiddenTags ») and
  kept in the backup file.
* 🎮 **Categories** — browse by game, then the live channels in it, filtered
  by language if you like (all, or a single one — kept for every category).
  Search puts the exact match first ("valorant" → VALORANT), with sharp box
  art. Counts past a million read 1.2M (they read 1234.6k before, on iPhone,
  Apple TV and Android). Every category shows its viewers — the Top, search results and the
  followed ones, those of your Twitch account included —, asked 15 at a time:
  since November 2026, Twitch refuses a GQL request with more than 15 aliases,
  and the single request for 100 returned nothing. A category you follow on Twitch shows as followed on its page, and
  unfollowing it there removes it from your Twitch account (web session).
  With the web session connected, **Follow** on a category's page also
  follows it on your Twitch account (the same request as twitch.tv's heart);
  if Twitch refuses (integrity check, session), it stays followed in the app
  and the log says why. Without it, follows stay on the device, as before,
  and the categories your Twitch account follows still show (read from your
  username, like on the website).
  Errors and empty lists have **Retry** / pull to refresh.
* 🗂️ **Followed categories your way** — Settings → General → Customize the app → Followed categories: **Compact** covers (3 per row on iPhone, more on a wider screen) and the order (most watched first, as before, or A → Z).
* 🏷 **Stream tags** — language, DropsEnabled… under each live stream, like on
  Twitch.
* 🔍 **Search** — type anything and the results come in tabs, like Twitch's
  results page: **Channels** (live ones first, with viewers or followers),
  **Categories**, **Live** (streams whose title, tags, category or name
  match) and **VODs** (with their channel), each tab with its count. Live
  streams and VODs from hidden channels or categories are left out (unless
  you follow them); channels and categories you searched for still show,
  marked hidden. A category opens its live channels, and **‹ Results for
  "…"** brings you back from a channel without searching again. A channel
  link (or `@name`), a VOD link or ID (a `?t=` link starts at that time) or
  a clip link still opens directly. The last 10 searches are kept on the
  device under the field, each removable, or **Clear** them all (also
  cleared with the history in Settings). Emptying the field (✕, or erasing
  the text) goes back to that start screen, from results, a category or a
  channel. On a channel, the VOD keyword
  filter can also look through older VODs (**Search older VODs**). Next to
  it, a game filter (**All games** by default) lists the games of the
  loaded VODs with their count — every game played in a VOD, read from its
  chapters, not only the one it started with; picking one shows the VODs
  where it was played (and the unlisted broadcasts of that game), and when
  fewer than 12 are loaded, older pages are fetched (up to 5 at a time).
* 🗓 **Schedule** — a channel with a streaming schedule gets a **Schedule**
  tab: its next streams in your device's day and time, with length, title,
  category, **Every week** for recurring ones and **Canceled** ones struck
  through, plus its vacation if it announced one. When it's offline, its page
  says **Next stream: Tuesday · 8:00 PM** (or "On vacation until …") right
  under its name. Read with your Twitch account if you're signed in, or
  publicly without one; a channel without a schedule shows nothing more.
* ℹ️ **About** — a channel's description, followers, social links and panels.
* 🕒 **History** — recently watched VODs and channels, each removable.
* 🔄 **Cloud sync** — watch progress and history follow your Twitch account, so
  you pick up where you left off on another device. Every send reads the backup
  first and merges, so what the website or another device added is kept (and
  nothing is sent until a read has worked). What's on this device is never
  dropped because the backup lacks it — an old website tab or another device
  can send an outdated list — so a VOD watched here never vanishes because of
  them. A VOD or channel removed here while signed in, or a history cleared
  while signed in, is removed from the backup right away and this device
  won't bring it back; the website or another device that still has it can
  send it again, and a removal made there isn't followed here. Removing or
  clearing while signed out only changes what this device shows. A resume
  point moved back here (VOD restarted) stays put on this device once it's
  past the first 30 seconds. Each account keeps its own history: switching
  accounts never mixes them, the previous account's history and resume points
  are set aside on the device as they were when it signed out (unsent changes
  included) and come back when it signs in again (up to 5 accounts, more
  while one still has unsent changes), and what you watch while signed out
  goes to the next account that signs in. 🧪 The backup is read again on
  coming back to the app at most every 30 minutes (launch included), instead
  of every 10; a send still reads it first.
* ⚙️ **Synced settings** — signed in, your settings follow your Twitch account
  on the website and your other devices (Settings → Twitch Account → **Sync my
  settings**, on by default): the chat settings shared with the website
  (timestamps, 12/24 h, deleted messages, recent messages loaded, bots,
  gifted subs, commands, hidden words and people, hidden and favorite emotes,
  highlighted words), the top streams language, Recent Streamers, the VOD
  speed, pinned channels, hidden channels, categories and tags, and the app's
  own customization
  (tabs, home, player buttons, chat banners, channel points chests, raids,
  ad-free with your sub, chat autocomplete, keyboard suggestions and the
  message box). Not
  synced, because they depend on the device: the app language, quality and
  mobile data, notifications and the Live Activity, downloads, the chat's
  sizes and landscape layout, fill screen, low latency, the chat synced with
  the video, the player type, the
  image cache and the home list layout. One document per account on the
  Worker (`/api/sync/prefs`), apart from the history backup — the 1.5.0 app
  and the Android app never touch it — in four parts, each with its own
  date: the latest change wins part by part, and pinned or hidden lists
  changed on both sides are merged (something removed on one side stays
  removed). Changes leave a few seconds after the last one, or when the app
  goes to the background; the account's settings are read at the history's
  pace (at most every 30 minutes, launch included 🧪). A device that never changed anything for
  the account first takes what the account has, adding its own lists
  (pinned, hidden, hidden chat words and people); one still on default
  values never sends them. Off, nothing is sent or applied on this device.
* 💾 **Backup & restore** — Settings → General → Backup: **Export** saves your
  channels (followed, pinned, hidden), followed categories, nearly every
  setting (language, qualities, chat, player, appearance, notifications,
  downloads; not the app icon, native tabs or your own Worker),
  the customization and Continue watching to a file — never your Twitch
  sign-ins, tokens or install ID. 🧪 The file is named after the platform, the
  app version and the date (`twitchunblock-ios-1.7.130-2026-12-22.json`,
  `mac` in the Mac app); any file name still imports. **Import** asks **Everything** or **Channels
  only**, adds without removing anything, then lists what it restored
  (unknown or invalid settings are skipped). Handy to move between the app
  and TU Test; older backups and the website's still import. The file picker
  copies the file into the app before reading it, so importing also works in
  LiveContainer without its « Fix File Picker » option.
* 🔁 **Send my settings to TU Test** (or **to TwitchUnblock** from TU Test) —
  same section, shown only when the other app is installed: it opens the
  other app with the whole backup in the link (compressed), and the other app
  asks **Everything** / **Channels only** / Cancel before importing, like a
  file. A backup too long for a link goes through the clipboard instead
  (kept 10 minutes, never sent to your other devices): the other app reads it
  after you confirm (iOS asks to allow pasting), or from **Import from
  clipboard** in its Backup section. A one-time transfer, not a live sync:
  install tools (Feather, SideStore, AltStore…) rewrite the app's
  entitlements, so a shared App Group wouldn't be reliable.
* ⬆️ **Update check** — the app tells you when a new version is out on the
  source, with a shortcut to Feather / SideStore / AltStore. **Later** keeps
  that version quiet for 3 days, app restarts included (a newer build alerts
  right away), and **Update alerts** (Settings → About, on by default) turns
  the alert off: the available version still shows in Settings → About.
* 🔢 **Build number** — Settings → About shows the version and its build
  (“Version 1.6.0 (build 352)”); a tap copies them, for a bug report.
* ☕ **Discord and Ko-fi** — two round buttons in the header, next to the bug
  button (on every tab, like the website's top bar), and a *Support me on
  Ko-fi* link under the Discord one in Settings → About
  (https://ko-fi.com/mxfia19). The header buttons ask first (“Open
  Discord?”, with where the link goes), so a stray tap opens nothing.
  🧪 Each of the three (Discord, Ko-fi, Report a bug) can be hidden in
  Customize the app → Header; they stay in Settings.
* 🩹 **Botched installs spotted** — when an install tool puts an old build under
  the latest version's number, the update alert explains it (old build N
  installed as X: delete the app and reinstall it from GitHub, after exporting
  a backup) and its button downloads the right IPA.
* 🔔 **Live notifications** — be told when a followed channel goes live
  (checked in the background, as often as iOS allows). For instant ones, even
  with the app closed, install the website as a web app: Settings → Features
  in testing → **Open the website** shows how (add it to the Home Screen,
  iOS 16.4 or later, open it from its icon, then Settings → Notifications →
  “Followed channels going live”); the website then sends them itself, with no
  third-party app. The **ntfy** notifications are gone: an app that had them
  on tells the backend to forget its topic (retried until it answers) and
  says once that ntfy can be uninstalled. **Notified channels** (same place)
  picks which followed channels the app notifies you about. The app's
  own notifications show the stream's thumbnail, are grouped per channel, and
  have **Watch** and **Stop notifying for this channel** (press and hold). A
  **bell** on a channel's page and next to **Follow** above the chat turns that
  channel's notifications on or off (shown when live notifications are on and
  you follow the channel).
  The background check asks iOS with the identifier the installed app's
  Info.plist allows, not a fixed one: an install tool that rewrites that list
  no longer gets it refused ("Unrecognized Identifier"). When iOS still won't
  allow it for this installation (it happens with some install tools, like
  SideStore), Settings says so plainly — live notifications can't arrive
  while the app is closed — instead of showing the raw error, which stays in
  the log with the app's identifier and the allowed list.
* ↕️ **Sort a category's lives** — chips above a category's live channels
  sort them by **Most viewers**, **Fewest viewers** or **Name (A → Z)**. The
  choice isn't kept for your next visit.
* 🏷️ **Filter a category by tag** — the **Tag** chip next to
  the language opens a field: type one or more tags (separated by spaces, 5
  at most), or tap one of the tags the loaded streams carry. Only the streams
  with every tag stay, like on twitch.tv (case doesn't matter), even when the
  list goes past the first 100. The tags are forgotten when you leave the
  category; ✕ on a tag removes it.
* 🏷️ **Filter the top streams by tag** — Home → **Top
  streams** has the same **Tag** chip, next to the language: only the streams
  with every tag, in your language or worldwide, page after page with **Load
  more** (also when you're signed in). The tags stay until you close the app.
* 🔎 **Suggestions while you type** — Search suggests channels as you type.
  Each one shows its avatar (with a red ring when live), a LIVE badge and
  the viewer count, and channels you've hidden are marked.
* 🔄 **Home refreshes itself** — when you come back to the app after more
  than a minute, every 3 minutes while Home is on screen, and when you pull
  it down.
* ➕ **Follow without an account** — signed out, **Follow** keeps the channel
  on this device. It shows in Following and live notifications cover it
  (Settings → Features in testing → Live notifications). Following a
  channel you had hidden shows it again. Your own channel (the
  account you're signed in with) has no **Follow** button: Twitch refuses to
  let an account follow itself.
* 🗳️ **Developer polls** — when I run a poll, a card shows on Home under
  the announcement. You vote anonymously (one vote per device), can change
  your vote until the poll ends, and can pick several answers when the poll
  allows it. You see the results once you've voted, and everyone sees them
  once the poll is over. ✕ closes the card for good. To hide every poll,
  turn the card off in Settings → General → Customize the app → Home ·
  cards. 🧪 The poll is read at launch and on coming back to the app at most
  every 30 minutes; the last one received stays on Home in between, and a
  vote is sent right away.
* 📼 **My VODs** — the tab lists your downloads, then the VODs you played
  with how far you got. A tap resumes, **Remove from history** takes one
  out, and **Clear** (after “Confirm?”) empties the list.

### Look & feel

* 🧩 **Customize the app** (Settings → General) — show, hide and reorder the
  tabs (and pick the one the app opens on), Home's live tabs and cards
  (Followed / Top / Offline, announcements, sign-in and web session cards,
  Continue watching, the Categories view), a channel page's tabs (VODs,
  Highlights, Collections, Clips, Schedule, About — the page opens on the first
  one shown), the player's bottom bar buttons (mute, PiP, reload,
  chat layout, rotation, and optionally sleep timer, multi-live and rewind;
  AirPlay too) and the chat banners (pinned message, drops, polls,
  predictions, hype train, raids, watch streak, Follow button). Drag ≡ to
  reorder; **Restore the default layout** puts everything back. Kept in the
  backup file.
* 🙈 **No Twitch account** (top of Customize the app) — for those who never
  log in: hides everything that needs an account or asks you to: the Twitch
  Account, Drops and Channel points pages of Settings (usage sharing moves to
  About), the points auto-claim and ad-free-with-my-sub settings, Home's
  sign-in cards, the log-in hints of the ad-break notice, the chat's ⋯ menu
  and predictions, and Create a clip. Followed channels stay on the device.
  It never hides anything while you're logged in (app account or web
  session): the switch is greyed out and says so. Kept when restoring the
  default layout.
* 🎨 **Themes** — 7 accent colours and 3 backgrounds (dark, OLED black, slate),
  in Settings → General → Appearance.
* 📐 **Large screens** — on the iPhone Duo's inner display and on iPad, grids
  of lives, VODs, clips and categories show more, smaller tiles instead of two
  giant ones: the number of columns follows the available width (2 on any
  iPhone, 3 in portrait and 4 in landscape on the iPhone Duo's inner display,
  up to 5 on iPad), live through rotation, folding and Split View. Each grid
  keeps its proportions (16:9 previews, 3:4 box art). When the window is wide
  (700 pt and more: the inner display in landscape, iPad), the tab bar becomes
  a **column of tabs on the left**, leaving the whole height to the content;
  it follows Customize the app (order, hidden tabs) and goes back to the
  bottom as soon as the window narrows. The header, grids, tab bar and mini
  player stay clear of iOS's status column on the side of the iPhone Duo's
  displays; the tabs then go **into that column**, as a pill of icons at its
  bottom under the clock (like apps made for the Duo), in portrait too, and
  the header keeps a margin at the top even though the screen has none
  there. The full-size player in landscape hides that column (as an iPhone
  hides its status bar in landscape), so the picture uses the whole display,
  and its rotate button goes away when iOS doesn't let apps turn the screen
  (apps in a window, as on the inner display). Its buttons and text then keep
  clear of the display's rounded corners, since iOS leaves no margin on those
  sides (iPhones with a notch keep theirs, unchanged).
* 🧪 💻 **Flex mode on the iPhone Duo** (iOS 27.1 and later) — half fold the
  iPhone Duo like a laptop (fold across the screen) while the immersive player
  is open: the video moves to the top half, above the fold. The bottom half
  shows the chat; with the chat turned off (or none, like a clip without its
  VOD), it shows big tiles like YouTube's player on foldables, within reach
  when the Duo sits on a table: a card with the streamer and the title, then
  mute, the chat (when there is one: it then takes the place below the fold,
  and a chat button in the picture's bottom bar turns it back off) and ⋯
  (no longer at the top of the picture in this mode) at the top; −10 s, play/pause (wider) and +10 s over the free
  height; a progress card; the bottom bar's buttons as tiles at the bottom
  (without mute, at the top, nor rotate, which a folded Duo can't do); they fade out with the picture's controls after a few seconds,
  and a tap on the video or the black area brings them back. The clock and
  the Dynamic Island's background are hidden, so the video stays in the top
  half (the same goes for the video alone in portrait, chat turned off). Open
  the Duo flat or fold it the other way and the player goes back to normal.
  Not in Chat only or with Apple's player.
* 🧪 📐 **iPhone Duo in portrait** (either display, not folded, the app's
  player) — the clock is hidden in portrait too, with the chat on as with it
  off, so it no longer pushes the video down, and the picture goes from edge
  to edge instead of stopping at the status column. The chat and the player's
  buttons stay clear of it. Any other iPhone is unchanged.
* 🧪 🔎 **Search in Settings** — a field at the top of the menu looks through
  every setting's name and explanation, in the app's language, ignoring
  accents and capitals. Tap a result to open its page right at that setting.
* 🧪 🛠 **Fixes from the December review** (not yet tried on devices):
  * *My proxy*: the check that tells whether an ad break is over goes through
    the proxy too, like the playlists it reads.
  * *Channel pages*: when Twitch doesn't answer, VODs, highlights, playlists
    and clips say so with **Retry** instead of “none” or “not found”; on the
    Apple TV too, for videos.
  * *VOD chat*: near the edge of a stream still being recorded, the chat asks
    for more every 30 s instead of stopping for good (Apple TV too). Opening
    another VOD quickly no longer gives it the first one's emotes.
  * *Live chat*: messages kept while the app is in the background follow
    moderation, and never show up in the next channel's chat.
  * *Channel points*: a chest already there when you open the stream is
    claimed automatically; rewards and balance of the previous channel no
    longer appear after a quick switch.
  * *Relays*: a network drop on the device no longer sets a relay aside for
    30 minutes. A Worker that doesn't answer costs 8 s at most on VODs with
    muted parts.
  * *Ad breaks*: three failed backup streams no longer turn the switch off
    until the stream is reopened (tried again after 10 minutes); when your
    account's stream fails, the ad-free source is tried even if its links are
    old.
  * *Followed channels* beyond 1,000 are read too. *Live notifications*
    aren't skipped when only the device's own follows fail to load.
  * *Downloads*: a piece that can't be stored counts as missing instead of
    leaving the download “in progress”.
  * *Apple TV*: when Twitch refuses to renew the sign-in with the app open,
    Following asks you to sign in again instead of showing an error forever.
* 🧪 **Native tabs** (Settings → Features in testing, iOS 26 and later, off by
  default) — iOS's own Liquid Glass tab bar instead of the app's: it shrinks
  while you scroll and the system places it for each screen (iPad, iPhone Duo).
* 🔠 **Text size** — the app follows iOS's text size (Display & Brightness →
  Text Size, or Accessibility → Larger Text), as soon as you change it, up to
  Accessibility 2: Home, Discover, search, channel pages, settings and chat
  messages (on top of the chat's own size). Or pick a size for the app alone,
  from 80 % to 200 %, in Settings → General → Appearance → **Text size**; a video that's playing keeps going. At the accessibility sizes, cards
  get twice as wide (one column on iPhone) and list rows put the details under the thumbnail; the
  player's controls over the video and the badges on thumbnails keep their size.
* 🖼️ **App icons** — seven to pick from in Settings → General → Appearance
  (Classic, Purple, Night, Light, Contrast, Neon and Twitch, the Twitch
  app's own icon, left out of TestFlight builds); the default one has dark
  and tinted versions, and “Contrast” stays the sharpest with iOS 26's clear
  and tinted icons. Drawn by `assets/icons/make_icons.py`; the alternate ones
  ship as separate PNG files (added by `buildipa.sh`), which is what works
  for apps installed with Feather. If the app was signed with a certificate's
  generic identifier (`TEAMID.*`, what Feather 2.9 and KSign 1.6 do with the
  generic profile of a purchased certificate), iOS refuses to change the icon:
  the app reads its own signature and says so. Feather's next version adds a
  **Merge Entitlements** option that fixes the signature.
  When the installing tool doesn't allow it (LiveContainer, GBox…), iOS's refusal is remembered and the picker gives way to a line saying why (it comes back with another version or signature).
* 🫧 **Liquid Glass** — optional on iOS 26: a floating tab bar and glass buttons
  over the picture.
* ⬆️ **Back to the top** — tap the tab you're already on to scroll Home (any
  live tab), Search or My VODs back to the top, or Discover back to its first
  page.
* 👈 **Swipe back** — swipe from the left edge to go back, as in iOS apps: in Settings (the page follows your finger), from a category's live channels and from a channel opened from search results. Once the swipe is recognized, the page stops scrolling up and down until you lift your finger.

### The rest

* 🧰 **Your own Worker** — Settings → About → Expert settings: if the official
  Workers go down (or the project disappears), give the address of your own
  (deployed from the [website's repository](https://github.com/MXFia19/TwitchUnblock-Web),
  on Cloudflare or with Docker). It's checked, then tried first for lives,
  VODs and playlists; a failed check says why (no answer, quota reached, not a
  TwitchUnblock Worker). iOS only allows `http://` on your local network: a
  Docker Worker on a server needs HTTPS in front of it (Caddy, Cloudflare
  Tunnel). **Send everything through this Worker** also moves
  history backups, feedback, announcements and polls, and the usage
  count there (your Twitch token is then sent to it — only for a Worker you
  host yourself).
* 🔒 **Chat restrictions said upfront** — above the message box, the room's
  modes (followers only and for how long, subscribers only, emotes only, slow
  mode, verified account…); the channel's chat rules to accept before your
  first message, like on Twitch; and when Twitch refuses a message, it's
  removed and the reason shown in your language instead of looking sent;
  banned from the chat, it switches to read-only (see above).
* 🧭 **Guided tour** — at first launch the app asks for your language, then
  walks you through the real screens, with a veil and a bubble on each part.
  Replay it anytime from Settings → About → **Replay the tutorial**.
* 📰 **Changelog** — Settings → Changelog lists everything new, version by
  version, read from the app's source (the one Feather, SideStore or
  AltStore installs from). When a new version is out, the update alert only
  shows what's new since yours.
* 🔗 **Open a live from a link** — `twitchunblock://live/<channel>` opens
  that channel's live in the app (`twitchunblock-test://live/<channel>` for
  TU Test).
* 💬 **Discord invite** — from the second launch, after the tour, a card
  invites you to the Discord: **Join the Discord**, **Later** or **Don't
  show again**. Joining or Don't show again stops it for good. The link
  stays in Settings → About.
* 📈 **App usage numbers** — Settings → Twitch Account → App usage (Settings
  → About with “No Twitch account”). **Refresh** shows how many use the app
  today, over 7 days and over 30 days, how often they came back (1 day only,
  2 to 6 days, 7 to 29 days, 30 days and up) and the split by version.
* 🌍 **Eight languages** — English (default), French, Spanish, Russian,
  Italian, Japanese, Traditional Chinese (Taiwan) and Arabic 🧪, on the iPhone
  and the Apple TV (where the default is the Apple TV's own language, English
  when it isn't one of the eight). The Russian translation was made with AI; the Italian one was
  contributed by Domenico-lel, the Japanese one by kinboy56 and the
  Traditional Chinese one by trend0522 (both made with AI), the Arabic one
  by ipapplus (🧪, the layout stays left to right for now), newer texts
  translated with AI. For these four, the iPhone app says so next to the
  language picker, with a button to report a mistake.
  On the iPhone, Settings → General → **App language** opens the list on its own page, like iOS's settings.
* 🐞 **Bug reports & ideas** — a form in the header, in Settings and in the
  player menu, screenshots included. Logged in, a report is signed with your
  Twitch account (a switch, on by default); otherwise you can add a nickname —
  so the developer knows it's you from one report to the next (both remembered
  on the device). **My reports** shows where each one stands
  (received, seen, accepted, in progress, in test build, done, declined; *in test build*: the fix or feature is already in the test build, not yet in the regular app) and the developer's reply,
  and lets you answer back; a badge flags new replies, and open conversations
  refresh on their own. A reply (or a new status) also shows up as a banner
  inside the app — notifications allowed or not; replies are checked every
  minute while the app is open — and as a notification while the app is in the
  background (without permission, the banner waits until you come back); tap it
  to open **My reports**. A report that's done or declined, with the developer
  having the last word, is no longer checked (opening it still looks once);
  answering it brings it back. A report signed with your Twitch account is
  linked to it (the app sends its Twitch token along, never the web session,
  and the Worker checks the login): after reinstalling the app, or on another
  device or the website, signing in with that account brings it back to
  **My reports** with its conversation (checked at launch, at sign-in and when
  the list opens, at most every 10 minutes; pulling the list down asks again).
  A report signed with a nickname, or not signed, stays on the device that
  sent it.
* 📣 **Developer announcements** — a card at the top of Home (published from
  /stats or Discord, same as on the website and Android), with reactions.
  It can carry **Report a bug** and **Suggest an idea** buttons, which open
  the report form on that kind; ready-made templates ask for bug reports and
  ideas (after an update, for instance). 🧪 Read at launch and on coming back
  to the app at most every 30 minutes; the last one received stays shown in
  between.
* 👥 **Switch account** — sign in with another Twitch account from Settings.
  After logging out, the next sign-in asks which account to use instead of
  quietly reusing the previous one.
* 🔐 **Web session check** — the Twitch web session has no known expiry date;
  it's verified at launch and at sign-in, and you're told when it needs
  restoring instead of channel points silently going quiet (restoring asks
  you to sign in again rather than reusing the dead session). It must also be
  the app's account: another account is refused at sign-in (and disconnected
  if found later), so points, drops and predictions never go to the wrong
  account — when the session changes, drop progress stops or carries on with
  the new one, and a live playing through your account (ad-free with your sub)
  reloads with the new session or without one.
* 📺 **Connect an LG TV** — Settings → Twitch Account → **Connect an LG TV**
  (offered once the web session is connected) scans the QR code shown by the
  TwitchUnblock app for LG TVs (webOS) and hands that TV your Twitch web
  session, so it watches with your account (ad-free on channels you're subbed
  to, followed channels) without typing anything on the remote. How I keep it
  safe: the session is encrypted end to end on the iPhone (AES-256-GCM, a
  fresh nonce each time) with a key the TV draws at random and that only
  exists inside the QR code — the Worker only ever holds the encrypted packet,
  hands it to the TV once and drops it after 5 minutes at most. The packet
  only goes to a Worker the app already knows (the official one, its fallback,
  or your own Worker from Expert settings), at the address written in the app:
  a code pointing anywhere else is refused, so a rigged QR code can't send
  your session to someone else's server. Nothing leaves the iPhone before you
  confirm, and the token never appears in the logs. Limits: whoever shows you
  a code receives your session if you confirm, so only scan the one on your
  own TV; the TV then has the same access as twitch.tv signed in, and logging
  out on the iPhone doesn't sign it out (log out on the TV, or change your
  Twitch password to end every session); the TV must use the same Worker as
  the iPhone. The camera is used for nothing else, and nothing is recorded.
* 📊 **Usage count** — logged in, your Twitch account (counted once across the
  app and the website); logged out, a random install ID. Plus the app version,
  the app language, iPhone or iPad, the iOS version and how many lives and
  VODs were started (which source served a live, failures, ad breaks seen,
  each with the hour it came, the source of the live and its type — Twitch's
  pre-roll or the channel's own break — counters only, so the website's
  /stats keeps the ad-free proxies apart from the account and official Twitch),
  at most once an hour. No channels watched, no IP address. Switching it off
  erases it server-side. Public numbers: [/stats](https://twitchunblock-web.pages.dev/stats). See
  [`Sources/Services/UsageService.swift`](Sources/Services/UsageService.swift).
* 🪵 **System logs** — everything the app does, visible in Settings, in the
  app's language (written in French, translated when shown: numbers and names
  stay as they are). Share them as text or export them as a `.txt` file
  (Files, AirDrop, Mail…): shared or exported, they're in English whatever
  the app's language, like the recent errors attached to a bug report.
  Categories (PLAYER, NETWORK…), settings changes and details built on the fly are translated too; only iOS's own error messages stay in iOS's language.
  The log also tells a freeze from a crash: while the app is in the
  foreground, a separate thread checks every half second that the main
  thread still answers. Blocked for 3 seconds or more, it writes "Main thread
  blocked" with how long once it's free again; closed while still frozen,
  the next launch says "The app was stopped while frozen" instead of "probable
  crash". A playback error shows iOS's error domain and code next to its
  message ("Cannot Complete Action" alone didn't say which error it was),
  and a restart of iOS's media services is logged, with the audio session set
  up again so the next playback isn't silent.
  "Main thread blocked" (and "stopped while frozen" at the next launch) now
  also gives the last step the main thread recorded before the freeze, with
  how long before it started: loading a new item, replacing it in the player,
  `play()`, a quality picked in the menu, a seek… — and, without adding log
  lines, each part of the player's half-second timer (seekable window,
  lock screen, segment time, chat delay, live edge), the ad break watcher
  and the item's ad metadata (`logger.mark`, a fixed text: nothing
  allocated).
* 🔎 **Detailed log** — a switch at the top of the log screen (Apple TV:
  the **Recent errors** section at the bottom of the Account tab), off by default. While it's on, the app records
  much more, kept apart from the normal log (3,000 lines at most) so it never
  pushes the normal lines out: every step of a playback start or quality
  change with its time on the main thread, item state, waiting reasons,
  what iOS says of each quality it plays (bitrate announced and measured,
  stalls, dropped frames), seeks, PiP and AirPlay, the audio session (output
  changes, interruptions, iOS's media services lost), each live playlist read
  (segments, ad breaks, size), every network request but images — badges,
  emotes, thumbnails — (method, host and path without its parameters,
  GraphQL operation, status, time, size), the chat's
  message rate, each switch of the player between portrait and landscape
  layouts (with its area and margins), memory warnings, device temperature
  and Low Power Mode. The
  "Detail" filter shows these lines mixed with the others, and sharing or
  exporting the log includes them. A bug report, or a reply in its
  conversation, then carries the last 400 lines (the form says so before
  sending), with tokens, signatures and authorization headers removed on the
  device and again on the server. Detailed lines are written for the
  developer and aren't translated (`logger.trace` / `logger.step`, ignored by
  `tools/log-translations`); a network call goes through
  `URLSession.tracedData(for:)`, the same as `data(for:)` when the switch is
  off. The Apple TV has no bug report form, so its log section gets
  **Send the log to the developer**: a few words, the recent errors and, if
  the switch is on, the detailed lines (the answer comes on Discord).
  See [`Sources/Services/Logger.swift`](Sources/Services/Logger.swift).

---

## 🔧 Settings reference

Every setting of the iPhone, iPad and Mac app, page by page in the app's order: Settings → Twitch Account, General, Player, Chat, Drops, Channel points, Features in testing, About; then those of the [Apple TV](#apple-tv). The [website and LG TV app](https://github.com/MXFia19/TwitchUnblock-Web/blob/main/DOCUMENTATION.md#settings-reference) and the [Android app](https://github.com/TwitchUnblock/TwitchUnblock-Android#-details-in-french) have their own.
A setting stays on the device where you change it, unless its line says “Synced with your Twitch account (Sync my settings)”; a line ending in 🧪 is only in the test builds for now.
After an update, a new or changed setting carries a **New** or **Changed** (*Nouveau*, *Modifié*) badge next to its title, and its page a dot in the Settings menu, until that setting has been on screen; a first install shows none.

### Settings → Twitch Account

This page is hidden, like Drops and Channel points, while “No Twitch account” is on (Settings → General → Customize the app).

#### Twitch Account

- **🟣 Log in with Twitch** (*🟣 Se connecter avec Twitch*) — button · Signs the app in to your Twitch account (“API login”: chat, followed channels and Top). Once you're signed in it becomes **Logout** (*Déconnexion*), which asks “Are you sure you want to log out?” first.
- **Switch account** (*Changer de compte*) — button · Twitch asks for your credentials: sign in with the other account. Signed in only.
- **Sync my settings** (*Synchroniser mes réglages*) — on by default · Keeps chat settings, the top streams language, VOD speed, customization, and pinned and hidden channels the same on the website and on your devices signed in to this account. Language, quality, notifications and appearance stay specific to each device. Signed in only.
- **Web session (points)** (*Session web (points)*) — button **Log in** (*Se connecter*) / **Logout** (*Déconnexion*) · A second Twitch sign-in, for channel points, drops, and ad-free viewing on channels you're subbed to. Logging out doesn't ask first. When Twitch rejects the session (it expired, or it belongs to another account), a banner offers **Restore the session** (*Rétablir la session*).
- **Connect an LG TV** (*Connecter une TV LG*) — button · Scan the code shown by the TwitchUnblock app on your LG TV: the TV then watches with your account, without signing in on it. Needs the web session first, since that's what the TV receives.

#### App usage

- **Share my usage** (*Partager mon utilisation*) — on by default · Sends a usage count at most once an hour. Logged out, it uses a random install ID; logged in, your Twitch account, so you count once across the app and the website. It also sends the app version, language, device, iOS version, plays and ad breaks seen, but never the channels you watch or your IP address. Turning it off erases it all from the server. While “No Twitch account” is on, this card is in Settings → About instead.

### Settings → General

#### Language

- **App language** (*Langue de l'app*) — default: English · The app's language: Français, English, Español, Русский, Italiano, 日本語, 繁體中文 or العربية 🧪 (Arabic: text only, the layout stays left to right; the tour at first launch asks too). Russian, Italian, Japanese and Traditional Chinese are translated with AI and come with a **Report a translation mistake** (*Signaler une erreur de traduction*) button.
- **Top streams** (*Top des lives*) — default: Device (your device's language) · Streamer language used by Top streams on Home and by Discover. Pick a language or keep your device's. Synced with your Twitch account (Sync my settings).
- **Streams as a list** (*Lives en liste*) — off by default · Shows live streams in a list like on Twitch (thumbnail on the left) instead of a grid, on Home, in categories and in search. The grid/list button on Home switches it too.
- **Recent Streamers** (*Streamers récents*) — on by default · Shortcuts in Search to the channels you opened last. Turned off, opened channels are no longer remembered. Synced with your Twitch account (Sync my settings).
- **Recommendations** (*Recommandations*) — on by default · “Live channels for you” under your followed channels on Home (your account's own with the web session, otherwise generic ones in the app's language), and “…'s viewers also watch” on a channel page and in a live's card in the player (tap its title). Turned off, both lists disappear and nothing is requested from Twitch. Kept in the backup file. 🧪
- **Recommended in Discover** (*Recommandées dans Découvrir*) 🧪 — off by default, shown while Recommendations is on · The channels Twitch recommends to you come first in Discover's Live feed, before the top streams. In the backup file.

#### Customize the app

- **Tabs, home, player, chat** (*Onglets, accueil, lecteur, chat*) — button · Opens the customization sheet, to show, hide and reorder tabs, Home, player buttons and chat banners (see “Settings → General → Customize the app” below).

#### Hidden channels and categories

- **Channels (n) · Categories (n)** (*Chaînes (n) · Catégories (n)*) — nothing hidden by default · Hidden channels and categories no longer show up in Top or in categories; search still finds them, and what you follow is never hidden. Tap **Show again** (*Réafficher*) next to one, or **Show all again** (*Tout réafficher*, after “Confirm?”). To hide one, long-press a stream or a category → Hide. While no channel or category is hidden, the card only says so and has no button, even with hidden tags. The same list also opens from “{n} hidden here · Manage” under Top, a category or search results. Synced with your Twitch account (Sync my settings). The button is always there (**Hidden tags**, *Tags masqués*, while nothing is hidden), with **· Tags (n)** added once tags are hidden.
- **Hidden tags** (*Tags masqués*) — empty by default · Tags separated by commas (e.g. “vtuber, asmr”): streams with one of them leave Top, categories and search. Up to 100. You can also long-press a stream → Hide the “…” tag. The field sits in the same list, which you can reach from Settings any time. Synced with your Twitch account (Sync my settings).

#### Appearance

- **Accent color** (*Couleur d'accent*) — default: Twitch purple · Twitch purple, Blue, Green, Pink, Orange, Red or Teal (*Violet Twitch, Bleu, Vert, Rose, Orange, Rouge, Turquoise*).
- **Background** (*Fond*) — default: Dark · Dark, OLED black or Slate (*Sombre, Noir OLED, Ardoise*).
- **Text size** (*Taille du texte*) — default: System size · **System size** (*Taille du système*) follows the size chosen in iOS (up to Accessibility 2), or pick one size for the whole app: 80 %, 87 %, 93 %, 100 % (iOS's default), 113 %, 127 %, 140 %, 167 % or 200 %. Each choice shows an “Aa” preview at its size; the controls over the video keep theirs. Not synced (it depends on the screen).
- **App icon** (*Icône de l'app*) — default: Classic · Classic, Purple, Night, Light, Contrast, Neon or Twitch, the Twitch app's own icon (*Classique, Violet, Nuit, Clair, Contraste, Néon, Twitch*). “Contrast” stays the sharpest with iOS 26's clear or tinted icons. Some install tools (LiveContainer, GBox…) don't let the app change its icon; the row then says so. Not in the backup file.
- **Liquid Glass** (*Verre liquide*) — off by default · Floating tab bar and glass buttons, iOS 26 style. iOS 26 or later only (greyed out before).

#### Auto-claim chests

- **Auto-claim chests** (*Obtenir les coffres auto*) — on by default · Collects channel point chests as soon as they appear. Hidden while “No Twitch account” is on. Synced with your Twitch account (Sync my settings).

#### Sleep timer

- **Set** (*Régler*) — button · Stops playback when the delay runs out: 15, 30 or 45 min, 1 h, 90 min, 2 h, or a custom duration from 1 to 720 min. While the timer runs, the button reads **Edit** (*Modifier*) and shows the time left, and its sheet offers **+15 min** and **Cancel**.

#### History

- **Clear** (*Effacer*) — button · After “Confirm?”, erases your watch history, recent searches and resume points, which also empties Continue watching. When you're signed in, the copy on your account is erased too.

#### Backup

- **Export** (*Exporter*) — button · Saves your channels (followed, pinned, hidden), settings, customization and Continue watching to a file, to bring them to TU Test, a reinstall or the website. Your Twitch sign-ins are never in it. 🧪 The file is named `twitchunblock-ios-<version>-<date>.json` (`mac` in the Mac app).
- **Import** (*Importer*) — button · Restores a backup file. **Everything** (*Tout*) brings back channels, settings and Continue watching; **Channels only** (*Chaînes seulement*) brings back followed, pinned and hidden channels and followed categories. Nothing is removed.
- **Send my settings to {app}** (*Envoyer mes réglages à {app}*) — button · Opens the other app (TU Test or TwitchUnblock), which takes your channels, settings and Continue watching once you confirm. No file needed. Only shown when the other app is installed.
- **Import from clipboard** (*Importer depuis le presse-papiers*) — button · Imports a backup that the other app put in the clipboard. Only shown when the clipboard holds one.

#### Emote & badge cache

- **Clear** (*Vider*) — button · Empties the emote and badge cache now; its size and file count show under “Storage used”.
- **Clear on exit** (*Vider en quittant*) — on by default · Empties the cache when you leave the stream or the app.

### Settings → General → Customize the app

A sheet opened with **Tabs, home, player, chat** (Settings → General → Customize the app).

#### No Twitch account

- **No Twitch account** (*Sans compte Twitch*) — off by default · Hides everything that needs an account or asks you to log in: the Twitch Account, Drops and Channel points pages of Settings, Home's sign-in cards, log-in reminders in the player, chat and predictions, and clip creation. Followed channels stay on this device. Can't be turned on while you're logged in (app account or web session). **Restore the default layout** leaves it as it is.

#### Tabs

- **Tabs** (*Onglets*) — all shown by default · Home, Discover, Search and My VODs (*Accueil, Découvrir, Recherche, Mes VODs*): hide some, or drag ≡ to reorder them. At least one tab always stays. Synced with your Twitch account (Sync my settings).
- **Tab at launch** (*Onglet au lancement*) — default: Home · The tab the app opens on. Synced with your Twitch account (Sync my settings).

#### Home · live tabs

- **Home · live tabs** (*Accueil · onglets des lives*) — all shown by default · Following, Top streams and Offline (*Suivis, Top streams, Hors ligne*): hide or reorder them. At least one stays. Synced with your Twitch account (Sync my settings).
- **Followed channels order** (*Ordre des chaînes suivies*) — default: By viewers · **By viewers** or **Most watched** (*Par spectateurs* / *Les plus regardées*), after the pinned channels: Most watched puts first the channels you watch most on this device (recent time counts more), then by viewers; Offline follows it too, then by name. The watch time itself stays on the device and isn't in the backup file. Synced with your Twitch account (Sync my settings).
- **Pinned sorted by viewers** (*Épinglées triées par spectateurs*) — on by default · Live pinned channels stay at the top of Following, most watched first. Turned off, they keep the order you pinned them in. Synced with your Twitch account (Sync my settings).

#### Home · cards

- **Home · cards** (*Accueil · cartes*) — all shown by default · Developer announcements, Developer polls, Sign-in invitation, Web session reminder, Twitch Recap is out, Continue watching and Categories view (*Annonces du développeur, Sondages du développeur, Invitation à se connecter, Rappel de la session web, Rétrospective Twitch disponible, Continuer à regarder, Vue Catégories*). Each card only shows when it applies: an announcement or poll running, no account, no web session, your new Twitch Recap out (December, January), a VOD you started. “No Twitch account” forces the two sign-in cards and the recap card off. Synced with your Twitch account (Sync my settings).

#### Followed categories

- **Cover size** (*Taille des jaquettes*) — default: Normal · **Normal** or **Compact** (*Normale* / *Compacte*) for Home → Categories → Followed. Compact fits 3 covers per row on iPhone, more on a wider screen. Synced with your Twitch account (Sync my settings).
- **Order** (*Ordre*) — default: Most viewers · **Most viewers** or **Name (A → Z)** (*Plus de spectateurs* / *Nom (A → Z)*) for your followed categories. Synced with your Twitch account (Sync my settings).

#### Channel page · tabs

- **Channel page · tabs** (*Page d'une chaîne · onglets*) — all shown by default · VODs, Highlights, Collections, Clips, Schedule and About (*VODs, Temps forts, Collections, Clips, Programme, À propos*): hide or reorder them. The page opens on the first tab shown; Schedule only appears when the channel has one. Synced with your Twitch account (Sync my settings).

#### Header

- **Header** (*En-tête*) — all shown by default · Discord, Ko-fi and Report a bug (*Discord, Ko-fi, Signaler un bug*), the round buttons at the top of the screen: hide any of them. Discord, Ko-fi and reports stay in Settings. Synced with your Twitch account (Sync my settings). 🧪

#### Player · bottom bar

- **Player · bottom bar** (*Lecteur · barre du bas*) — default: Mute, Picture in Picture, Reload, Chat layout (landscape) and Portrait / landscape shown; Sleep timer, Multi-live and Rewind hidden · The immersive player's buttons, left to right (*Couper le son, Image dans l'image, Recharger, Disposition du chat (paysage), Portrait / paysage, Minuteur de veille, Multi-live, Rembobiner*): show, hide or reorder them. PiP, chat, multi-live and rewind only show when they apply; sleep timer, multi-live and rewind also stay in the ⋯ menu. Synced with your Twitch account (Sync my settings).
- **AirPlay (top)** (*AirPlay (en haut)*) — shown by default · The AirPlay button at the top of the player. It can be hidden but not moved. Synced with your Twitch account (Sync my settings).

#### Chat · banners

- **Pinned messages** (*Messages épinglés*) — on by default · Same switch as in Settings → Chat → Customization. Synced with your Twitch account (Sync my settings).
- **Channel drops** (*Drops de la chaîne*) — on by default · Same switch as in Settings → Chat → Customization. Synced with your Twitch account (Sync my settings).
- **Special Events** (*Special Events*) — on by default · Twitch's own reward campaigns (“1 Month of Apple TV”…), shown as a card like drops on many channels. Hiding them still shows the channel's drops. Greyed out while Channel drops is off. Synced with your Twitch account (Sync my settings).
- **Live events** (*Événements du live*) — on by default · Same switch as “Polls & predictions” in Settings → Chat → Customization. Synced with your Twitch account (Sync my settings).
- **Polls** (*Sondages*) — on by default · The channel's polls, as a chat banner. Greyed out while Live events is off. Synced with your Twitch account (Sync my settings).
- **Predictions** (*Prédictions*) — on by default · The channel's predictions, as a chat banner. Greyed out while Live events is off. Synced with your Twitch account (Sync my settings).
- **Hype Train** (*Train de la Hype*) — on by default · The hype train, as a chat banner. Greyed out while Live events is off. Synced with your Twitch account (Sync my settings).
- **Raid system** (*Système de raid*) — on by default · Same switch as in Settings → Chat → Customization. Synced with your Twitch account (Sync my settings).
- **Watch streak** (*Série de visionnage*) — on by default · Same switch as in Settings → Chat → Customization. Synced with your Twitch account (Sync my settings).
- **Follow button above the chat** (*Bouton Suivre au-dessus du chat*) — on by default · Same switch as in Settings → Chat → Customization. Synced with your Twitch account (Sync my settings).
- **Notification bell** (*Cloche des notifications*) — on by default · The live notification bell next to Follow above the chat, shown when live notifications are on and you follow the channel. Hidden here, the bell stays on the channel page. Synced with your Twitch account (Sync my settings).
- **Chat mode (followers, slow…)** (*Mode du chat (followers, lent…)*) — on by default · A line above the message field showing the room's limits (followers-only, slow mode…), so you know before you write. Hidden, a refused message still says why. Synced with your Twitch account (Sync my settings).
- **Channel points button (crown)** (*Bouton des points (couronne)*) — on by default · The channel points button next to the message field. Hidden, channel points move to the chat's ⋯ menu. Synced with your Twitch account (Sync my settings).

#### Restore the default layout

- **Restore the default layout** (*Rétablir la disposition d'origine*) — button · After a confirmation, tabs, home, player buttons and chat banners go back to how they were at first launch. “No Twitch account” is kept.

### Settings → Player

#### Video player

- **Immersive player** (*Lecteur immersif*) — on by default · Controls and info over the picture, fading out on their own. Turned off, you get Apple's player with its own controls, PiP and system full screen.
- **PiP when leaving the player** (*PiP en quittant le lecteur*) — off by default · Minimizing a live or VOD while it plays (swipe down, back arrow) opens it in Picture in Picture instead of the mini player. Immersive player only. In LiveContainer's multitasking mode, Picture in Picture is off and the row says to use single-app mode.
- **Swipe from the edge to close** (*Fermer en glissant depuis le bord*) — off by default · Swipe in from the left edge of the screen to close the player, like ✕.
- **Double-tap ±10 s on lives** (*Double appui en direct : ±10 s*) — on by default (a choice you made in an earlier version stays) · On a live, double-tap the left or right of the picture to go back or forward 10 s, like on a VOD and in the Android app. Turned off, double-tapping a live in landscape shows or hides the chat. With it on, double-tapping the middle third in landscape still shows or hides the chat.
- **Volume and brightness by swiping** (*Volume et luminosité en glissant*) — off by default · In landscape, in the immersive player: swipe up or down on the right third of the picture for the volume, on the left third for the brightness. In the middle, swiping down still minimizes the player. Not offered on a Mac: the iPhone app through PlayCover, or the Mac app from its next build.
- **Background playback** (*Lecture en arrière-plan*) — default: Keep playing · What happens with the screen locked or in another app, even in PiP: **Keep playing**, **Audio only** (less data) or **Pause** (*Continuer / Audio uniquement / Pause*). Saved in the backup file. 🧪 With **Pause** or **Audio only**, PiP no longer starts on its own when you leave the app (both players), and a PiP you opened yourself closes when you leave it (immersive player).
- **Low latency mode** (*Mode latence basse*) — on by default · Stays as close to live as possible, like on Twitch. It may buffer a bit more on a slow connection. Applies to the next stream you open.
- **Watch ad-free with my sub** (*Regarder sans pub avec mon abonnement*) — on by default · If you're subscribed to the channel (or have Turbo), the stream goes through your Twitch account: no ad breaks, just like on Twitch, and Twitch sees your account watching. Needs the web session. Hidden while “No Twitch account” is on. Synced with your Twitch account (Sync my settings).
- **Higher qualities (if the channel offers them)** (*Qualités supérieures (si la chaîne les propose)*) — off by default · 1440p and above, sometimes in HEVC or AV1, on channels using Enhanced Broadcasting; they go through your account (web session). Without a sub or Turbo, playback drops to 1080p without ads during Twitch ad breaks, then comes back. The row shows what this device can decode. Greyed out while “Watch ad-free with my sub” is off, and hidden while “No Twitch account” is on. Applies to the next stream you open.
- **During ad breaks: another source or 360p** (*Pendant les pubs : autre source ou 360p*) — on by default · When Twitch puts an ad break (or an ad at the start) into the live, the player first tries the other source in your quality (official Twitch, or Moldova if you already watch through official Twitch); if it has an ad too, Twitch’s preview stream (the “autoplay” player, 360p at most), which Twitch almost never fills with ads. It comes back to your source and quality when the break is over. 🧪 If they all have an ad, it's filtered out, its countdown shows, and the player takes the first stream whose ad ends. 🧪 Also applies to multi-live and the vertical picture. Not with Higher qualities through your account (they have their own switch). Synced with your Twitch account (Sync my settings).
- **Live source order** (*Ordre des sources du direct*) — default: Moldova (test), then Official Twitch (ads) (*Moldavie (test)*, *Twitch officiel (pubs)*) · Sources are tried in this order: if one doesn't answer, the next takes over. Reorder them with **Move up** / **Move down** (*Monter* / *Descendre*), or reset with **Default order** (*Ordre par défaut*). The list can gain or lose a relay without an app update: the default order follows it, and an order you changed keeps its first source. Your own sources and proxies go first, and picking a source in the player's menu moves it to the top. No source blocks the channel's own ad breaks; if you're subscribed, use “Watch ad-free with my sub”.
- **My source** (*Ma source*) — empty by default · Address of your own luminous-ttv server (https://…); it goes to the top of the source order. **Add a source** (*Ajouter une source*) adds more, up to 5.
- **My proxy** (*Mon proxy*) — empty by default · Your own HTTP proxy (host:port, e.g. a TTV LOL PRO proxy), with an optional **Username** and **Password** (*Identifiant* / *Mot de passe*). The playback token and the stream's playlists go through it; the video itself still comes from Twitch. It goes to the top of the source order, and the next source takes over if it doesn't answer. **Test the proxy** (*Tester le proxy*) checks it. Pasting user:pass@host:port fills the three fields, and **Add a proxy** (*Ajouter un proxy*) adds more, up to 5. The password stays in the device's keychain, never in the backup.
- **Preferred quality** (*Qualité préférée*) — default: Source (original) · The quality a live or VOD starts in: Source (original), 1080p, 720p, 480p, 360p, 160p or Audio only (*Source (originale)*, …, *Audio uniquement*). If it isn't offered, the closest one below is used. Picking a quality in the player replaces it.
- **Quality on mobile data** (*Qualité en données mobiles*) — default: Auto (follows speed) · On mobile data, lives and VODs start in this quality: **Auto** (*Auto (selon le débit)*), **Same as Wi-Fi** (*Comme en Wi-Fi*), 720p, 480p, 360p or Audio only. Auto follows your connection speed, so the picture no longer freezes when the network weakens.
- **Autoplay in Discover** (*Lecture automatique dans Découvrir*) — on by default · The Discover page on screen plays a muted preview. Turned off, each page shows just the picture, with ▶︎ to start the preview; a tap still opens the live.
- **Live preview on a channel page** (*Aperçu du direct sur la page d'une chaîne*) — on by default · A live channel's page plays a muted preview instead of its thumbnail, like on Twitch (160p on mobile data). Turned off, just the thumbnail. 🧪
- **Fill the screen (landscape)** (*Remplir l'écran (paysage)*) — off by default · In landscape, zooms the picture to the edges and crops some of the top and bottom. Turned off, the whole picture shows with even bars on the sides. No effect in portrait.
- **Blurred background instead of black bars** (*Fond flou au lieu des bandes noires*) — off by default · When the picture doesn't fill the screen, a blurred, enlarged copy of the video replaces the black bars. Immersive player only (iPhone, iPad, Mac); turns itself off in Picture in Picture, in Low Power Mode and when there are no bars. Uses a bit more battery. Kept in the backup file. 🧪
- **Restore muted sound** (*Rétablir le son des passages coupés*) — on by default · Twitch mutes VOD parts with copyrighted music. For a day or two after the stream the original is still available, and the app puts it back when it can. No effect over AirPlay.
- **Download on Wi-Fi only** (*Télécharger en Wi-Fi seulement*) — off by default · Nothing downloads over cellular data: a download waits for Wi-Fi, then resumes on its own. It's the same switch as in the download sheet.
- **Chat in multi-live** (*Chat dans le multi-live*) — on by default · The chat of the video you hear (replayed for a VOD), next to the mosaic, or below it on an iPhone in portrait. Its tabs show another video's chat. The mosaic's chat button switches it too.
- **A chat under each video** (*Un chat sous chaque vidéo*) 🧪 — off by default, shown when Chat in multi-live is on · Multi-live with exactly two videos, on a screen wider than tall: each video has its own chat below it, both visible at once, instead of a single chat next to the mosaic. The two-column button in the mosaic's bar switches it too. Kept in the backup.
- **Spatial audio (AirPods)** (*Audio spatial (AirPods)*) — default: Automatic · **Off** (*Désactivé*) turns spatial audio, and with it head tracking, off in the app. iOS doesn't let an app pick “Fixed”: use Control Center → touch and hold the volume → Spatial Audio, or turn off “Follow iPhone” in the AirPods Accessibility settings for every app.
- 🧪 **Audio compressor** (*Compresseur audio*) — off by default · Evens out loud peaks and quiet parts, like FrankerFaceZ's (same settings as on the website and Android). Only shown on iOS 27 or later, and not in the Mac app: before iOS 27, Apple doesn't let an app process the sound of a stream. Not applied with AirPlay video, where the TV plays the stream itself.
- **Live Activity** (*Activité en direct*) — on by default · Shows what's playing (channel, title, playback) on the Lock Screen and in the Dynamic Island. Turned off, it goes away right away. iOS 16.2 or later. It does nothing on a Mac, where it's hidden from the Mac app's next build.
- **Show latency** (*Afficher la latence*) — off by default · A player badge showing how far behind live you are, in seconds.

### Settings → Chat

#### Chat behaviour

- **Turn off chat** (*Couper le chat*) — off by default · Video only: no chat, no chat button, and double-tapping doesn't bring it back. In portrait the video fills the screen (the clock goes away, as in landscape). This device only. 🧪
- **Show the message box** (*Afficher la zone d'envoi*) — on by default · The text field, emotes and Send button under the chat. Hidden, for those who only read, the messages get the room, live and in landscape; points and the ⋯ menu stay at the bottom right of the chat. Synced with your Twitch account (Sync my settings).
- **Load recent messages** (*Charger les messages récents*) — on by default · Twitch sends nothing from before you join, so the app fetches the recent lines from recent-messages.robotty.de, a third-party service. Synced with your Twitch account (Sync my settings).
- **Autocomplete** (*Autocomplétion*) — on by default · Suggests emotes and names while you type. Synced with your Twitch account (Sync my settings).
- **Keyboard suggestions** (*Suggestions du clavier*) — on by default · Predicted words above the keyboard, and iOS autocorrect. Turn them off if iOS keeps correcting your emotes. Synced with your Twitch account (Sync my settings).
- **Return sends the message** (*Entrée envoie le message*) — off by default · The Return key sends your message. Turned off, Return hides the keyboard and the ➤ button sends.
- **Show deleted messages** (*Afficher les messages supprimés*) — off by default · Keeps moderated messages, struck through, instead of removing them. Synced with your Twitch account (Sync my settings).
- **Hide bots** (*Masquer les bots*) — off by default · Hides messages from bots such as Nightbot, StreamElements and Fossabot. Synced with your Twitch account (Sync my settings).
- **Hide gifted subs** (*Masquer les subs offerts*) — off by default · Hides the “X gifted a sub to Y” lines, one per person, which come by the dozen when someone gifts a batch. The batch message stays. Synced with your Twitch account (Sync my settings).
- **Hide watch streaks** (*Masquer les séries de visionnage*) — off by default · Hides the “X watched N streams in a row” lines that people share in the chat. Synced with your Twitch account (Sync my settings). 🧪
- **Plain highlighted messages** (*Messages mis en évidence sans couleur*) — off by default · Messages sent with “Highlight My Message” (Channel Points) look like the others, without their yellow background and stripe. Subs, announcements and mentions keep their color. Synced with your Twitch account (Sync my settings). 🧪
- **Hide commands** (*Masquer les commandes*) — off by default · Hides messages starting with “!”. Synced with your Twitch account (Sync my settings).
- **Chat synced with the video** (*Chat synchronisé avec la vidéo*) — on by default · Live messages wait for the video to catch up, and the delay follows the player (stalls, back to live). Your own messages show right away. The ⏱ badge above the chat turns it off or on.
- **Sync adjustment** (*Ajustement de la synchro*) — default: 0 s (−20 to +20 s) · Chat still ahead of the video? Add a few seconds. Behind? Take some off. A long-press on the ⏱ badge above the chat does it too. Shown while “Chat synced with the video” is on.
- **Muted words** (*Mots masqués*) — empty by default · Words separated by commas: messages containing them are not shown. Up to 50. Synced with your Twitch account (Sync my settings).
- **{n} hidden user(s)** (*{n} personne(s) masquée(s)*) — nobody by default · The people you hid in the chat (message card → **Hide in chat**). **Clear** shows them all again, after “Confirm?” (*Confirmer ?*). Only shown once someone is hidden. Synced with your Twitch account (Sync my settings).
- **Hidden emotes** (*Émoticônes masquées*) — none by default · Emotes you hid show as the typed word; this list shows them again one by one or all at once. To hide one, long-press it in the chat, or open its card → **Hide this emote** (*Masquer cette émoticône*). Up to 200. Synced with your Twitch account (Sync my settings).
- **Chat identity** (*Identité dans le chat*) — button · The badge next to your name, everywhere (global badge) or on one channel. Like on twitch.tv, the badge you pick shows in every chat, on Twitch too. Needs the web session.
- **Highlighted words** (*Mots surlignés*) — empty by default · Words separated by commas: messages containing them, or mentioning you, stand out. Up to 30. Synced with your Twitch account (Sync my settings).

#### Customization

- **Pinned messages** (*Messages épinglés*) — on by default · Shows the pinned message banner. Synced with your Twitch account (Sync my settings).
- **Channel drops** (*Drops de la chaîne*) — on by default · A card at the top of the chat when the channel has drops; it can be dismissed. Synced with your Twitch account (Sync my settings).
- **Follow button above the chat** (*Bouton Suivre au-dessus du chat*) — on by default · The Follow button above the messages in the player. The channel page keeps its own. Synced with your Twitch account (Sync my settings).
- **Watch streak** (*Série de visionnage*) — on by default · Shows your 🔥 watch streak badge. Synced with your Twitch account (Sync my settings).
- **Polls & predictions** (*Sondages & prédictions*) — on by default · Shows polls, predictions and the hype train. It's the same switch as “Live events” in Customize the app. Synced with your Twitch account (Sync my settings).
- **Raid system** (*Système de raid*) — on by default · Shows the raid banner and follows the raid to the raided channel automatically. Synced with your Twitch account (Sync my settings).
- **Collapsed banners in landscape** (*Bandeaux repliés en paysage*) — off by default · In landscape, puts the pinned message, drops, polls, predictions and raids on a single line above the chat; tap it to expand them. **Hide** (*Masquer*) under the banners in landscape turns it on too.

#### Chat sizing

- **Timestamps** (*Horodatage*) — on by default · Shows the time in front of each chat message. Turn it off to remove the time next to messages. Synced with your Twitch account (Sync my settings).
- **Time format** (*Format de l’heure*) — default: Auto · **Auto**, **12 h** or **24 h**, for chat messages and the log. Auto follows your device's setting. Synced with your Twitch account (Sync my settings).
- **Alternating line background** (*Fond alterné des lignes*) — default: Off · Puts every other line on a tinted background so the chat is easier to follow: Off, Gray, Purple, Blue, Green, Orange or Red (*Non, Gris, Violet, Bleu, Vert, Orange, Rouge*). Not when the chat sits on the video. Synced with your Twitch account (Sync my settings).
- **Font size** (*Taille du texte*) — default: 13 pt (10 to 20) · Size of the chat text.
- **Message spacing** (*Espace entre messages*) — default: 8 px (0 to 16) · Space between chat messages.
- **Badge scale** (*Taille des badges*) — default: 1× (0.5 to 2×) · Size of the badges next to names.
- **Emote scale** (*Taille des émoticônes*) — default: 1× (0.5 to 2×) · Size of the emotes in the chat.
- **Chat width** (*Largeur du chat*) — default: 32 % (20 to 60 %) · Width of the chat in landscape, whether it's a column or sits on the video. Dragging the handle between the video and the chat changes it too.
- **Chat position in landscape** (*Place du chat en paysage*) — default: Right, Full height · **Left** or **Right** (*Gauche* / *Droite*) puts the chat in a column beside the video or on top of it. On top of the video it can also sit in a corner: **Full height**, **Top** or **Bottom** (*Toute la hauteur* / *En haut* / *En bas*). In the player, dragging the handle at the top of the chat snaps it to the nearest corner or edge.
- **Reset to defaults** (*Rétablir les valeurs par défaut*) — button · Puts the font size, spacing, badge and emote scales, chat width and position, and timestamps back to their defaults, plus the alternating background. The time format is left as it is, and nothing asks first.

### Settings → Drops

Hidden while “No Twitch account” is on. Without the web session, the page asks you to connect it first with **Connect** (*Connecter*): drops go through your Twitch session, like channel points.

- **Earn drops while watching** (*Faire progresser les drops*) — on by default · Twitch only counts drops when your account loads the stream itself. During a live with drops, the app does that quietly, with small requests and without downloading the video twice.
- **Claim automatically** (*Obtenir automatiquement*) — on by default · As soon as a drop is complete, the app claims it for you. It checks every 5 min during a live, and when you open this page.
- **Notify me** (*Me prévenir*) — on by default · A notification when a drop is ready to claim, or when the app has claimed it for you. Turning it on asks for notification permission.

### Settings → Twitch Recap

Hidden while “No Twitch account” is on. Without the web session, the page asks you to connect it first with **Connect** (*Connecter*).

- **Years** — chips · The newest year is shown first and found on its own each December; tap an older year (since 2023) to see it.
- **Your most watched channels** (*Tes chaînes les plus regardées*) — list · Hours watched per channel; tap a channel to open its page (Settings close first).
- **Your full recap on twitch.tv** (*Ta rétrospective complète sur twitch.tv*) — link · Opens twitch.tv/annual-recap.

### Settings → Channel points

Hidden while “No Twitch account” is on. Points are only counted while your web session is connected.

- **Reset** (*Remettre à zéro*) — button · After “Clear the counted time and points?”, clears what this device counted: the minutes Twitch counts for points, and the points earned by watching (passive, streaks, chests), not prediction winnings.

### Settings → Features in testing

- **Show live player bar** (*Afficher la mini-barre des directs*) — on by default · Shows playback controls at the bottom when you minimize a live stream. When it's hidden, tap the same channel to reopen the player.
- **Live notifications** (*Notifications de live*) — off by default · Notifies you when a followed channel goes live, for both Twitch follows and follows on this device. The check runs in the background when iOS allows it. Turning it on asks for notification permission. The card then shows the last check and **Send a test notification** (*Envoyer une notification de test*), and warns when Background App Refresh is off.
- **Notified channels** (*Chaînes notifiées*) — all channels by default · Turns notifications on or off channel by channel, or for all of them with **Turn all on** / **Turn all off** (*Tout activer* / *Tout couper*). The row reads “All the channels you follow” or “{n} channel(s) without notifications”. Shown while Live notifications are on. The bell on a channel's page and above the chat, and “Stop notifying for this channel” (*Ne plus notifier cette chaîne*) on a notification, change it too.
- **Native tabs (Liquid Glass)** (*Onglets natifs (Liquid Glass)*) — off by default · Uses iOS 26's own tab bar instead of the app's: it shrinks while you scroll, and the system places it for the screen (iPad, iPhone Duo). Still in testing. iOS 26 or later only. Not in the backup file.

### Settings → About

- **Update alerts** (*Alertes de mise à jour*) — on by default · Tells you when a new version is out; **Later** (*Plus tard*) on the alert silences it for 3 days for that version. Turned off, the available version still shows here, next to **Check for updates** (*Vérifier les mises à jour*). Not in TestFlight builds.
- **Detailed log** (*Journal détaillé*) — off by default · In **Show system logs** (*Afficher les logs système*): records much more (player, network, chat) to understand a bug. Turn it on before reproducing the bug, and its last 400 lines go with your report. It never records passwords or tokens.

#### Expert settings

- **Personal Worker** (*Worker personnel*) — empty by default · If TwitchUnblock's Worker goes down or disappears, the app can use yours, deployed from the website's repository on Cloudflare or with Docker. Type its address, then tap **Check and use** (*Vérifier et utiliser*). It's tried first for lives, VODs and playlists, with the official Workers kept as a fallback. **Back to the official Workers** (*Revenir aux Workers officiels*) undoes it. Not in the backup file.
- **Send everything through this Worker** (*Tout passer par ce Worker*) — off by default · Also sends history backups, feedback, announcements and the usage count through it. Your Twitch token then goes to it (for backups), so only turn this on for a Worker you host yourself. Shown once a personal Worker is in use. Refused if that Worker has no D1 database.

### Other places

Choices the app remembers that you make outside Settings:

- **Chat layout (landscape)** (*Disposition du chat (paysage)*) — default: column · Each tap of this player bottom-bar button moves the landscape chat to the next layout: column beside the video, then over the picture, then hidden. The app remembers it. Double-tapping a live in landscape also hides the chat or brings it back.
- **Dragging the chat** — In landscape, dragging the handle between the video and the chat sets **Chat width**. Dragging the handle of a chat that sits on the video snaps it to one of six places and sets **Chat position in landscape** (Settings → Chat → Chat sizing).
- **Quality and source in the player's ⋯ menu** — Picking a quality replaces **Preferred quality** (picking “Auto” doesn't). Picking a source moves it to the top of **Live source order**.
- **VOD speed** — The speed you pick for a VOD in the ⋯ menu is kept for the next VODs. Synced with your Twitch account (Sync my settings). A live's catch-up speed (1× to 2×) only lasts until the app closes, and a clip's speed isn't remembered.
- **Vertical video** (*Image verticale*) — On a channel streaming in both formats, the choice made with the ▯ button is kept for the next streams.
- **⏱ badge above the chat** — A tap turns **Chat synced with the video** off or on; a long-press nudges **Sync adjustment** by ±1 s.
- **Hide** (*Masquer*) under the banners in landscape — turns on **Collapsed banners in landscape**.
- **Hide this button in the player** (*Masquer ce bouton dans le lecteur*) — In the player's unfollow dialog, this turns off **Follow button above the chat**.
- **Drops card ✕** — A drops card closed with ✕ stays away for that campaign.
- **Hide in chat** (*Masquer dans le chat*) — On a message's card, this adds the person to the hidden users (Settings → Chat). Synced with your Twitch account (Sync my settings).
- **Add to favorites** / **Hide this emote** (*Ajouter aux favoris* / *Masquer cette émoticône*) — Long-press an emote to add it to your favorites (up to 100) or hide it (up to 200). Synced with your Twitch account (Sync my settings).
- **Username color** (*Couleur du pseudo*) — In the chat's ⋯ menu: 15 Twitch colors. It changes your name's color on your Twitch account. Signed in only.
- **Enable moderation tools** (*Activer les outils de modération*) — off by default · In the chat's **In chat** list or on a person's card, when you moderate the channel. It asks Twitch for the moderation permission; later sign-ins ask for it again until you sign out.
- **Pin to the top of Following** (*Épingler en tête des suivis*) — Long-press a stream or a channel to keep its live at the top of Following. Synced with your Twitch account (Sync my settings).
- **Hide this channel** / **Hide this category** / **Hide the “…” tag** (*Masquer cette chaîne* / *Masquer cette catégorie* / *Masquer le tag « … »*) — Long-press a stream or a category. These fill Settings → General → Hidden channels and categories. Synced with your Twitch account (Sync my settings).
- **Home** — The grid/list button switches **Streams as a list**. The last live tab (Following, Top streams, Offline) is remembered, but the Top language chip (your language or World) isn't, and the Top **Tag** filter lasts until you close the app. Closing the web session reminder with ✕ hides it for 7 days. Announcements and developer polls closed with ✕ stay closed.
- **Categories** — The Followed / All tab and the language filter (shared by every category) are remembered; the sort chips are not, nor the **Tag** filter.
- **Multi-live** — The mosaic's chat button switches **Chat in multi-live**; with two videos on a wide screen, its two-column button switches **A chat under each video** 🧪. The list of videos in the multi-live is kept on the device.
- **Download sheet** — Its Wi-Fi only switch is **Download on Wi-Fi only**. The quality it suggests is your preferred one, at most 720p.
- **Later** (*Plus tard*) on the update alert — Quiets that version for 3 days, app restarts included.
- **Discord invite card** — Shows from the 2nd launch, after the tour, with **Join the Discord** (*Rejoindre le Discord*), **Later** (*Plus tard*) and **Don’t show again** (*Ne plus afficher*). Joining or Don't show again stops it for good.
- **Report form** — **Sign with my Twitch account** (*Signer avec mon compte Twitch*, on by default when you're signed in) and the nickname field (*Ton pseudo (facultatif, pour te reconnaître)*, when you're signed out, 30 characters at most) are remembered for your next report.

### Apple TV

The Apple TV app keeps all its settings in the **Account** tab (*Compte*), the last tab at the top, in the order below; they're stored on this Apple TV only.

#### Twitch account (Account tab, at the top)

- **Sign in with Twitch** (*Se connecter avec Twitch*) — signed out · Shows a QR code and a code to enter at twitch.tv/activate from your phone; once you approve, Following lists your followed channels. The only permission asked is reading the channels you follow, and everything else works without an account. While it waits, **Cancel** (*Annuler*) stops it; switching tabs doesn't.
- **Sign out** (*Se déconnecter*) — button, shown when signed in · Removes your Twitch account from this Apple TV; Following then asks you to sign in. Settings, Continue watching and hidden channels stay.

#### Settings (Account tab → Settings)

- **Language** (*Langue*) — the Apple TV's language (English if the app doesn't have it) · The app's language: Français, English, Español, Русский, Italiano, 日本語, 繁體中文 or العربية 🧪. It changes at once.
- **Live source** (*Source du direct*) — Automatic · Where lives come from: *Automatic* (today the Moldova relay first, then official Twitch), *Moldova (test)* (a TwitchUnblock relay in Chisinau first) or *Official Twitch (ads)* (Twitch's own stream first, which can carry ads). When the first one doesn't answer, the next ones are tried, the TwitchUnblock server last; the player's **Live source** menu changes this setting too.
- **Preferred quality** (*Qualité préférée*) — Source (original) · The quality lives, VODs and clips start in, or the closest one below when a stream doesn't have it: Source (original), 1080p, 720p, 480p, 360p, 160p or *Audio only* (sound alone). Picking a quality in the player's **Quality** menu replaces it; in multi-live, a lower choice also caps every tile.
- **Spatial audio (headphones)** (*Audio spatial (écouteurs)*) — Off · Off keeps the sound in stereo, as in the Twitch app; On lets tvOS spatialize it in AirPods or headphones (a large-room effect). Applies from the next video.
- **During ad breaks: another source or 360p** (*Pendant les pubs : autre source ou 360p*) 🧪 — On · When Twitch puts an ad in the live, the player and the multi-live switch to another source without ads, or to Twitch's preview stream (360p at most), then come back to your source and quality.
- **“Continue watching” row** (*Rangée « Continuer à regarder »*) — Above live channels · Where Following shows the VODs you started on this Apple TV: *Above live channels*, *Below live channels* or *Hidden*. While the row shows, a **Live** title heads the live channels.
- **Chat by default** (*Chat par défaut*) — Shown · Whether the chat sits on the picture of lives, VODs and clips (*Shown* or *Hidden*). A channel where you showed or hid it from the player's **Chat** menu keeps its own choice.
- **Chat side** (*Côté du chat*) — Right · Default side of the chat on the picture: *Left* or *Right*. A channel where you moved it from the player keeps its own place.
- **Chat height** (*Hauteur du chat*) — Full height · Default height of the chat: *Full height*, *Top half* or *Bottom half* (a corner, on the chosen side). A channel where you moved it from the player keeps its own place.
- **Forget per-channel chat settings (n)** (*Oublier les réglages propres aux chaînes (n)*) — button · Every channel goes back to the three chat defaults above; n is how many channels have their own. Only shown when at least one has.
- **Share my usage** (*Partager mon utilisation*) — On · Sends a usage count for the /stats page at most once an hour: a random install ID (plus your Twitch account when signed in, so you count once across the iPhone, the Apple TV and the website), the version, the language, the number of plays (live source, failures) and the ad breaks seen (hour, source, type). No channels watched, no IP address; turning it off erases it all from the server.

#### Hidden channels and categories (Account tab, under Settings)

- **<name> · Show again** (*<nom> · Réafficher*) — one button per hidden channel or category (the latest 50 of each) · Brings it back in Top, Categories and a category's lives. You hide one by pressing and holding the center button on a card (see Other places).
- **Show all again** (*Tout réafficher*) — button, shown when something is hidden · Brings back every hidden channel and category.

#### About (Account tab, under the hidden channels)

- **About** (*À propos*) — information · Shows “Version 0.1.N (build N)”, also written next to the Settings title, to check an update or report a problem.

#### Recent errors (Account tab, at the bottom)

- **Detailed log** (*Journal détaillé*) — Off · Records much more (player, network, chat) to understand a bug: turn it on, reproduce the bug, then send the log. No passwords or tokens; it stays on until you turn it off.
- **Send the log to the developer** (*Envoyer le journal au développeur*) — button · Say in a few words what happened (5 characters at least), then **Send** (*Envoyer*): the recent errors, the app version, the Apple TV model and the tvOS version go with it, plus the last 400 detailed lines when Detailed log is on. The reply comes on Discord.
- **🗑 Clear** (*🗑 Effacer*) — button, under the last 30 errors and warnings (only when there are some) · Empties the log kept on this Apple TV, so the list starts over.

#### Other places

- **Quality** (*Qualité*) — ticks the quality playing · In the player's bar: another quality plays at once and becomes the Preferred quality (anything above 1080p counts as Source). A paused video stays paused, a VOD keeps its place.
- **Live source** (*Source du direct*) — ticks the source serving the live (or Automatic) · In the player's bar, lives only: reloads the live from the picked source and saves it as the Live source setting. If that source gives nothing, the live goes on with the previous one, which stays ticked.
- **Show chat** (*Afficher le chat*) — follows Chat by default · Player's bar → **Chat**: shows or hides the chat for the channel you're watching only, remembered for it (200 channels at most).
- **Chat side** / **Chat height** (*Côté du chat* / *Hauteur du chat*) — follow the defaults · Player's bar → **Chat**: moves the chat for this channel only, remembered for it; moving it also shows it if it was hidden.
- **Use for all channels** (*Garder pour toutes les chaînes*) — button, shown when the channel has its own chat settings · Player's bar → **Chat**: this channel's shown/hidden and place become the defaults in Account → Settings.
- **Back to the default** (*Revenir au réglage par défaut*) — button, same condition · Player's bar → **Chat**: this channel follows the defaults again.
- **Remove from list** (*Retirer de la liste*) — button · Following → press and hold a video in Continue watching: takes it off the row and forgets its position on this Apple TV, so it starts from the beginning next time. **Resume** (*Reprendre*), next to it, just plays it.
- **Hide this channel** (*Masquer cette chaîne*) — button · Press and hold a live's card in Top or in a category: the channel leaves Top and the categories' lives (not Following or Search), kept on this Apple TV.
- **Hide the “…” category** (*Masquer la catégorie « … »*) — button, Top only · Press and hold a live's card in Top: its category leaves Categories, and its lives leave Top.
- **Hide this category** (*Masquer cette catégorie*) — button · Press and hold a category in Categories: it leaves Categories, and its lives leave Top.
- **Add to multi-live** / **Remove from multi-live** (*Ajouter au multi-live* / *Retirer du multi-live*) — button · Press and hold a live's card (Following, Top, a category): adds the live to the multi-live list or takes it out; the list is kept between launches, 4 lives at most (the menu then says *4 videos at most*). In the multi-live, press and hold a tile to remove it.
- **Clear** (*Vider*) — button, in the **Multi-live (n/4)** bar above the lives · Empties the multi-live list.

#### Not on the Apple TV

These iPhone settings and features don't exist on the Apple TV, so there's nothing to look for: a low latency switch (lives always stay close to the edge), My source and My proxy, writing in the chat (the TV's sign-in only reads your follows), the web session and what needs it (channel points, drops, predictions, ad-free with your sub), downloads, the sleep timer, settings sync and the backup file, live notifications.

---

## 📺 Apple TV (test)

A first Apple TV app lives in `TV/` (target `TwitchUnblockTV`, tvOS 16+),
built on its own by `.github/workflows/build-tvos.yml` and published as an
unsigned `tv-test-N` pre-release (test builds; each push to `master`
publishes a stable `tv-N` release, with the iPhone app). 🧪 Like the iPhone
and Mac apps, it's compiled with Xcode 27.1 (tvOS 27 SDK, GitHub's `xcode-27`
image):

* Followed channels (sign in with a code or a QR code on twitch.tv/activate):
  the live ones, then the offline ones (most recently live first) to open
  their videos; top streams, categories, search, a channel's VODs. The
  Following list refreshes on its own (back on the tab or in the app, every
  2 minutes while it's shown, and when you come back down from the tab bar),
  so ended lives don't linger.
* **Sign in with Twitch** (Account) shows a QR code, which fills in the code,
  and the code to type at twitch.tv/activate; the only permission asked is
  reading the channels you follow. The wait goes on when you switch tabs,
  **Cancel** stops it, and an expired or refused code says so. The session is
  kept and renewed on its own (signed out only when Twitch refuses it, never
  for a network drop); **Sign out** removes the account from this Apple TV.
  🧪 Twitch's renewal token works only once, so the session is renewed only
  when Twitch rejects the current one (401), never after a failed load, and
  the renewal finishes even if the app goes to the background. Only a 400 or
  401 answer signs out, and each failed renewal is in **Recent errors**.
* Offline followed channels (up to 200) show their avatar, their name and how
  long ago their last live ended (“2 days ago”); Select opens the channel's
  page.
* **Top**: the 30 most watched lives, in Twitch's order, for the Apple TV's
  language or **Worldwide** (a switch at the top, back on the Apple TV's
  language at each launch). Hidden channels and categories are left out; when
  that leaves fewer than 24 cards, the next page of the top fills in.
* **Categories**: the most watched categories, six per row, with their box art
  and viewers; one opens its lives (hidden channels left out). The list is
  read again when you come back to the tab after 5 minutes.
* **Search**: type a channel name with the tvOS keyboard; results show from
  the second letter, with avatar, name and, for a channel that's live,
  **LIVE** · viewers · game. Select opens the channel's page.
* **Continue watching** in Following (at the top by default), with or
  without an account: the VODs started on this Apple TV (more than 30 s, not
  finished), last watched first (up to 10), with their progress; Select or
  Play resumes where you stopped.
* Any VOD picks up where you stopped on this Apple TV, wherever you open it
  (channel page, collection, Continue watching): the position is saved every
  10 s and when the player closes, and a VOD with less than 2 minutes left
  starts over. Clips always start from the beginning.
* Account → Settings → **“Continue watching” row**: above the live channels,
  below them, or hidden; when the row is shown, a **Live** title heads the
  live channels, which looked like part of it.
* Press and hold the center button on a Continue watching video: **Resume**,
  or **Remove from list** (its progress on this Apple TV is forgotten).
* The remote's **Play** button starts the focused live or VOD, like Select; on
  an offline channel (Following, Search) it opens the channel and plays its
  latest broadcast (or its live, if it just started).
* tvOS's native player, with **Quality**, **Chat** (when there is a chat) and,
  for lives, **Live source** in its bar: the chat (read-only, no account needed) sits on the picture — live, or
  a VOD's chat replayed in sync — with Twitch, BTTV, FFZ and 7TV emotes. The
  Chat menu shows or hides it and places it on the left or the right, full
  height or in the top or bottom half (any of the four corners); shown or
  hidden and its place are remembered for the channel being watched (a
  streamer who already shows their chat on screen doesn’t need ours), and
  Account sets the defaults.
* Account → Settings → **Live source**: *Automatic* (default; today the
  Moldova relay, then official Twitch), *Moldova (test)* or *Official Twitch
  (ads)*; when it doesn't answer, the others are tried, the TwitchUnblock
  server last. The player's **Live source** menu changes the same setting and
  ticks the source actually serving the live (Automatic stays ticked when
  chosen); if the new source gives nothing, the live goes on with the old one.
* The chat's defaults are in Account → Settings: **Chat by default** (Shown),
  **Chat side** (Right) and **Chat height** (Full height). A channel changed
  from the player's Chat menu keeps its own (up to 200 channels) until **Back
  to the default** in that menu, **Use for all channels** (its settings become
  the defaults) or Account's **Forget per-channel chat settings (n)**. Moving
  the chat from the menu shows it if it was hidden.
* The chat is read-only on the Apple TV: you can't write in it there (its
  sign-in only reads the channels you follow), so use the iPhone app or the
  website to chat. It starts empty (no past messages): *Connecting to chat…*,
  then *Chat connected, no messages yet* while nobody writes. It reconnects on
  its own, removes deleted messages and those of banned or timed-out users,
  and empties when the channel clears it; 40 messages at most, the oldest
  fading out at the top, /me lines in the user's color. On a VOD, going back
  or skipping ahead reloads the chat at the new spot.
* VODs and clips have tvOS's speed control (lives don't). On a live, a delay
  the channel adds on purpose is measured: a notice says it once per channel
  and launch (about n s, set by the streamer), and greyed lines under the
  qualities give it, with *Source only* for a channel Twitch doesn't
  transcode.
* Lives stay a few seconds behind the edge: their playlists are rewritten with
  the segments' real length (2 s), where the player used to sit about 20 s
  behind. There is no low latency switch: it's always on.
* A live, VOD or clip stopped by a player error (relay restarting, Wi-Fi lost)
  starts again on its own 2 s later, links asked again, with a notice; a
  second error within the minute shows the error instead, and a playback left
  stopped starts again when the network comes back.
* Recent VODs with muted parts get their original sound back when Twitch's CDN
  still has it; if it's refused, the VOD starts again at the same place with
  those parts silent. A VOD whose audio track is empty on Twitch shows *This
  VOD has no sound on Twitch* for 12 s.
* After an interruption (Siri, FaceTime…), playback starts again on its own: a
  VOD where it was, a live at its edge.
* When nothing can play, the player says why — *This channel isn't live.*,
  *Couldn't start this live.* (also when the live is blocked in your country),
  *This clip could not be found*, or the reason for a VOD (*This VOD couldn't
  be found.* otherwise) — with a **Back** button.
* **View channel** in the player's bar opens the channel's page, with its
  videos, clips and collections (if it has any); a video started there plays
  on top of it, and Menu goes back.
* A channel's page has **Videos and Clips** tabs, like the iPhone, plus
  **Collections** when the channel has some: they load with the page (one
  request), and the tab only shows up then — most channels have none, and an
  empty tab looked broken. Clips: the most viewed over 24 h, 7 days, 30 days
  or all time. Collections: one row each, stacked, with its title, its number
  of videos and its videos to scroll sideways; up and down move from one
  collection to the next, on the nearest video. A clip plays in the TV
  player, with its broadcast's chat replayed at that moment. The tabs always
  take the focus, so Menu goes back to the list even on an offline channel
  without videos (the focus used to stay on the tab bar, and Menu quit the
  app).
* A channel's page shows its avatar and name and, when it's live, the live's
  title and a **Watch live** button. Clips open on the 7-day top; each card
  shows its views, length, date and who clipped it.
* Recognized live ad segments are filtered, with the same break countdown as
  on the iPhone. Playback waits when clean broadcast content is unavailable.
  🧪 During a break, the player and each multi-live tile switch to another
  source without ads, or to Twitch's preview stream (360p at most), then come
  back, like on the iPhone.
* During a channel's ad break the banner and its countdown show, but the sound
  isn't muted: tvOS's player has no button to bring it back.
* Spatial audio is off by default: the sound stays stereo, as in the Twitch
  app (with AirPods or headphones, tvOS used to spatialize it, which sounded
  like a large room). Account → Settings → **Spatial audio (headphones)** → On turns it back on,
  from the next video.
* The app's version shows next to the Settings title in the Account tab, not
  only at the bottom under About.
* **Multi-live**: up to 4 lives side by side, as on the iPhone (same core:
  the list is kept, each tile's quality follows how many there are, ad
  breaks, retries). Press and hold a live's card → *Add to multi-live*; the
  *Multi-live (n/4)* bar at the top of Following, Top and a category's lives
  opens it (or *Watch · Multi-live* in the same menu). One live fills the
  screen, two sit side by side, three put the first one large with two
  stacked on the right, four make a 2 × 2 grid. The sound follows the tile
  that has the focus; Select makes it full screen (again, or Menu, goes back
  to the mosaic), or retries a tile that failed; press and hold a tile to
  remove it; Menu closes the multi-live.
* In the multi-live, each tile shows a speaker icon and the channel's name (a
  white frame on the one with the focus), its own *Ad break · n s* countdown,
  and *Offline or not found* or *Couldn't start this stream* / *Retry* when it
  can't play. The **Multi-live (n/4)** bar has **Clear**, which empties the
  list; a full list's menu says *4 videos at most*, and lives in the list
  carry a purple mark on their cards. A lower preferred quality also caps the
  tiles, and the remote's help shows at the bottom for 6 s when it opens.
  Lives only, no VODs.
* Usage count, like the iPhone (Account → Settings → **Share my usage**): a
  random install ID, or your Twitch account when signed in, the version, the
  language, how many lives and VODs started (which source, failures) and the
  ad breaks seen (hour, source, type), at most once an hour; never the
  channels. Turning it off erases it all from the server. It waits until the backend counts the Apple TV on its own.
* Account's settings move one row at a time with the remote, land on the
  ticked option (tvOS 17 or later; on tvOS 16, the nearest one), and always
  lead back up to the tab bar.
* Account → Settings → **Language**: eight languages (Français, English,
  Español, Русский, Italiano, 日本語, 繁體中文, العربية 🧪); the Apple TV's own language at
  first, English when it isn't one of them.
* In Following, moving down from the tab bar lands on the first card of the
  first row (top left), not on the one that happens to sit under the tab.
  Each row (Continue watching, Live, Offline) is a focus section: up and
  down always reach the neighbouring row, on its nearest card, even when it
  has fewer cards than the row you leave. Back from the player or a channel
  page, the focus returns to the card you opened.
* Menu, with the focus up in the tab bar while a channel or category page is
  open in Following, Categories or Search, closes that page instead of
  quitting the app.
* Account → **Recent errors**: the last 30 errors and warnings of the log
  (kept between launches), with their time, category, repeat count and details
  in the app's language; **🗑 Clear** empties the log.
* Account → Recent errors also has **Detailed log** (off by default: it
  records much more to understand a bug) and **Send the log to the
  developer**: a few words (5 characters at least) sent with the recent
  errors, the app version, the Apple TV model and the tvOS version, plus the
  last 400 detailed lines when the switch is on; the reply comes on Discord.
* Account → **About** shows the app's version and build number (“Version
  0.1.N (build N)”), to check an update or report a problem.
* A preferred quality (Account → Settings), same rule as the iPhone: the
  closest one below when the channel doesn't have it; picking a quality in the
  player's bar replaces it.
* Hide a channel or a category from Top and Categories: press and hold the
  center button on a card; Account lists them to show them again (kept on
  this Apple TV).
* Cards that grow when focused stay above their neighbours; the app has its
  own layered icon and Top Shelf banners (`TV/make_tv_icons.py`, drawn from
  the iPhone app's logo).

Installing it needs a tool that can sideload on tvOS, or a Mac with Xcode and
the Apple TV paired with it (AltStore, SideStore and Feather don't handle
tvOS). **ATVLoadly** (or any tool that reads AltStore sources) can update it
on its own from a source rewritten by each build with its release notes
(`Changelog: Apple TV: …` lines of the commits that touch the TV). Test
builds, from the test branch:

```
https://raw.githubusercontent.com/TwitchUnblock/TwitchUnblock/test-17d298/apps-tv.json
```

Releases built with the iPhone app (`master`, `tv-N`):

```
https://raw.githubusercontent.com/TwitchUnblock/TwitchUnblock/master/apps-tv-stable.json
```

Its GitHub releases can't be used for that: they also hold the iPhone IPAs.

---

## 💻 Mac (experimental)

A Mac version of the iPhone app, built with **Mac Catalyst** (macOS 13 or
later). It's a first try: some iPhone features may be missing or behave
differently (no Live Activities, for instance).

- It's built separately (`build-mac.yml`). A failure there blocks neither the
  iPhone nor the Apple TV builds.
- 🧪 Like the iPhone app, it's compiled with Xcode 27.1 (GitHub's `xcode-27`
  image), which finds a machine when `macos-latest` ones run short.
- 🧪 It's compiled on every push to the test branch that changes `Sources/`,
  `Shared/`, `Info.plist`, `project.yml` or `build-mac.yml`, so an error that
  only affects the Mac shows up right away. These builds publish nothing: the
  app is only kept in the run's artifacts.
- 🧪 Started by hand from the Actions tab, a build also publishes a pre-release
  `mac-test-N` with `TwitchUnblock-Mac-Test-<version>.zip`.
- There's no Apple developer account behind it, so the app is only signed
  "ad hoc" and macOS blocks it the first time:
  1. unzip it and move `TwitchUnblock.app` to Applications;
  2. right-click the app → **Open** → **Open** (on recent macOS: System
     Settings → Privacy & Security → **Open Anyway**);
  3. if macOS says the app is damaged, run in Terminal:
     `xattr -cr /Applications/TwitchUnblock.app`.

---

## 🌐 Web version

**No install? Use it in your browser: https://twitchunblock-web.pages.dev**

No sideloading? Add the website to your Home Screen: it opens like an app
and gets live notifications (iOS 16.4+).

The website has its own repository, [TwitchUnblock-Web](https://github.com/MXFia19/TwitchUnblock-Web),
and shares this app's backend (the Cloudflare Worker, which now lives there too).

What you get on the web:

* Top streams without logging in, followed channels once logged in
* Ad-free lives from the source you pick (settings, or the player's ⚙ menu),
  a few seconds behind live
* Live and VOD player with quality picker, speed, ±10 s, picture in picture, mini player
* Native chat: Twitch, BTTV, FFZ and 7TV emotes, badges, chat history, pinned message, replies
* VOD chat replayed in sync with the video
* Stream tags, clips, categories, Twitch-style links (`/xqc`, `/videos/…`)
* Resume VODs where you left off, history synced with your Twitch account
* English, French, Spanish and Russian

Channel points, drops and betting on predictions are **not** in the web version
and cannot be: they need the `twitch.tv` session cookie, which no third-party
site can read. For those, use the app.

---

## 🛠️ Building from source

**Requirements:** macOS, Xcode 16+, iOS 16.0 deployment target, and
[XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
The CI builds the iPhone app with Xcode 27.1 (iOS 27.1 SDK): an app linked
against an older SDK stays in a phone-sized black frame on the iPhone Duo's
inner display. Build with Xcode 27.1 or later to get the same result.

```bash
git clone https://github.com/TwitchUnblock/TwitchUnblock.git
cd TwitchUnblock
xcodegen generate
open TwitchUnblock.xcodeproj
```

The Xcode project isn't in the repository: it is generated from
[`project.yml`](project.yml) (run `xcodegen generate` again after adding files).
Signing is turned off in `project.yml` because CI builds unsigned IPAs: to run
the app on your device, pick your development team under *Signing &
Capabilities* (and a bundle identifier of your own). The app icons are
assembled by CI (step “Create App Icon Folder” in
[`build.yml`](.github/workflows/build.yml)): a local build has none unless you
run that step. GitHub Actions builds and publishes nightly IPAs from `master`.

### Versioning

Versions look like `1.1.4`. The first two numbers come from the
[`VERSION`](VERSION) file; the last one counts the builds since that file last
changed, and starts again at 0 when you bump it (edit `VERSION` to `1.2` for a
new series). The internal build number (`CFBundleVersion`) is the CI run number:
it only ever goes up, and it is what the app compares to detect an update.

### Backend

Playlist resolution, cloud sync and the usage count go through a Cloudflare
Worker that this project hosts. Nothing to do if you are just building the app —
it points at the shared instance out of the box.

If you **fork** the project and want your own backend, the Worker code and
deployment notes are in [`worker/`](worker/); change `kAPIURL` in
[`Sources/Constants.swift`](Sources/Constants.swift) to point at it.

**Live source list**: at launch and on coming back to the app (🧪 an hour
after the last list received at least, kept between launches; a request
without an answer is tried again 10 minutes later), and after a relay didn't
answer,
[`LiveSourceList`](Sources/Services/LiveSourceList.swift) reads
`GET /api/sources` on the Worker — `{ v, sources: [{ id, url?, country?, name? }] }`,
in the automatic order — and keeps the last answer on the device. Never
received, or refused: Moldova, then official Twitch. Only addresses under
`twitchunblock.tech` are accepted, and official Twitch is always there.
[`LiveSourceRules`](Sources/Services/LiveSourceRules.swift) holds the rules,
the same as the website's `sources.js` and the Android app: an order never
changed (saved as `bg,twitch`) follows the list; in a changed one, a new relay
goes after the one before it in the list, never ahead of your first choice; a
relay turned off is skipped, and takes its place back if it returns.

**Daily quota reserve** (the website's README, *Daily quota reserve*): the
free Worker has 100,000 requests a day, and Cloudflare counts even the ones it
refuses. Past 80%, the Worker says so on the usage count, the announcement and
the poll (`X-TU-Quota: reserve`, `Retry-After` until midnight UTC):
[`QuotaPause`](Sources/Services/QuotaPause.swift) then holds those automatic
calls (UsageService, AnnouncementService, PollService, LiveSourceList, and TVUsage on the Apple
TV) until midnight UTC — pending counters stay on the device. The channel
points relay (`/api/spade`) answers 429 `quota_reserve`: ChannelPointsService
leaves that Worker until the given time instead of 10 minutes, and sends the
minutes through the fallback. Past 95%, the main Worker answers playback like
Cloudflare's daily limit (`1027`), and the app already moves to the fallback
until midnight UTC.

🧪 **Fewer requests to the main Worker**: the backup and the synced settings
are read again at most every 30 minutes (launch included, the date is kept
between launches), the announcement and the poll too (the last answer stays
shown, a vote or a reaction leaves right away), the live source list at most
once an hour, and the channel points relay (`/api/spade`) goes through the
fallback Worker before the main one (that route doesn't touch the database).
A send to the backup still reads it first: the Worker keeps the history it
receives as it is.

🧪 **Proxy session token**: [`ProxyToken`](Sources/Services/ProxyToken.swift) keeps
the last `tu`/`tuExp` (24 h) of the Worker and relay answers, whose links already
carry it, and adds `&tu=` only to the `/api/proxy?url=…` addresses the app builds
itself (VODs with muted parts), for our servers only; none known: one
`GET /api/token` (4 s), else the address goes without, as before. A redirect to
another server isn't followed when the address can carry the token, and a token
that arrives through one isn't kept (`tools/test-proxy-token.sh`). Same during
playback: AVPlayer follows any redirect without asking, so the app itself reads
a playlist whose address carries the token (`VodUnmuteLoader.asset`: VODs with
muted parts, and Discover previews through a relay; live playlists already were).
Not covered: an AirPlay receiver, which reads the address itself, and a personal
Worker in plain `http`.

### TestFlight

Stable releases can also go to TestFlight, built and sent by GitHub Actions
([`testflight.yml`](.github/workflows/testflight.yml)) without a Mac. It is
ready, but sends nothing until the Apple developer account is set up (below).

**When.** After every successful `master` build (`build.yml`): same commit, same
version and same build number as the AltStore/SideStore IPA, read from
`apps.json`. It can also be run by hand (Actions → TestFlight → Run workflow)
to send the latest version again. On the test branch, a change to the workflow
or to [`tools/testflight/`](tools/testflight) runs the same build unsigned
(dry run), with the same checks, and sends nothing.

**What differs from the IPA.**

- **Its own app.** Bundle ID `com.mxfia19.TwitchUnblock.tf` (Live Activities:
  `.tf.Widgets`), so it installs next to a sideloaded copy. Its name comes from
  `displayName` in [`config.json`](tools/testflight/config.json), without
  “Twitch”.
- **Updates through TestFlight.** The channel is `testflight` (`TUChannel`):
  no update check, no “Check for updates” button, and no
  Feather/SideStore/AltStore URL schemes. The changelog still reads
  `apps.json`, where the build numbers are the same.
- **Opaque icon.** App Store Connect refuses icons with an alpha channel, so
  `assets/icon.png` is placed on black ([`flatten_icon.swift`](tools/testflight/flatten_icon.swift)).
  iOS already shows it on black, so it looks the same.
- **Alternate icons from the asset catalog** (`AppIcon-Purple`…), which Xcode
  declares itself. The IPA adds them as loose files instead, because Feather
  refuses the catalog ones.
- 🧪 **No private API.** The IPA names itself to iOS as the app the Dynamic
  Island opens, through a private MediaRemote function
  ([`NowPlayingApp.swift`](Sources/Services/NowPlayingApp.swift)). Only
  `buildipa.sh` compiles it (`TU_SIDELOAD`); the TestFlight workflow checks
  that it's absent.

The privacy manifest ([`Sources/PrivacyInfo.xcprivacy`](Sources/PrivacyInfo.xcprivacy))
and `ITSAppUsesNonExemptEncryption = NO` (HTTPS only, so no export compliance
question) are in every build.

**Setting it up (once, on a PC).**

1. Join the Apple Developer Program.
2. Create a key in App Store Connect: Users and Access → Integrations →
   App Store Connect API → Team Keys → *Admin* role. Download the
   `AuthKey_XXXXXXXXXX.p8` file (Apple gives it only once) and note the Issuer ID.
3. Run the setup script, with the GitHub CLI logged in:
   ```bash
   node tools/testflight/asc.mjs setup --key AuthKey_XXXXXXXXXX.p8 --issuer <Issuer ID>
   ```
   It checks the key and registers both bundle IDs. It creates the
   distribution certificate with a private key made on the PC, never sent to
   Apple and kept in `~/.twitchunblock/testflight/`. It then creates the
   App Store profiles and sets the repository secrets (`ASC_KEY_ID`,
   `ASC_ISSUER_ID`, `ASC_KEY_P8`, `TF_DIST_KEY`) without printing them. It
   also says whether the app exists yet. Running it again reuses what is
   already there.
4. Create the app in App Store Connect (Apps → + → New App, iOS, bundle ID
   `com.mxfia19.TwitchUnblock.tf`). The API can't create apps. For external
   testers, fill in the TestFlight test information (beta description, feedback
   email, privacy policy) and answer App Privacy as listed in the privacy
   manifest's header.
5. Put the app's name in `displayName` ([`config.json`](tools/testflight/config.json)).
   The upload stops while it is empty.

**Every year.** The certificate lasts a year. When it expires, run the setup
script again. The workflow redoes the profiles by itself. In CI logs, the
account holder's name (it is in the certificate) is masked.

---

## 🙌 Contributors

Thanks to the people who improved the app (also credited in the app, under
Settings → About):

* [Domenico-lel](https://github.com/Domenico-lel) — Italian translation
* [kinboy56](https://github.com/kinboy56) — Japanese translation
* [trend0522](https://github.com/trend0522) — Traditional Chinese translation
* [ipapplus](https://github.com/ipapplus) — Arabic translation (🧪)
* [dwojc6](https://github.com/dwojc6) — more responsive swipe-down on the player
* [ihavenoface](https://github.com/ihavenoface) — ad filtering on lives

All contributors on GitHub:
https://github.com/TwitchUnblock/TwitchUnblock/graphs/contributors

---

## ⚠️ Disclaimer

Made for educational and personal use. **TwitchUnblock is not affiliated with,
endorsed by, or sponsored by Twitch Interactive, Inc.** All trademarks and
company names belong to their respective owners.

Support your favourite creators whenever you can.

## 📜 License

MIT — see [`LICENSE`](LICENSE). Do what you want with the code, keep the
copyright notice, and don't hold anyone liable.

This covers the code in this repository, and nothing else: Twitch's
trademarks, its API terms of service and the content on it are not ours to
license.
