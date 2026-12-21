#!/usr/bin/env bash
# Packages a staged root directory as an OpenWrt package: .ipk for opkg (OpenWrt 24.10 and
# older) or .apk for apk (OpenWrt 25.x and newer), with the metadata the respective package
# manager and OpenWrt expect (including config file protection).
#
# Environment:
#   STAGE         directory with the files to install, as the router sees them (required)
#   OUT_DIR       directory for the package file (required)
#   PKG_VERSION   version including the OpenWrt release, e.g. 0.17.1-r1 (required)
#   ARCH          OpenWrt package architecture, e.g. aarch64_cortex-a53 (required)
#   PKG_NAME      package name (default zigbee2mqtt-rs)
#   DEPENDS       space separated dependencies (default libc)
#   DESCRIPTION   one line description
#   MAINTAINER    maintainer, Name <mail>
#   URL, LICENSE  package homepage and license
#   CONFFILES     file with one absolute configuration path per line (optional)
#   SDK_DIR       OpenWrt SDK; for opkg its scripts/ipkg-build is used
#   APK           apk host tool; packaging is apk when set (or when the SDK has one)
set -euo pipefail

: "${STAGE:?}" "${OUT_DIR:?}" "${PKG_VERSION:?}" "${ARCH:?}"
PKG_NAME="${PKG_NAME:-zigbee2mqtt-rs}"
DEPENDS="${DEPENDS:-}"
DESCRIPTION="${DESCRIPTION:-zigbee2mqtt-rs with the windfront web UI}"
MAINTAINER="${MAINTAINER:-PriZZZrak <iprizzzrak@gmail.com>}"
URL="${URL:-https://github.com/PriZZZrak/zigbee2mqtt-rs-openwrt}"
LICENSE="${LICENSE:-MIT AND GPL-3.0}"
CONFFILES="${CONFFILES:-}"

if [ -n "${APK:-}" ]; then
	manager=apk
elif [ -n "${SDK_DIR:-}" ] && [ -x "$SDK_DIR/staging_dir/host/bin/apk" ]; then
	manager=apk
	APK="$SDK_DIR/staging_dir/host/bin/apk"
else
	manager=opkg
fi

# the package contents must belong to root, but CI builds as a normal user: fakeroot makes
# the files appear root-owned to tar and apk
if [ "$(id -u)" = 0 ]; then
	AS_ROOT=()
elif command -v fakeroot >/dev/null; then
	AS_ROOT=(fakeroot)
else
	echo "warning: no fakeroot, the package files keep the build user's owner" >&2
	AS_ROOT=()
fi

# the C locale keeps the timestamps ipkg-build passes to tar parseable everywhere
export LC_ALL=C

mkdir -p "$OUT_DIR"

case "$manager" in
apk)
	# OpenWrt apk conventions (include/package-pack.mk): the package keeps its file list and
	# the protected configuration files below /lib/apk/packages/
	meta="$STAGE/lib/apk/packages"
	mkdir -p "$meta"
	(cd "$STAGE" && find . -type f,l -printf '/%P\n' | sort >"$meta/$PKG_NAME.list")
	if [ -n "$CONFFILES" ] && [ -s "$CONFFILES" ]; then
		cp "$CONFFILES" "$meta/$PKG_NAME.conffiles"
		while read -r file; do
			[ -f "$STAGE$file" ] || continue
			echo "$file $(sha256sum "$STAGE$file" | cut -d' ' -f1)"
		done <"$CONFFILES" >>"$meta/$PKG_NAME.conffiles_static"
	fi
	args=(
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
	"${AS_ROOT[@]}" "$APK" mkpkg "${args[@]}" \
		--files "$STAGE" \
		--output "$OUT_DIR/$PKG_NAME-$PKG_VERSION.apk"
	;;
opkg)
	: "${SDK_DIR:?SDK_DIR is required for opkg packaging}"
	control="$STAGE/CONTROL"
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
		cp "$CONFFILES" "$control/conffiles"
	fi
	"${AS_ROOT[@]}" "$SDK_DIR/scripts/ipkg-build" "$STAGE" "$OUT_DIR"
	;;
*)
	echo "error: unknown package manager '$manager'" >&2
	exit 1
	;;
esac

ls -la "$OUT_DIR"
