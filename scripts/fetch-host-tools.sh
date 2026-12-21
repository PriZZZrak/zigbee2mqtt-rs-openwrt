#!/usr/bin/env bash
# Extracts the host tools needed to sign the feed (apk, usign) from an OpenWrt SDK without
# unpacking the whole SDK.
#
# The SDK ships them as wrappers around .apk.bin / .usign.bin (a custom loader + preloaded
# libraries); the .bin files run with the system libc, so only those are extracted.
#
# Environment:
#   TOOLS_DIR        where apk and usign are written (required)
#   OPENWRT_VERSION  SDK version (default: the current stable release)
#   TARGET           target/subtarget (default x86/64)
set -euo pipefail

: "${TOOLS_DIR:?}"
DOWNLOADS="${OPENWRT_DOWNLOADS_URL:-https://downloads.openwrt.org}"

if [ -x "$TOOLS_DIR/apk" ] && [ -x "$TOOLS_DIR/usign" ]; then
	echo "== using the host tools already in $TOOLS_DIR"
	exit 0
fi

if [ -n "${OPENWRT_VERSION:-}" ]; then
	version="$OPENWRT_VERSION"
else
	version="$(curl -fsSL "$DOWNLOADS/.versions.json" | jq -r .stable_version)"
fi
target="${TARGET:-x86/64}"

listing="$(curl -fsSL "$DOWNLOADS/releases/$version/targets/$target/")"
sdk="$(grep -o 'openwrt-sdk-[^"]*Linux-x86_64\.tar\.zst' <<<"$listing" | head -n1)"
[ -n "$sdk" ] || {
	echo "error: no SDK for $version $target" >&2
	exit 1
}

mkdir -p "$TOOLS_DIR"
echo "== extracting apk and usign from $sdk"
curl -fsSL "$DOWNLOADS/releases/$version/targets/$target/$sdk" |
	tar --zstd -x -C "$TOOLS_DIR" --wildcards --strip-components=4 \
		'*/staging_dir/host/bin/.apk.bin' '*/staging_dir/host/bin/.usign.bin'
mv "$TOOLS_DIR/.apk.bin" "$TOOLS_DIR/apk"
mv "$TOOLS_DIR/.usign.bin" "$TOOLS_DIR/usign"
chmod +x "$TOOLS_DIR/apk" "$TOOLS_DIR/usign"

"$TOOLS_DIR/apk" --version
