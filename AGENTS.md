# AGENTS.md

Instructions for coding agents working in this repository.

## What this repository is

An OpenWrt package feed for [zigbee2mqtt-rs](https://github.com/founek2/zigbee2mqtt-rs)
with the [windfront](https://github.com/Koenkk/zigbee2mqtt-windfront) web UI in one package.
GitHub Actions cross-compiles the binary with the OpenWrt SDK of every target, packages it
as `.ipk` (opkg, OpenWrt 24.10 and older) or `.apk` (apk, OpenWrt 25.x and newer), signs
the indexes and publishes the feed to GitHub Pages.

## Layout

- `.github/workflows/build-feed.yml` - the whole pipeline:
  - `prepare` resolves the OpenWrt versions (oldstable + stable from
    `downloads.openwrt.org/.versions.json`) and the latest zigbee2mqtt-rs release tag
    (`git ls-remote`, no GitHub API) and builds the matrix
    (`scripts/prepare-matrix.sh`).
  - `build` runs once per (OpenWrt version, target): downloads the SDK, cross-compiles,
    packages, uploads the package as an artifact (`scripts/build-package.sh`).
  - `publish` (only on push/schedule/manual, never on pull requests) merges the artifacts,
    signs the indexes and deploys to Pages (`scripts/fetch-host-tools.sh`,
    `scripts/make-feed.sh`).
  - It also runs daily on a schedule, so new OpenWrt and zigbee2mqtt-rs releases are picked
    up automatically.
- `scripts/`
  - `prepare-matrix.sh` - prints the JSON build matrix and the resolved `z2m_ref`.
  - `build-package.sh` - one matrix cell: SDK download, Rust cross build, staging the
    router files, then `package.sh`. Environment inputs are documented at its top.
  - `package.sh` - turns a staged root directory into an `.ipk` (via the SDK's
    `ipkg-build`) or `.apk` (via the SDK's `apk mkpkg`), including OpenWrt metadata and
    config-file protection.
  - `make-feed.sh` - `assemble` copies packages into `<series>/<arch>/`, `index-opkg` /
    `index-apk` create and verify the signed indexes, `all` does everything. It also
    refuses to sign with secrets that don't match the committed public keys.
  - `fetch-host-tools.sh` - extracts `apk` and `usign` from an SDK archive without
    unpacking the whole SDK (they ship as `.apk.bin` / `.usign.bin`).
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

The same scripts the workflow runs (needs bash, curl, jq, rustup; the SDK is downloaded):

```sh
# one package for one target (SDK name from ./scripts/prepare-matrix.sh)
OPENWRT_VERSION=24.10.8 TARGET=x86/64 ARCH=x86_64 \
RUST_TARGET=x86_64-unknown-linux-musl \
SDK=openwrt-sdk-24.10.8-x86-64_gcc-13.3.0_musl.Linux-x86_64.tar.zst \
./scripts/build-package.sh

# the feed from the built packages (needs the private keys in KEYS_DIR)
TOOLS_DIR=tools ./scripts/fetch-host-tools.sh
FEED_SRC=dist SITE=site KEYS_DIR=keys TOOLS_DIR=tools ./scripts/make-feed.sh
```

`WORK` (default `build/`) and `DIST` (default `dist/`) are gitignored. On a machine without
`fakeroot` the packages keep the build user's ownership (a warning is printed); CI installs
`fakeroot` so the router files are root-owned.

## Facts that are easy to get wrong

- OpenWrt package architecture and SDK directory differ for ARM: the matrix uses
  `arm_cortex-a7_neon-vfpv4`, the SDK has `target-arm_cortex-a7+neon-vfpv4_musl_eabi`
  (`+` vs `_`); `build-package.sh` normalizes this.
- OpenWrt 24.10 opkg decompresses the downloaded `Packages.gz` (with `src/gz`) and
  verifies `Packages.sig` against the uncompressed `Packages` list, so sign `Packages`,
  not `Packages.gz` (verified on OpenWrt 24.10.8).
- apk needs the repository entry to point to the index file itself
  (`.../<series>/<arch>/packages.apk` is wrong, `packages.adb` is right): a plain directory
  is read as a v2 repository (`<url>/<arch>/APKINDEX.tar.gz`).
- The apk public key on the router is `/etc/apk/keys/z2m-openwrt.pem`; the opkg key is
  `/etc/opkg/keys/<key id>`, the key id is printed by `usign -F -p keys/z2m-openwrt.pub`.
- The binary is built fully static (as in the upstream release: Rust's musl targets link
  statically by default), so the package has no runtime dependencies and `Depends:` stays
  empty. `build-package.sh` fails when `readelf -d` shows `NEEDED` entries - don't go back
  to dynamic linking without adding `libc`/`libgcc1` dependencies.
- MIPS routers (ramips, ath79) are not supported: current Rust has no std for
  mips/mipsel. Don't add mips rows to the matrix.
- The feed is grouped by OpenWrt **series** (`24.10`, `25.12`), not by point release.
- The workflow's push trigger has a `paths` filter: a commit that changes only `README.md`,
  `AGENTS.md` or `keys/*.md` does not start a run.
