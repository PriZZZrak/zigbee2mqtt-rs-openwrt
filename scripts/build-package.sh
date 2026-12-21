#!/usr/bin/env bash
# Packages zigbee2mqtt-rs for one OpenWrt release: the official upstream release binary
# plus the windfront web UI, as .ipk (opkg) or .apk (apk) for every compatible OpenWrt
# architecture name. Nothing is compiled here.
#
# Environment (usually set from the workflow matrix):
#   OPENWRT_VERSION    e.g. 24.10.8 (required)
#   MANAGER            opkg or apk (required)
#   ARCHES             space separated OpenWrt package architectures, e.g.
#                      "aarch64_cortex-a53 aarch64_cortex-a72 x86_64" (required)
#   Z2M_REF            zigbee2mqtt-rs release tag, zigbee2mqtt-rs-X.Y.Z (required)
#   Z2M_REPO           zigbee2mqtt-rs repository (default the GitHub one)
#   PKG_RELEASE        OpenWrt package release, the -rN suffix (default 1)
#   WINDFRONT_VERSION  optional, the zigbee2mqtt-rs release default otherwise
#   WORK               build directory (default <repo>/build)
#   DIST               output directory (default <repo>/dist)
#   READELF            readelf binary (default readelf; needs binutils)
set -euo pipefail

: "${OPENWRT_VERSION:?}" "${MANAGER:?}" "${ARCHES:?}" "${Z2M_REF:?}"
Z2M_REPO="${Z2M_REPO:-https://github.com/founek2/zigbee2mqtt-rs}"
PKG_RELEASE="${PKG_RELEASE:-1}"

case "$Z2M_REF" in
zigbee2mqtt-rs-[0-9]*.[0-9]*.[0-9]*) ;;
*)
	echo "error: '$Z2M_REF' is not a zigbee2mqtt-rs release tag (zigbee2mqtt-rs-X.Y.Z)" >&2
	echo "the feed packages the official release binaries, not branches or commits" >&2
	exit 1
	;;
esac
VERSION="${Z2M_REF#zigbee2mqtt-rs-}"
PKG_VERSION="$VERSION-r$PKG_RELEASE"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${WORK:-$ROOT/build}"
DIST="${DIST:-$ROOT/dist}"
READELF="${READELF:-readelf}"
. "$ROOT/scripts/arch-map.sh"

mkdir -p "$WORK" "$DIST"

if ! command -v "$READELF" >/dev/null; then
	echo "error: '$READELF' is missing (install binutils or set READELF)" >&2
	exit 1
fi

# --- 1. the sources of the tag: web UI and settings schema (no Rust, no cargo) -------------
Z2M_DIR="$WORK/zigbee2mqtt-rs"
if [ ! -d "$Z2M_DIR/.git" ]; then
	echo "== fetching zigbee2mqtt-rs $Z2M_REF"
	mkdir -p "$Z2M_DIR"
	git -C "$Z2M_DIR" init -q
	git -C "$Z2M_DIR" remote add origin "$Z2M_REPO"
fi
git -C "$Z2M_DIR" fetch --depth 1 -q origin "refs/tags/$Z2M_REF"
git -C "$Z2M_DIR" checkout -q FETCH_HEAD
rm -rf "$Z2M_DIR/assets"
(cd "$Z2M_DIR" && ./scripts/fetch-assets.sh)

# --- 2. the upstream release binaries, one per release architecture, checksum verified ----
releases="$(for arch in $ARCHES; do release_arch "$arch" || true; done | sort -u)"
for release in $releases; do
	rc=0
	"$ROOT/scripts/fetch-release.sh" "$VERSION" "$release" "$WORK/release/$release" || rc=$?
	case "$rc" in
	0) ;;
	2)
		echo "warning: zigbee2mqtt-rs $VERSION has no $release binary, no packages for those architectures" >&2
		continue
		;;
	*) exit "$rc" ;;
	esac
	binary="$WORK/release/$release/zigbee2mqtt-rs"
	if "$READELF" -d "$binary" | grep -q NEEDED; then
		echo "error: $binary is not static:" >&2
		"$READELF" -d "$binary" | grep NEEDED >&2
		exit 1
	fi
done

# --- 3. host tools of the package format (the SDK is only streamed, never built) ----------
APK=""
if [ "$MANAGER" = apk ]; then
	TOOLS_DIR="$WORK/tools-$OPENWRT_VERSION"
	TOOLS_DIR="$TOOLS_DIR" OPENWRT_VERSION="$OPENWRT_VERSION" "$ROOT/scripts/fetch-host-tools.sh"
	APK="$TOOLS_DIR/apk"
fi

# --- 4. one package per OpenWrt architecture name -----------------------------------------
SOURCE_DATE_EPOCH="$(git -C "$Z2M_DIR" log -1 --format=%ct)"
export SOURCE_DATE_EPOCH

for arch in $ARCHES; do
	release="$(release_arch "$arch")" || continue
	binary="$WORK/release/$release/zigbee2mqtt-rs"
	[ -x "$binary" ] || continue

	echo "== $arch (zigbee2mqtt-rs $VERSION, $release binary, $MANAGER)"
	STAGE="$WORK/stage-$OPENWRT_VERSION-$arch"
	rm -rf "$STAGE"
	install -Dm755 "$binary" "$STAGE/usr/bin/zigbee2mqtt-rs"
	mkdir -p "$STAGE/usr/share/zigbee2mqtt-rs"
	cp -a "$Z2M_DIR/assets/frontend" "$STAGE/usr/share/zigbee2mqtt-rs/frontend"
	cp "$Z2M_DIR/assets/settings.schema.json" "$STAGE/usr/share/zigbee2mqtt-rs/"
	install -Dm755 "$ROOT/files/etc/init.d/zigbee2mqtt-rs" "$STAGE/etc/init.d/zigbee2mqtt-rs"
	install -Dm644 "$ROOT/files/etc/config/zigbee2mqtt-rs" "$STAGE/etc/config/zigbee2mqtt-rs"
	install -Dm644 "$ROOT/files/etc/zigbee2mqtt-rs/configuration.yaml" \
		"$STAGE/etc/zigbee2mqtt-rs/configuration.yaml"

	CONFFILES="$WORK/conffiles-$OPENWRT_VERSION-$arch"
	printf '%s\n' /etc/config/zigbee2mqtt-rs /etc/zigbee2mqtt-rs/configuration.yaml >"$CONFFILES"

	STAGE="$STAGE" \
	OUT_DIR="$DIST/$OPENWRT_VERSION/$arch" \
	PKG_VERSION="$PKG_VERSION" \
	ARCH="$arch" \
	APK="$APK" \
	CONFFILES="$CONFFILES" \
	DESCRIPTION="zigbee2mqtt-rs $VERSION with the windfront web UI" \
		"$ROOT/scripts/package.sh"
done
