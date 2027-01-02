# SPDX-License-Identifier: GPL-2.0-only
# Thin wrapper over build.sh, which does the work, but for the container image; see README.md.
# make with no target prints help and builds nothing.

STEPS = fetch tools prepare deps configure build install smoke functional package all clean tag worktree
VERSIONED = pin rebase rebase-export
# The container engine: docker or nerdctl.
ENGINE = docker
IMAGE = ghcr.io/sineferro/qemu-build
TAG = $(shell ./build.sh tag)

# What check runs, in this order, and what the workflow ci runs beside that. scripts/test-check.sh holds the two together.
CHECK = lint test-scripts fetch worktree all functional package
NOT_CHECKED = container

.PHONY: help $(STEPS) $(VERSIONED) container lint test-scripts check

help:
	@echo "usage: make <step> [JOBS=n]"
	@echo "  steps: $(STEPS)"
	@echo "  all = fetch tools prepare deps configure build install smoke"
	@echo "  functional: optional end-to-end tests after install (README.md)"
	@echo "  package: archives of the build and of its source, in dist/"
	@echo "  container: a local image of the archive in dist/, after package [ENGINE=docker] [IMAGE=name] [TAG=tag]"
	@echo "  lint: shellcheck, and that each series lists every patch"
	@echo "  test-scripts: the tests of scripts/"
	@echo "  check: what CI runs, on this machine: $(CHECK)"
	@echo "usage: make pin|rebase|rebase-export VERSION=<version>"

$(STEPS):
	JOBS='$(JOBS)' ./build.sh $@

$(VERSIONED):
	@test -n '$(VERSION)' || { echo "make $@: VERSION=<version> is required" >&2; exit 2; }
	./build.sh $@ '$(VERSION)'

container:
	$(ENGINE) build --build-arg TAG='$(TAG)' -t '$(IMAGE):$(TAG)' .

lint:
	shellcheck -x build.sh scripts/*.sh
	python3 -I -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' scripts/edk2-modules.py
	@for d in patches patches/slirp; do \
		listed=$$(sed '/^#/d;/^$$/d' $$d/series | sort); \
		there=$$(cd $$d && ls -- *.patch | sort); \
		[ "$$listed" = "$$there" ] || { echo "$$d/series does not list the patches that are in $$d" >&2; exit 1; }; \
	done

test-scripts:
	@for t in scripts/test-*.sh; do echo "$$t"; "$$t" || exit 1; done

check:
	@for t in $(CHECK); do $(MAKE) --no-print-directory "$$t" || exit 1; done
	@echo "check: passed. CI also builds on the other architecture, runs the archives on other systems and in the"
	@echo "container image, and tries tyto, parliament and libhootl on them (scripts/check-tyto.sh, check-parliament.sh, e2e)."
