#!/usr/bin/env bash
# Checks scripts/fetch-release.sh against a fake release served from file://:
# - a correct SHA256SUMS unpacks the binary,
# - a wrong checksum fails with a clear error,
# - an asset missing from SHA256SUMS (architecture not published) exits with 2.
# Offline, needs curl, tar, sha256sum.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

version=9.9.9
release=amd64
asset="zigbee2mqtt-rs-$version-linux-$release.tar.gz"
mkdir -p "$TMP/rel" "$TMP/tree/zigbee2mqtt-rs-$version-linux-$release"
printf '#!/bin/sh\necho fake zigbee2mqtt-rs\n' >"$TMP/tree/zigbee2mqtt-rs-$version-linux-$release/zigbee2mqtt-rs"
chmod +x "$TMP/tree/zigbee2mqtt-rs-$version-linux-$release/zigbee2mqtt-rs"
tar -czf "$TMP/rel/$asset" -C "$TMP/tree" "zigbee2mqtt-rs-$version-linux-$release"
(cd "$TMP/rel" && sha256sum "$asset" >SHA256SUMS)

export Z2M_RELEASE_URL="file://$TMP/rel"
fail=0

# correct checksum
if "$ROOT/scripts/fetch-release.sh" "$version" "$release" "$TMP/out-ok" >/dev/null 2>&1 &&
	[ -x "$TMP/out-ok/zigbee2mqtt-rs" ]; then
	echo "ok   verified asset unpacked"
else
	echo "FAIL verified asset was not unpacked"
	fail=1
fi

# corrupted SHA256SUMS
{
	echo "0000000000000000000000000000000000000000000000000000000000000000  $asset"
} >"$TMP/rel/SHA256SUMS"
rc=0
"$ROOT/scripts/fetch-release.sh" "$version" "$release" "$TMP/out-bad" 2>"$TMP/err" || rc=$?
if [ "$rc" = 1 ] && grep -q "checksum mismatch" "$TMP/err"; then
	echo "ok   corrupted checksum rejected: $(grep 'checksum mismatch' "$TMP/err")"
else
	echo "FAIL corrupted checksum: rc=$rc, $(cat "$TMP/err")"
	fail=1
fi

# architecture without an asset
(cd "$TMP/rel" && sha256sum "$asset" >SHA256SUMS)
rc=0
"$ROOT/scripts/fetch-release.sh" "$version" armv7 "$TMP/out-missing" 2>/dev/null || rc=$?
if [ "$rc" = 2 ]; then
	echo "ok   missing architecture exits with 2"
else
	echo "FAIL missing architecture: rc=$rc (want 2)"
	fail=1
fi

[ "$fail" = 0 ] && echo "fetch-release: all ok"
exit "$fail"
