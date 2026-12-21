#!/usr/bin/env bash
# Prints "<OpenWrt arch>\t<release arch>" for every architecture of an OpenWrt release
# that an upstream zigbee2mqtt-rs release binary runs on (scripts/arch-map.sh).
#
# The architectures are the package architecture directories of the release on
# downloads.openwrt.org (the same names the routers report with `opkg
# print-architecture` / `apk --print-arch`), so the list follows the OpenWrt release
# instead of a hardcoded one.
#
#   ./scripts/openwrt-arches.sh 24.10.8
#   aarch64_cortex-a53	arm64
#   arm_cortex-a7_neon-vfpv4	armv7
#   x86_64	amd64
#   ...
set -euo pipefail

version="${1:?usage: $0 <OpenWrt version>}"
DOWNLOADS="${OPENWRT_DOWNLOADS_URL:-https://downloads.openwrt.org}"
. "$(dirname "$0")/arch-map.sh"

listing="$(curl -fsSL "$DOWNLOADS/releases/$version/packages/")"

# the directory names of the listing ("aarch64_cortex-a53/", ...)
grep -o 'href="[^"]*/"' <<<"$listing" |
	sed -e 's|href="||' -e 's|/"||' |
	grep -E '^[A-Za-z0-9_+.-]+$' |
	sort -u |
	while IFS= read -r arch; do
		if release="$(release_arch "$arch")"; then
			printf '%s\t%s\n' "$arch" "$release"
		fi
	done
