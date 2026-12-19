# SPDX-License-Identifier: GPL-2.0-only
# aarch64 device set: QEMU's default plus host-side IPMI on PCI.
# Only x86 selects the IPMI devices in Kconfig. The ISA variants cannot be
# enabled here: aarch64 has no ISA bus, and minikconf rejects them.
include default.mak
CONFIG_PCI_IPMI_KCS=y
