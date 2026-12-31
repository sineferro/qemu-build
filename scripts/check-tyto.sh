#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Runs journeys of the tyto whose source is at DIR on the QEMU unpacked at QEMU, so that a change here that breaks what tyto does
# with it shows here. JOURNEY is one that `make emulation` of tyto has, for a management controller run from its firmware, or
# host, for the host in a virtual machine. Two controllers run at a time, in the order given, and the host after them. tyto judges
# a journey by its own list of cases, and a case that did not run fails it. One that fails does not stop the others.
# Usage: check-tyto.sh DIR QEMU JOURNEY... It needs Go, the internet, and what tyto builds its guest from. tyto's own script
# fetches the firmware.
set -euo pipefail
[ $# -ge 3 ] || { echo "usage: check-tyto.sh DIR QEMU JOURNEY..." >&2; exit 2; }
qemu=$(cd "$2" && pwd -P)
cd "$1"
shift 2
[ "$(go list -m)" = github.com/sineferro/tyto ] || { echo "check-tyto.sh: this is not tyto's source: $PWD" >&2; exit 2; }
"$qemu/bin/qemu-system-x86_64" --version
export TYTO_TEST_QEMU=$qemu/bin/qemu-system-x86_64 TYTO_TEST_QEMU_ARM=$qemu/bin/qemu-system-arm
# tyto refuses to start on a busy machine, which the first of two journeys makes of this one.
export TYTO_TEST_ANY_LOAD=1

host=no targets=() images=()
for journey; do
	case $journey in
	host) host=yes ;;
	*) targets+=("emulation-$journey") images+=("${journey%%-*}") ;;
	esac
done
failed=0
if [ ${#targets[@]} -gt 0 ]; then
	work=$(mktemp -d)
	trap 'rm -rf "$work"' EXIT
	mapfile -t images < <(printf '%s\n' "${images[@]}" | sort -u)
	found=$(scripts/fetch-emulation.sh "$work" "${images[@]}")
	while read -r assignment; do export "${assignment?}"; done <<<"$found"
	make -k -j2 -O "${targets[@]}" || failed=1
fi
[ $host = no ] || make journeys || failed=1
exit $failed
