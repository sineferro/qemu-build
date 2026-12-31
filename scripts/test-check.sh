#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Tests that `make check` runs what the workflow ci does: every target that ci makes is one of check's, or one that check says it
# leaves out, and check has none that ci lacks.
set -euo pipefail
cd "$(dirname "$0")/.."
ci=$(grep -oE '^ *(- )?(run: )?make [a-z-]+' .github/workflows/ci.yml | sed 's/.* //' | sort -u)
check=$(sed -n 's/^CHECK = //p; s/^NOT_CHECKED = //p' Makefile | tr ' ' '\n' | sort -u)
diff <(echo "$ci") <(echo "$check") || { echo 'ci (<) and make check (>) do not run the same'; exit 1; }
