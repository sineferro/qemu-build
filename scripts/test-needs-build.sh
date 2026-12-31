#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Tests needs-build.sh on pull requests of a repository made for it.
set -euo pipefail
script=$(cd "$(dirname "$0")" && pwd -P)/needs-build.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
cd "$work"
git init -q -b main
mkdir -p .github/workflows scripts patches
touch README.md build.sh patches/0001.patch scripts/image-names.sh scripts/release-check.sh .github/workflows/release.yml
git add .
git commit -q -m base

# says WANT EVENT WHAT: what the script says of what is checked out.
says() {
	got=$(GITHUB_EVENT_NAME=$2 "$script")
	[ "$got" = "build=$1" ] || { echo "$3: it says $got, want build=$1"; exit 1; }
}

# pull WANT WHAT COMMAND: a pull request in which COMMAND makes the change, merged as GitHub merges it for a run, while main
# has gone on with the build.
pull() {
	git checkout -q -B change main
	(eval "$3") >/dev/null
	git add -A
	git commit -q --allow-empty -m change
	git checkout -q -B merged main
	echo "of main: $2" >>build.sh
	git commit -qam 'main goes on'
	git merge -q --no-ff -m merge change
	says "$1" pull_request "$2"
}
pull no 'a page' 'echo x >>README.md'
says yes push 'the merge of a page, on main'
says yes workflow_dispatch 'the merge of a page, by hand'
pull no 'a page taken away' 'git rm -q README.md'
pull no 'what publishes a release' 'echo x | tee -a scripts/image-names.sh .github/workflows/release.yml'
pull no 'the test of a script' 'echo x >scripts/test-image-names.sh'
pull yes 'a patch' 'echo x >>patches/0001.patch'
pull yes 'a page and a patch' 'echo x | tee -a README.md patches/0001.patch'
pull yes 'a script that runs on what is built' 'echo x >>scripts/release-check.sh'
pull yes 'a file that nobody has thought of' 'echo x >new'
pull yes 'a patch that becomes a page' 'git mv patches/0001.patch page.md'
pull yes 'a name that only starts like a page' 'echo x >page.md.sh'
pull yes 'nothing' ':'
git checkout -q change
says yes pull_request 'a commit that is no merge'
