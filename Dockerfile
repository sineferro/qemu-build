# SPDX-License-Identifier: GPL-2.0-only
# A base image holding a packed release, unchanged, in /opt/qemu: see README.md, "Container image".
# The binaries need glibc, so a musl system such as Alpine cannot run them.
# TAG is the release's tag as ./build.sh tag prints it; dist/ holds its archives.
ARG TAG

# ADD unpacks the archive, so no command runs and either architecture builds on the other.
FROM scratch AS release-amd64
ARG TAG
ADD dist/qemu-build-${TAG}-linux-x86_64.tar.xz /

FROM scratch AS release-arm64
ARG TAG
ADD dist/qemu-build-${TAG}-linux-aarch64.tar.xz /

FROM release-${TARGETARCH} AS release

FROM docker.io/library/debian:13-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
ARG TAG
LABEL org.opencontainers.image.title="qemu-build" \
      org.opencontainers.image.description="QEMU for emulating servers and their management controllers" \
      org.opencontainers.image.version="${TAG}" \
      org.opencontainers.image.source="https://github.com/sineferro/qemu-build" \
      org.opencontainers.image.url="https://github.com/sineferro/qemu-build/releases"
COPY --from=release /qemu-build-${TAG}-linux-*/ /opt/qemu/
ENV PATH="/opt/qemu/bin:${PATH}"
