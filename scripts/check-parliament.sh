#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds the images of the parliament whose source is at DIR on this QEMU, in place of the release of it that they begin from, and
# runs parliament's own check of them, which boots machines in a lab. So a change here that breaks what parliament does with QEMU
# shows here.
# Usage: check-parliament.sh DIR IMAGE. IMAGE is what `make container` built, as docker's builds take one:
# docker-image://NAME:TAG. It needs docker or CLI=nerdctl, Go and the internet. BUILD holds more arguments for the build.
set -euo pipefail
[ $# -eq 2 ] || { echo "usage: check-parliament.sh DIR IMAGE" >&2; exit 2; }
image=$2
cd "$1"
[ "$(go list -m)" = github.com/sineferro/parliament ] ||
	{ echo "check-parliament.sh: $1 is not parliament's source" >&2; exit 2; }
# The whole reference with its digest, as a build replaces an image only by the name that the Dockerfile has.
base=$(sed -n 's|^FROM \(ghcr\.io/sineferro/qemu-build:[^ ]*\) .*|\1|p' images/Dockerfile)
[ -n "$base" ] || { echo "check-parliament.sh: this parliament's images do not begin from qemu-build's" >&2; exit 1; }
BUILD="${BUILD:-} --build-context $base=$image" scripts/check-images.sh
