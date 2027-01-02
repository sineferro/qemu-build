#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Build a pinned QEMU release with the patch queue in patches/series.
#
# Usage: ./build.sh <step>...   (see usage below; no argument prints it)
# Environment: JOBS (default 8), PYTHON (default: the first python3 that QEMU takes).
set -eu
# shellcheck disable=SC3040
(set -o pipefail) 2>/dev/null && set -o pipefail

ROOT=$(cd "$(dirname "$0")" && pwd -P)
cd "$ROOT"
# shellcheck source=manifest
. ./manifest
JOBS=${JOBS:-8}
PATH=$ROOT/tools/bin:$PATH
export PATH

# QEMU needs Python 3.12, and the oldest system built on has an older python3 beside it. Exported for QEMU's configure.
python_ok() { "$1" -c 'import sys; sys.exit(sys.version_info < (3, 12))' 2>/dev/null; }
if [ -z "${PYTHON-}" ]; then
	PYTHON=python3
	for p in python3 python3.15 python3.14 python3.13 python3.12; do
		if python_ok "$p"; then
			PYTHON=$p
			break
		fi
	done
fi
export PYTHON

die() { echo "build.sh: $*" >&2; exit 1; }
sha() { sha256sum "$1" | cut -d' ' -f1; }
# macOS builds with Apple's toolchain and, for what build.sh needs of GNU, Homebrew's coreutils, gnu-tar and
# gpatch. The release is named for the system it runs on.
OS=$(uname -s)
case $OS in
Linux)
	PLATFORM=linux-$(uname -m)
	GTAR="tar"
	PATCH="patch"
	TIMEOUT="timeout"
	SYM=
	BUILD_DEPS=$STATIC_DEPS
	;;
Darwin)
	PLATFORM=macos-$(uname -m)
	GTAR=gtar
	PATCH=gpatch
	TIMEOUT=gtimeout
	# Mach-O prefixes C symbols with an underscore.
	SYM=_
	# seccomp is Linux's.
	BUILD_DEPS=
	for d in $STATIC_DEPS; do [ "$d" = libseccomp ] || BUILD_DEPS="$BUILD_DEPS $d"; done
	MACOSX_DEPLOYMENT_TARGET=$MACOS_MIN
	export MACOSX_DEPLOYMENT_TARGET
	sha256sum() { shasum -a 256 "$@"; }
	timeout() { "$TIMEOUT" "$@"; }
	;;
*) die "unsupported system: $OS" ;;
esac

check_sha() {
	[ -f "$1" ] || die "missing file: $1"
	got=$(sha "$1")
	[ "$got" = "$2" ] || die "sha256 mismatch for $1: got $got, want $2"
}

# patches/series patches QEMU; patches/slirp/series patches libslirp.
SLIRP_SERIES=patches/slirp/series
# libslirp's version string carries this, so a binary's libslirp tells it is not the plain release.
SLIRP_SUFFIX=-qemu-build

series() { # [series file]
	{ sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e 's/^[[:space:]]*//' "${1:-patches/series}" | grep -v '^$'; } || true
}

check_series() { # series file
	seen=
	for p in $(series "$1"); do
		case $p in
		.* | *[!A-Za-z0-9._-]*) die "bad patch name in $1: $p" ;;
		*.patch) ;;
		*) die "$1 entry is not a .patch file: $p" ;;
		esac
		[ -f "$(dirname "$1")/$p" ] || die "$1 names a missing patch: $p"
		case " $seen " in *" $p "*) die "patch listed twice in $1: $p" ;; esac
		seen="$seen $p"
	done
}

