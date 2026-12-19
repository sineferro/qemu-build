# Security

## Reporting

Report a vulnerability privately, through GitHub's private vulnerability reporting: "Report a vulnerability" on the
repository's Security tab. Please do not open a public issue for one.

A vulnerability in QEMU itself goes to the QEMU project: see https://www.qemu.org/contribute/security-process/. If you
cannot tell whether a patch here causes it, report it here.

## Supported versions

Only the latest release is supported. A fix goes into the next release.

## Scope

These are vulnerabilities here:

- An input that is built without matching its pin in `manifest`, or a signature check that can be passed without the
  release manager's key.
- A patch in `patches/` that lets a guest, or a usbredir or I2C peer, crash or take over the QEMU process that runs it.

The builds are for lab and CI use.
