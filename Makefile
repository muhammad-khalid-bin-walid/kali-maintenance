#!/usr/bin/make -f
# Kali Maintenance — Build, Test, Lint, Deploy, Package
# Phases 20, 29, 30

PACKAGE    := kali-maintenance
VERSION    := $(shell cat VERSION 2>/dev/null || echo "1.0.0")
DEB_NAME   := $(PACKAGE)_$(VERSION)_all.deb
DESTDIR    ?= /opt/$(PACKAGE)

# Colors
GREEN  := \033[32m
YELLOW := \033[33m
CYAN   := \033[36m
RESET  := \033[0m

.PHONY: all build install deploy verify test lint clean dist help ci release fmt check sbom precommit fix

all: lint test build

# ── Build .deb package (Phase 20) ──────────────────────────────────────
build:
	@printf "${CYAN}→ Building .deb package...${RESET}\n"
	dpkg-buildpackage -b -us -uc
	mv ../$(DEB_NAME) ./
	@printf "${GREEN}✓ Package built: $(DEB_NAME)${RESET}\n"

# ── Install files directly ─────────────────────────────────────────────
install:
	@printf "${CYAN}→ Installing to $(DESTDIR)...${RESET}\n"
	install -D -m 755 src/kali-maintenance.sh $(DESTDIR)/src/kali-maintenance.sh
	install -D -m 644 systemd/kali-maintenance.service /lib/systemd/system/
	install -D -m 644 systemd/kali-maintenance.timer    /lib/systemd/system/
	install -D -m 644 etc/kali-maintenance/config       /etc/kali-maintenance/config
	install -D -m 644 debian/kali-maintenance.logrotate /etc/logrotate.d/kali-maintenance
	install -D -m 644 docs/help.txt                     $(DESTDIR)/docs/help.txt
	install -D -m 644 contrib/man/kali-maintenance.1    /usr/share/man/man1/kali-maintenance.1
	install -D -m 644 contrib/completion/bash/kali-maintenance \
		/etc/bash_completion.d/kali-maintenance
	install -d /var/log/$(PACKAGE)
	install -d $(DESTDIR)/hooks/pre-maintenance.d
	install -d $(DESTDIR)/hooks/post-maintenance.d
	install -m 755 hooks/pre-maintenance.d/*.sh  $(DESTDIR)/hooks/pre-maintenance.d/ 2>/dev/null || true
	install -m 755 hooks/post-maintenance.d/*.sh $(DESTDIR)/hooks/post-maintenance.d/ 2>/dev/null || true
	install -D -m 644 contrib/desktop/kali-maintenance.desktop \
		/usr/share/applications/kali-maintenance.desktop
	install -D -m 644 apparmor/kali-maintenance \
		/etc/apparmor.d/opt.kali-maintenance.src.kali-maintenance.sh 2>/dev/null || true
	@printf "${GREEN}✓ Installed successfully${RESET}\n"

# ── Generate deployment config (Phase 29) ──────────────────────────────
deploy:
	@printf "${CYAN}→ Generating deployment config for $(shell hostname)...${RESET}\n"
	@mkdir -p $(DESTDIR)/etc
	sed -e 's|{{LOG_DIR}}|$(LOG_DIR)|g' \
	    -e 's|{{MEM_THRESHOLD}}|$(MEM_THRESHOLD)|g' \
	    etc/kali-maintenance/config > $(DESTDIR)/etc/kali-maintenance/config
	@printf "${GREEN}✓ Config generated at $(DESTDIR)/etc/kali-maintenance/config${RESET}\n"

# ── Lint with ShellCheck ───────────────────────────────────────────────
lint:
	@printf "${CYAN}→ Running ShellCheck...${RESET}\n"
	shellcheck -s bash src/kali-maintenance.sh
	shellcheck -s bash debian/postinst debian/prerm debian/postrm
	shellcheck -s bash hooks/pre-maintenance.d/*.sh 2>/dev/null || true
	shellcheck -s bash hooks/post-maintenance.d/*.sh 2>/dev/null || true
	@printf "${GREEN}✓ Lint passed${RESET}\n"

# ── Run Bats tests ─────────────────────────────────────────────────────
test:
	@printf "${CYAN}→ Running Bats tests...${RESET}\n"
	bats tests/
	@printf "${GREEN}✓ Tests passed${RESET}\n"

# ── Verify .deb with lintian (Phase 30) ────────────────────────────────
verify:
	@printf "${CYAN}→ Verifying package with lintian...${RESET}\n"
	lintian --info --display-info $(DEB_NAME)
	dpkg-deb --info $(DEB_NAME)
	dpkg-deb --contents $(DEB_NAME) | head -25
	@printf "${GREEN}✓ Verification complete${RESET}\n"

# ── Build source tarball ───────────────────────────────────────────────
dist:
	@printf "${CYAN}→ Building source tarball...${RESET}\n"
	tar -czf ../$(PACKAGE)-$(VERSION).tar.gz \
	    --transform 's,^,$(PACKAGE)-$(VERSION)/,' \
	    --exclude='.git' \
	    --exclude='*.deb' \
	    --exclude='$(PACKAGE)_*' \
	    -C .. $(PACKAGE)
	@printf "${GREEN}✓ Tarball: ../$(PACKAGE)-$(VERSION).tar.gz${RESET}\n"

# ── Clean artifacts ────────────────────────────────────────────────────
clean:
	@printf "${CYAN}→ Cleaning...${RESET}\n"
	rm -f *.deb
	rm -rf debian/.debhelper
	rm -rf debian/$(PACKAGE)
	rm -rf debian/debhelper-build-stamp
	rm -rf debian/files
	rm -rf tests/results
	@printf "${GREEN}✓ Clean complete${RESET}\n"

# ── Format (ShellCheck auto-fix) ──────────────────────────────────────
fmt:
	@printf "${CYAN}→ Formatting scripts...${RESET}\n"
	shfmt -w -i 4 -ci -bn src/kali-maintenance.sh 2>/dev/null || \
	    printf "${YELLOW}⚠ shfmt not installed — install with: go install mvdan.cc/sh/v3/cmd/shfmt@latest${RESET}\n"

# ── Fix common syntax issues ──────────────────────────────────────────
fix:
	@printf "${CYAN}→ Fixing common syntax issues...${RESET}\n"
	@printf "${YELLOW}⚠ This target applies known fixes to the script${RESET}\n"
	@printf "${CYAN}→ Fixing array declarations...${RESET}\n"
	sed -i 's/local snapshots()/local -a snapshots=()/g' src/kali-maintenance.sh
	@printf "${CYAN}→ Fixing array comparisons...${RESET}\n"
	sed -i 's/if \[\[ -n "\$snapshots" \]\]/if [[ ${#snapshots[@]} -gt 0 ]]/g' src/kali-maintenance.sh
	@printf "${CYAN}→ Fixing pipeline loops...${RESET}\n"
	sed -i 's/ls -t "\${snapshots\[@\]}" | while read -r snap; do/for snap in "${snapshots[@]}"; do/g' src/kali-maintenance.sh
	@printf "${GREEN}✓ Common syntax issues fixed${RESET}\n"

# ── Pre-commit hooks setup ─────────────────────────────────────────────
precommit:
	@printf "${CYAN}→ Installing pre-commit hooks...${RESET}\n"
	pre-commit install 2>/dev/null || \
	    printf "${YELLOW}⚠ pre-commit not installed — install with: pip install pre-commit${RESET}\n"

# ── CI (runs full pipeline like CI) ────────────────────────────────────
ci: lint test build verify

# ── Release (tag-based) ────────────────────────────────────────────────
release:
	@printf "${CYAN}→ Creating release v$(VERSION)...${RESET}\n"
	git tag -a "v$(VERSION)" -m "Release v$(VERSION)"
	git push origin "v$(VERSION)"
	@printf "${GREEN}✓ Tag v$(VERSION) pushed — GitHub Actions will build the release${RESET}\n"

# ── Software Bill of Materials ─────────────────────────────────────────
sbom:
	@printf "${CYAN}→ Generating SBOM...${RESET}\n"
	@printf '{\n  "bomFormat": "CycloneDX",\n  "specVersion": "1.5",\n  "version": 1,\n  "metadata": {\n    "component": {\n      "name": "kali-maintenance",\n      "version": "%s",\n      "type": "application"\n    }\n  },\n  "components": [\n    {"name": "bash", "version": ">=4.4", "type": "runtime"},\n    {"name": "apt", "version": ">=2.0", "type": "runtime"},\n    {"name": "systemd", "version": ">=240", "type": "runtime"},\n    {"name": "curl", "version": ">=7.0", "type": "runtime"},\n    {"name": "apt-clone", "version": ">=0.4", "type": "runtime"},\n    {"name": "procps", "version": "*", "type": "runtime"},\n    {"name": "bc", "version": "*", "type": "runtime"}\n  ]\n}\n' "$(VERSION)" > ../$(PACKAGE)-$(VERSION).sbom
	@printf "${GREEN}✓ SBOM: ../$(PACKAGE)-$(VERSION).sbom${RESET}\n"

# ── Check (quick validation) ──────────────────────────────────────────
check:
	@printf "${CYAN}→ Running quick checks...${RESET}\n"
	@for f in src/kali-maintenance.sh hooks/*.d/*.sh debian/postinst debian/prerm debian/postrm; do \
	    [ -f "$$f" ] || continue; \
	    shellcheck -s bash "$$f" || { printf "${RED}✗ ShellCheck failed: $$f${RESET}\n"; exit 1; } \
	done
	@printf "${GREEN}✓ Quick checks passed${RESET}\n"

# ── Help ───────────────────────────────────────────────────────────────
help:
	@printf "${CYAN}Kali Maintenance — Build System${RESET}\n"
	@printf "${CYAN}──────────────────────────────${RESET}\n"
	@printf "  make fix        — Fix common syntax issues\n"
	@printf "  make lint        — Run ShellCheck on all scripts\n"
	@printf "  make fmt         — Auto-format with shfmt\n"
	@printf "  make test        — Run Bats test suite\n"
	@printf "  make build       — Build .deb package\n"
	@printf "  make verify      — Lintian check on .deb\n"
	@printf "  make install     — Direct install to system\n"
	@printf "  make deploy      — Generate deployment config\n"
	@printf "  make dist        — Create source tarball\n"
	@printf "  make sbom        — Generate CycloneDX SBOM\n"
	@printf "  make ci          — Full CI: lint → test → build → verify\n"
	@printf "  make release     — Tag and push release\n"
	@printf "  make check       — Quick validation (shellcheck only)\n"
	@printf "  make precommit   — Install pre-commit hooks\n"
	@printf "  make clean       — Remove build artifacts\n"
	@printf "  make all         — lint + test + build\n"
