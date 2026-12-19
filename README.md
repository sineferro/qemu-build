# qemu-build

A pinned, verified build of QEMU for emulating servers and their management controllers
(BMCs), with a patch queue on top. It builds the x86_64, aarch64 and arm system emulators on
Linux. This is not a QEMU project, and QEMU's maintainers do not support it.

It is made for [tyto](https://github.com/sineferro/tyto), a BMC simulator, which will run its
virtual hosts and emulated controllers on it. It needs nothing from tyto and works on its own.

Every input is pinned by hash or commit, the QEMU tarball's signature is checked, and the
build itself uses no network. Each build records what went into it.

## What the patches add

The order is that of `patches/series`. Each patch's message says what it changes and why.

| Patches | Adds |
|---|---|
| `0001` | The host side of an Aspeed LPC KCS channel can set the command/data bit, so IPMI over KCS can be driven from outside the guest |
| `0002`, `0005`, `0010` | `pcie-placeholder`: a PCIe endpoint with settable IDs, link, serial number, VPD and SR-IOV |
| `0003`, `0006` | `usb-net` at high speed, and with a settable USB identity |
| `0004` | Backport: an SR-IOV reset overflow fix |
| `0007`, `0008` | A selectable SMBIOS 3.x entry point version, and no SMBIOS IPMI record for a PCI KCS device whose address is not known |
| `0009` | Link speed and width on the PCIe switch ports |
| `0011` to `0014` | Backport: the ASPEED USB device controller (UDC) and its gadget |
| `0015` to `0020` | Fixes to the UDC model, its qtest, and the EHCI driver the USB qtests share |
| `0021`, `0022`, `0027` | The ASPEED USB virtual hub, on the AST2600 and AST2500 |
| `0023` to `0026`, `0028`, `0030` | USB export: a device model in one QEMU offered over usbredir to another |
| `0029` | An interrupt fix in the ASPEED PCIe root complex |
| `0031` | A fix to SDHCI: an SDMA transfer resumes after it stops at a buffer boundary |
| `0032` | An eMMC that reports its user area as already set up as enhanced storage |
| `0033` | A fix to the FTGMAC100 network controller: a soft reset keeps the chosen PHY command format |
| `0034` | `i2c-extern`: an I2C target that a program outside QEMU plays, over a socket |
| `0035` | Aspeed I2C, old register mode: another master reads from the firmware, and the firmware refuses a byte |
| `0036` | `i2c-extern-controller`: an I2C controller that a program outside QEMU plays, such as a host that sends IPMI over SMBus |

## How the patches were written

Apart from the backports, the patches were written with agent assistance. An AI agent did much
of the research, discovery and pathfinding. It also wrote first versions of the code,
starting with the qtests, and those were not written again from a clean sheet.
So the code here derives from its output, however much has changed since. That was a choice
for speed, to get a working proof of concept that could better characterize the problem space.

QEMU's [contribution policy](https://www.qemu.org/docs/master/devel/code-provenance.html)
allows the first use and not the second: AI may serve research, analysis and debugging, but a
contribution may not include or derive from AI-generated content.

For upstream, think of a patch here as at most an AI-generated bug report: half the work. It
points at a fault or a gap, and its test reproduces it. The other half is to confirm it on
current QEMU, and to write the fix and its test from a clean sheet. Please do not submit these
patches, or code derived from them, however much of it was rewritten by hand.

Upstream already plans some of what is here, and a patch is dropped once a release covers it.
Work on tyto will keep showing how these devices behave and what is still missing. That may
lead to patches for QEMU itself. Those will be written from a clean sheet, and will only link
here as background.

## Layout

Everything fetched or built lives in gitignored directories here:

| Directory | Holds |
|---|---|
| `dl/` | Verified downloads: the QEMU tarball and signature, the ninja source, the dtc checkout |
| `tools/` | ninja, bootstrapped from the pinned source |
| `src/<tag>/` | The unpacked, patched source tree |
| `build/<tag>/` | The QEMU build tree |
| `out/<tag>/` | The install prefix, with `BUILD-RECORD`, `SMOKE` and `FUNCTIONAL` |
| `dist/` | The archives `make package` writes |
| `logs/`, `tmp/` | Step logs; scratch for signature checks, smoke tests, packaging, work trees and rebases |

The committed inputs are `manifest`, `keys/`, `patches/` and `devices/`.

`<tag>` is `<qemu version>-<input hash>`. The input hash is the first 12 hex digits
of the sha256 over the lines `<patch name> <patch sha256>` (in series order), followed
by `devices/<file> <sha256>` for each device set. `./build.sh tag` prints the current tag.

## Build

```
make                  # prints help; builds nothing
make all              # fetch tools prepare configure build install smoke
make all JOBS=4       # default is -j8
make smoke            # rerun one step
make functional       # optional end-to-end tests, after a build
make package          # archives of the build and its source, in dist/
make pin VERSION=11.2.1
```

The Makefile is a thin wrapper: each target runs the build.sh step of the same name.
`./build.sh` takes the same steps directly, several in order
(`./build.sh prepare configure build`). With no argument it prints usage and exits 2;
it never starts a build by default.

Host requirements: a C toolchain, python3 with venv, pip, setuptools and wheel, curl, git,
gpg/gpgv, xz, bzip2, patch, pkg-config, and the development files for glib, pixman, libslirp,
libseccomp and libusbredirparser (usbredir 0.6 or later; BUILD-RECORD records the version
found). On Ubuntu 26.04 that is:

```
sudo apt-get install build-essential python3-venv python3-pip python3-setuptools python3-wheel \
  curl git gpg gpgv xz-utils bzip2 patch pkg-config libglib2.0-dev libpixman-1-dev \
  libslirp-dev libseccomp-dev libusbredirparser-dev
```

A build tree takes about 3.5 GB (src 0.9, build 1.8, out 0.65).

No meson or ninja is needed. Meson comes from the wheel bundled in the QEMU tarball,
and ninja is built from source.

The logic lives in a POSIX shell script, not in make. Every step is a sequential
check-then-act: verify a hash, verify a signature, refuse and clean up. Make's
timestamp model adds nothing here, because ninja already handles incremental
compilation. The Makefile has no dependencies between targets. Each step starts from a clean
directory, so a stale tree cannot be mistaken for a verified one.

### What fetch verifies

All network access of a build happens in `fetch`; only the optional functional tests download
anything else, also checked by sha256. Configure runs with `--disable-download`, so
meson cannot pull a wrap or a PyPI package behind the pins.

- QEMU tarball: the sha256 must equal `QEMU_SHA256`. The detached signature must
  verify with `gpgv` against `keys/qemu-release.asc`. The key file's primary
  fingerprint, and the `VALIDSIG` primary fingerprint, must both equal
  `QEMU_KEY_FPR`. A download that fails its sha256 is deleted, and so is a signature
  that fails to verify.
- Meson wheel: its sha256 is checked in the unpacked tree. The tarball signature
  covers it.
- ninja: the tarball's sha256 must equal `NINJA_SHA256`.
- dtc: fetched at `DTC_COMMIT`, and `HEAD` must equal that commit. `prepare` also
  checks that the tarball's `subprojects/dtc.wrap` pins the same commit, so a version
  bump that moves dtc fails loudly.

### Configure flags

`--without-default-features` turns every auto-detected feature off, so the build does
not change when the host gains another `-devel` package. Everything needed is then
enabled explicitly, and a missing dependency fails configure instead of quietly
dropping the feature.

| Flag | Why |
|---|---|
| `--target-list=x86_64-softmmu,aarch64-softmmu,arm-softmmu` | x86_64 for the host VM; arm and aarch64 for the Aspeed BMC machines, such as `ast2600-evb` |
| `--disable-download` | No network after fetch (see above) |
| `--enable-kvm` | The x86_64 host VM runs under KVM |
| `--enable-tcg` | The Aspeed machines are emulated; it is also the fallback without `/dev/kvm` |
| `--enable-slirp` | User-mode networking for the BMC and for tests. Tap needs no library |
| `--enable-seccomp` | `-sandbox on` for QEMUs that run untrusted firmware images |
| `--enable-vhost-kernel --enable-vhost-net` | vhost-net for tap NICs that carry traffic between nodes |
| `--enable-fdt=internal` | Device trees for `virt` and the Aspeed machines. The pinned dtc is built in, so the host needs no libfdt |
| `--enable-pixman` | Many display devices that machine types include by default depend on it. Without it, the stock device set shrinks |
| `--enable-tools` | `qemu-img` for flash and disk overlays, plus `qemu-nbd` and `qemu-storage-daemon` |
| `--enable-trace-backends=log` | Tracepoints via `-trace` / `-d trace:...`. This is the default, made explicit because tracepoint patches depend on it |
| `--enable-usb-redir` | `usb-redir`, the usbredir USB device, and the USB export patches that build on libusbredirparser. Configure fails if the library is missing, and `configure` checks the summary says `usb_redir: enabled` |
| `--disable-docs --disable-rust --disable-werror` | No sphinx, no pinned Rust toolchain, and a host gcc may be newer than the release |

These need no flag, because they are built in on Linux: the `vfio-user-pci` client,
the IPMI devices on x86_64 (`isa-ipmi-kcs`, `pci-ipmi-kcs`, `ipmi-bmc-extern`),
`usb-net`, `igb`, `pxb-pcie` and the PCIe switch ports. `smoke` checks that they are
present.

### Device sets

Each `devices/<target>.mak` replaces QEMU's default device set for that target. `prepare`
copies it into the tree as `configs/devices/<target>/qemu-build.mak`, and configure
gets `--with-devices-<arch>=qemu-build`. No Kconfig is patched.

`devices/aarch64-softmmu.mak` includes the default set and adds `CONFIG_PCI_IPMI_KCS=y`.
In stock QEMU only x86 selects the IPMI devices, so without this file the aarch64
binary has none at all. With it, aarch64 gets `pci-ipmi-kcs`, `ipmi-bmc-extern` and
`ipmi-bmc-sim`. The ISA variants (`isa-ipmi-kcs`, `isa-ipmi-bt`) cannot be enabled:
aarch64 has no ISA bus, and minikconf rejects them ("contradiction between clauses").

Left off: TPM (nothing relies on it yet; it has no dependency, so it can be added
with `--enable-tpm`), VNC, GTK and SDL (headless), vhost-user, io_uring and Linux AIO,
zstd, gnutls (QEMU itself does no TLS; HTTPS boot is in the firmware), capstone,
libudev, the guest agent and the vfio-user server.

The bundled OVMF offers no network boot at all unless the guest has an
RNG source. Either `-device virtio-rng-pci` or a CPU model with RDRAND (`-cpu host`)
works; the default `qemu64` CPU has no RDRAND. With an RNG source, HTTP boot over
IPv4 starts once both `opt/org.tianocore/IPv4PXESupport` and `IPv6PXESupport` are
`no`. With only IPv4 PXE off, PXE over IPv6 is tried first.

### Output

`out/<tag>/BUILD-RECORD` lists the inputs and their hashes, the host toolchain, the
configure line, the build time, the applied patches with their sha256, every binary's
sha256, the bundled edk2 version, and the sha256 of every installed edk2 firmware file
and of its source `.bz2`.

It also records which network modules the firmware contains.
`scripts/edk2-modules.py` decompresses the LZMA firmware volumes and looks for the
FFS file GUIDs of HttpBootDxe, HttpDxe, DnsDxe, TlsDxe and TlsAuthConfigDxe. The
GUIDs come from the `.inf` files under `roms/edk2`. This checks the shipped binary,
not the build config, which states only what was intended. `smoke` also boots the
x86_64 firmware on user networking and waits for its HTTP boot attempt on serial.

Binaries are not bit-reproducible: two builds of the same tag on one host gave the
same `qemu-system-x86_64` but a different `qemu-system-arm`. Compare builds by their
inputs (`BUILD-RECORD`), not by binary hashes.

### Smoke test

`./build.sh smoke` writes `out/<tag>/SMOKE`, with one `ok`/`FAIL` line per check. The
details go to `logs/smoke-<tag>.log`. It checks:

- each `qemu-system-*` binary and `qemu-img` reports the pinned version;
- the devices and machines listed above are present, including the aarch64 IPMI devices;
- aarch64 `virt` starts with `ipmi-bmc-extern` (on a null chardev) and `pci-ipmi-kcs`;
- `ast2600-evb` with no image starts and runs (QMP `query-status` is `running`,
  and `info registers` answers);
- `usb-redir` is present on all three targets, `aspeed.udc-gadget` on arm, and
  `ast2600-evb` runs with a `usb-redir` on EHCI1 and the UDC gadget on EHCI2;
- x86_64 OVMF on q35 with a virtio-net NIC, a virtio-rng device, and IPv4 and IPv6
  PXE turned off reaches HTTP boot (`>>Start HTTP Boot over IPv4` on serial);
- QEMU's own qtests `aspeed_gpio-test` and `aspeed_lpc-test` (arm; the latter is added
  by the KCS patch), `ipmi-kcs-test` (x86_64), `pcie-placeholder-test` (x86_64, added by the
  PCIe placeholder patch), `xio3130-test` (x86_64, added by the switch-port link patch),
  `smbios-ep-test` (x86_64 and aarch64, added by the SMBIOS entry-point version patch),
  `smbios-ipmi-test` (x86_64 and aarch64, added by the SMBIOS IPMI record patch),
  `usb-net-test` (arm, added by the high-speed usb-net patch), `aspeed-udc-test`,
  `aspeed-udc-mmio-test` and `aspeed-udc-dma-test` (arm, added with the UDC backport and its model
  fixes), `usb-export-test` (arm, added by the USB export patches), `aspeed-vhub-test` (arm,
  added by the virtual hub patch), `aspeed-pcie-intx-test` (arm, added by the PCIe root
  complex interrupt patch), `aspeed-emmc-test` (arm, added by the SDHCI and eMMC patches),
  `aspeed-ftgmac100-test` (arm, added by the FTGMAC100 patch), `aspeed-i2c-extern-test` (arm,
  added by the I2C target patch) and `aspeed-i2c-extern-controller-test` (arm, added by the I2C
  controller patch).

