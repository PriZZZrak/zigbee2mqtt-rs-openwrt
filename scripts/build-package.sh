#!/usr/bin/env bash
# Builds the zigbee2mqtt-rs package (binary + windfront web UI) for one OpenWrt version and
# target: downloads the SDK, cross-compiles with the SDK toolchain and packages the result
# as .ipk (opkg) or .apk (apk).
#
# Environment (usually set from the workflow matrix):
#   OPENWRT_VERSION  e.g. 24.10.8 or 25.12.6 (required)
#   TARGET           target/subtarget, e.g. mediatek/filogic (required)
#   ARCH             OpenWrt package architecture, e.g. aarch64_cortex-a53 (required)
#   RUST_TARGET      Rust target triple, e.g. aarch64-unknown-linux-musl (required)
#   SDK              SDK file name from the downloads server (required)
#   CPU              target CPU for -C target-cpu (optional)
#   Z2M_REF          zigbee2mqtt-rs git ref (default main)
#   Z2M_REPO         zigbee2mqtt-rs repository
#   WINDFRONT_VERSION  zigbee2mqtt-windfront version (default: the script's own default)
#   PKG_RELEASE      OpenWrt package release (default 1)
#   WORK             build directory (default <repo>/build)
#   DIST             output directory (default <repo>/dist)
set -euo pipefail

: "${OPENWRT_VERSION:?}" "${TARGET:?}" "${ARCH:?}" "${RUST_TARGET:?}" "${SDK:?}"
Z2M_REF="${Z2M_REF:-main}"
Z2M_REPO="${Z2M_REPO:-https://github.com/founek2/zigbee2mqtt-rs}"
WINDFRONT_VERSION="${WINDFRONT_VERSION:-}"
PKG_RELEASE="${PKG_RELEASE:-1}"
DOWNLOADS="${OPENWRT_DOWNLOADS_URL:-https://downloads.openwrt.org}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${WORK:-$ROOT/build}"
DIST="${DIST:-$ROOT/dist}"
TARGET_SLUG="${TARGET//\//-}"

mkdir -p "$WORK" "$DIST"

# --- 1. SDK: the cross toolchain (and for packaging: ipkg-build, apk, usign) --------------
SDK_DIR="$WORK/sdk-$OPENWRT_VERSION-$TARGET_SLUG"
if [ ! -d "$SDK_DIR/staging_dir" ]; then
	echo "== downloading the SDK: $SDK"
	rm -rf "$SDK_DIR"
	mkdir -p "$SDK_DIR"
	curl -fSL --retry 3 --retry-delay 2 -o "$WORK/sdk.tar.zst" "$DOWNLOADS/releases/$OPENWRT_VERSION/targets/$TARGET/$SDK"
	tar --zstd -xf "$WORK/sdk.tar.zst" -C "$SDK_DIR" --strip-components=1
	rm -f "$WORK/sdk.tar.zst"
fi

sdk_arch="$(basename "$SDK_DIR"/staging_dir/target-* | sed -e 's/^target-//' -e 's/_musl.*//' -e 's/+/_/g')"
if [ "$sdk_arch" != "$ARCH" ]; then
	echo "error: the SDK is for '$sdk_arch', the matrix says '$ARCH'" >&2
	exit 1
fi

# --- 2. sources ---------------------------------------------------------------------------
Z2M_DIR="$WORK/zigbee2mqtt-rs"
if [ ! -d "$Z2M_DIR/.git" ]; then
	echo "== cloning $Z2M_REPO ($Z2M_REF)"
	mkdir -p "$Z2M_DIR"
	git -C "$Z2M_DIR" init -q
	git -C "$Z2M_DIR" remote add origin "$Z2M_REPO"
fi
git -C "$Z2M_DIR" fetch --depth 1 -q origin "$Z2M_REF"
git -C "$Z2M_DIR" checkout -q FETCH_HEAD

VERSION="$(cd "$Z2M_DIR" && cargo metadata --no-deps --format-version 1 |
	jq -r '.packages[] | select(.name == "zigbee2mqtt-rs") | .version')"
[ -n "$VERSION" ] || {
	echo "error: no zigbee2mqtt-rs version in the Cargo.toml" >&2
	exit 1
}
PKG_VERSION="$VERSION-r$PKG_RELEASE"
echo "== zigbee2mqtt-rs $PKG_VERSION for $ARCH (OpenWrt $OPENWRT_VERSION)"