# Files in devices/ replace QEMU's default device set for one target each.
devices() {
	for f in devices/*-softmmu.mak; do [ -f "$f" ] && basename "$f" .mak; done
	return 0
}

# Files in firmware/ are added to QEMU's pc-bios/, which a patch in text cannot do.
firmware() {
	for f in firmware/*; do [ -f "$f" ] && basename "$f"; done
	return 0
}

# dep <library> <field>: the manifest's <LIBRARY>_<FIELD> for one of STATIC_DEPS.
dep() { eval "printf '%s' \"\${$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')_$2}\""; }
dep_tarball() { printf '%s' "$ROOT/dl/$1-$(dep "$1" VERSION)/$(basename "$(dep "$1" URL)")"; }

# Everything that changes the build beyond the QEMU version: the patches, the device sets, the firmware added,
# libslirp and the static libraries, which are pinned apart from QEMU.
input_hash() {
	{
		for p in $(series); do printf '%s %s\n' "$p" "$(sha "patches/$p")"; done
		for p in $(series "$SLIRP_SERIES"); do printf 'slirp/%s %s\n' "$p" "$(sha "patches/slirp/$p")"; done
		for d in $(devices); do printf 'devices/%s.mak %s\n' "$d" "$(sha "devices/$d.mak")"; done
		for f in $(firmware); do printf 'firmware/%s %s\n' "$f" "$(sha "firmware/$f")"; done
		printf 'libslirp %s\n' "$LIBSLIRP_SHA256"
		for d in $STATIC_DEPS; do printf '%s %s\n' "$d" "$(dep "$d" SHA256)"; done
	} | sha256sum | cut -c1-12
}

[ -f patches/series ] || die "patches/series is missing"
[ -f "$SLIRP_SERIES" ] || die "$SLIRP_SERIES is missing"
check_series patches/series
check_series "$SLIRP_SERIES"
TAG=$QEMU_VERSION-$(input_hash)
QDL=$ROOT/dl/qemu-$QEMU_VERSION
NDL=$ROOT/dl/ninja-$NINJA_VERSION
DDL=$ROOT/dl/dtc-$DTC_COMMIT
SDL=$ROOT/dl/libslirp-$LIBSLIRP_VERSION
STAR=$SDL/libslirp-$LIBSLIRP_VERSION.tar.xz
SRC=$ROOT/src/$TAG
TREE=$SRC/qemu-$QEMU_VERSION
BLD=$ROOT/build/$TAG
OUT=$ROOT/out/$TAG
DP=$ROOT/deps/$TAG
MESON=$ROOT/tools/meson/bin/meson
LOGS=$ROOT/logs
mkdir -p "$LOGS"

# Every flag is required: a missing dependency fails configure instead of
# silently dropping a feature. README.md says why each one is here.
configure_flags() {
	printf '%s\n' \
		"--prefix=$OUT" \
		"--target-list=$TARGETS" \
		--disable-download \
		--without-default-features
	# KVM, seccomp and vhost are Linux's. On macOS the build is headless and runs on TCG.
	case $OS in
	Linux) echo --enable-kvm ;;
	Darwin) printf '%s\n' --disable-cocoa --disable-coreaudio ;;
	esac
	printf '%s\n' \
		--enable-tcg \
		--enable-hmp \
		--enable-tests \
		--enable-slirp \
		-Dforce_fallback_for=slirp \
		-Dslirp:default_library=static \
		"-Dslirp:version_suffix=$SLIRP_SUFFIX"
	[ "$OS" != Linux ] || printf '%s\n' --enable-seccomp --enable-vhost-kernel --enable-vhost-net
	printf '%s\n' \
		--enable-fdt=internal \
		--enable-pixman \
		--enable-tools \
		--enable-trace-backends=log \
		--enable-usb-redir \
		--enable-vvfat \
		--disable-docs \
		--disable-rust \
		--disable-werror
	for d in $(devices); do echo "--with-devices-${d%-softmmu}=qemu-build"; done
}

# A download that fails its pin is deleted so the next run fetches afresh.
verify_or_remove() {
	got=$(sha "$1")
	[ "$got" = "$2" ] || { rm -f "$1"; die "sha256 mismatch for $1: got $got, want $2; file removed"; }
}

fetch_file() { # url dest
	[ -f "$2" ] && return 0
	curl -fsSL --proto '=https' --tlsv1.2 -o "$2.part" "$1" || { rm -f "$2.part"; die "download failed: $1"; }
	mv "$2.part" "$2"
}

verify_qemu_sig() { # tarball sig
	gh=$ROOT/tmp/gnupg.$$
	rm -rf "$gh"
	mkdir -p "$gh"
	chmod 700 "$gh"
	trap 'gpgconf --homedir "$gh" --kill all 2>/dev/null; rm -rf "$gh"' EXIT
	keyfpr=$(gpg --homedir "$gh" --batch --quiet --with-colons --show-keys "$QEMU_KEY_FILE" | awk -F: '$1=="fpr"{print $10; exit}')
	[ "$keyfpr" = "$QEMU_KEY_FPR" ] || die "key file fingerprint $keyfpr does not match manifest"
	gpg --homedir "$gh" --batch --quiet --dearmor -o "$gh/ring.gpg" "$QEMU_KEY_FILE"
	gpgv --keyring "$gh/ring.gpg" --status-fd 3 "$2" "$1" 3>"$gh/status" 2>"$gh/gpgv.err" || {
		rm -f "$2"
		die "signature check failed for $(basename "$1"); signature removed"
	}
	sigfpr=$(awk '$2=="VALIDSIG"{print ($12 != "" ? $12 : $3)}' "$gh/status")
	[ "$sigfpr" = "$QEMU_KEY_FPR" ] || die "$(basename "$1") signed by $sigfpr, want $QEMU_KEY_FPR"
	gpgconf --homedir "$gh" --kill all 2>/dev/null || true
	rm -rf "$gh"
	trap - EXIT
	echo "signature: good, primary key $sigfpr"
}

do_fetch() {
	mkdir -p "$QDL" "$NDL"
	fetch_file "$QEMU_URL" "$QDL/qemu-$QEMU_VERSION.tar.xz"
	verify_or_remove "$QDL/qemu-$QEMU_VERSION.tar.xz" "$QEMU_SHA256"
	fetch_file "$QEMU_SIG_URL" "$QDL/qemu-$QEMU_VERSION.tar.xz.sig"
	verify_qemu_sig "$QDL/qemu-$QEMU_VERSION.tar.xz" "$QDL/qemu-$QEMU_VERSION.tar.xz.sig"
	fetch_file "$NINJA_URL" "$NDL/ninja-$NINJA_VERSION.tar.gz"
	verify_or_remove "$NDL/ninja-$NINJA_VERSION.tar.gz" "$NINJA_SHA256"
	mkdir -p "$SDL"
	fetch_file "$LIBSLIRP_URL" "$STAR"
	verify_or_remove "$STAR" "$LIBSLIRP_SHA256"
	for d in $STATIC_DEPS; do
		mkdir -p "$(dirname "$(dep_tarball "$d")")"
		fetch_file "$(dep "$d" URL)" "$(dep_tarball "$d")"
		verify_or_remove "$(dep_tarball "$d")" "$(dep "$d" SHA256)"
	done
	# Fetched everywhere, so that the one source archive covers the macOS releases too.
	mkdir -p "$(dirname "$(dep_tarball proxyintl)")"
	fetch_file "$PROXYINTL_URL" "$(dep_tarball proxyintl)"
	verify_or_remove "$(dep_tarball proxyintl)" "$PROXYINTL_SHA256"
	if [ ! -d "$DDL/.git" ]; then
		rm -rf "$DDL"
		mkdir -p "$DDL"
		git -C "$DDL" init -q
		git -C "$DDL" fetch -q --depth 1 "$DTC_URL" "$DTC_COMMIT" || { rm -rf "$DDL"; die "dtc fetch failed"; }
		git -C "$DDL" -c advice.detachedHead=false checkout -q FETCH_HEAD
	fi
	[ "$(git -C "$DDL" rev-parse HEAD)" = "$DTC_COMMIT" ] || die "dtc checkout is not $DTC_COMMIT"
	echo "fetch: all inputs verified"
}

do_tools() {
	python_ok "$PYTHON" || die "QEMU $QEMU_VERSION needs Python 3.12 or newer; set PYTHON to one"
	tools_ninja
	tools_meson
}

tools_ninja() {
	if [ -x tools/bin/ninja ] && [ "$(tools/bin/ninja --version)" = "$NINJA_VERSION" ]; then
		return 0
	fi
	check_sha "$NDL/ninja-$NINJA_VERSION.tar.gz" "$NINJA_SHA256"
	rm -rf tools/src
	mkdir -p tools/src tools/bin
	tar -xzf "$NDL/ninja-$NINJA_VERSION.tar.gz" -C tools/src
	(cd "tools/src/ninja-$NINJA_VERSION" && "$PYTHON" -I configure.py --bootstrap) >"$LOGS/ninja-bootstrap.log" 2>&1 ||
		die "ninja bootstrap failed, see logs/ninja-bootstrap.log"
	install -m 755 "tools/src/ninja-$NINJA_VERSION/ninja" tools/bin/ninja
	[ "$(tools/bin/ninja --version)" = "$NINJA_VERSION" ] || die "bootstrapped ninja reports the wrong version"
}

# The static libraries that use meson are built with the wheel QEMU bundles, in a venv of its own.
tools_meson() {
	want=$(basename "$MESON_WHEEL" | cut -d- -f2)
	if [ -x "$MESON" ] && [ "$("$MESON" --version)" = "$want" ]; then
		return 0
	fi
	check_sha "$QDL/qemu-$QEMU_VERSION.tar.xz" "$QEMU_SHA256"
	rm -rf tools/meson tools/wheel
	mkdir -p tools/wheel
	tar -xJf "$QDL/qemu-$QEMU_VERSION.tar.xz" -C tools/wheel --strip-components=1 "qemu-$QEMU_VERSION/$MESON_WHEEL"
	check_sha "tools/wheel/$MESON_WHEEL" "$MESON_WHEEL_SHA256"
	{ "$PYTHON" -m venv tools/meson && tools/meson/bin/pip install --no-index --no-deps "tools/wheel/$MESON_WHEEL"; } \
		>"$LOGS/meson-venv.log" 2>&1 || die "meson venv failed, see logs/meson-venv.log"
	rm -rf tools/wheel
	[ "$("$MESON" --version)" = "$want" ] || die "the meson venv reports the wrong version"
}

apply_series() { # series file, tree, log
	for p in $(series "$1"); do
		pd=$(dirname "$1")
		echo "== $pd/$p $(sha "$pd/$p")" >>"$3"
		if ! "$PATCH" -p1 -N --fuzz=0 --batch --no-backup-if-mismatch -d "$2" -i "$ROOT/$pd/$p" >>"$3" 2>&1; then
			rm -rf "$SRC"
			die "patch $pd/$p does not apply cleanly (see logs/patch-$TAG.log); source tree removed"
		fi
		echo "applied: $pd/$p"
	done
}

do_prepare() {
	check_sha "$QDL/qemu-$QEMU_VERSION.tar.xz" "$QEMU_SHA256"
	check_sha "$STAR" "$LIBSLIRP_SHA256"
	[ "$(git -C "$DDL" rev-parse HEAD)" = "$DTC_COMMIT" ] || die "dtc checkout is not $DTC_COMMIT"
	rm -rf "$SRC"
	mkdir -p "$SRC"
	trap 'rm -rf "$SRC"' EXIT
	tar -xJf "$QDL/qemu-$QEMU_VERSION.tar.xz" -C "$SRC"
	[ -d "$TREE" ] || die "tarball did not unpack to qemu-$QEMU_VERSION"
	check_sha "$TREE/$MESON_WHEEL" "$MESON_WHEEL_SHA256"
	wrap=$(awk -F' *= *' '$1=="revision"{print $2}' "$TREE/subprojects/dtc.wrap")
	[ "$wrap" = "$DTC_COMMIT" ] || die "dtc.wrap pins $wrap, manifest pins $DTC_COMMIT"
	mkdir "$TREE/subprojects/dtc"
	git -C "$DDL" archive HEAD | tar -x -C "$TREE/subprojects/dtc"
	# The pinned release takes the place of the wrap's revision and of the host's libslirp. Built
	# static, libslirp overrides only the static dependency, so the wrap names its variable.
	[ -f "$TREE/subprojects/slirp.wrap" ] || die "qemu-$QEMU_VERSION has no subprojects/slirp.wrap"
	printf '[wrap-git]\nurl = %s\nrevision = %s\n\n[provide]\nslirp = libslirp_libdep\n' \
		"$LIBSLIRP_GIT" "$LIBSLIRP_COMMIT" >"$TREE/subprojects/slirp.wrap"
	mkdir "$TREE/subprojects/slirp"
	tar -xJf "$STAR" -C "$TREE/subprojects/slirp" --strip-components=1
	grep -q "^ *version : '$LIBSLIRP_VERSION',\$" "$TREE/subprojects/slirp/meson.build" ||
		die "the libslirp tarball is not version $LIBSLIRP_VERSION"
	# libslirp asks git for its version, which in a clone of this repository would be ours.
	echo "$LIBSLIRP_VERSION" >"$TREE/subprojects/slirp/.tarball-version"
	for d in $(devices); do
		[ -d "$TREE/configs/devices/$d" ] || die "devices/$d.mak names a target QEMU does not have"
		cp "devices/$d.mak" "$TREE/configs/devices/$d/qemu-build.mak"
	done
	for f in $(firmware); do
		[ ! -e "$TREE/pc-bios/$f" ] || die "qemu-$QEMU_VERSION has its own $f; drop firmware/$f"
		cp "firmware/$f" "$TREE/pc-bios/"
	done
	log=$LOGS/patch-$TAG.log
	: >"$log"
	apply_series patches/series "$TREE" "$log"
	apply_series "$SLIRP_SERIES" "$TREE/subprojects/slirp" "$log"
	{
		series
		series "$SLIRP_SERIES" | sed 's,^,slirp/,'
	} >"$SRC/.prepared"
	trap - EXIT
}

# STATIC_DEPS, built static into deps/<tag> from the pinned releases. pkg-config sees only that
# prefix, here and in configure, so no library is taken from the host but the C library.
do_deps() {
	[ -x "$MESON" ] && [ -x tools/bin/ninja ] || die "no meson or ninja; run ./build.sh tools"
	for d in $BUILD_DEPS; do check_sha "$(dep_tarball "$d")" "$(dep "$d" SHA256)"; done
	[ "$OS" != Darwin ] || check_sha "$(dep_tarball proxyintl)" "$PROXYINTL_SHA256"
	DW=$ROOT/deps/$TAG-src
	rm -rf "$DP" "$DW"
	mkdir -p "$DW"
	trap 'rm -rf "$DP" "$DW"' EXIT
	for d in $BUILD_DEPS; do
		mkdir "$DW/$d"
		tar -xf "$(dep_tarball "$d")" -C "$DW/$d" --strip-components=1
		(
			unset PKG_CONFIG_PATH
			PKG_CONFIG_LIBDIR=$DP/lib/pkgconfig
			export PKG_CONFIG_LIBDIR
			cd "$DW/$d" && "build_$d"
		) >"$LOGS/deps-$d-$TAG.log" 2>&1 || die "building $d failed, see logs/deps-$d-$TAG.log"
		echo "built: $d $(dep "$d" VERSION)"
	done
	rm -rf "$DW"
	touch "$DP/.built"
	trap - EXIT
}

# set -e does not hold in a function whose status is tested, so every step is chained.
autotools_dep() { # configure option...
	./configure --prefix="$DP" --libdir="$DP/lib" --disable-shared --enable-static --with-pic "$@" &&
		make -j "$JOBS" && make install
}

meson_dep() { # meson option...
	"$MESON" setup _build --prefix="$DP" --libdir=lib --buildtype=release --default-library=static \
		--prefer-static --wrap-mode=nodownload "$@" &&
		ninja -C _build -j "$JOBS" && "$MESON" install -C _build
}

# Each runs in the library's unpacked source and copies its licence for install.
build_zlib() {
	CFLAGS="-O2 -fPIC" ./configure --static --prefix="$DP" --libdir="$DP/lib" &&
		make -j "$JOBS" && make install && cp LICENSE "$DP/LICENSE.zlib"
}

# glib needs libffi and pcre2 to build, but no binary links them (smoke checks), so they ship no licence.
build_libffi() { autotools_dep --disable-docs --disable-multi-os-directory; }

build_pcre2() { autotools_dep; }

build_glib() {
	[ "$OS" != Darwin ] || glib_libintl || return 1
	meson_dep -Dauto_features=disabled -Dtests=false -Dxattr=false && cp COPYING "$DP/LICENSE.glib" &&
		{ [ "$OS" != Darwin ] || cp "subprojects/proxy-libintl-$PROXYINTL_VERSION/COPYING" "$DP/LICENSE.proxy-libintl"; }
}

# macOS's C library has no gettext, so glib falls back to its proxy-libintl wrap, a stub that it
# links in. The wrap pins the same sha256 as the manifest; meson takes the tarball from the
# package cache, checks it against the wrap and downloads nothing.
glib_libintl() {
	grep -qx "source_hash = $PROXYINTL_SHA256" subprojects/proxy-libintl.wrap &&
		grep -qx "directory = proxy-libintl-$PROXYINTL_VERSION" subprojects/proxy-libintl.wrap &&
		mkdir -p subprojects/packagecache &&
		cp "$(dep_tarball proxyintl)" "subprojects/packagecache/$(basename "$PROXYINTL_URL")"
}

build_pixman() {
	meson_dep -Dopenmp=disabled -Dgtk=disabled -Dlibpng=disabled -Dtests=disabled -Ddemos=disabled &&
		cp COPYING "$DP/LICENSE.pixman"
}

build_libseccomp() { autotools_dep --disable-python && cp LICENSE "$DP/LICENSE.libseccomp"; }

# QEMU uses only libusbredirparser. libusbredirhost and the test client built on it need libusb,
# so the two lines that build them are dropped.
build_usbredir() {
	awk '/^ *subdir\(.usbredir(host|testclient).\)$/ { n++; next } { print } END { exit n != 2 }' \
		meson.build >meson.build.new && mv meson.build.new meson.build &&
		meson_dep -Dtools=disabled -Dtests=disabled -Dfuzzing=disabled -Dgit_werror=disabled &&
		cp COPYING.LIB "$DP/LICENSE.usbredir"
}

do_configure() {
	[ -f "$SRC/.prepared" ] || die "source not prepared; run ./build.sh prepare"
	[ -f "$DP/.built" ] || die "static libraries not built; run ./build.sh deps"
	rm -rf "$BLD"
	mkdir -p "$BLD"
	configure_flags >"$BLD/configure-flags"
	# libslirp asks git for its version, and would take this repository's changes for its own.
	# --static would make the C library static too, so pkg-config is asked for static flags instead.
	# shellcheck disable=SC2046
	(cd "$BLD" && GIT_CEILING_DIRECTORIES=$(dirname "$TREE") env -u PKG_CONFIG_PATH PKG_CONFIG_LIBDIR="$DP/lib/pkgconfig" PKG_CONFIG="pkg-config --static" \
		"$TREE/configure" $(cat configure-flags)) >"$LOGS/configure-$TAG.log" 2>&1 ||
		die "configure failed, see logs/configure-$TAG.log"
	# The venv sees system site-packages, so a host meson could win over the wheel.
	want=$(basename "$MESON_WHEEL" | cut -d- -f2)
	got=$("$BLD/pyvenv/bin/meson" --version)
	[ "$got" = "$want" ] || die "configure used meson $got, not the bundled $want"
	grep -q '^ *usb_redir *: enabled$' "$LOGS/configure-$TAG.log" || die "configure did not enable usbredir"
	grep -q "^Dependency slirp for host machine from subproject subprojects/slirp found: YES $LIBSLIRP_VERSION\$" \
		"$LOGS/configure-$TAG.log" || die "configure did not take libslirp from subprojects/slirp"
	grep -q "^#define SLIRP_VERSION_STRING \"$LIBSLIRP_VERSION$SLIRP_SUFFIX\"\$" \
		"$BLD/subprojects/slirp/libslirp-version.h" || die "configure did not set libslirp's version suffix"
	seccomp="libseccomp $LIBSECCOMP_VERSION"
	[ "$OS" = Linux ] || seccomp=
	for p in "glib-2.0 $GLIB_VERSION" "pixman-1 $PIXMAN_VERSION" "zlib $ZLIB_VERSION" \
		${seccomp:+"$seccomp"} "libusbredirparser-0.5 $USBREDIR_VERSION"; do
		grep -q "^Run-time dependency ${p% *} found: YES ${p#* }\$" "$LOGS/configure-$TAG.log" ||
			die "configure did not find ${p% *} ${p#* } in deps/$TAG"
	done
}

do_build() {
	[ -f "$BLD/build.ninja" ] || die "not configured; run ./build.sh configure"
	t0=$(date +%s)
	ninja -C "$BLD" -j "$JOBS" >"$LOGS/build-$TAG.log" 2>&1 || die "build failed, see logs/build-$TAG.log"
	echo $(($(date +%s) - t0)) >"$BLD/build-seconds"
	echo "build: $(cat "$BLD/build-seconds") s with -j$JOBS"
}

do_install() {
	[ -f "$BLD/build-seconds" ] || die "not built; run ./build.sh build"
	rm -rf "$OUT"
	ninja -C "$BLD" install >"$LOGS/install-$TAG.log" 2>&1 || die "install failed, see logs/install-$TAG.log"
	cp LICENSE "$OUT/"
	st=$TREE/subprojects
	notices "$st/slirp/src" "$st/slirp/LICENSE" "$st/slirp/COPYRIGHT" >"$OUT/LICENSE.libslirp"
	notices "$st/dtc/libfdt" "$st/dtc/BSD-2-Clause" >"$OUT/LICENSE.libfdt"
	cp "$DP"/LICENSE.* "$OUT/"
	write_record >"$OUT/BUILD-RECORD"
	echo "installed: $OUT"
}

# notices DIR TEXT...: libslirp and libfdt are linked in, so the licence and every source file's copyright notice ship with
# the binaries.
notices() {
	dir=$1
	shift
	cat "$1"
	shift
	for f; do
		echo
		cat "$f"
	done
	for f in "$dir"/*.[ch]; do
		echo
		echo "== $(basename "$dir")/$(basename "$f")"
		awk '!c && $0 !~ /^[ \t]*(\/\*|\/\/|$)/ { exit } { print } /\/\*/ { c = 1 } /\*\// { c = 0 }' "$f"
	done
}