### Functional tests

`make functional` (or `./build.sh functional`) runs QEMU functional tests that the patch queue
adds. It is optional and is not part of `all` or `smoke`; CI runs it. It needs an installed
build and the build tree's Python venv. It writes `out/<tag>/FUNCTIONAL`, with one `ok`/`FAIL` line per
test, and logs to `logs/functional-<tag>.log`. Assets are downloaded by sha256 into
`dl/functional/`, which is the framework's cache, so later runs work offline.

- `arm/test_usb_export.py` boots two `ast2600-evb` VMs from the public ASPEED SDK v11.01
  AST2600 image, which is OpenBMC. VM A exports a USB device over `usb-redir-export` to a
  stock `usb-redir` on VM B. In the first case a `usb-net` sits behind a stock `usb-hub` and B's Linux reaches
  it over `qemu-xhci`. In the second case A's Linux runs a configfs ECM and RNDIS gadget on a
  virtual hub port, and B sees it on its EHCI. Each case checks that the device enumerates,
  that `cdc_ether` binds, and that ping works both ways. Each takes about two minutes.

## Patch queue

`patches/series` lists patch files, one per line, applied in order by
`patch -p1 -N --fuzz=0`. Blank lines and `#` comments are ignored. `prepare` always
unpacks a fresh tree. If any patch fails to apply exactly, it deletes the tree and
exits non-zero, so a half-patched source is never built. The log is
`logs/patch-<tag>.log`.

