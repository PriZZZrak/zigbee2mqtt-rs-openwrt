# AGENTS.md

Instructions for coding agents working in this repository.

## What this repository is

An OpenWrt package feed for [zigbee2mqtt-rs](https://github.com/founek2/zigbee2mqtt-rs)
with the [windfront](https://github.com/Koenkk/zigbee2mqtt-windfront) web UI in one package.
The packages contain the **official upstream release binaries** (nothing is compiled
here), packaged as `.ipk` (opkg, OpenWrt 24.10 and older) or `.apk` (apk, OpenWrt 25.x and
newer) for every compatible OpenWrt architecture. GitHub Actions signs the indexes and
publishes the feed to GitHub Pages.

## Layout

- `.github/workflows/build-feed.yml` - the whole pipeline:
  - `prepare` resolves the OpenWrt versions (oldstable + stable from
    `downloads.openwrt.org/.versions.json`), their supported architectures and the latest
    zigbee2mqtt-rs release tag (`git ls-remote`, no GitHub API) and builds the matrix
    (`scripts/prepare-matrix.sh`).
  - `package` runs once per OpenWrt release: downloads and verifies the upstream release
    binaries, fetches windfront and packages every compatible architecture name
    (`scripts/build-package.sh`).
  - `publish` (only on push/schedule/manual, never on pull requests) merges the
    artifacts, signs the indexes and deploys to Pages (`scripts/fetch-host-tools.sh`,
    `scripts/make-feed.sh`).
  - It also runs daily on a schedule, so new OpenWrt and zigbee2mqtt-rs releases are picked
    up automatically.
- `scripts/`
  - `prepare-matrix.sh` - prints the JSON matrix (`openwrt`, `series`, `manager`,
    `arches`) and the resolved `z2m_ref`; rejects anything that is not a release tag.
  - `openwrt-arches.sh` - reads the architecture directories of a release from
    `downloads.openwrt.org/releases/<version>/packages/` and prints the supported ones.
  - `arch-map.sh` - the OpenWrt arch -> release binary mapping, sourced by the scripts
    and the tests.
  - `fetch-release.sh` - downloads one release asset, verifies it against the release's
    `SHA256SUMS` and unpacks the binary (exit 2: no asset for that architecture).
  - `build-package.sh` - one matrix cell: fetch the sources of the tag (Web UI), fetch the
    release binaries, check they are static, then package every architecture name.
  - `package.sh` - turns a staged root directory into an `.ipk` (built here with tar, no
    SDK) or `.apk` (the SDK's `apk mkpkg` host tool), including OpenWrt metadata and
    config-file protection.
  - `make-feed.sh` - `assemble` copies packages into `<series>/<arch>/`, `index-opkg` /
    `index-apk` create and verify the signed indexes, `all` does everything. It also
    refuses to sign with secrets that don't match the committed public keys.
  - `fetch-host-tools.sh` - extracts `apk` and `usign` from an SDK archive without
    unpacking the whole SDK (they ship as `.apk.bin` / `.usign.bin`).
- `tests/` - offline tests: `arch-map-test.sh` (the architecture mapping, including the
  excluded MIPS/ARMv6/soft-float names) and `fetch-release-test.sh` (checksum verification,
  corrupted checksum, missing asset).
- `files/` - the files installed on the router, mirroring its filesystem:
  `/etc/init.d/zigbee2mqtt-rs` (procd), `/etc/config/zigbee2mqtt-rs` (UCI),
  `/etc/zigbee2mqtt-rs/configuration.yaml` (application settings, a conffile).
- `install.sh` - the on-router installer, published at `<feed>/install.sh`; it detects the
  OpenWrt series, architecture and package manager, adds the key and the feed and installs
  the package.
- `keys/` - public signing keys are committed, private keys are **never** committed
  (`*.sec`, `*-key.pem` are in `.gitignore`); they live in the repository secrets
  `OPKG_SIGN_KEY` (usign) and `APK_SIGNING_KEY` (apk). See `keys/README.md`.
- `README.md` - user documentation. `keys/README.md` - key details.

## Build and test locally

There is no Rust toolchain and no OpenWrt build: the scripts download the release
binaries. Needs bash, curl, tar, sha256sum, readelf (binutils), jq.

```sh
# offline tests
./tests/arch-map-test.sh
./tests/fetch-release-test.sh

# the matrix (network: downloads.openwrt.org, git ls-remote)
./scripts/prepare-matrix.sh

# package one OpenWrt release (network: GitHub releases, npm)
OPENWRT_VERSION=24.10.8 MANAGER=opkg \
ARCHES="aarch64_cortex-a53 x86_64" Z2M_REF=zigbee2mqtt-rs-0.19.1 \
./scripts/build-package.sh

# the feed from the packages (needs the private keys in KEYS_DIR)
TOOLS_DIR=tools ./scripts/fetch-host-tools.sh
FEED_SRC=dist SITE=site KEYS_DIR=keys TOOLS_DIR=tools ./scripts/make-feed.sh
```

`WORK` (default `build/`) and `DIST` (default `dist/`) are gitignored. On a machine without
`fakeroot` the apk files keep the build user's ownership (a warning is printed; the ipk
files are always root-owned); CI installs `fakeroot`.

## Facts that are easy to get wrong

- One release binary serves many OpenWrt arch names: `linux-arm64` -> every `aarch64_*`,
  `linux-armv7` -> every `arm_*` with `vfp`/`neon` in the name, `linux-armv6` ->
  `arm_arm1176jzf-s_vfp` (Raspberry Pi 1/Zero; an upstream asset since 0.19.3), and
  `linux-amd64` -> `x86_64`. `arm_cortex-a9`, `arm_cortex-a7`, `arm_arm926ej-s`, ... have
  no FPU in the name (soft float ABI) and are excluded, as are MIPS and other CPU
  families. The mapping lives in `scripts/arch-map.sh`; the architecture list comes from
  the OpenWrt release's `packages/` directory listing.
- The upstream release archive is `zigbee2mqtt-rs-<version>-linux-<arch>.tar.gz` with the
  binary in `zigbee2mqtt-rs-<version>-linux-<arch>/zigbee2mqtt-rs`; `README.md` and
  `LICENSE` are next to it.
- Not every release has every asset (0.19.0 had no armv7 binary, releases before 0.19.3
  have no armv6 binary): `fetch-release.sh` exits with 2 and `build-package.sh` skips
  those architectures with a warning.
- `Z2M_REF` must be a release tag `zigbee2mqtt-rs-X.Y.Z`; branches and commits are rejected
  because only release tags have the binary assets.
- The binary must be static (no `NEEDED` entries in `readelf -d`), so `Depends:` stays
  empty; `build-package.sh` fails otherwise.
- OpenWrt 24.10 opkg decompresses the downloaded `Packages.gz` (with `src/gz`) and
  verifies `Packages.sig` against the uncompressed `Packages` list, so sign `Packages`,
  not `Packages.gz` (verified on OpenWrt 24.10.8).
- apk needs the repository entry to point to the index file itself
  (`.../<series>/<arch>/packages.apk` is wrong, `packages.adb` is right): a plain directory
  is read as a v2 repository (`<url>/<arch>/APKINDEX.tar.gz`).
- The apk public key on the router is `/etc/apk/keys/z2m-openwrt.pem`; the opkg key is
  `/etc/opkg/keys/<key id>`, the key id is printed by `usign -F -p keys/z2m-openwrt.pub`.
- The feed is grouped by OpenWrt **series** (`24.10`, `25.12`), not by point release.
- The workflow's push trigger has a `paths` filter: a commit that changes only `README.md`,
  `AGENTS.md` or `keys/*.md` does not start a run.
