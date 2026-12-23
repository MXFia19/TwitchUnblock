#!/bin/sh
# Jeton du proxy (Sources/Services/ProxyToken.swift) : jamais envoyé à un autre
# serveur, redirections comprises (deux serveurs locaux, sans Internet).
set -eu
cd "$(dirname "$0")/.."
# AVPlayer suit toute redirection : seul VodUnmuteLoader.asset lui donne une adresse.
if grep -rnE '(AVPlayerItem|AVPlayer|AVURLAsset|AVAsset)\(url:' Sources TV --include='*.swift' | grep -v '^Sources/Services/VodUnmute.swift:'; then
  echo "Lecture sans contrôle du jeton : passer par VodUnmuteLoader.asset(url:)" >&2
  exit 1
fi
test_dir=$(mktemp -d)
server=
trap '[ -z "$server" ] || kill "$server" 2>/dev/null || true; rm -rf "$test_dir"' EXIT HUP INT TERM
target=
[ "$(uname)" != Darwin ] || target="-target $(uname -m)-apple-macosx13.0"
# shellcheck disable=SC2086
swiftc $target -swift-version 5 -module-cache-path "$test_dir/modules" \
  Sources/Services/ProxyToken.swift Sources/Services/TwitchAdPlaylist.swift \
  Tests/ProxyTokenSupport.swift Tests/ProxyTokenTests.swift -o "$test_dir/proxy-token-tests"
python3 Tests/ProxyTokenServer.py "$test_dir/ports" &
server=$!
tries=0
while [ ! -f "$test_dir/ports" ]; do
  tries=$((tries + 1))
  [ "$tries" -le 50 ] || { echo "Serveurs de test muets" >&2; exit 1; }
  sleep 0.2
done
# shellcheck disable=SC2046
"$test_dir/proxy-token-tests" $(cat "$test_dir/ports")