Patches must be `git format-patch` output (a mail header, then the diff) against the
pinned release, so that `rebase` can replay them with `git am`.

### Add a patch

1. Make a git work tree of the pinned release with the current series applied as
   commits, then commit the change on top of it:
   ```
   ./build.sh worktree                     # prints tmp/work-<tag>
   cd tmp/work-<tag>
   # edit, then: git commit -am "hw/i2c: ..."
   git format-patch -1 --no-signature --zero-commit -o ../../patches/
   ```
   The work tree leaves out `roms/` (firmware sources), like `rebase` does.
2. Rename it to a stable name (`NNNN-short-name.patch`) and add that name to
   `patches/series`.
3. `make all`. The new input hash gives a new tag, so the old output stays
   beside it for comparison.

Keep each patch small and single-purpose. Record in its commit message why the
stock build cannot do the job.

### Bump the QEMU version

1. Download and verify the new release, and print its manifest lines:
   ```
   ./build.sh pin 11.2.1
   ```
   This checks the signature against `keys/qemu-release.asc`. If the release manager
   has changed, the check fails. Get the new key's fingerprint from
   qemu.org/download, add the key under `keys/`, and set `QEMU_KEY_FILE` and
   `QEMU_KEY_FPR`.
2. Rebase the queue while the manifest still names the old version:
   ```
   ./build.sh rebase 11.2.1
   ```
   This imports the old and new releases (without `roms/`) into a git repository at
   `tmp/rebase-11.2.1`, applies the series to the old release with `git am`, and
   rebases it onto the new one. On a clean rebase it rewrites `patches/*.patch` in
   place, keeping their names. On a conflict it stops. Resolve the conflict in that
   repository, run `git rebase --continue`, then run `./build.sh rebase-export 11.2.1`.
   That repository has no committer identity of its own, so give one if git asks:
   `git -c user.name=... -c user.email=... rebase --continue`.
   Drop a patch that went upstream by removing it from the series.