write_record() {
	echo "tag: $TAG"
	echo "qemu: $QEMU_VERSION"
	echo "qemu tarball: $QEMU_URL"
	echo "qemu sha256: $(sha "$QDL/qemu-$QEMU_VERSION.tar.xz")"
	echo "qemu signature key: $QEMU_KEY_FPR (verified at fetch)"
	echo "meson: $("$BLD/pyvenv/bin/meson" --version) from bundled wheel $MESON_WHEEL sha256 $(sha "$TREE/$MESON_WHEEL")"
	echo "ninja: $NINJA_VERSION from $NINJA_URL sha256 $(sha "$NDL/ninja-$NINJA_VERSION.tar.gz")"
	echo "dtc: $DTC_URL commit $DTC_COMMIT"
	echo "libslirp: $LIBSLIRP_VERSION from $LIBSLIRP_URL sha256 $(sha "$STAR"), commit $LIBSLIRP_COMMIT, linked statically, version string $LIBSLIRP_VERSION$SLIRP_SUFFIX"
	for d in $BUILD_DEPS; do
		case $d in libffi | pcre2) how="built for glib, not linked" ;; *) how="linked statically" ;; esac
		echo "$d: $(dep "$d" VERSION) from $(dep "$d" URL) sha256 $(sha "$(dep_tarball "$d")"), $how"
	done
	echo "host: $(uname -srm)"
	case $OS in
	Linux) echo "libc: $(getconf GNU_LIBC_VERSION)" ;;
	Darwin)
		echo "proxy-libintl: $PROXYINTL_VERSION from $PROXYINTL_URL sha256 $(sha "$(dep_tarball proxyintl)"), built by glib, linked statically"
		echo "macos: $(sw_vers -productVersion), sdk $(xcrun --show-sdk-version), deployment target $MACOSX_DEPLOYMENT_TARGET"
		;;
	esac
	echo "cc: $(cc --version | head -n 1)"
	echo "python: $("$PYTHON" --version)"
	echo "configure: $TREE/configure $(tr '\n' ' ' <"$BLD/configure-flags")"
	echo "build seconds: $(cat "$BLD/build-seconds") (-j$JOBS)"
	echo "input hash: $(input_hash) (patches, device sets, added firmware, libslirp and the static libraries)"
	echo "device sets:"
	for d in $(devices); do echo "  devices/$d.mak $(sha "devices/$d.mak")"; done
	echo "patches:"
	n=0
	for p in $(series); do
		echo "  $p $(sha "patches/$p")"
		n=$((n + 1))
	done
	[ "$n" -gt 0 ] || echo "  (none)"
	echo "libslirp patches:"
	n=0
	for p in $(series "$SLIRP_SERIES"); do
		echo "  $p $(sha "patches/slirp/$p")"
		n=$((n + 1))
	done
	[ "$n" -gt 0 ] || echo "  (none)"
	echo "binaries:"
	for b in "$OUT"/bin/*; do echo "  $(basename "$b") $(sha "$b")"; done
	echo "bundled edk2: $(tr '\n' ' ' <"$TREE/roms/edk2-version")"
	echo "edk2 firmware (installed .fd, then source .bz2):"
	for f in "$OUT"/share/qemu/edk2-*; do echo "  $(basename "$f") $(sha "$f")"; done
	for f in "$TREE"/pc-bios/edk2-*.bz2; do echo "  $(basename "$f") $(sha "$f")"; done
	echo "edk2 network modules (scripts/edk2-modules.py):"
	"$PYTHON" -I scripts/edk2-modules.py "$OUT/share/qemu/edk2-x86_64-code.fd" \
		"$OUT/share/qemu/edk2-x86_64-secure-code.fd" "$OUT/share/qemu/edk2-aarch64-code.fd" | sed 's/^/  /'
	echo "disk: src $(du -sh "$SRC" | cut -f1), build $(du -sh "$BLD" | cut -f1), out $(du -sh "$OUT" | cut -f1)"
}

qmp_script() {
	printf '%s\n' '{"execute":"qmp_capabilities"}' '{"execute":"query-status"}' \
		'{"execute":"human-monitor-command","arguments":{"command-line":"info registers"}}' \
		'{"execute":"quit"}'
}

check() { # description, then command
	d=$1
	shift
	if "$@" >>"$SMOKE_LOG" 2>&1; then echo "ok   $d"; else echo "FAIL $d"; fi
}

has_lines() { # output-file pattern...
	f=$1
	shift
	for pat in "$@"; do grep -q -- "$pat" "$f" || { echo "missing: $pat"; return 1; }; done
}

# A release carries every library but the C library, and runs on any glibc from GLIBC_MAX on.
# Each check covers every executable a release ships, and fails on an empty or missing directory.
only_libc() {
	for b in "$OUT"/bin/* "$OUT"/libexec/*; do
		[ -f "$b" ] || { echo "no binary at $b" && return 1; }
		readelf -d "$b" >"$ST/dyn" || return 1
		sed -n 's/.*(NEEDED).*\[\(.*\)\]$/\1/p' "$ST/dyn" >"$ST/needed"
		[ -s "$ST/needed" ] || { echo "$(basename "$b") lists no shared library" && return 1; }
		while read -r l; do
			case $l in
			libc.so.* | libm.so.* | libpthread.so.* | libdl.so.* | librt.so.* | libutil.so.* | ld-linux*.so.*) ;;
			*) echo "$(basename "$b") needs $l" && return 1 ;;
			esac
		done <"$ST/needed"
	done
}

# Static linking takes only the objects a binary uses: QEMU uses neither GClosure's libffi marshaller nor GRegex.
no_ffi_pcre2() {
	for b in "$OUT"/bin/* "$OUT"/libexec/*; do
		# QEMU installs nothing in libexec on macOS; release-check.sh holds the exact lists.
		[ "$OS" = Linux ] || [ "$b" != "$OUT/libexec/*" ] || continue
		[ -f "$b" ] || { echo "no binary at $b" && return 1; }
		nm "$b" >"$ST/nm" || return 1
		grep -q " T ${SYM}main$" "$ST/nm" || { echo "$(basename "$b") has no symbol table" && return 1; }
		! grep -q -e " ${SYM}ffi_" -e " ${SYM}pcre2_" "$ST/nm" || { echo "$(basename "$b") links libffi or pcre2" && return 1; }
	done
}

vsort() { sort -t. -k1,1n -k2,2n -k3,3n; }

# The macOS checks cover bin and libexec like the Linux ones, but libexec is empty there.
# A macOS release carries every library but the system's: libSystem, the few dylibs QEMU, glib and
# libslirp take from it (resolv, iconv, objc, util) and Apple's frameworks. The static zlib, libffi and
# everything from Homebrew or elsewhere must not appear.
only_system_libs() {
	for b in "$OUT"/bin/* "$OUT"/libexec/*; do
		[ "$b" != "$OUT/libexec/*" ] || continue
		[ -f "$b" ] || { echo "no binary at $b" && return 1; }
		otool -L "$b" >"$ST/otool" || return 1
		awk 'NR > 1 { print $1 }' "$ST/otool" >"$ST/libs"
		[ -s "$ST/libs" ] || { echo "otool lists no library for $(basename "$b")" && return 1; }
		while read -r l; do
			case $l in
			/usr/lib/libSystem.B.dylib | /usr/lib/libresolv.9.dylib | /usr/lib/libiconv.2.dylib | \
				/usr/lib/libobjc.A.dylib | /usr/lib/libutil.dylib) ;;
			/System/Library/Frameworks/*.framework/*) ;;
			*) echo "$(basename "$b") needs $l" && return 1 ;;
			esac
		done <"$ST/libs"
	done
}

macos_min() {
	for b in "$OUT"/bin/* "$OUT"/libexec/*; do
		[ "$b" != "$OUT/libexec/*" ] || continue
		[ -f "$b" ] || { echo "no binary at $b" && return 1; }
		otool -l "$b" >"$ST/loads" || return 1
		m=$(awk '$1 == "cmd" { f = $2 == "LC_BUILD_VERSION" } f && $1 == "minos" { print $2; exit }' "$ST/loads")
		echo "$(basename "$b") needs macOS ${m:-(none)}"
		[ -n "$m" ] && [ "$(printf '%s\n' "$m" "$MACOS_MIN" | vsort | tail -n 1)" = "$MACOS_MIN" ] || return 1
	done
}

# minos above shows only the target asked for: ld links an object or a library built for a newer macOS with
# no more than a warning, which ld64 and ld-prime word differently but both as "built for newer".
no_newer_objects() {
	for l in "$LOGS/build-$TAG.log" "$LOGS"/deps-*-"$TAG.log"; do
		[ -f "$l" ] || { echo "no log at $l" && return 1; }
		! grep -i 'warning.*built for newer' "$l" || { echo "in $(basename "$l")" && return 1; }
	done
}

# Apple silicon runs no unsigned code; the linker signs ad hoc, and QEMU's install must not break it.
signed() {
	for b in "$OUT"/bin/* "$OUT"/libexec/*; do
		[ "$b" != "$OUT/libexec/*" ] || continue
		[ -f "$b" ] || { echo "no binary at $b" && return 1; }
		codesign -v "$b" || { echo "$(basename "$b") has no valid signature" && return 1; }
	done
}

# A GLIBC_ name that is no release, such as GLIBC_ABI_DT_RELR or GLIBC_PRIVATE, needs more than a version.
libc_max() {
	for b in "$OUT"/bin/* "$OUT"/libexec/*; do
		[ -f "$b" ] || { echo "no binary at $b" && return 1; }
		readelf -V "$b" >"$ST/ver" || return 1
		sed -n 's/.*Name: \(GLIBC_[^ ]*\).*/\1/p' "$ST/ver" >"$ST/glibc"
		[ -s "$ST/glibc" ] || { echo "$(basename "$b") needs no GLIBC version" && return 1; }
		if grep -vx 'GLIBC_[0-9][0-9]*\(\.[0-9][0-9]*\)*' "$ST/glibc"; then
			echo "$(basename "$b") needs a GLIBC version that is no release" && return 1
		fi
		m=$(sed 's/^GLIBC_//' "$ST/glibc" | vsort | tail -n 1)
		echo "$(basename "$b") needs GLIBC_$m"
		[ "$(printf '%s\n' "$m" "$GLIBC_MAX" | vsort | tail -n 1)" = "$GLIBC_MAX" ] || return 1
	done
}

