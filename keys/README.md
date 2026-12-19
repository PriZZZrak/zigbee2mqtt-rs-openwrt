# Signing keys

These keys sign the package feed. The **private** keys are never committed: they
are kept in this directory during a local build (`.gitignore`) and in the GitHub
repository secrets:

| Secret            | Key file              | Used for                      |
| ----------------- | --------------------- | ----------------------------- |
| `OPKG_SIGN_KEY`   | `z2m-openwrt.sec`     | opkg (OpenWrt 24.10 and older) |
| `APK_SIGNING_KEY` | `z2m-openwrt-key.pem` | apk (OpenWrt 25.x and newer)   |

The secrets must contain the private keys **of the committed public keys**: the
publish job checks this and fails with `OPKG_SIGN_KEY does not match
keys/z2m-openwrt.pub` (or the apk equivalent) when they don't belong together.

The public keys are committed and published in the feed:

* `z2m-openwrt.pub` - usign public key (opkg); the key id (`usign -F -p ...`) is the
  file name below `/etc/opkg/keys/` on the router.
* `z2m-openwrt.pem` - EC P-256 public key (apk); installed as `/etc/apk/keys/z2m-openwrt.pem`.

Generate new keys (only needed once, or to rotate them):

```sh
# opkg / usign (from an OpenWrt SDK: staging_dir/host/bin/usign)
usign -G -c "zigbee2mqtt-rs-openwrt opkg feed key" -p keys/z2m-openwrt.pub -s keys/z2m-openwrt.sec

# apk / ECDSA P-256
openssl ecparam -name prime256v1 -genkey -noout -out keys/z2m-openwrt-key.pem
openssl ec -in keys/z2m-openwrt-key.pem -pubout -out keys/z2m-openwrt.pem
```

Then update the two repository secrets (Settings → Secrets and variables →
Actions) and delete the old feed keys on the routers
(`/etc/opkg/keys/`, `/etc/apk/keys/`).
