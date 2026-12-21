#!/usr/bin/env bash
# Downloads one zigbee2mqtt-rs release asset, verifies it against the release's
# SHA256SUMS and unpacks the binary.
#
#   fetch-release.sh <version> <release arch> <destination directory>
#
# Writes <dest>/SHA256SUMS, <dest>/<asset>.tar.gz and <dest>/zigbee2mqtt-rs.
# Exit codes: 0 ok, 2 the release has no asset for this architecture (e.g. 0.19.0
# has no armv7 asset), 1 the checksum does not match.
#
# Z2M_RELEASE_URL overrides the download base (used by tests/ with file://).
set -euo pipefail

version="${1:?usage: $0 <version> <release arch> <destination>}"
release_arch="${2:?}"
dest="${3:?}"
BASE="${Z2M_RELEASE_URL:-https://github.com/founek2/zigbee2mqtt-rs/releases/download/zigbee2mqtt-rs-$version}"
asset="zigbee2mqtt-rs-$version-linux-$release_arch.tar.gz"

mkdir -p "$dest"
curl -fsSL -o "$dest/SHA256SUMS" "$BASE/SHA256SUMS"

expected="$(awk -v asset="$asset" '$2 == asset || $2 == "*" asset { print $1; exit }' "$dest/SHA256SUMS")"
if [ -z "$expected" ]; then
	echo "warning: zigbee2mqtt-rs $version has no $release_arch release binary (not in SHA256SUMS)" >&2
	exit 2
fi

curl -fsSL -o "$dest/$asset" "$BASE/$asset"
actual="$(sha256sum "$dest/$asset" | cut -d' ' -f1)"
if [ "$actual" != "$expected" ]; then
	echo "error: checksum mismatch for $asset" >&2
	echo "  SHA256SUMS: $expected" >&2
	echo "  downloaded: $actual" >&2
	exit 1
fi

tar -xzf "$dest/$asset" -C "$dest" --strip-components=1 --wildcards '*/zigbee2mqtt-rs'
chmod +x "$dest/zigbee2mqtt-rs"
