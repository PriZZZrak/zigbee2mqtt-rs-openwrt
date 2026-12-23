#!/usr/bin/env bash
# Maps an OpenWrt package architecture to the upstream release binary that runs on it.
# Sourced by the other scripts and by tests/: never executed.
#
#   release_arch aarch64_cortex-a53        -> arm64
#   release_arch arm_cortex-a7_neon-vfpv4  -> armv7
#   release_arch arm_arm1176jzf-s_vfp      -> armv6
#   release_arch arm_cortex-a9             -> (nothing: soft float, no FPU in the name)
#   release_arch mips_24kc                -> (nothing: no upstream binary)
#
# The upstream binaries are static musl builds for:
#   amd64  x86_64
#   arm64  ARMv8-A (every aarch64_* architecture)
#   armv7  ARMv7 hard float, VFPv3-D16 baseline (every arm_* with a VFP/NEON FPU)
#   armv6  ARMv6 hard float, VFPv2 (arm_arm1176jzf-s_vfp, the Raspberry Pi Zero/1;
#          upstream release asset since 0.19.3)
# Excluded: arm_* without an FPU in the name (soft float ABI: arm_cortex-a9,
# arm_cortex-a7, arm_arm926ej-s, arm_fa526, arm_xscale, ...), and every other CPU
# family (MIPS, i386, powerpc, riscv, ...) that zigbee2mqtt-rs does not publish a
# binary for.
release_arch() {
	case "$1" in
	x86_64) echo amd64 ;;
	aarch64_*) echo arm64 ;;
	arm_*)
		# the name says whether the target has an FPU; the hard float ABI needs one
		case "$1" in
		*neon* | *vfp*) ;;
		*) return 1 ;;
		esac
		# ARMv6 (bcm2708, Raspberry Pi 1/Zero): an armv7 binary does not run there
		case "$1" in
		arm_arm1176jzf-s_vfp) echo armv6 ;;
		*) echo armv7 ;;
		esac
		;;
	*) return 1 ;;
	esac
}
