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

* **zigbee2mqtt-rs** - the official static release binary from the upstream GitHub releases
  (`zigbee2mqtt-rs-<version>-linux-{amd64,arm64,armv7,armv6}.tar.gz`). The archive is verified
  against the release's `SHA256SUMS` before it is unpacked, and the binary must be fully
  static (`readelf -d` without `NEEDED` entries). Nothing is compiled here.
* **windfront** - `zigbee2mqtt-windfront` from npm, the web UI (`scripts/fetch-assets.sh` of
  the zigbee2mqtt-rs release tag), installed to `/usr/share/zigbee2mqtt-rs/frontend`.
* package files: `/usr/bin/zigbee2mqtt-rs`, `/usr/share/zigbee2mqtt-rs/`,
  `/etc/init.d/zigbee2mqtt-rs` (procd), `/etc/config/zigbee2mqtt-rs` (UCI),
  `/etc/zigbee2mqtt-rs/configuration.yaml` (application settings, kept across upgrades).

## Supported architectures

The OpenWrt architectures are read from the release on downloads.openwrt.org
(`packages/<arch>/`), so the list follows the OpenWrt release instead of a hardcoded one.
Every architecture one of the upstream binaries runs on is packaged:

| upstream binary | OpenWrt package architectures |
| --------------- | ----------------------------- |
| `linux-amd64`   | `x86_64` |
| `linux-arm64`   | `aarch64_cortex-a53`, `aarch64_cortex-a72`, `aarch64_cortex-a76`, `aarch64_generic`, ... |
| `linux-armv7`   | `arm_cortex-a15_neon-vfpv4`, `arm_cortex-a5_vfpv4`, `arm_cortex-a7_neon-vfpv4`, `arm_cortex-a7_vfpv4`, `arm_cortex-a8_vfpv3`, `arm_cortex-a9_neon`, `arm_cortex-a9_vfpv3-d16`, ... |
| `linux-armv6`   | `arm_arm1176jzf-s_vfp` (ARMv6 + VFP: Raspberry Pi 1/Zero; upstream asset since zigbee2mqtt-rs 0.19.3) |

Excluded are `arm_*` without an FPU (`arm_cortex-a9`, `arm_cortex-a7`, `arm_arm926ej-s`,
... - soft float ABI), MIPS and every other CPU family: the upstream project
publishes no binary for them. The mapping is in `scripts/arch-map.sh`. When a release has
no binary for a family (e.g. no armv6 asset before 0.19.3, or no armv7 asset in 0.19.0),
those architectures are skipped with a warning.

The OpenWrt versions are resolved at build time from
[downloads.openwrt.org/.versions.json](https://downloads.openwrt.org/.versions.json): the
oldstable (24.10.x, opkg) and the stable release (25.x, apk). The workflow also runs daily
on a schedule, so new point releases are picked up automatically. Feeds are grouped by
`<series>/<architecture>` on the Pages site.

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

1. `prepare` resolves the OpenWrt versions, their supported architectures and the latest
   zigbee2mqtt-rs release tag (`scripts/prepare-matrix.sh`).
2. `package` runs once per OpenWrt release: downloads and checksums the upstream release
   binaries, fetches windfront, and creates a package for every compatible architecture
   (`scripts/build-package.sh`).
3. `publish` merges all packages, creates and signs the indexes and deploys the feed to
   GitHub Pages.

Repository setup:

* Settings → Pages → Source: **GitHub Actions**
* the two secrets above (and optionally the variable `FEED_URL` if the feed is not served
  from `https://prizzzrak.github.io/zigbee2mqtt-rs-openwrt`)

Manual runs (`workflow_dispatch`) can override the OpenWrt versions, the zigbee2mqtt-rs
release tag, the windfront version and the package release. Without an override the latest
zigbee2mqtt-rs release tag is used (resolved in `prepare` with `git ls-remote`), together
with the windfront version that release uses. Only release tags are supported - the feed
packages the official release binaries.

## Local build

The scripts are plain bash, the same code the workflow runs:

```sh
# the tests (offline)
./tests/arch-map-test.sh
./tests/fetch-release-test.sh

# the resolved matrix
./scripts/prepare-matrix.sh

# the packages of one OpenWrt release (readelf comes from binutils)
OPENWRT_VERSION=24.10.8 MANAGER=opkg \
ARCHES="aarch64_cortex-a53 x86_64" Z2M_REF=zigbee2mqtt-rs-0.19.1 \
./scripts/build-package.sh

# the feed from the packages in dist/ (needs the private keys in $KEYS_DIR)
FEED_SRC=dist SITE=site KEYS_DIR=/path/to/keys TOOLS_DIR=/path/to/tools \
./scripts/make-feed.sh
```

`scripts/fetch-host-tools.sh` extracts `apk` and `usign` from an SDK into `TOOLS_DIR`
(without unpacking the whole SDK).
