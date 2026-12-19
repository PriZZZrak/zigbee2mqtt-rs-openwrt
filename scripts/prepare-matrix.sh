#!/usr/bin/env bash
# Resolves the OpenWrt versions to build for and prints the GitHub Actions build matrix.
#
# Without OPENWRT_VERSIONS the two maintained releases are built: the oldstable and the
# stable version from https://downloads.openwrt.org/.versions.json (e.g. 24.10.x and 25.x),
# which is exactly "from 24.10 to the current release". Each version is combined with every
# target of TARGETS that has an x86_64 SDK on downloads.openwrt.org.
#
# Output (stdout, or GITHUB_OUTPUT when set): matrix={"include":[{"openwrt","target","arch",
# "rust_target","cpu","sdk"}]}, where sdk is the SDK file name of that target.
set -euo pipefail

DOWNLOADS="${OPENWRT_DOWNLOADS_URL:-https://downloads.openwrt.org}"

# target/subtarget | OpenWrt package architecture | Rust target | target CPU (empty: Rust default)
#
# The package architecture is what the feed is grouped by: one target per architecture is
# enough, every router of that architecture can use the packages. The architecture is
# mapped: x86_64 (x86/64), aarch64_cortex-a53 (mediatek/filogic and other arm64
# routers), arm_cortex-a7_neon-vfpv4 (ipq40xx and other armv7 routers).
# mips/mipsel (ramips, ath79, ...) is missing on purpose: Rust ships no std for it any more.
TARGETS="
x86/64|x86_64|x86_64-unknown-linux-musl|
mediatek/filogic|aarch64_cortex-a53|aarch64-unknown-linux-musl|cortex-a53
ipq40xx/generic|arm_cortex-a7_neon-vfpv4|armv7-unknown-linux-musleabihf|cortex-a7
"

if [ -n "${OPENWRT_VERSIONS:-}" ]; then
	versions="$OPENWRT_VERSIONS"
else
	json="$(curl -fsSL "$DOWNLOADS/.versions.json")"
	oldstable="$(jq -r .oldstable_version <<<"$json")"
	stable="$(jq -r .stable_version <<<"$json")"
	versions="$oldstable $stable"
fi
versions="$(printf '%s\n' $versions | sort -uV)"

# the zigbee2mqtt-rs release to build: the given ref, or the latest release tag
Z2M_REPO="${Z2M_REPO:-https://github.com/founek2/zigbee2mqtt-rs}"
if [ -n "${Z2M_REF:-}" ]; then
	z2m_ref="$Z2M_REF"
else
	z2m_ref="$(git ls-remote --tags --refs "$Z2M_REPO" 'refs/tags/zigbee2mqtt-rs-*' |
		sed 's|.*refs/tags/||' |
		grep -E '^zigbee2mqtt-rs-[0-9]+\.[0-9]+\.[0-9]+$' |
		sort -V | tail -n1)"
fi
[ -n "$z2m_ref" ] || { echo "error: no zigbee2mqtt-rs release tag found in $Z2M_REPO" >&2; exit 1; }

matrix="$(
	for version in $versions; do
		for row in $TARGETS; do
			IFS='|' read -r target arch rust_target cpu <<<"$row"
			listing="$(curl -fsSL "$DOWNLOADS/releases/$version/targets/$target/" 2>/dev/null || true)"
			sdk="$(grep -o 'openwrt-sdk-[^"]*Linux-x86_64\.tar\.zst' <<<"$listing" | head -n1 || true)"
			[ -n "$sdk" ] || continue
			jq -nc --arg openwrt "$version" --arg target "$target" --arg arch "$arch" \
				--arg rust_target "$rust_target" --arg cpu "$cpu" --arg sdk "$sdk" \
				'{openwrt: $openwrt, target: $target, arch: $arch,
				  rust_target: $rust_target, cpu: $cpu, sdk: $sdk}'
		done
	done | jq -sc '{include: .}'
)"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
	echo "matrix=$matrix" >>"$GITHUB_OUTPUT"
	echo "z2m_ref=$z2m_ref" >>"$GITHUB_OUTPUT"
else
	echo "$matrix"
	echo "z2m_ref=$z2m_ref"
fi