if [ ! -d "$Z2M_DIR/assets/frontend" ]; then
	# WINDFRONT_VERSION is optional: the zigbee2mqtt-rs release's own default is used
	(cd "$Z2M_DIR" && ./scripts/fetch-assets.sh)
fi

# --- 3. cross-compile ---------------------------------------------------------------------
rustup target add "$RUST_TARGET"

toolchain_gcc="$(ls "$SDK_DIR"/staging_dir/toolchain-*/bin/*-openwrt-linux-musl*gcc | head -n1)"
cc_var="CC_${RUST_TARGET//-/_}"
ar_var="AR_${RUST_TARGET//-/_}"
linker_var="CARGO_TARGET_$(echo "$RUST_TARGET" | tr 'a-z-' 'A-Z_')_LINKER"
export "$cc_var=$toolchain_gcc"
export "$ar_var=${toolchain_gcc%gcc}ar"
export "$linker_var=$toolchain_gcc"

# static musl binary, like the upstream release (its Docker image runs it on scratch):
# no runtime libraries, so the package needs neither libc nor libgcc
rustflags=""
[ -n "${CPU:-}" ] && rustflags="-C target-cpu=$CPU"
[ -n "$rustflags" ] && export RUSTFLAGS="$rustflags"

cd "$Z2M_DIR"
cargo build --release --locked --target "$RUST_TARGET" --bin zigbee2mqtt-rs \
	--config profile.release.lto=true \
	--config profile.release.codegen-units=1 \
	--config 'profile.release.opt-level="s"' \
	--config profile.release.strip=true

BIN="$Z2M_DIR/target/$RUST_TARGET/release/zigbee2mqtt-rs"
readelf="${toolchain_gcc%gcc}readelf"
# the package has no runtime dependencies only when the binary is fully static
if "$readelf" -d "$BIN" | grep -q NEEDED; then
	echo "error: $BIN is not static:" >&2
	"$readelf" -d "$BIN" | grep NEEDED >&2
	exit 1
fi
DEPENDS=""

# --- 4. stage the files the router gets ---------------------------------------------------
STAGE="$WORK/stage-$OPENWRT_VERSION-$ARCH"
rm -rf "$STAGE"
install -Dm755 "$BIN" "$STAGE/usr/bin/zigbee2mqtt-rs"
mkdir -p "$STAGE/usr/share/zigbee2mqtt-rs"
cp -a "$Z2M_DIR/assets/frontend" "$STAGE/usr/share/zigbee2mqtt-rs/frontend"
cp "$Z2M_DIR/assets/settings.schema.json" "$STAGE/usr/share/zigbee2mqtt-rs/"
install -Dm755 "$ROOT/files/etc/init.d/zigbee2mqtt-rs" "$STAGE/etc/init.d/zigbee2mqtt-rs"
install -Dm644 "$ROOT/files/etc/config/zigbee2mqtt-rs" "$STAGE/etc/config/zigbee2mqtt-rs"
install -Dm644 "$ROOT/files/etc/zigbee2mqtt-rs/configuration.yaml" \
	"$STAGE/etc/zigbee2mqtt-rs/configuration.yaml"

CONFFILES="$WORK/conffiles-$OPENWRT_VERSION-$ARCH"
printf '%s\n' /etc/config/zigbee2mqtt-rs /etc/zigbee2mqtt-rs/configuration.yaml >"$CONFFILES"

# reproducible package timestamps (ipkg-build and tar use it)
export SOURCE_DATE_EPOCH="$(git -C "$Z2M_DIR" log -1 --format=%ct)"

# --- 5. package --------------------------------------------------------------------------
STAGE="$STAGE" \
OUT_DIR="$DIST/$OPENWRT_VERSION/$ARCH" \
PKG_VERSION="$PKG_VERSION" \
ARCH="$ARCH" \
DEPENDS="$DEPENDS" \
CONFFILES="$CONFFILES" \
SDK_DIR="$SDK_DIR" \
DESCRIPTION="zigbee2mqtt-rs $VERSION with the windfront web UI" \
	"$ROOT/scripts/package.sh"
