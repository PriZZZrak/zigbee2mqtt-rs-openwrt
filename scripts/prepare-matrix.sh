#!/usr/bin/env bash
# Resolves what to build and prints the GitHub Actions matrix: one entry per maintained
# OpenWrt release (oldstable + stable from https://downloads.openwrt.org/.versions.json,
# e.g. 24.10.8 and 25.12.7), with the package manager of that series and every OpenWrt
# package architecture an upstream zigbee2mqtt-rs release binary runs on
# (scripts/openwrt-arches.sh).
#
# The zigbee2mqtt-rs release is the given Z2M_REF or the latest release tag. Only release
# tags work: the feed packages the official release binaries, there is no compilation.
#
# Output (stdout, or GITHUB_OUTPUT when set):
#   matrix={"include":[{"openwrt","series","manager","arches"}]}
#   z2m_ref=zigbee2mqtt-rs-X.Y.Z
set -euo pipefail

DOWNLOADS="${OPENWRT_DOWNLOADS_URL:-https://downloads.openwrt.org}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ -n "${OPENWRT_VERSIONS:-}" ]; then
	versions="$OPENWRT_VERSIONS"
else
	json="$(curl -fsSL "$DOWNLOADS/.versions.json")"
	versions="$(jq -r .oldstable_version <<<"$json") $(jq -r .stable_version <<<"$json")"
fi
versions="$(printf '%s\n' $versions | sort -uV)"

Z2M_REPO="${Z2M_REPO:-https://github.com/founek2/zigbee2mqtt-rs}"
if [ -n "${Z2M_REF:-}" ]; then
	z2m_ref="$Z2M_REF"
else
	z2m_ref="$(git ls-remote --tags --refs "$Z2M_REPO" 'refs/tags/zigbee2mqtt-rs-*' |
		sed 's|.*refs/tags/||' |
		grep -E '^zigbee2mqtt-rs-[0-9]+\.[0-9]+\.[0-9]+$' |
		sort -V | tail -n1)"
fi
if ! grep -qE '^zigbee2mqtt-rs-[0-9]+\.[0-9]+\.[0-9]+$' <<<"$z2m_ref"; then
	echo "error: '$z2m_ref' is not a zigbee2mqtt-rs release tag (zigbee2mqtt-rs-X.Y.Z)." >&2
	echo "The feed packages the official release binaries of zigbee2mqtt-rs, so branches and commits are not supported." >&2
	exit 1
fi

matrix="$(
	for version in $versions; do
		grep -qE '^[0-9]+\.[0-9]+' <<<"$version" ||
			{ echo "error: '$version' is not an OpenWrt version number" >&2; exit 1; }
		series="$(echo "$version" | cut -d. -f1-2)"
		# OpenWrt 25 and newer use apk, 24.10 and older opkg
		if [ "$(echo "$version" | cut -d. -f1)" -ge 25 ]; then
			manager=apk
		else
			manager=opkg
		fi
		arches="$("$ROOT/scripts/openwrt-arches.sh" "$version" | cut -f1 | paste -sd' ' -)"
		if [ -z "$arches" ]; then
			echo "error: no supported architecture found for OpenWrt $version" >&2
			exit 1
		fi
		jq -nc --arg openwrt "$version" --arg series "$series" --arg manager "$manager" \
			--arg arches "$arches" \
			'{openwrt: $openwrt, series: $series, manager: $manager, arches: $arches}'
	done | jq -sc '{include: .}'
)"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
	echo "matrix=$matrix" >>"$GITHUB_OUTPUT"
	echo "z2m_ref=$z2m_ref" >>"$GITHUB_OUTPUT"
else
	echo "$matrix"
	echo "z2m_ref=$z2m_ref"
fi