# ldd must list each binary's libraries: a failure or an empty list would hide a shared libslirp.
no_shared_slirp() {
	for b in "$OUT"/bin/*; do
		libs=$(ldd "$b") || return 1
		case $libs in *' => '*) ;; *) return 1 ;; esac
		case $libs in *libslirp*) echo "$b loads libslirp" && return 1 ;; esac
	done
}

# qemu-img reads the disk that vvfat makes of a directory, as a guest would.
vvfat_shows_a_directory() {
	mkdir -p "$ST/seed"
	echo 'instance-id: smoke' >"$ST/seed/meta-data"
	"$OUT/bin/qemu-img" convert -O raw \
		"json:{\"driver\":\"vvfat\",\"dir\":\"$ST/seed\",\"label\":\"CIDATA\"}" "$ST/seed.raw" &&
		grep -aq 'CIDATA' "$ST/seed.raw" && grep -aq 'instance-id: smoke' "$ST/seed.raw"
}

version_is() { "$1" --version | head -n 1 | grep "version $QEMU_VERSION" >/dev/null; }

arm_runs() {
	qmp_script | timeout 60 "$OUT/bin/qemu-system-arm" -M ast2600-evb -display none -serial null \
		-monitor none -qmp stdio >"$ST/arm-qmp.out" 2>&1
	grep -oE '"status": "running"|R15=[0-9a-f]*' "$ST/arm-qmp.out" | head -n 2
	grep -q '"status": "running"' "$ST/arm-qmp.out" && grep -q 'R15=' "$ST/arm-qmp.out"
}

arm_usb_redir() {
	qmp_script | timeout 60 "$OUT/bin/qemu-system-arm" -M ast2600-evb -display none -serial null \
		-monitor none -chardev null,id=ur0 -device usb-redir,chardev=ur0,bus=usb-bus.0 \
		-device aspeed.udc-gadget,udc=/machine/soc/udc,bus=usb-bus.1 -qmp stdio >"$ST/arm-usbredir.out" 2>&1
	grep -q '"status": "running"' "$ST/arm-usbredir.out"
}

a64_ipmi() {
	qmp_script | timeout 60 "$OUT/bin/qemu-system-aarch64" -M virt -cpu max -display none -serial null \
		-monitor none -chardev null,id=ipmi0 -device ipmi-bmc-extern,id=bmc0,chardev=ipmi0 \
		-device pci-ipmi-kcs,bmc=bmc0 -qmp stdio >"$ST/a64-ipmi.out" 2>&1
	grep -q '"status": "running"' "$ST/a64-ipmi.out"
}

# Without an RNG source (virtio-rng, or RDRAND from -cpu host) this OVMF loads no
# network stack and offers no network boot at all. PXE is off so HTTP is tried first.
ovmf_http_boot() {
	accel=tcg
	[ "$(uname -m)" = x86_64 ] && [ -r /dev/kvm ] && [ -w /dev/kvm ] && accel=kvm
	cp "$OUT/share/qemu/edk2-i386-vars.fd" "$ST/vars.fd"
	: >"$ST/ovmf-serial.log"
	"$OUT/bin/qemu-system-x86_64" -M q35 -accel "$accel" -m 512 -nodefaults -display none \
		-drive "if=pflash,format=raw,unit=0,readonly=on,file=$OUT/share/qemu/edk2-x86_64-code.fd" \
		-drive "if=pflash,format=raw,unit=1,file=$ST/vars.fd" \
		-netdev user,id=n0 -device virtio-net-pci,netdev=n0,romfile=,bootindex=1 \
		-device virtio-rng-pci \
		-fw_cfg name=opt/org.tianocore/IPv4PXESupport,string=no \
		-fw_cfg name=opt/org.tianocore/IPv6PXESupport,string=no \
		-serial "file:$ST/ovmf-serial.log" &
	qpid=$!
	rc=0
	# shellcheck disable=SC2016
	timeout 180 sh -c 'until grep -q "HTTP Boot" "$1"; do sleep 1; done' sh "$ST/ovmf-serial.log" || rc=1
	kill "$qpid" 2>/dev/null || true
	wait "$qpid" 2>/dev/null || true
	echo "accel: $accel"
	grep -a "HTTP" "$ST/ovmf-serial.log" | head -n 5 || true
	return $rc
}

qtest() { # target binary test
	ninja -C "$BLD" "tests/qtest/$3" >>"$SMOKE_LOG" 2>&1 || return 1
	(cd "$BLD" && TMPDIR=$QT QTEST_QEMU_BINARY="./qemu-system-$2" QTEST_QEMU_IMG=./qemu-img "./tests/qtest/$3")
}

slirp_test() { # test
	ninja -C "$BLD" "subprojects/slirp/$1" >>"$SMOKE_LOG" 2>&1 || return 1
	# They take seconds; a hang must not use up a CI job.
	timeout 120 "$BLD/subprojects/slirp/$1"
}

do_smoke() {
	[ -f "$OUT/BUILD-RECORD" ] || die "not installed; run ./build.sh install"
	ST=$ROOT/tmp/smoke-$TAG
	rm -rf "$ST"
	mkdir -p "$ST"
	# qtest QMP socket paths must fit in 107 bytes, so qtests run in a short temporary directory.
	QT=$(mktemp -d /tmp/qbqt.XXXXXX)
	SMOKE_LOG=$LOGS/smoke-$TAG.log
	: >"$SMOKE_LOG"
	{
		for b in qemu-system-x86_64 qemu-system-aarch64 qemu-system-arm qemu-img; do
			check "$b reports $QEMU_VERSION" version_is "$OUT/bin/$b"
		done
		check "vvfat shows a directory as a disk" vvfat_shows_a_directory
		"$OUT/bin/qemu-system-x86_64" -device help >"$ST/x86-dev" 2>&1
		"$OUT/bin/qemu-system-x86_64" -M help >"$ST/x86-mach" 2>&1
		"$OUT/bin/qemu-system-aarch64" -device help >"$ST/a64-dev" 2>&1
		"$OUT/bin/qemu-system-aarch64" -M help >"$ST/a64-mach" 2>&1
		"$OUT/bin/qemu-system-arm" -device help >"$ST/arm-dev" 2>&1
		"$OUT/bin/qemu-system-arm" -M help >"$ST/arm-mach" 2>&1
		# The vfio-user client builds on QEMU's VFIO PCI code, which is Linux's.
		vfio_user='"vfio-user-pci"'
		[ "$OS" = Linux ] || vfio_user=
		if [ "$OS" = Linux ]; then
			check "no binary loads a shared libslirp" no_shared_slirp
			check "no binary needs a shared library but the C library's" only_libc
			check "no binary needs a C library symbol newer than GLIBC_$GLIBC_MAX" libc_max
		else
			check "no binary links a library but the system's" only_system_libs
			check "no binary needs a macOS newer than $MACOS_MIN" macos_min
			check "ld linked nothing built for a macOS newer than $MACOS_MIN" no_newer_objects
			[ "$(uname -m)" != arm64 ] || check "every binary carries a valid code signature" signed
		fi
		check "no binary links libffi or pcre2" no_ffi_pcre2
		check "x86_64 devices" has_lines "$ST/x86-dev" ${vfio_user:+"$vfio_user"} '"isa-ipmi-kcs"' '"ipmi-bmc-extern"' \
			'"pxb-pcie"' '"usb-net"' '"igb"' '"virtio-net-pci"' '"qemu-xhci"' '"pcie-root-port"' '"x3130-upstream"' \
			'"usb-redir"'
		check "x86_64 machines" has_lines "$ST/x86-mach" '^q35 '
		check "aarch64 devices" has_lines "$ST/a64-dev" ${vfio_user:+"$vfio_user"} '"usb-net"' '"pcie-root-port"' \
			'"pci-ipmi-kcs"' '"ipmi-bmc-extern"' '"ipmi-bmc-sim"' \
			'"usb-redir"'
		check "aarch64 virt realizes pci-ipmi-kcs with ipmi-bmc-extern" a64_ipmi
		check "aarch64 machines" has_lines "$ST/a64-mach" '^virt ' '^ast2600-evb '
		check "arm devices" has_lines "$ST/arm-dev" '"tmp105"' '"at24c-eeprom"' '"emc1413"' '"usb-net"' \
			'"usb-redir"' '"aspeed.udc-gadget"' '"i2c-extern"' \
			'"i2c-extern-controller"' '"espi-extern"' '"ssi-extern"'
		check "arm machines" has_lines "$ST/arm-mach" '^ast2600-evb '
		check "arm ast2600-evb runs with no image (QMP status, registers)" arm_runs
		check "x86_64 OVMF reaches HTTP boot on user networking" ovmf_http_boot
		check "arm ast2600-evb realizes usb-redir on EHCI1 and the UDC gadget on EHCI2" arm_usb_redir
		check "qtest arm aspeed_adc-test" qtest arm arm aspeed_adc-test
		check "qtest arm aspeed_pwm-test" qtest arm arm aspeed_pwm-test
		check "qtest arm aspeed_gpio-test" qtest arm arm aspeed_gpio-test
		check "qtest arm aspeed_smc-test" qtest arm arm aspeed_smc-test
		check "qtest arm aspeed_lpc-test" qtest arm arm aspeed_lpc-test
		check "qtest arm at24c-eeprom-test" qtest arm arm at24c-eeprom-test
		check "qtest arm usb-net-test" qtest arm arm usb-net-test
		check "qtest arm aspeed-udc-test" qtest arm arm aspeed-udc-test
		check "qtest arm aspeed-udc-mmio-test" qtest arm arm aspeed-udc-mmio-test
		check "qtest arm aspeed-udc-dma-test" qtest arm arm aspeed-udc-dma-test
		check "qtest arm usb-export-test" qtest arm arm usb-export-test
		check "qtest arm aspeed-vhub-test" qtest arm arm aspeed-vhub-test
		check "qtest arm aspeed-pcie-intx-test" qtest arm arm aspeed-pcie-intx-test
		check "qtest arm aspeed-emmc-test" qtest arm arm aspeed-emmc-test
		check "qtest arm aspeed-ftgmac100-test" qtest arm arm aspeed-ftgmac100-test
		check "qtest arm aspeed-i2c-extern-test" qtest arm arm aspeed-i2c-extern-test
		check "qtest arm aspeed-i2c-extern-controller-test" qtest arm arm aspeed-i2c-extern-controller-test
		check "qtest arm aspeed-ssi-extern-test" qtest arm arm aspeed-ssi-extern-test
		check "qtest arm aspeed-flash-drive-test" qtest arm arm aspeed-flash-drive-test
		check "qtest arm aspeed-boot-flash-test" qtest arm arm aspeed-boot-flash-test
		check "qtest arm aspeed-secondary-start-test" qtest arm arm aspeed-secondary-start-test
		check "qtest arm aspeed-espi-extern-test" qtest arm arm aspeed-espi-extern-test
		check "qtest x86_64 ipmi-kcs-test" qtest x86_64 x86_64 ipmi-kcs-test
		check "qtest x86_64 pcie-placeholder-test" qtest x86_64 x86_64 pcie-placeholder-test
		check "qtest x86_64 pcie-sriov-test" qtest x86_64 x86_64 pcie-sriov-test
		[ "$OS" != Linux ] || check "qtest x86_64 vfio-user-test" qtest x86_64 x86_64 vfio-user-test
		check "qtest x86_64 smbios-ep-test" qtest x86_64 x86_64 smbios-ep-test
		check "qtest x86_64 smbios-ipmi-test" qtest x86_64 x86_64 smbios-ipmi-test
		check "qtest x86_64 xio3130-test" qtest x86_64 x86_64 xio3130-test
		check "qtest x86_64 tco-test" qtest x86_64 x86_64 tco-test
		check "qtest aarch64 smbios-ep-test" qtest aarch64 aarch64 smbios-ep-test
		check "qtest aarch64 smbios-ipmi-test" qtest aarch64 aarch64 smbios-ipmi-test
		check "qtest aarch64 mlxbf-tmfifo-test" qtest aarch64 aarch64 mlxbf-tmfifo-test
		check "qtest x86_64 guestfwd-connect-test" qtest x86_64 x86_64 guestfwd-connect-test
		check "libslirp restrictedudptest" slirp_test restrictedudptest
		check "libslirp hostfwdeoftest" slirp_test hostfwdeoftest
		check "libslirp guestfwdoutsidetest" slirp_test guestfwdoutsidetest
	} | tee "$OUT/SMOKE"
	rm -rf "$ST" "$QT"
	! grep -q '^FAIL' "$OUT/SMOKE" || die "smoke test failed, see logs/smoke-$TAG.log"
}

# Optional, not part of all or smoke: QEMU functional tests that boot public
# firmware images (fetched by sha256 into dl/functional on first use) and
# exercise the USB export end to end.
FUNCTIONAL_TESTS="arm/test_usb_export.py"

do_functional() {
	[ -f "$OUT/BUILD-RECORD" ] || die "not installed; run ./build.sh install"
	[ -x "$BLD/pyvenv/bin/python3" ] || die "no build venv; run ./build.sh configure build"
	FT=$ROOT/tmp/functional-$TAG
	rm -rf "$FT"
	mkdir -p "$FT" "$ROOT/dl/functional"
	log=$LOGS/functional-$TAG.log
	: >"$log"
	for t in $FUNCTIONAL_TESTS; do
		if (cd "$FT" && env QEMU_TEST_QEMU_BINARY="$OUT/bin/qemu-system-${t%%/*}" MESON_BUILD_ROOT="$FT" \
			QEMU_TEST_CACHE_DIR="$ROOT/dl/functional" PYTHONPATH="$TREE/python:$TREE/tests/functional" \
			"$TIMEOUT" -s KILL 1800 "$BLD/pyvenv/bin/python3" "$TREE/tests/functional/$t") >"$FT/out" 2>&1; then
			if grep -q '^ok .*# SKIP' "$FT/out"; then r=skip; else r=ok; fi
		else
			r=FAIL
		fi
		cat "$FT/out" >>"$log"
		printf '%-4s functional %s\n' "$r" "$t"
	done | tee "$OUT/FUNCTIONAL"
	rm -rf "$FT"
	! grep -q '^FAIL' "$OUT/FUNCTIONAL" || die "functional tests failed, see logs/functional-$TAG.log"
}

# Download a release, check its signature against the committed key, and print
# the manifest lines for it. Changes nothing outside dl/.
do_pin() {
	v=$1
	d=$ROOT/dl/qemu-$v
	mkdir -p "$d"
	fetch_file "https://download.qemu.org/qemu-$v.tar.xz" "$d/qemu-$v.tar.xz"
	fetch_file "https://download.qemu.org/qemu-$v.tar.xz.sig" "$d/qemu-$v.tar.xz.sig"
	verify_qemu_sig "$d/qemu-$v.tar.xz" "$d/qemu-$v.tar.xz.sig"
	echo "QEMU_VERSION=$v"
	echo "QEMU_URL=https://download.qemu.org/qemu-$v.tar.xz"
	echo "QEMU_SIG_URL=https://download.qemu.org/qemu-$v.tar.xz.sig"
	echo "QEMU_SHA256=$(sha "$d/qemu-$v.tar.xz")"
}

git_w() { git -C "$RW" -c user.name=qemu-build -c user.email=qemu-build@localhost -c commit.gpgsign=false "$@"; }

# roms/ holds firmware sources (about half the tree); patches do not touch it.
import_tree() { # tarball message
	git_w rm -rq --ignore-unmatch .
	"$GTAR" -xJf "$1" -C "$RW" --strip-components=1 --anchored --no-wildcards-match-slash --exclude='*/roms'
	git_w add -A -f .
	git_w commit -q -m "$2"
}

