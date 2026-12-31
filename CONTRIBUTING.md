# Contributing

Open an issue before a large change. `README.md` describes how to add a patch and how to move to a new QEMU release.

- A patch is small, does one thing, and says in its message what the release cannot do without it. It comes with a qtest
  that fails without it.
- A patch's message says what the hardware or the standard does and what QEMU does instead. It names no firmware that
  is not public, nor says that one showed the gap.
- A fix that upstream QEMU would take belongs there first, if it meets QEMU's contribution policy (see `README.md`).
  Backports keep the upstream author, trailers and commit hash.
- Tests use generic QEMU machines and publicly released firmware only, such as OpenBMC images, fetched by hash. Firmware
  images are not committed, except the empty variable store in `firmware/`, which QEMU 11.2.0 lacks (see `README.md`).
- `make check` passes before you open a pull request. Beside what the build needs it takes shellcheck and jq. The build is
  tried on glibc 2.34: in the Rocky Linux 9 container (see `README.md`, "Build") `make all functional package` will do, and
  `make lint test-scripts fetch worktree` runs outside of it.

Contributions are under the licence of the files they change: GPL-2.0-only for this repository's own files, and QEMU's
licensing for the patches.
