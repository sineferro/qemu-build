#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Makes DIR, which holds what a run of ci handed on, into what a release publishes: checks that it is the three archives of the
# build TAG (./build.sh tag), each with its checksum in a file of its own, and joins those files into SHA256SUMS.
# Usage: release-archives.sh DIR TAG
set -euo pipefail
[ $# -eq 2 ] || { echo "usage: release-archives.sh DIR TAG" >&2; exit 2; }
[ -d "$1" ] || { echo "that run of ci has no archives any more: release a later commit" >&2; exit 1; }
cd "$1"
parts=(linux-x86_64 source linux-aarch64)
want=$(for p in "${parts[@]}"; do printf '%s\n' "qemu-build-$2-$p.tar.xz" "SHA256SUMS-$p"; done | sort)
have=$(find . -mindepth 1 -printf '%P\n' | sort)
[ "$have" = "$want" ] || { printf 'not the archives of %s and their checksums, but:\n%s\n' "$2" "$have" >&2; exit 1; }
for p in "${parts[@]}"; do
	[ "$(cut -d' ' -f3- "SHA256SUMS-$p")" = "qemu-build-$2-$p.tar.xz" ] ||
		{ echo "the checksum in SHA256SUMS-$p is not that of qemu-build-$2-$p.tar.xz" >&2; exit 1; }
	sha256sum -c "SHA256SUMS-$p"
	cat "SHA256SUMS-$p" >>SHA256SUMS
	rm "SHA256SUMS-$p"
done