3. Paste the lines from `pin` into `manifest`, then run `./build.sh prepare`. If it
   reports that the dtc wrap moved, update `DTC_COMMIT`. If it reports a missing
   meson wheel, set `MESON_WHEEL` and `MESON_WHEEL_SHA256` from
   `src/<tag>/qemu-<v>/python/wheels/`. For example, 11.2.0-rc1 bundles meson 1.12.0.
4. `./build.sh all`, then review the diff of `out/<tag>/BUILD-RECORD`. In particular,
   check that the edk2 network modules are still present.

### Work on several patches at once

Use a `git clone` under `tmp/`, which is gitignored, for each. Link `dl/` and `tools/` into it
so nothing is fetched or bootstrapped again, and let it have its own `src/`, `build/` and
`out/`:

```
git clone -q . tmp/<name>
ln -s ../../dl tmp/<name>/dl
ln -s ../../tools tmp/<name>/tools
```

Never share `src/` or `build/`: two builds of one tag would corrupt each other.

## Continuous integration

- `check`: shellcheck, the Python script's syntax, and that the patch queue is complete and
  replays with `git am`.
- `build`: on every pull request and push to `main`, the whole build on Ubuntu 26.04, then
  `smoke`, `functional` and `package`. A push to `main` keeps the archives for 7 days.
