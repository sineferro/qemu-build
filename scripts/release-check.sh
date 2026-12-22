#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Runs an unpacked release on the system it is on, which needs nothing but its C library.
# Usage: sh release-check.sh <unpacked release directory>
# Needs a POSIX shell and diff (a bare Rocky Linux 9 image lacks diff: install diffutils).
# The checks below are called through check(), which shellcheck cannot follow.
# shellcheck disable=SC2329
set -eu

R=${1:?usage: release-check.sh <unpacked release directory>}
R=$(cd "$R" && pwd -P)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
fail=0

check() { # description, then command
	d=$1
	shift
	if "$@" >"$W/log" 2>&1; then
		echo "ok   $d"
	else
		echo "FAIL $d"
		sed 's/^/     /' "$W/log"
		fail=1
	fi
}

qmp_runs() { # binary, option...
	b=$1
	shift
	if ! printf '%s\n' '{"execute":"qmp_capabilities"}' '{"execute":"query-status"}' '{"execute":"quit"}' |
		timeout 60 "$R/bin/$b" -display none -serial null -monitor none -qmp stdio "$@" >"$W/qmp" 2>&1 ||
		! grep -q '"status": "running"' "$W/qmp"; then
		cat "$W/qmp"
		return 1
	fi
}

finds_firmware() {
	"$R/bin/qemu-system-x86_64" -L help >"$W/dirs" && cat "$W/dirs" && grep -qx "$R/bin/../share/qemu" "$W/dirs"
}

# Every executable the build installs, so a missing or an extra one fails.
BIN='qemu-edid qemu-img qemu-io qemu-nbd qemu-pr-helper qemu-storage-daemon qemu-system-aarch64 qemu-system-arm
qemu-system-x86_64'
# QEMU builds it on x86_64 only.
[ "$(uname -m)" != x86_64 ] || BIN="$BIN qemu-vmsr-helper"
LIBEXEC='qemu-bridge-helper'

has_exactly() { # directory, names
	ls -A "$R/$1" >"$W/have"
	printf '%s\n' "$2" | tr ' ' '\n' | sort >"$W/want"
	sort "$W/have" | diff "$W/want" -
}

# qemu-edid has no --version, and qemu-vmsr-helper checks for an Intel CPU, then for RAPL (which a virtual
# machine lacks), before its options: each must still start.
# qemu-bridge-helper has neither: --help prints its usage and returns 1, so the usage shows that it loaded.
starts() { # binary
	case $(basename "$1") in
	qemu-edid) "$1" >"$W/edid" && [ -s "$W/edid" ] ;;
	qemu-bridge-helper) { "$1" --help || :; } >"$W/bh" 2>&1 && cat "$W/bh" && grep -q '^Usage: qemu-bridge-helper ' "$W/bh" ;;
	qemu-vmsr-helper) "$1" --version || "$1" --version 2>&1 | grep -Eq 'CPU is not INTEL|RAPL driver not enable' ;;
	*) "$1" --version ;;
	esac
}

compresses() {
	"$R/bin/qemu-img" create -f raw "$W/a.raw" 16M &&
		"$R/bin/qemu-img" convert -c -O qcow2 "$W/a.raw" "$W/a.qcow2" &&
		"$R/bin/qemu-img" check "$W/a.qcow2"
}

echo "libc: $(getconf GNU_LIBC_VERSION)"
check "bin holds the binaries the build installs" has_exactly bin "$BIN"
check "libexec holds the binaries the build installs" has_exactly libexec "$LIBEXEC"
for b in $BIN; do
	check "$b starts" starts "$R/bin/$b"
done
for b in $LIBEXEC; do
	check "$b starts" starts "$R/libexec/$b"
done
check "arm ast2600-evb runs (QMP status)" qmp_runs qemu-system-arm -M ast2600-evb
check "arm ast2600-evb runs sandboxed, with user networking and usb-redir" qmp_runs qemu-system-arm -M ast2600-evb \
	-sandbox on -nic user -chardev null,id=ur0 -device usb-redir,chardev=ur0,bus=usb-bus.0
check "aarch64 virt runs" qmp_runs qemu-system-aarch64 -M virt -cpu max
check "x86_64 finds its firmware in the unpacked tree" finds_firmware
check "qemu-img writes and checks a compressed qcow2" compresses
exit "$fail"
