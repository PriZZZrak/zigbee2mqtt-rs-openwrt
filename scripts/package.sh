#!/usr/bin/env bash
# Packages a staged root directory as an OpenWrt package: .ipk for opkg or .apk for apk,
# with the metadata the respective package manager and OpenWrt expect (including config
# file protection).
#
# The .ipk is built here with tar (no OpenWrt SDK needed); the .apk needs the apk host
# tool (from an OpenWrt SDK, see scripts/fetch-host-tools.sh).
#
# Environment:
#   STAGE         directory with the files to install, as the router sees them (required)
#   OUT_DIR       directory for the package file (required)
#   PKG_VERSION   version including the OpenWrt release, e.g. 0.19.0-r1 (required)
#   ARCH          OpenWrt package architecture, e.g. aarch64_cortex-a53 (required)
#   PKG_NAME      package name (default zigbee2mqtt-rs)
#   DEPENDS       space separated dependencies (default: none, the binary is static)
#   DESCRIPTION   one line description
#   MAINTAINER    maintainer, Name <mail>
#   URL, LICENSE  package homepage and license
#   CONFFILES     file with one absolute configuration path per line (optional)
#   APK           apk host tool; packaging is apk when set, ipk otherwise
#   SOURCE_DATE_EPOCH  timestamp of the package files (default: now)
set -euo pipefail

: "${STAGE:?}" "${OUT_DIR:?}" "${PKG_VERSION:?}" "${ARCH:?}"
PKG_NAME="${PKG_NAME:-zigbee2mqtt-rs}"
DEPENDS="${DEPENDS:-}"
DESCRIPTION="${DESCRIPTION:-zigbee2mqtt-rs with the windfront web UI}"
MAINTAINER="${MAINTAINER:-PriZZZrak <iprizzzrak@gmail.com>}"
URL="${URL:-https://github.com/PriZZZrak/zigbee2mqtt-rs-openwrt}"
LICENSE="${LICENSE:-MIT AND GPL-3.0}"
CONFFILES="${CONFFILES:-}"
EPOCH="${SOURCE_DATE_EPOCH:-$(date +%s)}"

export LC_ALL=C
mkdir -p "$OUT_DIR"

# .ipk: data.tar.gz + control.tar.gz + debian-binary in one tar.gz (the format ipkg-build
# creates); the files belong to root, independent of the build user (no fakeroot needed)
make_ipk() {
	local control="$STAGE/CONTROL" tmp data_size entry
	mkdir -p "$control"
	{
		echo "Package: $PKG_NAME"
		echo "Version: $PKG_VERSION"
		[ -n "$DEPENDS" ] && echo "Depends: $DEPENDS"
		echo "Section: utils"
		echo "Priority: optional"
		echo "Architecture: $ARCH"
		echo "Installed-Size: 0"
		echo "Maintainer: $MAINTAINER"
		echo "Source: $URL"
		echo "License: $LICENSE"
		echo "Description: $DESCRIPTION"
	} >"$control/control"
	if [ -n "$CONFFILES" ] && [ -s "$CONFFILES" ]; then
		# like ipkg-build: the paths of the configuration files that exist in the package
		while read -r entry; do
			[ -f "$STAGE$entry" ] && echo "$entry"
		done <"$CONFFILES" | sort >"$control/conffiles"
	fi

	tmp="$(mktemp -d)"
	(cd "$STAGE" && tar --format=gnu --numeric-owner --sort=name --mtime="@$EPOCH" \
		--owner=0 --group=0 -cf - --exclude=./CONTROL . | gzip -n -9) >"$tmp/data.tar.gz"
	data_size="$(gzip -dc "$tmp/data.tar.gz" | wc -c)"
	sed -i "s/^Installed-Size: .*/Installed-Size: $data_size/" "$control/control"

	local entries=(./control)
	[ -f "$control/conffiles" ] && entries+=(./conffiles)
	(cd "$control" && tar --format=gnu --numeric-owner --sort=name --mtime="@$EPOCH" \
		--owner=0 --group=0 -cf - "${entries[@]}" | gzip -n -9) >"$tmp/control.tar.gz"

	echo "2.0" >"$tmp/debian-binary"
	(cd "$tmp" && tar --format=gnu --numeric-owner --sort=name --mtime="@$EPOCH" \
		--owner=0 --group=0 -cf - ./debian-binary ./data.tar.gz ./control.tar.gz |
		gzip -n -9) >"$OUT_DIR/${PKG_NAME}_${PKG_VERSION}_${ARCH}.ipk"
	rm -rf "$tmp"
}

# .apk: apk mkpkg of the host tool; the package keeps its file list and the protected
# configuration files below /lib/apk/packages/ (OpenWrt convention, include/package-pack.mk)
make_apk() {
	local meta="$STAGE/lib/apk/packages" file
	mkdir -p "$meta"
	(cd "$STAGE" && find . -type f,l -printf '/%P\n' | sort >"$meta/$PKG_NAME.list")
	if [ -n "$CONFFILES" ] && [ -s "$CONFFILES" ]; then
		cp "$CONFFILES" "$meta/$PKG_NAME.conffiles"
		while read -r file; do
			[ -f "$STAGE$file" ] || continue
			echo "$file $(sha256sum "$STAGE$file" | cut -d' ' -f1)"
		done <"$CONFFILES" >>"$meta/$PKG_NAME.conffiles_static"
	fi

	# the package contents must belong to root, but CI builds as a normal user: fakeroot
	# makes the files appear root-owned to apk
	local as_root=()
	if [ "$(id -u)" != 0 ]; then
		if command -v fakeroot >/dev/null; then
			as_root=(fakeroot)
		else
			echo "warning: no fakeroot, the package files keep the build user's owner" >&2
		fi
	fi

	local args=(
		--info "name:$PKG_NAME"
		--info "version:$PKG_VERSION"
		--info "description:$DESCRIPTION"
		--info "arch:$ARCH"
		--info "license:$LICENSE"
		--info "origin:$PKG_NAME-openwrt"
		--info "url:$URL"
		--info "maintainer:$MAINTAINER"
	)
	[ -n "$DEPENDS" ] && args+=(--info "depends:$DEPENDS")
	"${as_root[@]}" "$APK" mkpkg "${args[@]}" \
		--files "$STAGE" \
		--output "$OUT_DIR/$PKG_NAME-$PKG_VERSION.apk"
}

if [ -n "${APK:-}" ]; then
	make_apk
else
	make_ipk
fi

ls -la "$OUT_DIR"
