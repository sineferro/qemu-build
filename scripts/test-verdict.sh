#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Tests verdict.sh on how the jobs of a run can end.
set -euo pipefail
script=$(cd "$(dirname "$0")" && pwd -P)/verdict.sh

# judged WANT WORDS EVENT BUILD LINT BUILT RELEASED: whether the run passes, and words that it says why with.
judged() {
	needs=$(jq -n --arg build "$4" --arg lint "$5" --arg built "$6" --arg released "$7" '{
		lint: {result: $lint, outputs: (if $build == "" then {} else {build: $build} end)},
		build: {result: $built, outputs: {}}, release: {result: $released, outputs: {}}}')
	got=pass
	said=$(GITHUB_EVENT_NAME=$3 NEEDS=$needs "$script" 2>&1) || got=fail
	[ "$got" = "$1" ] || { echo "$3 $4 $5 $6 $7: $got, want $1: $said"; exit 1; }
	[[ $said == *"$2"* ]] || { echo "$3 $4 $5 $6 $7: it does not say '$2': $said"; exit 1; }
}
judged pass 'every job passed' pull_request yes success success success
judged pass 'every job passed' push yes success success success
judged pass 'QEMU was not built' pull_request no success skipped skipped
judged fail 'lint: failure' pull_request yes failure success success
judged fail 'build: failure' push yes success failure skipped
judged fail 'release: cancelled' push yes success success cancelled
judged fail 'build: skipped' pull_request yes success skipped skipped
# A build that was not asked for, and one that failed for it.
judged fail 'build: failure' pull_request no success failure skipped
# Only a pull request may go without the build, as a release takes what main's run built.
judged fail 'only a pull request' push no success skipped skipped
judged fail 'lint did not say' pull_request '' success skipped skipped
judged fail 'lint did not say' pull_request maybe success success success
for needs in '' '{}'; do
	if GITHUB_EVENT_NAME=push NEEDS=$needs "$script" >/dev/null 2>&1; then echo "it passes a run with NEEDS='$needs'"; exit 1; fi
done