- `release`: on a pushed tag `<qemu version>-sineferro-<n>`, the same build, then a draft release with
  the archives, their checksums and a build provenance attestation.

None of it needs `/dev/kvm`: the firmware check falls back to TCG without it.

## Licence

This repository's own scripts and patches are licensed under GPL-2.0, to match QEMU,
which is GPL-2.0 as a whole. `LICENSE` holds the text, copied unchanged from `COPYING`
in the pinned QEMU tarball. `build.sh`, the `Makefile`, `manifest`, `devices/` and
`scripts/` are GPL-2.0-only and carry an `SPDX-License-Identifier` line.

The patches in `patches/` change QEMU and carry QEMU's licensing. Each new file states its
own licence (GPL-2.0-or-later, as QEMU asks of new files). A change to an existing QEMU file
keeps that file's licence; `hw/usb/dev-network.c`, which `0003` and `0006` change, is under
the MIT licence in its header, and those hunks stay MIT. `keys/qemu-release.asc` is the QEMU
release manager's public key as published on qemu.org.

Nothing here relicenses anything fetched or bundled. QEMU's own files under BSD, MIT or
LGPL terms, the edk2/OVMF firmware (BSD-2-Clause-Patent), dtc (GPL-2.0 or BSD-2-Clause),
ninja (Apache-2.0), meson (Apache-2.0) and the other firmware sources keep their own
licences.

The backports (`0004` and `0011` to `0014`) keep the upstream author, the upstream sign-off and
review trailers, and the `cherry picked from` line; the backport note is added below them.

## Licensing of the built binaries and source offer

QEMU is licensed under GPL-2.0 as a whole, with parts under GPL-2.0-or-later,
LGPL-2.1 and BSD. Other components carry their own licences:

- dtc: GPL-2.0 or BSD-2-Clause;
- the bundled edk2 firmware: BSD-2-Clause-Patent plus the licences in
  `share/qemu/edk2-licenses.txt`;
- the other firmware blobs (SeaBIOS, iPXE and so on): their sources are under
  `roms/` in the same tarball.

### Distributing a build

Before you pass any binary from `out/` to somebody else, provide the complete corresponding
source with it, under GPL-2.0 section 3. `make package` writes both, and they belong together
(section 3(a)):

- `qemu-build-<tag>-linux-x86_64.tar.xz`: the installed tree, with `LICENSE`, `BUILD-RECORD` and `SMOKE`.
  It runs from wherever it is unpacked. It leaves out `share/qemu/firmware/`, whose
  descriptors name absolute paths.
- `qemu-build-<tag>-source.tar.xz`: this repository at the commit that was built, with the
  QEMU tarball and its signature, the dtc source and the ninja source in `dl/`. Its
  `./build.sh all` rebuilds the binaries with no network.
- `SHA256SUMS`.

The binaries link dynamically to the libraries of the host that built them. Those of a
release need Ubuntu 26.04's:

```
sudo apt-get install libglib2.0-0t64 libpixman-1-0 libslirp0 libseccomp2 libusbredirparser1t64
```

## Backports

`0011` to `0014` are upstream commits a8cbaf13dc7c, 2ceae485fcf1, 8c5b23d07001 and 6c2816a39996
(the ASPEED UDC series, in 11.2.0-rc0, not in stable-11.1). Drop them from the series before
`rebase` to 11.2.x, and keep the patches that follow them: the fixes to the UDC model are not
upstream.

`0004-pcie-sriov-reset-overflow.patch` is upstream commit 6bfd637d4f9b (in 11.2.0-rc0, not in stable-11.1).
Take it out of `patches/series` before `rebase` to 11.2.x; the follow-up upstream commit 5bc52da8047b edits the
same lines, so it will conflict rather than drop out. `0005` (a test-only placement property on the placeholder and
its qtest case) stays as a regression guard.
