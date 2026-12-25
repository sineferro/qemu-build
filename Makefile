# SPDX-License-Identifier: GPL-2.0-only
# Thin wrapper over build.sh, which does the work, but for the container image; see README.md.
# make with no target prints help and builds nothing.

STEPS = fetch tools prepare deps configure build install smoke functional package all clean tag worktree
VERSIONED = pin rebase rebase-export
# The container engine: docker or nerdctl.
ENGINE = docker
IMAGE = ghcr.io/sineferro/qemu-build
TAG = $(shell ./build.sh tag)

.PHONY: help $(STEPS) $(VERSIONED) container

help:
	@echo "usage: make <step> [JOBS=n]"
	@echo "  steps: $(STEPS)"
	@echo "  all = fetch tools prepare deps configure build install smoke"
	@echo "  functional: optional end-to-end tests after install (README.md)"
	@echo "  package: archives of the build and of its source, in dist/"
	@echo "  container: a local image of the archive in dist/, after package [ENGINE=docker] [IMAGE=name] [TAG=tag]"
	@echo "usage: make pin|rebase|rebase-export VERSION=<version>"

$(STEPS):
	JOBS='$(JOBS)' ./build.sh $@

$(VERSIONED):
	@test -n '$(VERSION)' || { echo "make $@: VERSION=<version> is required" >&2; exit 2; }
	./build.sh $@ '$(VERSION)'

container:
	$(ENGINE) build --build-arg TAG='$(TAG)' -t '$(IMAGE):$(TAG)' .
