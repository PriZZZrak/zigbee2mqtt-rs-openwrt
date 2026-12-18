#!/bin/sh
# Adds the zigbee2mqtt-rs package feed to this OpenWrt router and installs the package.
#
#   wget -O - https://<feed>/install.sh | sh
#
# The feed URL can be overridden with Z2M_FEED_URL (useful for a local mirror).
set -e

BASE="${Z2M_FEED_URL:-https://prizzzrak.github.io/zigbee2mqtt-rs-openwrt}"
PKG=zigbee2mqtt-rs

[ -f /etc/openwrt_release ] || {
	echo "error: this does not look like an OpenWrt system" >&2
	exit 1
}

. /etc/openwrt_release
SERIES="$(echo "$DISTRIB_RELEASE" | cut -d. -f1-2)"

have() { command -v "$1" >/dev/null 2>&1; }

if have apk; then
	ARCH="$(apk --print-arch)"
	URL="$BASE/$SERIES/$ARCH"

	wget -qO /dev/null "$URL/packages.adb" || {
		echo "error: no apk feed at $URL (OpenWrt $DISTRIB_RELEASE, $ARCH)" >&2
		echo "available feeds: $BASE" >&2
		exit 1
	}

	echo "Adding apk feed $URL"
	mkdir -p /etc/apk/keys /etc/apk/repositories.d
	wget -qO /etc/apk/keys/z2m-openwrt.pem "$BASE/keys/z2m-openwrt.pem"
	# apk needs the index file itself (a directory would be read as a v2 repository)
	ENTRY="$URL/packages.adb"
	if [ -f /etc/apk/repositories.d/customfeeds.list ] && grep -qxF "$ENTRY" /etc/apk/repositories.d/customfeeds.list; then
		:
	else
		echo "$ENTRY" >>/etc/apk/repositories.d/customfeeds.list
	fi
	apk update
	apk add "$PKG"
else
	KEYID="$(wget -qO- "$BASE/keys/z2m-openwrt.keyid")"
	ARCH="$(opkg print-architecture | awk '$1 == "arch" { print $3, $2 }' | sort -rn | head -n1 | cut -d' ' -f2)"
	URL="$BASE/$SERIES/$ARCH"

	wget -qO /dev/null "$URL/Packages" || {
		echo "error: no opkg feed at $URL (OpenWrt $DISTRIB_RELEASE, $ARCH)" >&2
		echo "available feeds: $BASE" >&2
		exit 1
	}

	echo "Adding opkg feed $URL"
	mkdir -p /etc/opkg/keys
	wget -qO "/etc/opkg/keys/$KEYID" "$BASE/keys/z2m-openwrt.pub"
	LINE="src/gz z2m-openwrt $URL"
	if [ -f /etc/opkg/customfeeds.conf ] && grep -qxF "$LINE" /etc/opkg/customfeeds.conf; then
		:
	else
		echo "$LINE" >>/etc/opkg/customfeeds.conf
	fi
	opkg update
	opkg install "$PKG"
fi

echo
echo "$PKG installed. Next:"
echo "  1. edit /etc/zigbee2mqtt-rs/configuration.yaml (serial.port, mqtt.server, ...)"
echo "  2. enable and start the service:"
echo "       /etc/init.d/zigbee2mqtt-rs enable"
echo "       /etc/init.d/zigbee2mqtt-rs start"
echo "  3. open the web UI at http://<router>:8080"
