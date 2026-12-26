#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Runs one journey of the tyto whose source is at DIR on the QEMU unpacked at QEMU, so that a change here that breaks what tyto
# does with it shows here. JOURNEY is host, for the host in a virtual machine, or one that `make emulation` of tyto has, for a
# management controller run from its firmware. tyto judges the journey by its own list of cases, and a case that did not run
# fails it.
# Usage: check-tyto.sh DIR QEMU JOURNEY. It needs Go and what tyto builds its guest from. The firmware's image is the one that the
# variable of tyto's names, as `make help` there says, or is fetched as tyto's emulation workflow pins it, which needs yq.
set -euo pipefail
[ $# -eq 3 ] || { echo "usage: check-tyto.sh DIR QEMU JOURNEY" >&2; exit 2; }
qemu=$(cd "$2" && pwd -P)
cd "$1"
[ "$(go list -m)" = github.com/sineferro/tyto ] || { echo "check-tyto.sh: $1 is not tyto's source" >&2; exit 2; }
"$qemu/bin/qemu-system-x86_64" --version
if [ "$3" = host ]; then
	TYTO_TEST_QEMU=$qemu/bin/qemu-system-x86_64 make journeys
	exit
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# The entry of the journey, or for one without its own the entry that names none, as a workflow's matrix has it.
yq -o=json '.jobs.controller.strategy.matrix.include' .github/workflows/emulation.yml |
	jq --arg journey "$3" '(map(select(.journey == $journey)) + map(select(has("journey") | not)))[0]' >"$work/pin"
pin() { jq -er ".$1" "$work/pin"; }
variable=$(pin variable)
if [ -z "${!variable-}" ]; then
	curl -fsSL --retry 3 -o "$work/download" "$(pin url)"
	packing=$(pin packing)
	case $packing in
	tar) tar -xzOf "$work/download" --wildcards '*/image-bmc' >"$work/image" ;;
	xz) xz -dc "$work/download" >"$work/image" ;;
	none) mv "$work/download" "$work/image" ;;
	*) echo "check-tyto.sh: tyto packs its image as $packing, which this does not know" >&2; exit 1 ;;
	esac
	echo "$(pin image_sha256)  $work/image" | sha256sum -c -
	export "$variable=$work/image"
fi
TYTO_TEST_QEMU_ARM=$qemu/bin/qemu-system-arm make emulation JOURNEY="$3"