# The pinned release with the series applied as commits, for writing new patches.
do_worktree() {
	check_sha "$QDL/qemu-$QEMU_VERSION.tar.xz" "$QEMU_SHA256"
	RW=$ROOT/tmp/work-$TAG
	rm -rf "$RW"
	mkdir -p "$RW"
	git -C "$RW" init -q -b queue
	import_tree "$QDL/qemu-$QEMU_VERSION.tar.xz" "qemu $QEMU_VERSION"
	git_w tag base
	for p in $(series); do
		git_w am -q "$ROOT/patches/$p" || die "patch $p is not a git format-patch file or fails on $QEMU_VERSION"
	done
	echo "work tree: $RW (commit on branch queue; git format-patch base..queue)"
	check_sha "$STAR" "$LIBSLIRP_SHA256"
	RW=$ROOT/tmp/work-$TAG-slirp
	rm -rf "$RW"
	mkdir -p "$RW"
	git -C "$RW" init -q -b queue
	import_tree "$STAR" "libslirp $LIBSLIRP_VERSION"
	git_w tag base
	for p in $(series "$SLIRP_SERIES"); do
		git_w am -q "$ROOT/patches/slirp/$p" ||
			die "patch slirp/$p is not a git format-patch file or fails on libslirp $LIBSLIRP_VERSION"
	done
	echo "libslirp work tree: $RW (commit on branch queue; git format-patch base..queue)"
}

