#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Judges a run of the workflow ci by how its jobs ended. NEEDS is GitHub's `needs` as JSON. Every job must have passed. But where
# lint said that a pull request needs no build, the others must have been skipped, and this says so. A run of any other event
# must have built, as a release takes what it built. Needs jq.
set -euo pipefail
fail() { echo "ci: $*"; exit 1; }
ended=$(jq -er 'to_entries[] | "\(.key): \(.value.result)"' <<<"${NEEDS:-}") || fail 'NEEDS names no job'
echo "$ended"
case $(jq -r '.lint.outputs.build // ""' <<<"$NEEDS") in
yes) others=success said='every job passed' ;;
no)
	[ "$GITHUB_EVENT_NAME" = pull_request ] || fail "only a pull request may go without a build, and this is a $GITHUB_EVENT_NAME"
	others=skipped
	said='passed, but QEMU was not built, and nothing was tested on it: the change is to files that no build reads'
	;;
*) fail 'lint did not say whether the change needs a build' ;;
esac
wrong=$(jq -r --arg others "$others" \
	'[to_entries[] | select(.value.result != (if .key == "lint" then "success" else $others end)) | .key] | join(", ")' <<<"$NEEDS")
[ -z "$wrong" ] || fail "these did not end as they have to: $wrong"
echo "ci: $said" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
