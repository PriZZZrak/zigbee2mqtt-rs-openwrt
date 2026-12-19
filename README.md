# zigbee2mqtt-rs for OpenWrt

OpenWrt packages of [zigbee2mqtt-rs](https://github.com/founek2/zigbee2mqtt-rs) with the
[windfront](https://github.com/Koenkk/zigbee2mqtt-windfront) web UI, in one package, for every
maintained OpenWrt release from 24.10 to the current one - as signed `.ipk` (opkg) and `.apk`
(apk) package feeds.

## Install on the router

```sh
wget -O - https://prizzzrak.github.io/zigbee2mqtt-rs-openwrt/install.sh | sh
```

The script detects the OpenWrt release, the architecture and the package manager, adds the
signed feed and installs `zigbee2mqtt-rs`. Then:

```sh
vi /etc/zigbee2mqtt-rs/configuration.yaml   # serial.port, mqtt.server, ...
/etc/init.d/zigbee2mqtt-rs enable
/etc/init.d/zigbee2mqtt-rs start
```

The web UI is at `http://<router>:8080`.

## What is built

* **zigbee2mqtt-rs** - the Rust binary, cross-compiled with the OpenWrt SDK toolchain of every
  target (dynamically linked against the router's musl).
* **windfront** - `zigbee2mqtt-windfront` from npm, the web UI (`scripts/fetch-assets.sh` of
  zigbee2mqtt-rs), installed to `/usr/share/zigbee2mqtt-rs/frontend`.
* package files: `/usr/bin/zigbee2mqtt-rs`, `/usr/share/zigbee2mqtt-rs/`,
  `/etc/init.d/zigbee2mqtt-rs` (procd), `/etc/config/zigbee2mqtt-rs` (UCI),
  `/etc/zigbee2mqtt-rs/configuration.yaml` (application settings, kept across upgrades).

The OpenWrt versions are resolved at build time from
[downloads.openwrt.org/.versions.json](https://downloads.openwrt.org/.versions.json): the
oldstable (24.10.x, opkg) and the stable release (25.x, apk). The workflow also runs daily
on a schedule, so new point releases are picked up automatically. Feeds are grouped by
package architecture, so a package serves every router of that architecture:

| Target               | Package architecture     | Rust target                    |
| -------------------- | ------------------------ | ------------------------------ |
| x86/64               | x86_64                   | x86_64-unknown-linux-musl       |
| mediatek/filogic     | aarch64_cortex-a53       | aarch64-unknown-linux-musl      |
| ipq40xx/generic      | arm_cortex-a7_neon-vfpv4  | armv7-unknown-linux-musleabihf  |

More targets can be added in `TARGETS` in `scripts/prepare-matrix.sh`. MIPS routers
(ramips, ath79, ...) are not supported: Rust no longer ships the standard library for
mips/mipsel.

## Signing

The feeds are signed, OpenWrt verifies them (`option check_signature` for opkg, mandatory for
apk):

* opkg: usign key, signature of `Packages` (`Packages.sig`); the key on the router is
  `/etc/opkg/keys/<key id>`.
* apk: EC P-256 key, signature of the index (`packages.adb`, embedded); the key on the router
  is `/etc/apk/keys/z2m-openwrt.pem`.

Public keys are in `keys/`, private keys are in the repository secrets (see
[keys/README.md](keys/README.md)):

* `OPKG_SIGN_KEY` - the usign secret key
* `APK_SIGNING_KEY` - the apk private key

## GitHub Actions

`.github/workflows/build-feed.yml`:

1. `prepare` resolves the OpenWrt versions and the build matrix.
2. `build` runs once per (OpenWrt version, target): downloads the SDK, cross-compiles
   zigbee2mqtt-rs, fetches windfront, packages and uploads the package.
3. `publish` merges all packages, creates and signs the indexes and deploys the feed to
   GitHub Pages.

Repository setup:

* Settings → Pages → Source: **GitHub Actions**
* the two secrets above (and optionally the variable `FEED_URL` if the feed is not served
  from `https://prizzzrak.github.io/zigbee2mqtt-rs-openwrt`)

Manual runs (`workflow_dispatch`) can override the OpenWrt versions, the zigbee2mqtt-rs
ref, the windfront version and the package release. Without an override the latest
zigbee2mqtt-rs release tag is built (resolved in `prepare` with `git ls-remote`), together
with the windfront version that release uses.

## Local build

The scripts are plain bash, the same code the workflow runs:

```sh
# one package (downloads the SDK, builds zigbee2mqtt-rs, packages it)
OPENWRT_VERSION=24.10.8 TARGET=x86/64 ARCH=x86_64 \
RUST_TARGET=x86_64-unknown-linux-musl \
SDK=openwrt-sdk-24.10.8-x86-64_gcc-13.3.0_musl.Linux-x86_64.tar.zst \
./scripts/build-package.sh

# the feed from the packages in dist/ (needs the private keys in $KEYS_DIR)
FEED_SRC=dist SITE=site KEYS_DIR=/path/to/keys TOOLS_DIR=/path/to/tools \
./scripts/make-feed.sh
```

`scripts/fetch-host-tools.sh` extracts `apk` and `usign` from an SDK into `TOOLS_DIR`.