# Rebase the series from the pinned version onto a newer one in tmp/rebase-<new>.
# A clean rebase rewrites patches/*.patch in place; a conflict leaves the work tree
# for manual resolution (see README.md).
do_rebase() {
	nv=$1
	check_sha "$QDL/qemu-$QEMU_VERSION.tar.xz" "$QEMU_SHA256"
	do_pin "$nv" >/dev/null
	nd=$ROOT/dl/qemu-$nv
	RW=$ROOT/tmp/rebase-$nv
	rm -rf "$RW"
	mkdir -p "$RW"
	git -C "$RW" init -q -b queue
	import_tree "$QDL/qemu-$QEMU_VERSION.tar.xz" "qemu $QEMU_VERSION"
	git_w tag base
	for p in $(series); do
		git_w am -q "$ROOT/patches/$p" || die "patch $p is not a git format-patch file or fails on $QEMU_VERSION"
	done
	git_w checkout -q -b upstream base
	import_tree "$nd/qemu-$nv.tar.xz" "qemu $nv"
	git_w checkout -q queue
	if ! git_w rebase -q --onto upstream base queue; then
		echo "rebase stopped on a conflict in $RW" >&2
		echo "resolve it there, run git rebase --continue, then ./build.sh rebase-export $nv" >&2
		exit 1
	fi
	do_rebase_export "$nv"
}

