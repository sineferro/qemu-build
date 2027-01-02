# qemu-build

<img src="docs/qemu-build.svg" alt="" width="150" align="right">

[![ci][ci badge]][ci] [![integration][integration badge]][integration]
[![Belfry Nightly][nightly badge]][nightly] [![release][release badge]][releases]

[ci badge]: https://github.com/sineferro/qemu-build/actions/workflows/ci.yml/badge.svg?branch=main
[ci]: https://github.com/sineferro/qemu-build/actions/workflows/ci.yml?query=branch%3Amain
[integration badge]: https://github.com/sineferro/qemu-build/actions/workflows/integration.yml/badge.svg?branch=main
[integration]: https://github.com/sineferro/qemu-build/actions/workflows/integration.yml?query=branch%3Amain
[nightly badge]: https://github.com/sineferro/belfry/actions/workflows/nightly.yml/badge.svg?branch=main
[nightly]: https://github.com/sineferro/belfry/actions/workflows/nightly.yml?query=branch%3Amain
[release badge]: https://img.shields.io/github/v/release/sineferro/qemu-build
[releases]: https://github.com/sineferro/qemu-build/releases

A pinned, verified build of QEMU for emulating servers and their management controllers
(BMCs), with a patch queue on top. It builds the x86_64, aarch64 and arm system emulators on
Linux. This is not a QEMU project, and QEMU's maintainers do not support it.

