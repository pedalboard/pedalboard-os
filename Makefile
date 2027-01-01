.PHONY: build build-mod-host install uninstall enable disable status help deps dev dev-down e2e test curate harden

.DEFAULT_GOAL := help

SERVICES = pedalboard-jack pedalboard-modhost pedalboard-bridge
CONFIG_DIR = /etc/pedalboard

GITHUB_ORG     = pedalboard
OS_REPO        = pedalboard-os
BRIDGE_REPO    = pedalboard-bridge
CONTAINER     ?= $(shell command -v podman || command -v docker)

# ─── CM5 targets ───

deps: ## Install all audio dependencies (JACK, plugins, AIDA-X, MOD UI)
	sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
	sudo DEBIAN_FRONTEND=noninteractive apt-get remove -y -qq pulseaudio pulseaudio-utils 2>/dev/null || true
	sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq jackd2 liblilv-dev libjack-jackd2-dev lilv-utils
	@echo "Installing LV2 plugins (curated for guitar pedalboard)..."
	sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq calf-plugins guitarix-lv2 x42-plugins
	@echo "Adding KXStudio repository for AIDA-X..."
	sudo apt-get install -y -qq gpgv wget
	wget -q https://launchpad.net/~kxstudio-debian/+archive/kxstudio/+files/kxstudio-repos_11.2.0_all.deb -O /tmp/kxstudio-repos.deb
	sudo dpkg -i /tmp/kxstudio-repos.deb && rm /tmp/kxstudio-repos.deb
	sudo apt-get update -qq
	@echo "Installing AIDA-X (neural amp loader)..."
	sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq aida-x
	@echo "Installing MOD UI dependencies..."
	sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3 python3-pip python3-pil python3-numpy
	sudo pip3 install --break-system-packages 'tornado==4.5.3'
	@echo "Installing MOD UI..."
	@if [ ! -d /opt/mod-ui ]; then \
		sudo git clone --depth 1 https://github.com/mod-audio/mod-ui.git /opt/mod-ui; \
	fi
	@echo "Patching for Python 3.11 + Tornado 4.5 compatibility..."
	sudo sed -i '1s/^/import collections.abc\nimport collections\ncollections.MutableMapping = collections.abc.MutableMapping\ncollections.Callable = collections.abc.Callable\n/' /opt/mod-ui/server.py
	cd /opt/mod-ui/utils && make
	@echo "Installing MOD plugin GUIs..."
	cd /tmp && rm -rf mod-lv2-data && git clone --depth 1 https://github.com/moddevices/mod-lv2-data.git \
		&& for dir in /usr/lib/lv2/*.lv2; do \
			name=$$(basename $$dir); \
			if [ -d /tmp/mod-lv2-data/plugins-fixed/$$name/modgui ]; then \
				sudo cp -r /tmp/mod-lv2-data/plugins-fixed/$$name/modgui $$dir/; \
				sudo cp /tmp/mod-lv2-data/plugins-fixed/$$name/*.ttl $$dir/ 2>/dev/null || true; \
			elif [ -d /tmp/mod-lv2-data/plugins/$$name/modgui ]; then \
				sudo cp -r /tmp/mod-lv2-data/plugins/$$name/modgui $$dir/; \
				sudo cp /tmp/mod-lv2-data/plugins/$$name/*.ttl $$dir/ 2>/dev/null || true; \
			fi; \
		done && rm -rf /tmp/mod-lv2-data
	@echo "All dependencies installed."

install: deploy ## Install services and configuration (alias for deploy)

uninstall: ## Remove services and configuration
	sudo dpkg -r pedalboard-os || true
	@echo "Services removed. Config left in $(CONFIG_DIR)."

deploy: ## Download and install latest release (OS config, bridge, mod-host)
	@echo "Deploying latest pedalboard release..."
	@# Install pedalboard-bridge .deb
	@BRIDGE_DEB_URL=$$(curl -sf "https://api.github.com/repos/$(GITHUB_ORG)/$(BRIDGE_REPO)/releases/tags/latest" \
		| grep -o '"browser_download_url": *"[^"]*_arm64\.deb"' \
		| grep -o 'https://[^"]*' | tail -1) && \
	if [ -z "$$BRIDGE_DEB_URL" ]; then \
		echo "Error: could not find arm64 .deb in latest release of $(BRIDGE_REPO)" >&2; exit 1; \
	fi && \
	echo "  Installing $$BRIDGE_DEB_URL" && \
	curl -sL "$$BRIDGE_DEB_URL" -o /tmp/pedalboard-bridge.deb && \
	sudo systemctl stop pedalboard-bridge 2>/dev/null || true && \
	sudo dpkg -i /tmp/pedalboard-bridge.deb && \
	rm -f /tmp/pedalboard-bridge.deb
	@# Install pedalboard-mod-host .deb, with apt because of its libraries
	@MOD_HOST_DEB_URL=$$(curl -sf "https://api.github.com/repos/$(GITHUB_ORG)/$(OS_REPO)/releases/tags/latest" \
		| grep -o '"browser_download_url": *"[^"]*/pedalboard-mod-host_[^"]*_arm64\.deb"' \
		| grep -o 'https://[^"]*' | tail -1) && \
	if [ -z "$$MOD_HOST_DEB_URL" ]; then \
		echo "Error: could not find the mod-host .deb in latest release of $(OS_REPO)" >&2; exit 1; \
	fi && \
	echo "  Installing $$MOD_HOST_DEB_URL" && \
	curl -sL "$$MOD_HOST_DEB_URL" -o /tmp/pedalboard-mod-host.deb && \
	sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq /tmp/pedalboard-mod-host.deb && \
	rm -f /tmp/pedalboard-mod-host.deb
	@# Install pedalboard-os .deb
	@OS_DEB_URL=$$(curl -sf "https://api.github.com/repos/$(GITHUB_ORG)/$(OS_REPO)/releases/tags/latest" \
		| grep -o '"browser_download_url": *"[^"]*_all\.deb"' \
		| grep -o 'https://[^"]*' | tail -1) && \
	if [ -z "$$OS_DEB_URL" ]; then \
		echo "Error: could not find .deb in latest release of $(OS_REPO)" >&2; exit 1; \
	fi && \
	echo "  Installing $$OS_DEB_URL" && \
	curl -sL "$$OS_DEB_URL" -o /tmp/pedalboard-os.deb && \
	sudo dpkg -i /tmp/pedalboard-os.deb && \
	rm -f /tmp/pedalboard-os.deb
	@echo "Deploy complete. Run 'make status' to verify."

enable: ## Enable and start services
	sudo systemctl enable --now $(addsuffix .service,$(SERVICES))

disable: ## Stop and disable services
	sudo systemctl disable --now $(addsuffix .service,$(SERVICES))

status: ## Show service status
	@systemctl status $(addsuffix .service,$(SERVICES)) --no-pager || true

# ─── Dev targets ───

dev: ## Run local dev environment (bridge:8080 + sim:3001 + MOD UI:8888)
	docker compose -f dev/docker-compose.yml --profile sim run --rm --build sim-build 2>/dev/null || true
	docker compose -f dev/docker-compose.yml up --build

dev-down: ## Stop local dev environment
	docker compose -f dev/docker-compose.yml down

e2e: ## Run end-to-end audio routing tests
	MODE=test MOD_HOST_TIMEOUT=2s docker compose -f dev/docker-compose.yml run --rm --build pedalboard /opt/pedalboard-os/tests/e2e-audio.sh

build: ## Build the pedalboard-os .deb into dist/ (in a container)
	mkdir -p dist
	$(CONTAINER) run --rm -v "$(CURDIR):/src:ro" -v "$(CURDIR)/dist:/dist" docker.io/library/debian:bookworm sh -ec '\
		apt-get update -qq; \
		apt-get install -y -qq --no-install-recommends build-essential debhelper git >/dev/null 2>&1; \
		mkdir /build; cp -r /src /build/src; cd /build/src; \
		dpkg-buildpackage -us -uc -b; \
		cp /build/pedalboard-os_*.deb /dist/'

build-mod-host: ## Build the pedalboard-mod-host .deb for this computer into dist/ (in a container)
	mkdir -p dist
	$(CONTAINER) run --rm -v "$(CURDIR)/mod-host:/src:ro" -v "$(CURDIR)/dist:/dist" docker.io/library/debian:bookworm sh -ec '\
		apt-get update -qq; \
		apt-get install -y -qq --no-install-recommends build-essential ca-certificates devscripts equivs git >/dev/null 2>&1; \
		mk-build-deps -i -r -t "apt-get -y -qq --no-install-recommends" /src/debian/control >/dev/null 2>&1; \
		/src/build.sh /dist'

test: ## Test the MOD UI data preparation (in a container)
	$(CONTAINER) run --rm -v "$(CURDIR):/src:ro" docker.io/library/debian:bookworm /src/tests/modui-data.sh

# ─── Hardening ───

harden: ## Harden OS for reliable live use (disables services, sets RT limits, watchdog, fast boot)
	@echo "Hardening CM5 for live pedalboard use..."
	sudo bash hardening/disable-services.sh $(USER)
	sudo cp hardening/audio-limits.conf /etc/security/limits.d/99-pedalboard-audio.conf
	sudo cp hardening/blacklist-onboard-audio.conf /etc/modprobe.d/blacklist-onboard-audio.conf
	sudo mkdir -p /etc/systemd/system.conf.d
	sudo cp hardening/watchdog.conf /etc/systemd/system.conf.d/watchdog.conf
	sudo bash hardening/fast-boot.sh
	sudo bash hardening/audio-rt.sh
	@echo ""
	@echo "Hardening complete. Reboot to apply all changes."
	@echo "After reboot, verify with: make harden-check"

harden-check: ## Verify hardening is active
	@echo "=== Disabled services ==="
	@for s in bluetooth ModemManager cups lightdm triggerhappy; do \
		printf "  %-20s %s\n" "$$s" "$$(systemctl is-enabled $$s 2>/dev/null || echo 'not found')"; \
	done
	@echo ""
	@echo "=== RT limits ==="
	@ulimit -r 2>/dev/null && echo "  rtprio: $$(ulimit -r)" || echo "  (check with: ulimit -r as audio user)"
	@echo ""
	@echo "=== Watchdog ==="
	@cat /proc/sys/kernel/watchdog 2>/dev/null && echo "  kernel watchdog: active" || true
	@test -f /dev/watchdog && echo "  /dev/watchdog: present" || echo "  /dev/watchdog: not found"
	@echo ""
	@echo "=== Blacklisted modules ==="
	@lsmod | grep -q snd_bcm2835 && echo "  snd_bcm2835: LOADED (bad!)" || echo "  snd_bcm2835: not loaded (good)"
	@echo ""
	@echo "=== Boot config ==="
	@cat /boot/firmware/cmdline.txt
	@echo ""
	@echo "=== Swap ==="
	@swapon --show 2>/dev/null | grep -q . && echo "  SWAP ACTIVE (bad for RT!)" || echo "  No swap (good)"

# ─── Utilities ───

curate: ## Remove non-curated LV2 plugins (keeps only essentials)
	@echo "Removing non-curated plugins..."
	@cd /usr/lib/lv2 && for dir in *.lv2; do \
		keep=0; \
		for w in $(LV2_KEEP); do \
			[ "$$dir" = "$$w" ] && keep=1 && break; \
		done; \
		[ $$keep -eq 0 ] && [ -d "$$dir" ] && echo "  removing $$dir" && sudo rm -rf "$$dir" || true; \
	done
	@echo "Done. Kept $$(ls /usr/lib/lv2/*.lv2 -d 2>/dev/null | wc -l) plugin bundles."

# LV2 bundles to keep (curated for guitar pedalboard)
LV2_KEEP = calf.lv2 rt-neural-generic.lv2 \
	gxts9.lv2 gx_bmp.lv2 gx_aclipper.lv2 gx_fuzz.lv2 gx_fumaster.lv2 \
	gx_compressor.lv2 gx_mbreverb.lv2 gx_chorus.lv2 gx_tremolo.lv2 \
	gx_flanger.lv2 gx_phaser.lv2 gx_delay.lv2 gx_digital_delay.lv2 \
	gx_echo.lv2 gx_reverb.lv2 gx_cabinet.lv2 gx_amp.lv2 \
	gxtuner.lv2 gxbooster.lv2 gxechocat.lv2 \
	tuna.lv2 zeroconvo.lv2 fil4.lv2 darc.lv2

help:
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2}'