do_rebase_export() {
	nv=$1
	RW=$ROOT/tmp/rebase-$nv
	[ -d "$RW/.git" ] || die "no rebase work tree for $nv"
	n=$(git_w rev-list --count upstream..queue)
	[ "$n" -eq "$(series | wc -l)" ] || die "work tree has $n commits, series has $(series | wc -l)"
	i=0
	for p in $(series); do
		i=$((i + 1))
		c=$(git_w rev-list --reverse upstream..queue | sed -n "${i}p")
		git_w format-patch -q --no-signature --zero-commit --stdout -1 "$c" >"$ROOT/patches/$p"
		echo "rebased: $p"
	done
	echo "now set the manifest to $nv (./build.sh pin $nv prints the lines) and run ./build.sh all"
}

# Two archives for distribution, in dist/: the installed tree, and its complete
# corresponding source, which builds offline (README.md, "Distributing a build").
do_package() {
	[ -f "$OUT/SMOKE" ] || die "not smoke-tested; run ./build.sh smoke"
	! grep -q '^FAIL' "$OUT/SMOKE" || die "the smoke test failed for $TAG"
	git diff --quiet HEAD -- || die "the work tree has uncommitted changes; the source archive holds the commit"
	name=qemu-build-$TAG
	PT=$ROOT/tmp/package-$TAG
	rm -rf "$PT" dist
	mkdir -p "$PT/moved" dist
	# The firmware descriptors name absolute paths under the build's own prefix.
	pack "$OUT" "$name-$PLATFORM" --exclude='*/share/qemu/firmware'
	git archive --prefix="$name-source/" HEAD | tar -x -C "$PT"
	mkdir "$PT/$name-source/dl"
	cp -R "$QDL" "$NDL" "$DDL" "$SDL" "$PT/$name-source/dl/"
	for d in $STATIC_DEPS proxyintl; do cp -R "$(dirname "$(dep_tarball "$d")")" "$PT/$name-source/dl/"; done
	pack "$PT/$name-source" "$name-source"
	(cd dist && sha256sum -- *.tar.xz >SHA256SUMS)
	# The binaries must find their firmware wherever the archive is unpacked.
	tar -xJf "dist/$name-$PLATFORM.tar.xz" -C "$PT/moved"
	for b in x86_64 aarch64 arm; do
		dirs=$("$PT/moved/$name-$PLATFORM/bin/qemu-system-$b" -L help)
		case $dirs in *"$OUT"*) die "the moved qemu-system-$b looks for firmware in $OUT" ;; esac
		echo "$dirs" | grep "^$PT/moved/.*/share/qemu\$" >/dev/null || die "the moved qemu-system-$b does not find its firmware"
	done
	rm -rf "$PT"
	cat dist/SHA256SUMS
}

