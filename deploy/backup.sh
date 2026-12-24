#!/bin/sh
# Run from the deployment directory with the same project name as the live app.
set -eu
umask 077
project=${1:?Usage: sh backup.sh PROJECT BACKUP_DIRECTORY}
out=${2:?Specify an existing private directory outside the deployment}
test -d "$out"
dc() { docker compose -p "$project" "$@"; }
test -n "$(dc ps --status running -q app)" || { echo "Application not running" >&2; exit 1; }
dest=$(mktemp -d "$out/tft-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
trap 'dc start app >&2' EXIT
dc stop app
dc run --rm --no-deps -T app python -m app.snapshot backup > "$dest/snapshot.partial"
dc start app
trap - EXIT
mv "$dest/snapshot.partial" "$dest/snapshot.zip"
(cd "$dest" && sha256sum snapshot.zip > SHA256SUMS)
printf '%s\n' "$dest/snapshot.zip"