It is made for [tyto](https://github.com/sineferro/tyto), a BMC simulator, which will run its
virtual hosts and emulated controllers on it. It needs nothing from tyto and works on its own.

Every input is pinned by hash or commit, the QEMU tarball's signature is checked, and the
build itself uses no network. Each build records what went into it. The binaries carry their
libraries, built from pinned releases, and need nothing from the system they run on but its C
library: a release runs on any x86_64 or aarch64 Linux with glibc 2.34 or newer.

| Platform | Release archive | Runs on |
|---|---|---|
| Linux x86_64 | `-linux-x86_64` | glibc 2.34 or newer |
| Linux aarch64 | `-linux-aarch64` | glibc 2.34 or newer |

There is no macOS release, and CI builds none. `build.sh` has steps for Apple silicon that nobody has run yet: see "macOS".

## What the patches add

The order is that of `patches/series`, then `patches/slirp/series` for libslirp. Each patch's
message says what it changes and why.

| Patches | Adds |
|---|---|
| `0001` | The host side of an Aspeed LPC KCS channel can set the command/data bit, so IPMI over KCS can be driven from outside the guest |
| `0002`, `0008` | `pcie-placeholder`: a PCIe endpoint with settable IDs, link, serial number, VPD and SR-IOV |
| `0003`, `0004` | `usb-net` at high speed, and with a settable USB identity |
| `0005`, `0006` | A selectable SMBIOS 3.x entry point version, and no SMBIOS IPMI record for a PCI KCS device whose address is not known |
| `0007` | Link speed and width on the PCIe switch ports |
| `0009` to `0014` | Fixes to QEMU's model of the ASPEED USB device controller (UDC), its qtest, and the EHCI driver the USB qtests share |
| `0015`, `0016` | The ASPEED USB virtual hub, on the AST2600 and AST2500 |
| `0017` to `0021`, `0023` | USB export: a device model in one QEMU offered over usbredir to another |
| `0022` | An interrupt fix in the ASPEED PCIe root complex |
| `0024` | An eMMC that reports its user area as already set up as enhanced storage |
| `0025` | A fix to the FTGMAC100 network controller: a soft reset keeps the chosen PHY command format |
| `0026` | `i2c-extern`: an I2C target that a program outside QEMU plays, over a socket |
| `0027` | Aspeed I2C, old register mode: another master reads from the firmware, and the firmware refuses a byte |
| `0028` | `i2c-extern-controller`: an I2C controller that a program outside QEMU plays, such as a host that sends IPMI over SMBus |
| `0029` | A trace event, `i2c_start_unanswered`, for an I2C start that no device answers, with its bus and address |
| `0030` | A fix to the ASPEED machines' `-drive if=mtd` units: the second SPI controller's flash (on `gb200nvl-bmc`) takes a unit of its own, after the first SPI controller's, instead of the FMC's second chip's |
| `0031` | A fix to the AST2600's start: the primary core waits at reset until the secondary core reaches the SCU boot mailbox, as both cores start together on hardware, so the secondary core's entry code no longer wipes the mailbox the primary core set up |
| `0032` | A fix to the FTGMAC100 network controller: a received frame's length and status replace those the descriptor held, so a driver that hands a descriptor back by clearing only its ready bit does not read the previous frame's length |
| `0033` | A fix to Arm `SEV` with one TCG thread (`-accel tcg,thread=single`, or record and replay): the event ends the sending core's time slice only if it wakes a core from `WFE`. In 11.2.0 every event does, so a core that spins runs for a whole slice after each spin unlock of the other, and Linux on an AST2600 took over 100 seconds for the start of its kernel alone, where it reaches its login prompt in 60 with the fix |
| `0034` | A fix to TLB flushes that must reach every core, such as Arm's broadcast TLB invalidations, with one TCG thread: every core's TLB is flushed at once instead of the sending core giving up its time slice for each flush, which can slow a Linux boot to a crawl, as, for example, in Linux's `stop_machine()` while one core changes kernel page permissions and the other waits |
| `0035` | A fix to the FTGMAC100 network controller: a frame larger than the receive buffer size spans several descriptors instead of being cut off after the first, and a frame the free descriptors cannot hold is dropped whole with a no-buffer interrupt. VLAN tag removal happens before the split, so each length counts what was written |
| `0036`, `0043` | Fixes to the `vfio-user-pci` client, for devices that a server outside QEMU plays: plugging out a device with MSI-X, and a `device_add` that fails, no longer crash QEMU |
| `0037` to `0042` | From the QEMU list, not merged there: a machine with a `vfio-user-pci` device can be migrated or saved to a file, if the device's server supports it (`enable-migration=on`). See "Migrating vfio-user devices" |
| `0044` | A fix to SR-IOV: a virtual function that the user created (`sriov-pf=`) keeps its state when a saved machine is loaded, instead of being reset by its physical function's load |
| `0045` | SR-IOV on `vfio-user-pci`: each virtual function is a device with a server of its own, and names its physical function with `sriov-pf=` |
| `0046` | Fixes to the migration of `vfio-user-pci` devices: a server that answers with a `data_fd` or with too large a data size no longer makes QEMU close its stdin or crash |
| `0047` | The variable store of the x86_64 OVMF, `edk2-i386-vars.fd`, which 11.2.0 dropped with the 32-bit firmware though its own firmware descriptors still name it. The file itself is in `firmware/` |
| `0048` | The CPR modes of migration (`cpr-reboot`, `cpr-transfer`, `cpr-exec`) stay blocked for `vfio-user-pci` devices, as in 11.2.0, though `0042` lets the normal mode through |
| `0049` | `pcie-root-port` takes `x-speed` and `x-width`, the names before 11.2.0, as well as `speed` and `width` |
| `0050` | A guest forwarding rule can lead to a unix socket, with a connection of its own for each connection of the guest: `guestfwd=tcp:ADDRESS:PORT-connect:PATH`. QEMU starts nothing for it, so it works under `-sandbox on,spawn=deny`, where `cmd:` does not |
| `0051` | The snoop channels of the Aspeed LPC block: a BMC gets its host's POST codes from a program outside QEMU, which writes each byte to the property `snoop0` or `snoop1` of the block (`/machine/soc/lpc`) over QMP. The property reads 1 until the firmware has taken the byte; only then may the next one be written |
| `0052` to `0055` | The eSPI controller of the AST2600, and `espi-extern`: a program outside QEMU plays the host's end of its link over a socket, with the virtual wires, the bus's reset and the configuration (`0052`), OOB messages (`0053`) and accesses to the flash of either side (`0054`). In the mode in which the hardware serves the host's accesses, the host reads the flash behind the first SPI controller (`0055`); that it is this flash is inferred, and writes and erases fail there. The protocol is in the patches' `docs/system/devices/espi-extern.rst` |
| `0056` | A fix to the ASPEED flash controllers: a write to a chip whose write enable bit is off is dropped, as before, but no longer gives the guest a bus error, which panics Linux. A DMA write to such a chip now runs to its end and drops every word, where it stopped at the first. No public source says what the hardware answers |
| `0057` | The second Ethernet port of `ast2500-evb`: a second `-nic` goes to the SoC's second MAC, which had no network |
| `0058` | A fix to code that runs straight from a device, such as the boot flash of an ASPEED machine with `execute-in-place=on`, or with `-nodefaults` and the flash given with `-device`: QEMU no longer aborts at an instruction that crosses a page |
| `0059` | A fix to VFIO devices, `vfio-user-pci` among them: QEMU no longer aborts, now and then, when a reset of the machine takes the last such device out |
| `0060` | A fix to the `vfio-user-pci` client: QEMU no longer aborts when the server ends with a request unread, which a Unix socket reports as a reset and not as an end of file. The guest runs on, and its accesses to the device fail |
| `0061` | A fix to the `vfio-user-pci` client: when the connection to the server ends, what waits for a reply fails at once, and so does each later access. In 11.2.0 the machine stands still for `x-msg-timeout`, 5 seconds, once or at every access. A server that ends in order sees QEMU's end of file at once. A server that sends what cannot be a message is taken for gone |
| `0062` | A fix to the `vfio-user-pci` client: a reply that comes after `x-msg-timeout`, because the server's host was busy or slept, is thrown away, and the device works on; the access that waited for it has failed. A server that ends or hangs in the middle of a reply no longer crashes QEMU |
| `0063` | A fix to the `vfio-user-pci` client: a change of the machine's memory, such as the firmware makes at a reboot, no longer ends QEMU ("DMA mapping failed, unable to continue") if the device's server is gone |
| `0064` | QEMU no longer aborts as it ends if the server of a `vfio-user-pci` device with `enable-migration=on` is gone: the migration object, to which the device reports that it cannot be stopped, was freed before the devices were stopped |
| `0065` | The inputs of the Aspeed ADC: the voltage at a channel is a property of its engine, `adci[N]` of `/machine/soc/adc/engine[0]` or `engine[1]`, in microvolts, that a program outside QEMU sets over QMP. The channel then holds still and reads as that voltage against the engine's reference, whose external one is the property `vref`; one that nobody set gives another value at each read, as in 11.2.0 |
| `0066` | A fix to `at24c-eeprom`: an EEPROM with one address byte and more than 256 bytes no longer reads from another block of 256 bytes, depending on where the last read ended. So a BMC's EEPROM can be given its content: `-device at24c-eeprom,bus=aspeed.i2c.bus.3,address=0x50,rom-size=512,address-size=1,drive=ID`, with an image of 512 bytes. On an address that the board has a device at already, as here on `ast2500-evb`, the one from the command line answers |
| `0067` | The BT channel of the Aspeed LPC block, over which a host and its BMC exchange IPMI messages as blocks: a program outside QEMU plays the host over QMP, with the properties `bt-ctrl`, `bt-data` and `bt-intmask` of the block (`/machine/soc/lpc`), which are the host's three ports |
| `0068` | More of the eSPI controller's own rules in its qtest; the controller does not change |
| `0069` | The TmFifo of BlueField-3, over which the card's Arm SoC has a console and a network link to its host: `-device mlxbf-tmfifo,chardev=ID,netdev=ID` on the aarch64 `virt` machine. Linux's `mlxbf-tmfifo` finds it by ACPI and gives it an `hvc` console and a network interface |
| `0070` | The PHY of the FTGMAC100 says in its extended status register that it does 1000BASE-T, and keeps what a driver advertises of it. Without it a guest can take the link for one of 100 Mbit/s |
| `0071` | The fans of the AST2600: `/machine/soc/pwm` has the duty cycle that a BMC gives each output, `duty[N]`, of 1000000, and whether it drives it at all, `enabled[N]`, and takes the speed at each tachometer, `rpm[N]`, over QMP. A program outside QEMU plays the fan between them |
| `0072` | A fix to the Aspeed SPI controllers: a chip whose chip select the software holds inactive in user mode stays unselected. QEMU selected it at a second such write, or left it selected if another chip's register was written meanwhile, and it took the bytes that followed |
| `0073` | `ssi-extern`: an SPI device that a program outside QEMU plays, over a socket. The Aspeed controllers connect their chip selects to it, and no longer to flash chips only |
| `0074` | A fix to the watchdog of the ICH9 chipset (the TCO timer of `q35`): a reset of the machine stops it and resets the registers in the chipset's core well. It ran on with its old timeout, and reset a guest that had started it again while the guest booted. The status that tells of a reboot by the watchdog stays |
| `slirp/0001` | libslirp: in restricted mode (`-netdev user,restrict=on`), the guest can answer a UDP forwarding rule (`hostfwd=udp:...`), to the host peer that last sent to it only; how the guest sees a peer does not depend on the one it answered before |
| `slirp/0002` | libslirp: a connection whose unix-socket peer has closed spins at full CPU once the guest sends to it, as with a unix socket forwarding rule (`hostfwd=unix:...`) whose client closed; libslirp now drops it with a reset, once the guest has all that the client sent |
| `slirp/0003` | libslirp: a client of a TCP forwarding rule that goes away in the middle of a large upload aborts QEMU (an assertion in `soread()`), when the send buffer to the guest is full and the guest's own data waits to be written; the guest now gets what libslirp can still read of what the client sent, then its end or a reset, and what the guest sends meanwhile is discarded |
| `slirp/0004` | libslirp: a guest forwarding rule (`guestfwd=tcp:...`) may name an address outside of the user network. The guest then reaches the rule there and nothing else at that address, as with a cloud's metadata address. See "Closing an address to the guest" |
| `slirp/0005` | libslirp: a guest's connection that is led to a unix socket whose listener hangs, with its queue full, stopped QEMU until the listener took it; the connection is now closed |

### Migrating vfio-user devices

- A machine with a `vfio-user-pci` device whose server does not support migration cannot be migrated or saved
  (`migrate`, `savevm`): QEMU refuses. QEMU 11.2.0 without these patches refuses it for every `vfio-user-pci` device. The
  CPR modes of migration (`cpr-reboot`, `cpr-transfer`, `cpr-exec`) are refused for all of them here too.
- With two or more such devices whose servers support migration, QEMU migrates the machine only if every one of the
  servers offers peer-to-peer migration (`VFIO_MIGRATION_P2P`) and takes the `RUNNING_P2P` state. That includes a
  physical function with its virtual functions. QEMU's description of the protocol lists the state as not used in
  vfio-user, so a server that keeps to it can be migrated only as the machine's single device.
- `data_fd` in the reply to a change of the migration state is to be -1. `0046` ignores any other value, but other
  QEMUs with the series may not.

## How the patches were written

Apart from `0036` to `0042`, which are other authors' patches from the QEMU list
(see "Patches from the QEMU list"), the patches were written with agent assistance. An AI agent did much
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
| `dl/` | Verified downloads: the QEMU tarball and signature, the ninja source, the dtc checkout, the libslirp tarball, the static libraries' tarballs, proxy-libintl's |
| `tools/` | ninja, bootstrapped from the pinned source, and `tools/meson`, a venv with the meson wheel QEMU bundles |
| `deps/<tag>/` | The static libraries, built and installed for this tag |
| `src/<tag>/` | The unpacked, patched source tree |
| `build/<tag>/` | The QEMU build tree |
| `out/<tag>/` | The install prefix, with `BUILD-RECORD`, `SMOKE` and `FUNCTIONAL` |
| `dist/` | The archives `make package` writes |
| `logs/`, `tmp/` | Step logs; scratch for signature checks, smoke tests, packaging, work trees and rebases |

The committed inputs are `manifest`, `keys/`, `patches/` (with `patches/slirp/`), `devices/` and
`firmware/`, whose files `prepare` adds to QEMU's `pc-bios/`.

`<tag>` is `<qemu version>-<input hash>`. The input hash is the first 12 hex digits
of the sha256 over the lines `<patch name> <patch sha256>` (in series order), then
`slirp/<patch name> <patch sha256>` for the libslirp series, then
`devices/<file> <sha256>` for each device set, then `firmware/<file> <sha256>` for each firmware
file added, then `libslirp <tarball sha256>`, then
`<library> <tarball sha256>` for each static library. `./build.sh tag` prints the current tag.
It is the same on every system, so the Linux and macOS archives of one commit share it.

## Build

```
make                  # prints help; builds nothing
make all              # fetch tools prepare deps configure build install smoke
make all JOBS=4       # default is -j8
make smoke            # rerun one step
make functional       # optional end-to-end tests, after a build
make package          # archives of the build and its source, in dist/
make container        # a container image of the archive in dist/
make check            # what CI runs, on this machine
make pin VERSION=11.2.1
```

The Makefile is a thin wrapper: each target but `container`, `lint`,
`test-scripts` and `check` runs the build.sh step of the same name.
`./build.sh` takes the same steps directly, several in order
(`./build.sh prepare configure build`). With no argument it prints usage and exits 2;
it never starts a build by default.

Build on glibc 2.34, the oldest C library a release supports: the binaries need the
C library they were linked against or a newer one, and `smoke` fails on a symbol newer than
`GLIBC_MAX`, so a build on a newer system may fail `smoke`, if a symbol needs a newer glibc.
Rocky Linux 9 or AlmaLinux 9 will do, or their container. The host needs a C and C++ toolchain
(C++ for ninja), Python 3.12 or newer with pip, setuptools and wheel, curl, git, gpg/gpgv, xz, bzip2,
patch, pkg-config, gperf (libseccomp) and binutils. No library's development files are needed:
every library but the C library is built from source (see below). `build.sh` takes the first of `python3`,
`python3.15` and down to `python3.12` that is new enough, or the one that `PYTHON` names. On Rocky Linux 9,
whose `python3` is 3.9:

```
dnf install --enablerepo=crb gcc gcc-c++ make python3.12 python3.12-pip python3.12-setuptools \
  python3.12-wheel git gnupg2 xz bzip2 patch pkgconf-pkg-config diffutils findutils binutils tar gperf
```

or, from this directory, in a container (CI pins the image by digest). dnf runs as root; the
build needs no root and runs as the owner of this directory, so the trees it writes are yours:

```
docker run --rm -v "$PWD:$PWD" -w "$PWD" rockylinux/rockylinux:9 sh -c \
  'dnf install -qy --enablerepo=crb gcc gcc-c++ make python3.12 python3.12-pip python3.12-setuptools \
     python3.12-wheel git gnupg2 xz bzip2 patch pkgconf-pkg-config diffutils findutils \
     binutils tar gperf || exit 1
   if [ "$(stat -c %u .)" = 0 ]; then TAR_OPTIONS=--no-same-owner make all
   else setpriv --reuid="$(stat -c %u .)" --regid="$(stat -c %g .)" --clear-groups env HOME=/tmp make all; fi'
```

Under rootful docker the directory is your uid's and the build drops to it; under a rootless
engine (podman, nerdctl) it is the container root's, which is you, and `TAR_OPTIONS=--no-same-owner`
stops tar giving an unpacked file its tarball's owner, a subordinate uid on the host.

A build tree takes about 3.6 GB (src 0.9, build 1.8, out 0.65, deps 0.07).

No meson or ninja is needed. Meson comes from the wheel bundled in the QEMU tarball,
and ninja is built from source.

The logic lives in a POSIX shell script, not in make. Every step is a sequential
check-then-act: verify a hash, verify a signature, refuse and clean up. Make's
timestamp model adds nothing here, because ninja already handles incremental
compilation. The Makefile has no dependencies between targets. Each step starts from a clean
directory, so a stale tree cannot be mistaken for a verified one.

### macOS

No macOS archive is published, CI does not build one, and as far as is known nobody has: expect to have to fix something.

The same steps are meant to build one on Apple silicon (`uname -m` names the archive, so an Intel
Mac builds `-macos-x86_64`). The host needs Xcode's command line
tools, Python 3.12 or newer, which the command line tools' own is not, and from Homebrew:

```
brew install pkgconf coreutils gnu-tar gpatch gnupg xz
```

`build.sh` uses `gtimeout`, `gtar` (for `package` and `worktree`) and `gpatch` from them, and
`shasum -a 256` for sha256. As on Linux, meson and ninja come from the QEMU tarball and the
pinned source, and every library but the system's is built from source.

On an Intel Mac, Homebrew lives in `/usr/local`, where the compiler and the linker look by default,
so a static `.a` of a library from there can be linked in without a word, and `otool`, which lists
only dynamic libraries, cannot see it. Build on Apple silicon, whose Homebrew is in
`/opt/homebrew`, or keep Homebrew's `/usr/local` out of those paths.

What differs on macOS:

- KVM, seccomp and vhost are Linux interfaces, so `--enable-kvm`, `--enable-seccomp`,
  `--enable-vhost-kernel` and `--enable-vhost-net` are left out, libseccomp is not built, and
  `-sandbox` is not available. The build is headless (`--disable-cocoa --disable-coreaudio`) and
  runs on TCG. HVF is not enabled, so no binary carries the hypervisor entitlement.
  QEMU's VFIO code is Linux's too, so the macOS binaries have no `vfio-user-pci`.
- macOS's C library has no gettext, so glib links in proxy-libintl, the libintl stub its own
  build falls back to (`PROXYINTL_*` in `manifest`, checked against glib's wrap).
- `MACOS_MIN` (13.0) is the deployment target of everything built. QEMU guards the newer macOS
  interfaces it uses, all of them in HVF, which is off, and glib needs 10.13, so nothing in the
  build asks for more. The floor is not proven yet: `smoke` checks that the binaries ask for no
  more than 13.0, and nothing runs them on 13.0 itself.
- `smoke` swaps the ELF checks for `otool`: each binary may link only `libSystem` and the
  system's `libresolv`, `libiconv`, `libobjc` and `libutil` from `/usr/lib`, and Apple's
  frameworks under `/System/Library/Frameworks`; no binary may need a macOS newer than
  `MACOS_MIN` (`minos` of `LC_BUILD_VERSION`); and on arm64 every binary must carry a valid code
  signature (`codesign -v`). It also fails if the build's or the libraries' logs hold ld's warning
  that an object or library was built for a newer macOS, which ld links with no more than that.
- Even headless, the binaries link Apple's AppKit and Foundation, among other frameworks: the
  static glib needs them. The list of allowed `/usr/lib` libraries is a first guess, and a system
  library it leaves out, such as `/usr/lib/libc++.1.dylib`, fails `smoke`; the first build may
  show one to add.

The binaries are signed ad hoc by the linker, which Apple silicon requires, and nothing else:
they are not signed with a Developer ID and not notarized, which needs an Apple Developer
account. A browser marks a download with the quarantine attribute, and tar passes it on to the
files it unpacks, so Gatekeeper refuses the binaries until it is removed from the unpacked tree:

```
xattr -dr com.apple.quarantine qemu-build-<tag>-macos-arm64
```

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
- libslirp: the release tarball's sha256 must equal `LIBSLIRP_SHA256`. Its contents
  equal the tree of `LIBSLIRP_COMMIT`, the commit of the release tag; that was checked
  when it was pinned. `prepare` also checks the version in its `meson.build`.
- The static libraries: each release tarball's sha256 must equal `<LIBRARY>_SHA256`. Each
  was checked against the digest or signature its project publishes when it was pinned.
- proxy-libintl (macOS only, fetched everywhere for the source archive): the sha256 must equal
  `PROXYINTL_SHA256`, which glib's `subprojects/proxy-libintl.wrap` pins too; meson checks the
  tarball against the wrap again when glib uses it.

### Configure flags

`--without-default-features` turns every auto-detected feature off, so the build does
not change when the host gains another `-devel` package. Everything needed is then
enabled explicitly, and a missing dependency fails configure instead of quietly
dropping the feature.

| Flag | Why |
|---|---|
| `--target-list=x86_64-softmmu,aarch64-softmmu,arm-softmmu` | x86_64 for the host VM; arm and aarch64 for the Aspeed BMC machines, such as `ast2600-evb` |
| `--disable-download` | No network after fetch (see above) |
| `--enable-kvm` | The x86_64 host VM runs under KVM on an x86_64 host |
| `--enable-tcg` | The Aspeed machines are emulated; it is also the fallback without `/dev/kvm` |
| `--enable-hmp` | The human monitor, which QMP's `human-monitor-command` needs too. 11.2.0 made it a feature, so `--without-default-features` leaves it out |
| `--enable-tests` | The qtests that `smoke` runs, a feature since 11.2.0 as well. Nothing of them is installed |
| `--enable-slirp` | User-mode networking for the BMC and for tests. Tap needs no library |
| `-Dforce_fallback_for=slirp -Dslirp:default_library=static` | libslirp from the pinned, patched release in `subprojects/slirp`, linked statically, even when the host has its own |
| `-Dslirp:version_suffix=-qemu-build` | libslirp's version string reads `4.9.8-qemu-build`, so it does not pass for the plain release |
| `--enable-seccomp` | `-sandbox on` for QEMUs that run untrusted firmware images |
| `--enable-vhost-kernel --enable-vhost-net` | vhost-net for tap NICs that carry traffic between nodes |
| `--enable-fdt=internal` | Device trees for `virt` and the Aspeed machines. The pinned dtc is built in, so the host needs no libfdt |
| `--enable-pixman` | Many display devices that machine types include by default depend on it. Without it, the stock device set shrinks |
| `--enable-tools` | `qemu-img` for flash and disk overlays, plus `qemu-nbd` and `qemu-storage-daemon` |
| `--enable-trace-backends=log` | Tracepoints via `-trace` / `-d trace:...`. This is the default, made explicit because tracepoint patches depend on it |
| `--enable-usb-redir` | `usb-redir`, the usbredir USB device, and the USB export patches that build on libusbredirparser. Configure fails if the library is missing, and `configure` checks the summary says `usb_redir: enabled` |
| `--enable-vvfat` | A directory as a small FAT disk (`file.driver=vvfat`), such as the seed that cloud-init reads from a disk labelled `CIDATA`, with no tool to make an image |
| `--disable-docs --disable-rust --disable-werror` | No sphinx, no pinned Rust toolchain, and a host gcc may be newer than the release |

These need no flag, because they are built in on Linux: the `vfio-user-pci` client,
the IPMI devices on x86_64 (`isa-ipmi-kcs`, `pci-ipmi-kcs`, `ipmi-bmc-extern`),
`usb-net`, `igb`, `pxb-pcie` and the PCIe switch ports. `smoke` checks that they are
present.

### Static libraries

`deps` builds the libraries QEMU needs from the release tarballs pinned in `manifest`
(`STATIC_DEPS`), static only and position-independent, into `deps/<tag>/`, and `configure`
links them in. pkg-config sees only that prefix (`PKG_CONFIG_LIBDIR`, with `--static`), so no
library comes from the host but the C library, and `configure` fails unless it found each one
at its pinned version. QEMU's `--static` is not used, as it links the C library statically too:
a static glibc cannot look up names reliably, and QEMU's system emulators are little tested on musl.

| Library | Version | Licence | In the binaries |
|---|---|---|---|
| glib | 2.90.3 | LGPL-2.1-or-later | yes |
| pixman | 0.46.4 | MIT | yes |
| zlib | 1.3.2 | Zlib | yes |
| libseccomp | 2.6.2 | LGPL-2.1-only | yes, on Linux; not built on macOS |
| usbredir (libusbredirparser) | 0.15.0 | LGPL-2.1-or-later | yes |
| libffi | 3.8.3 | MIT | no: glib needs it to build |
| pcre2 | 10.50 | BSD-3-Clause, with an exception for binaries | no: glib needs it to build |
| proxy-libintl | 0.5 | LGPL-2.0-or-later | on macOS only: glib's libintl |

glib is built with every optional feature off. usbredir's host library and test client need
libusb, and QEMU uses only the parser, so `deps` drops them from its build. Static linking takes
only the objects a binary uses, and QEMU uses neither GClosure's libffi marshaller nor GRegex:
`smoke` checks that no binary contains libffi or pcre2, so a release ships no licence of theirs.

### Device sets

Each `devices/<target>.mak` replaces QEMU's default device set for that target. `prepare`
copies it into the tree as `configs/devices/<target>/qemu-build.mak`, and configure
gets `--with-devices-<arch>=qemu-build`. No Kconfig is patched.

`devices/aarch64-softmmu.mak` includes the default set and adds `CONFIG_PCI_IPMI_KCS=y`.
In stock QEMU only x86 selects the IPMI devices, so without this file the aarch64
binary has none at all. With it, aarch64 gets `pci-ipmi-kcs`, `ipmi-bmc-extern` and
`ipmi-bmc-sim`. The ISA variants (`isa-ipmi-kcs`, `isa-ipmi-bt`) cannot be enabled:
aarch64 has no ISA bus, and minikconf rejects them ("contradiction between clauses").

### libslirp

User networking (`-netdev user`) comes from libslirp. QEMU takes the host's shared library
when there is one; this build always uses the pinned libslirp release instead, so that it
can carry patches and the binaries do not depend on the host's version. `prepare` unpacks
it into `subprojects/slirp`, replaces QEMU's `subprojects/slirp.wrap` (which names a git
revision to download) with one that names the pinned commit, and applies
`patches/slirp/series` with `patch -p1 --fuzz=0` inside it. `configure` fails unless
meson took libslirp from there and its version string carries the `-qemu-build` suffix,
and `smoke` fails if any binary loads a shared libslirp.

With `-netdev user,restrict=on`, `slirp/0001` lets the guest answer a UDP forwarding rule,
but only the host peer that last sent to the forwarded port: an earlier sender cannot be
answered, and with two UDP rules to the same guest port only one rule's peer can be. A rule
bound to `0.0.0.0` makes any sender on the network, spoofed ones included, the peer the guest
may answer, so bind UDP forwards to the loopback (`hostfwd=udp:127.0.0.1:...`).

#### Closing an address to the guest

A guest on `-netdev user` reaches what the host reaches. On a cloud instance that includes the
metadata address, `169.254.169.254`, and with it the instance's credentials. With `slirp/0004`,
a guest forwarding rule that names an address outside of the user network closes that address:
only its rules are left there.

To close it, name a port that nobody uses:

```
-netdev 'user,id=net0,guestfwd=tcp:169.254.169.254:9-cmd:false'
```

To put a service there, name its port and the unix socket that the service listens on. Each connection of the guest gets
its own connection to the socket, also when several are open at once. The socket need not be there when QEMU starts: while
nobody listens, or the service hangs with its queue full, the guest's connection is closed as soon as it is made.

```
-netdev 'user,id=net0,guestfwd=tcp:169.254.169.254:80-connect:/run/metadata.sock'
```

`cmd:` in place of `connect:` starts a command for each connection, with the connection as its stdin, stdout and stderr. It
fails under `-sandbox on,spawn=deny`.

- TCP to any other port of the address is reset, and UDP and ICMP echo are answered with an ICMP port
  unreachable, so a guest that asks at boot goes on at once. Nothing leaves the host, with or without
  `restrict=on`. The unused port of the first example takes a connection and closes it.
- `cmd:false` rather than a `null` character device: that never closes a connection, and only one
  network of a machine can have it on a given port.
- A character device in place of `cmd:` (`...:80-unix:/path`) is opened once, when QEMU starts, and all of the
  guest's connections share it with nothing to tell them apart, so it does not suit HTTP.
- Other addresses stay open, as they are without a rule. More `guestfwd=` options close more of them. A rule for an
  address of the user network closes nothing.
- Rules are IPv4 only. The IPv4-mapped IPv6 form of the address is closed with it, but a metadata address of
  IPv6's own, such as `fd00:ec2::254`, stays open: turn IPv6 off with `ipv6=off`.
- A DNS query to the user network's name server (`10.0.2.3`) still goes to the host's resolver, even one at the
  closed address.

A QEMU without the patch refuses the option and does not start: "Conflicting/invalid host:port in guest
forwarding rule". To ask beforehand, which exits with 0 if the QEMU has the patch and with 1 if not:

```
echo quit | qemu-system-x86_64 -M none -nodefaults -display none -monitor stdio \
  -netdev user,id=probe,guestfwd=tcp:169.254.169.254:9-cmd:false
```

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
configure line, the build time, the applied patches with their sha256 (QEMU's, then
libslirp's), every binary's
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

`out/<tag>/LICENSE.libslirp` holds libslirp's licence and the copyright notice of each of
its source files, since the binaries contain it. `LICENSE.<library>` holds the licence of
each static library the binaries contain.

### Smoke test

`./build.sh smoke` writes `out/<tag>/SMOKE`, with one `ok`/`FAIL` line per check. The
details go to `logs/smoke-<tag>.log`. It checks:

- each `qemu-system-*` binary and `qemu-img` reports the pinned version;
- no binary loads a shared libslirp (`ldd`, which must list each binary's libraries);
- no binary needs a shared library but the C library's (`libc`, `libm` and the loader), nor a
  C library symbol version newer than `GLIBC_MAX` (2.34);
- no binary contains libffi or pcre2 (see "Static libraries");
- the devices and machines listed above are present, including the aarch64 IPMI devices;
- aarch64 `virt` starts with `ipmi-bmc-extern` (on a null chardev) and `pci-ipmi-kcs`;
- `ast2600-evb` with no image starts and runs (QMP `query-status` is `running`,
  and `info registers` answers);
- `usb-redir` is present on all three targets, `aspeed.udc-gadget` on arm, and
  `ast2600-evb` runs with a `usb-redir` on EHCI1 and the UDC gadget on EHCI2;
- x86_64 OVMF on q35 with a virtio-net NIC, a virtio-rng device, and IPv4 and IPv6
  PXE turned off reaches HTTP boot (`>>Start HTTP Boot over IPv4` on serial);
- QEMU's own qtests `aspeed_gpio-test`, `aspeed_smc-test` and `aspeed_lpc-test` (arm; the last is added
  by the KCS patch and extended by the snoop and BT patches), `ipmi-kcs-test` (x86_64), `pcie-placeholder-test` (x86_64, added by the
  PCIe placeholder patch), `xio3130-test` (x86_64, added by the switch-port link patch),
  `pcie-sriov-test` (x86_64, added by the SR-IOV load patch), `vfio-user-test` (x86_64 on Linux,
  added by the vfio-user patches, with a small server of its own),
  `smbios-ep-test` (x86_64 and aarch64, added by the SMBIOS entry-point version patch),
  `smbios-ipmi-test` (x86_64 and aarch64, added by the SMBIOS IPMI record patch),
  `usb-net-test` (arm, added by the high-speed usb-net patch), `aspeed-udc-test`,
  `aspeed-udc-mmio-test` and `aspeed-udc-dma-test` (arm, added with the fixes to the UDC
  model), `usb-export-test` (arm, added by the USB export patches), `aspeed-vhub-test` (arm,
  added by the virtual hub patch), `aspeed-pcie-intx-test` (arm, added by the PCIe root
  complex interrupt patch), `aspeed-emmc-test` (arm, added by the eMMC patch),
  `aspeed-ftgmac100-test` (arm, added by the FTGMAC100 patches), `aspeed-i2c-extern-test` (arm,
  added by the I2C target patch), `aspeed-i2c-extern-controller-test` (arm, added by the I2C
  controller patch), `aspeed-flash-drive-test` (arm, added by the flash drive unit patch),
  `aspeed-boot-flash-test` (arm, added by the patches for writes to a write-protected flash chip and for code that runs
  from a device),
  `aspeed-secondary-start-test` (arm, added by the AST2600 start, `SEV` and TLB flush patches),
  `aspeed-espi-extern-test` (arm, added by the eSPI patches),
  `aspeed-ssi-extern-test` (arm, added by the SPI device patch),
  `at24c-eeprom-test` (arm, added by the EEPROM address patch), `aspeed_pwm-test` (arm, added by the
  fan patch) and `mlxbf-tmfifo-test` (aarch64, added by the TmFifo patch);
- QEMU's own qtest `tco-test` (x86_64), extended by the watchdog reset patch;
- `guestfwd-connect-test` (x86_64, added by the patch for `connect:`);
- libslirp's `restrictedudptest`, `hostfwdeoftest` and `guestfwdoutsidetest`, added by the libslirp
  patches `slirp/0001`, `slirp/0002` and `slirp/0004`; `slirp/0003` adds two cases to the second. They
  drive libslirp through its API, with no QEMU.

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

A libslirp patch works the same way. `./build.sh worktree` also prints `tmp/work-<tag>-slirp`,
the pinned libslirp release with `patches/slirp/series` applied as commits. Commit there,
write the patch to `patches/slirp/` with the same `git format-patch` line, and add its name to
`patches/slirp/series`. A test for it goes into libslirp's `test/` and its `meson.build`, and
into `smoke`. To move to another libslirp release, set the `LIBSLIRP_*` lines in `manifest`
from the release page (its tarball and the commit of its tag), check that the tarball holds
exactly that commit's tree, and run `./build.sh fetch worktree` to replay the series on it.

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
   A patch that went upstream stays in the series until the rebase has started, as later patches may need it on the old
   release. Drop it there, with `git rebase --skip` where it conflicts or with `git rebase --edit-todo`. Then remove it
   from `patches/series` and `patches/`, and run `rebase-export`, which matches the commits to the series by their order.
   A clean rebase does not show that a patch is still needed: read what the new release changed in the files it touches.
3. Paste the lines from `pin` into `manifest`, then run `./build.sh prepare`. If it
   reports that the dtc wrap moved, update `DTC_COMMIT`. If it reports a missing
   meson wheel, set `MESON_WHEEL` and `MESON_WHEEL_SHA256` from
   `src/<tag>/qemu-<v>/python/wheels/`. For example, 11.2.0 bundles meson 1.12.0.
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

## Container image

`ghcr.io/sineferro/qemu-build:<release>`, for amd64 and arm64, holds a release's archive unchanged in
`/opt/qemu`, with its `bin` on `PATH`. It is meant as a base, so it sets no entry point:

```
FROM ghcr.io/sineferro/qemu-build:<release>
```

To try it, `ghcr.io/sineferro/qemu-build:latest` is the latest release; a base that must not change under you names a
release, or better its digest. The base is Debian 13 slim. Alpine will not do, because the binaries need glibc. For KVM,
run with `--device /dev/kvm`.

`make container` builds the image for this machine from the archive `make package` left in `dist/`, and pushes
nothing. `ENGINE=nerdctl` replaces docker, and `TAG=<tag>` names an archive of another build.

The source of each image is the `-source` archive of the
[release](https://github.com/sineferro/qemu-build/releases) it is tagged with.

## Continuous integration

The workflow `ci` runs on every pull request, at each push to it, and once for each commit that `main` gets. Its last job,
also `ci`, judges the others and is the one check that branch protection requires. `make check` runs on your machine what
`ci` runs on one of its own.

- `lint`: shellcheck, the tests of `scripts/`, the Python script's syntax, and that both patch queues are complete and
  replay with `git am`. It also says whether the change needs a build. A pull request needs none if it changes only
  documentation or what publishes a release; `scripts/needs-build.sh` has the list, and any other file needs one. Then the
  jobs below are skipped, and `ci` says that QEMU was not built. A commit on `main` is always built.
- `functional / build`, on x86_64 and on aarch64: the whole build in a Rocky Linux 9 container (glibc 2.34), then `smoke`,
  `functional` and `package`. Only downloads are cached, and `fetch` verifies those again. The archives of a commit on
  `main` are kept for 90 days, for a release.
- `functional / release`, on both: the packed release, unpacked and run by `scripts/release-check.sh` on
  Ubuntu 22.04 and Debian 13, with nothing added to their images: the release holds the binaries
  the build installs, each starts, `ast2600-evb` and `virt` run (one sandboxed, with user
  networking and `usb-redir`), and `qemu-img` writes a compressed image. Those images carry their
  own base libraries (zlib, libseccomp, libgcc_s, libstdc++), so it is `smoke`'s check that no
  binary needs a shared library but the C library's that shows a release needs nothing else.
  The script needs a POSIX shell and `diff`, which those images have; the bare Rocky Linux 9
  image has no `diff` until `diffutils` is installed. The container image of the archive is built and checked by the
  same script, and not pushed.
- `integration`: the projects that run on this QEMU, each in its latest release, on the QEMU that this run built. It
  is a part of the run on a pull request, and a workflow of its own on `main`, which starts once `ci` has passed
  there. `scripts/check-tyto.sh` runs journeys of tyto's: a host in a virtual machine, and management controllers from
  their public firmware. `scripts/check-parliament.sh` builds parliament's images on this one and runs their check,
  which boots machines in a lab. libhootl's `make e2e` runs its tests against this QEMU, ipmitool and net-snmp. A change
  may break one on purpose, so `ci` does not judge it. Where one is red, say in the pull request what the next release of
  that project must change.

Two workflows publish:

- `release`: on a pushed tag `<qemu version>-sineferro-<n>`, a draft release with the Linux and source archives that `ci`
  built and tested on that commit, their checksums and a build provenance attestation. It builds nothing, and refuses a tag
  that is not on `main` or whose commit has not passed `ci` there. So wait for `ci` on `main` before you push the tag; if
  you did not, run the workflow again once `ci` has passed. The attestation names the run of `release`, whose summary names
  the run of `ci` that built the archives.
- `container`: when a release is published, the image of its archives, pushed to
  ghcr.io under the release's tag, with a build provenance attestation, which GitHub keeps. Then it puts `latest`
  on the same digest, if GitHub calls that release the latest: so not for a repair of an older line, which is
  published with "Set as the latest release" cleared. A release's image is pushed once. Run the workflow by hand, on
  `main`, for a release that has none, or whose run failed: an image that is there is left as it is, and only what
  is missing is done. `scripts/image-names.sh` decides that. Nothing else pushes an image.

None of it needs `/dev/kvm`: the firmware check falls back to TCG without it.

## Licence

This repository's own scripts and patches are licensed under GPL-2.0, to match QEMU,
which is GPL-2.0 as a whole. `LICENSE` holds the text, copied unchanged from `COPYING`
in the pinned QEMU tarball. `build.sh`, the `Makefile`, `manifest`, `devices/` and
`scripts/` are GPL-2.0-only and carry an `SPDX-License-Identifier` line.

The patches in `patches/` change QEMU and carry QEMU's licensing. Each new file states its
own licence (GPL-2.0-or-later, as QEMU asks of new files). A change to an existing QEMU file
keeps that file's licence; `hw/usb/dev-network.c`, which `0003` and `0004` change, is under
the MIT licence in its header, and those hunks stay MIT. `keys/qemu-release.asc` is the QEMU
release manager's public key as published on qemu.org.

The patches in `patches/slirp/` change libslirp and carry its licensing: a changed file keeps
the licence in its header, and a new file states its own (BSD-3-Clause, like libslirp's tests).

`firmware/edk2-i386-vars.fd.bz2` is copied unchanged from the QEMU 11.1.4 tarball. It is the empty variable store that an
edk2 build makes, under edk2's licence (BSD-2-Clause-Patent).

Nothing here relicenses anything fetched or bundled. QEMU's own files under BSD, MIT or
LGPL terms, the edk2/OVMF firmware (BSD-2-Clause-Patent), dtc (GPL-2.0 or BSD-2-Clause),
libslirp (BSD-3-Clause, with some files under MIT), the static libraries (see "Static
libraries"), ninja (Apache-2.0), meson (Apache-2.0) and the other firmware sources keep their
own licences.

The patches from the QEMU list (`0036` to `0042`) keep their author and their trailers; a note on where they were posted
is added below them. A backport also keeps its `cherry picked from` line. There is none at present.

## Licensing of the built binaries and source offer

QEMU is licensed under GPL-2.0 as a whole, with parts under GPL-2.0-or-later,
LGPL-2.1 and BSD. Other components carry their own licences:

- libfdt, from dtc: GPL-2.0 or BSD-2-Clause; `LICENSE.libfdt` holds the latter and the notices;
- libslirp: BSD-3-Clause, with some files under MIT; `LICENSE.libslirp` holds the notices;
- glib, usbredir's parser (LGPL-2.1-or-later), libseccomp (LGPL-2.1-only, Linux),
  proxy-libintl (LGPL-2.0-or-later, macOS), pixman (MIT) and zlib (Zlib), linked statically;
  `LICENSE.<library>` holds each licence. The LGPL lets a GPL-2.0 program link them statically
  when the recipient can relink it with a changed library: the source archive below is the complete corresponding source of the whole, every
  library's tarball included, and rebuilds the binaries;
- the bundled edk2 firmware: BSD-2-Clause-Patent plus the licences in
  `share/qemu/edk2-licenses.txt`;
- the other firmware blobs (SeaBIOS, iPXE and so on): their sources are under
  `roms/` in the same tarball.

### Distributing a build

Before you pass any binary from `out/` to somebody else, provide the complete corresponding
source with it, under GPL-2.0 section 3. `make package` writes both, and they belong together
(section 3(a)):

- `qemu-build-<tag>-linux-x86_64.tar.xz` (or `-linux-aarch64`, `-macos-arm64`): the installed tree,
  with `LICENSE`, `LICENSE.libslirp`, `LICENSE.<library>`, `BUILD-RECORD` and `SMOKE`.
  It runs from wherever it is unpacked. It leaves out `share/qemu/firmware/`, whose
  descriptors name absolute paths.
- `qemu-build-<tag>-source.tar.xz`: this repository at the commit that was built, with the
  QEMU tarball and its signature, the dtc source, the libslirp tarball, the static libraries'
  tarballs, the proxy-libintl tarball and the ninja source in `dl/`. It is the same for every
  system's archive of a commit. Its `./build.sh all` rebuilds the binaries with no
  network, on a host set up as in "Build".
- `SHA256SUMS`.

The binaries carry every library but the C library, so a release runs on any Linux of its architecture
with glibc 2.34 or newer (RHEL 9 and its rebuilds, Ubuntu 22.04, Debian 12 and later) and
needs nothing installed.

## Patches from the QEMU list

`0036` to `0042` are patches from the qemu-devel list that no release has yet. They are
as their authors posted them, but for what a note in `0041` and `0042` names, and each names its mail:

- `0036` is "vfio-user: Do not delete the subregion" by Akihiko Odaki, of October 2025.
- `0037` to `0042` are patches 3 to 8 of "[PATCH v2 0/8] vfio-user: live migration support" by Hugo Komatsu,
  of September 2026. Patches 1 and 2 change QEMU's documentation only, which is not built here, and are left
  out; they describe the messages that a server has to answer. The messages may still change before QEMU
  takes them, so a server written for this build may need a change later.

11.2.0 refuses to migrate a vfio-user device at all, in any mode. `0042` takes that out, and `0048` keeps it for the
CPR modes, which the series does not support. Drop these patches when a release has them. `0043` to `0046` and `0048` are not
from the list; `0046` changes what `0040` and `0041` add, so it goes when they do, unless the release still needs it.

## Moving from 11.1

- The build needs Python 3.12 or newer, as QEMU 11.2 and its meson do. A release needs no Python to run.
- `pcie-root-port` takes `speed` and `width` in 11.2.0, and no longer `x-speed` and `x-width`. `0049` keeps the old names
  working here, but not in other builds of 11.2.0. The switch ports of `0007` (`x3130-upstream`, `xio3130-downstream`) keep the `x-` names.
- 11.2.0 has no 32-bit edk2 firmware: `edk2-arm-code.fd`, `edk2-i386-code.fd` and `edk2-i386-secure-code.fd` are gone, and
  `edk2-arm-vars.fd` is now `edk2-aarch64-vars.fd`. `edk2-i386-vars.fd` stays, by `0047`.
- The backports from 11.2.0 are gone: the SR-IOV reset overflow and the ASPEED UDC. So is the patch for SDMA over a buffer
  boundary, as 11.2.0 has a fix of its own. 11.2.0 also wakes a core from `WFE` at once, as the `SEV` patch did; what is
  left of that, `0033`, corrects 11.2.0's fix.
