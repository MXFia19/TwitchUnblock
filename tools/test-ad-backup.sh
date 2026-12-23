#!/bin/sh
# Flux sans pub pendant une pause (Sources/Services/AdBackup.swift) : bascule,
# retour, et pub sur toutes les sources, sur une horloge simulée (sans Internet).
set -eu
cd "$(dirname "$0")/.."
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
target=
[ "$(uname)" != Darwin ] || target="-target $(uname -m)-apple-macosx14.0"
# shellcheck disable=SC2086
swiftc $target -swift-version 5 -parse-as-library -module-cache-path "$test_dir/modules" \
  Sources/Services/AdBackup.swift Tests/AdBackupSupport.swift Tests/AdBackupTests.swift -o "$test_dir/ad-backup-tests"
"$test_dir/ad-backup-tests"
