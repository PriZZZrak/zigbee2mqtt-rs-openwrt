#!/usr/bin/env bash
# Assembles the published package feed and creates its signed indexes:
#
#   make-feed.sh assemble    copy the packages of FEED_SRC into <series>/<arch>, add the
#                            public keys, install.sh and index.html
#   make-feed.sh index-opkg  create and sign the opkg indexes (Packages, Packages.gz, Packages.sig)
#   make-feed.sh index-apk   create and sign the apk indexes (packages.adb)
#   make-feed.sh all         everything (the default)
#
# The series (24.10, 25.12, ...) groups the point releases: the packages are built against the
# latest point release of a series and installed by every router of the series (the feed URL
# on the router is $FEED_URL/<series>/<arch>, see install.sh).
#
# Environment:
#   FEED_SRC    directory with <version>/<arch>/*.ipk and/or *.apk (default feed)
#   SITE        output directory, the content published by GitHub Pages (default site)
#   KEYS_DIR    directory with the private keys z2m-openwrt.sec and z2m-openwrt-key.pem
#   TOOLS_DIR   directory with the apk and usign host tools
#   FEED_URL    public URL of the feed, written into index.html
set -euo pipefail

MODE="${1:-all}"
FEED_SRC="${FEED_SRC:-feed}"
SITE="${SITE:-site}"
KEYS_DIR="${KEYS_DIR:?}"
TOOLS_DIR="${TOOLS_DIR:?}"
FEED_URL="${FEED_URL:-https://prizzzrak.github.io/zigbee2mqtt-rs-openwrt}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APK="$TOOLS_DIR/apk"
USIGN="$TOOLS_DIR/usign"

"$APK" --version >/dev/null
[ -x "$USIGN" ] || { echo "error: $USIGN is missing" >&2; exit 1; }

# apk resolves a relative --keys-dir against /, not the working directory
mkdir -p "$SITE"
SITE="$(cd "$SITE" && pwd)"

# usign -P wants the public key named like its id, apk wants the .pem name it was signed with
VERIFY_KEYS="$(mktemp -d)"
trap 'rm -rf "$VERIFY_KEYS"' EXIT
KEYID="$("$USIGN" -F -p "$ROOT/keys/z2m-openwrt.pub")"
cp "$ROOT/keys/z2m-openwrt.pub" "$VERIFY_KEYS/$KEYID"
cp "$ROOT/keys/z2m-openwrt.pem" "$VERIFY_KEYS/z2m-openwrt.pem"

# the secrets must contain the private keys of the public keys committed here
if [ "$("$USIGN" -F -s "$KEYS_DIR/z2m-openwrt.sec")" != "$KEYID" ]; then
	echo "error: OPKG_SIGN_KEY does not match keys/z2m-openwrt.pub" >&2
	exit 1
fi
if ! openssl pkey -in "$KEYS_DIR/z2m-openwrt-key.pem" -pubout 2>/dev/null | cmp -s - "$ROOT/keys/z2m-openwrt.pem"; then
	echo "error: APK_SIGNING_KEY does not match keys/z2m-openwrt.pem" >&2
	exit 1
fi

assemble() {
	compgen -G "$FEED_SRC/*/" >/dev/null || { echo "error: no packages in $FEED_SRC" >&2; exit 1; }
	rm -rf "$SITE"
	mkdir -p "$SITE/keys"

	for version_dir in "$FEED_SRC"/*/; do
		version="$(basename "$version_dir")"
		series="$(echo "$version" | cut -d. -f1-2)"
		for arch_dir in "$version_dir"*/; do
			arch="$(basename "$arch_dir")"
			mkdir -p "$SITE/$series/$arch"
			cp "$arch_dir"/* "$SITE/$series/$arch"/ 2>/dev/null || true
		done
	done

	cp "$ROOT/keys/z2m-openwrt.pub" "$SITE/keys/"
	cp "$ROOT/keys/z2m-openwrt.pem" "$SITE/keys/"
	echo "$KEYID" >"$SITE/keys/z2m-openwrt.keyid"
	cp "$ROOT/install.sh" "$SITE/install.sh"
	chmod +x "$SITE/install.sh"
	landing_page
}

# a directory listing page: Pages serves index.html for a directory URL
dir_listing() {
	local dir="${1%/}" rel="${1#$SITE/}" depth up="" f name size human
	rel="${rel%/}"
	depth="$(awk -F/ '{print NF}' <<<"$rel")"
	for ((i = 0; i < depth; i++)); do up="$up../"; done
	{
		echo '<!doctype html>'
		echo '<html lang="en"><head><meta charset="utf-8">'
		echo "<title>zigbee2mqtt-rs feed: $rel</title></head><body>"
		echo "<h1>$rel</h1>"
		echo "<p><a href=\"$up\">zigbee2mqtt-rs OpenWrt feed</a></p><ul>"
		for f in "$dir"/*; do
			[ -f "$f" ] || continue
			name="$(basename "$f")"
			[ "$name" = index.html ] && continue
			size="$(stat -c%s "$f")"
			human="$(numfmt --to=iec --suffix=B "$size" 2>/dev/null || echo "$size bytes")"
			echo "<li><a href=\"$name\">$name</a> ($human)</li>"
		done
		echo '</ul></body></html>'
	} >"$dir/index.html"
}

index_opkg() {
	for out in "$SITE"/*/*/; do
		compgen -G "$out/*.ipk" >/dev/null || continue
		echo "== opkg index: $out"
		# the opkg index: control fields of every package plus file name, size and hash
		: >"$out/Packages"
		while IFS= read -r ipk; do
			sha256="$(sha256sum "$ipk" | cut -d' ' -f1)"
			size="$(stat -c%s "$ipk")"
			tar -xzOf "$ipk" ./control.tar.gz | tar -xzOf - ./control |
				sed -e 's/^Description:/Filename: '"$(basename "$ipk")"'\nSize: '"$size"'\nSHA256sum: '"$sha256"'\nDescription:/' \
					>>"$out/Packages"
			echo >>"$out/Packages"
		done < <(find "$out" -maxdepth 1 -name '*.ipk' | sort)

		gzip -n -9 -c "$out/Packages" >"$out/Packages.gz"
		# OpenWrt 24.10 opkg decompresses Packages.gz and verifies Packages.sig
		# against the uncompressed Packages list.
		"$USIGN" -S -m "$out/Packages" -s "$KEYS_DIR/z2m-openwrt.sec" -x "$out/Packages.sig"
		"$USIGN" -V -q -m "$out/Packages" -x "$out/Packages.sig" -P "$VERIFY_KEYS" ||
			{ echo "error: the opkg index of $out does not verify" >&2; exit 1; }
		dir_listing "$out"
	done
}