pack() { # directory name [tar option...]
	dir=$1 base=$2
	shift 2
	"$GTAR" -c --sort=name --owner=0 --group=0 --numeric-owner "$@" \
		-C "$(dirname "$dir")" --transform="flags=r;s,^$(basename "$dir"),$base," "$(basename "$dir")" |
		xz -T "$JOBS" >"dist/$base.tar.xz"
}

# tmp/ is kept: it may hold clones and work trees.
do_clean() { rm -rf src build deps logs; }

usage() {
	cat >&2 <<-EOF
		usage: ./build.sh <step>...
		  steps, run in the order given: fetch tools prepare deps configure build install smoke clean tag worktree
		  functional package (optional, after smoke; see README.md)
		  all = fetch tools prepare deps configure build install smoke
		  ./build.sh pin|rebase|rebase-export <version>
		environment: JOBS (default 8), PYTHON (3.12 or newer)
	EOF
	exit 2
}

[ $# -gt 0 ] || usage
for step in "$@"; do
	case $step in
	fetch) do_fetch ;;
	tools) do_tools ;;
	deps) do_deps ;;
	prepare) do_prepare ;;
	configure) do_configure ;;
	build) do_build ;;
	install) do_install ;;
	smoke) do_smoke ;;
	functional) do_functional ;;
	package) do_package ;;
	all) do_fetch && do_tools && do_prepare && do_deps && do_configure && do_build && do_install && do_smoke ;;
	clean) do_clean ;;
	tag) echo "$TAG" ;;
	worktree) do_worktree ;;
	pin | rebase | rebase-export)
		[ $# -eq 2 ] || die "usage: ./build.sh $step <version>"
		case $2 in *[!0-9a-z.-]* | "") die "bad version: $2" ;; esac
		"do_$(echo "$step" | tr - _)" "$2"
		exit 0
		;;
	help | -h | --help) usage ;;
	*) die "unknown step: $step" ;;
	esac
done
