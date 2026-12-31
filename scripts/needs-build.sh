#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Says whether the change that is checked out needs QEMU built to be tested: prints build=yes or build=no. No is only for a pull
# request that changes nothing but the files named here, which no build and no test of one reads. HEAD is then the merge that
# GitHub made, and its first parent the branch it goes to. A file that is not named here needs a build, as does any other event
# than a pull request, which GITHUB_EVENT_NAME names.
set -euo pipefail
unread='^(.*\.md|\.github/dependabot\.yml|\.github/workflows/(release|container)\.yml'
unread+='|scripts/(image-names|release-archives|test-[a-z-]+)\.sh)$'
build=yes
if [ "${GITHUB_EVENT_NAME:-}" = pull_request ] && git rev-parse -q --verify 'HEAD^2' >/dev/null; then
	changed=$(git diff --name-only --no-renames 'HEAD^1' HEAD)
	if ! grep -qvE "$unread" <<<"$changed"; then build=no; fi
fi
echo "build=$build"