index_apk() {
	for out in "$SITE"/*/*/; do
		compgen -G "$out/*.apk" >/dev/null || continue
		echo "== apk index: $out"
		(cd "$out" && "$APK" mkndx --allow-untrusted \
			--sign-key "$KEYS_DIR/z2m-openwrt-key.pem" \
			--output packages.adb ./*.apk)
		"$APK" --keys-dir "$VERIFY_KEYS" verify "$out/packages.adb" ||
			{ echo "error: the apk index of $out does not verify" >&2; exit 1; }
		dir_listing "$out"
	done
}

landing_page() {
	{
		cat <<EOF
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>zigbee2mqtt-rs OpenWrt feed</title>
<style>
 body { font-family: sans-serif; max-width: 50rem; margin: 2rem auto; padding: 0 1rem; line-height: 1.5; }
 code, pre { background: #f2f2f2; padding: .1rem .3rem; border-radius: 4px; }
 pre { padding: .8rem; overflow-x: auto; }
 table { border-collapse: collapse; } td, th { border: 1px solid #ccc; padding: .3rem .6rem; }
</style>
</head>
<body>
<h1>zigbee2mqtt-rs for OpenWrt</h1>
<p>Signed opkg (OpenWrt 24.10 and older) and apk (OpenWrt 25.x and newer) packages of
<a href="https://github.com/founek2/zigbee2mqtt-rs">zigbee2mqtt-rs</a> with the
<a href="https://github.com/Koenkk/zigbee2mqtt-windfront">windfront</a> web UI.</p>

<h2>Install on the router</h2>
<pre>wget -O - $FEED_URL/install.sh | sh</pre>
<p>or add the feed manually: for apk put
<code>$FEED_URL/&lt;version&gt;/&lt;arch&gt;/packages.adb</code> into <code>/etc/apk/repositories.d/customfeeds.list</code>,
for opkg <code>src/gz z2m-openwrt $FEED_URL/&lt;version&gt;/&lt;arch&gt;</code> into
<code>/etc/opkg/customfeeds.conf</code>.</p>

<h2>Feeds</h2>
<table>
<tr><th>OpenWrt</th><th>Architecture</th><th>Package manager</th></tr>
EOF
		for series_dir in "$SITE"/*/; do
			series="$(basename "$series_dir")"
			[ "$series" = keys ] && continue
			for arch_dir in "$series_dir"*/; do
				arch="$(basename "$arch_dir")"
				manager=apk
				compgen -G "$arch_dir/*.ipk" >/dev/null && manager=opkg
				echo "<tr><td>$series</td><td><a href=\"$series/$arch/\">$arch</a></td><td>$manager</td></tr>"
			done
		done
		cat <<EOF
</table>

<h2>Keys</h2>
<ul>
<li><a href="keys/z2m-openwrt.pem">z2m-openwrt.pem</a> - apk key (/etc/apk/keys/)</li>
<li><a href="keys/z2m-openwrt.pub">z2m-openwrt.pub</a> - opkg key (/etc/opkg/keys/$KEYID)</li>
</ul>

<h2>Sources</h2>
<p><a href="https://github.com/PriZZZrak/zigbee2mqtt-rs-openwrt">github.com/PriZZZrak/zigbee2mqtt-rs-openwrt</a></p>
</body>
</html>
EOF
	} >"$SITE/index.html"
}

case "$MODE" in
all)
	assemble
	index_opkg
	index_apk
	find "$SITE" -maxdepth 3 | sort
	;;
assemble) assemble ;;
index-opkg) index_opkg ;;
index-apk) index_apk ;;
*)
	echo "usage: $0 [assemble|index-opkg|index-apk|all]" >&2
	exit 1
	;;
esac
