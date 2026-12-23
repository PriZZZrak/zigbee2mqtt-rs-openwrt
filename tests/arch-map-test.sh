#!/usr/bin/env bash
# Checks the OpenWrt architecture -> upstream release binary mapping (scripts/arch-map.sh).
# Offline, no dependencies beyond bash.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/scripts/arch-map.sh"

fail=0
expect() { # <OpenWrt arch> <expected release arch, empty: unsupported>
	local arch="$1" want="$2" got=""
	got="$(release_arch "$arch" || true)"
	if [ "$got" = "$want" ]; then
		printf 'ok   %-28s -> %s\n' "$arch" "${got:-unsupported}"
	else
		printf 'FAIL %-28s -> %s (want %s)\n' "$arch" "${got:-unsupported}" "${want:-unsupported}"
		fail=1
	fi
}

# amd64
expect x86_64 amd64
# arm64: every aarch64_* architecture
expect aarch64_cortex-a53 arm64
expect aarch64_cortex-a72 arm64
expect aarch64_cortex-a76 arm64
expect aarch64_generic arm64
# armv7: arm_* with an FPU
expect arm_cortex-a7_neon-vfpv4 armv7
expect arm_cortex-a7_vfpv4 armv7
expect arm_cortex-a9_vfpv3-d16 armv7
expect arm_cortex-a15_neon-vfpv4 armv7
expect arm_cortex-a5_vfpv4 armv7
expect arm_cortex-a8_vfpv3 armv7
expect arm_cortex-a9_neon armv7
# armv6: ARM1176 + VFP (bcm2708, Raspberry Pi 1/Zero), upstream armv6 asset since 0.19.3
expect arm_arm1176jzf-s_vfp armv6
# excluded: no FPU in the arch name (soft float ABI)
expect arm_cortex-a9 ""
expect arm_cortex-a7 ""
expect arm_arm926ej-s ""
expect arm_arm1176jzf-s ""
# excluded: other CPU families
expect arm_fa526 ""
expect arm_xscale ""
expect armeb_xscale ""
expect mips_24kc ""
expect mipsel_24kc ""
expect mips64_mips64r2 ""
expect i386_pentium4 ""
expect riscv64_generic ""
expect loongarch64_generic ""
expect powerpc_464fp ""

[ "$fail" = 0 ] && echo "arch-map: all ok"
exit "$fail"
