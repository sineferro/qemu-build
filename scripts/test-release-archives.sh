#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Tests release-archives.sh on small files with the names of what ci hands on.
set -euo pipefail
script=$(cd "$(dirname "$0")" && pwd -P)/release-archives.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
a=qemu-build-1.2.3-0123456789ab

handed_on() {
	rm -rf dist
	mkdir dist
	for part in linux-x86_64 source linux-aarch64; do
		echo "$part" >"dist/$a-$part.tar.xz"
		(cd dist && sha256sum -- "$a-$part.tar.xz" >"SHA256SUMS-$part")
	done
}

handed_on
"$script" dist 1.2.3-0123456789ab >/dev/null
want=$(printf '%s\n' "$a-linux-x86_64.tar.xz" "$a-source.tar.xz" "$a-linux-aarch64.tar.xz")
[ "$(cut -d' ' -f3 dist/SHA256SUMS)" = "$want" ] || { echo 'SHA256SUMS does not name the three archives in order'; exit 1; }
(cd dist && sha256sum --quiet -c SHA256SUMS)
[ "$(find dist -type f | wc -l)" -eq 4 ] || { echo 'there is more than the archives and SHA256SUMS'; exit 1; }

# refused WHAT WORDS COMMAND: with the change that COMMAND makes, the script fails and says WORDS.
refused() {
	handed_on
	(cd dist && eval "$3")
	if said=$("$script" dist 1.2.3-0123456789ab 2>&1); then echo "$1: it was taken"; exit 1; fi
	[[ $said == *"$2"* ]] || { echo "$1: it does not say '$2': $said"; exit 1; }
}
refused 'an archive that changed' 'did NOT match' "echo x >>$a-source.tar.xz"
refused 'an archive that is not there' 'not the archives' "rm $a-linux-aarch64.tar.xz SHA256SUMS-linux-aarch64"
refused 'one file more' 'not the archives' 'echo x >more'
refused 'the archives of another build' 'not the archives' "for f in *.xz; do mv \$f \${f/0123/4567}; done"
refused 'checksums of another archive' 'not that of' 'cp SHA256SUMS-source SHA256SUMS-linux-x86_64'
refused 'an empty directory' 'not the archives' 'rm -- *'
if said=$("$script" gone 1.2.3-0123456789ab 2>&1); then echo 'no directory: it was taken'; exit 1; fi
[[ $said == *'release a later commit'* ]] || { echo "no directory: it does not say what to do: $said"; exit 1; }
