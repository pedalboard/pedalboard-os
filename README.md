# Pedalboard OS

System configuration for the Open Pedalboard audio+MIDI platform running on Raspberry Pi CM5.

**Stack:** Debian Bookworm + JACK + AIDA-X + mod-host + pedalboard-bridge

## Hardware

- Raspberry Pi CM5 with Debian Bookworm
- Pedalboard soundcard (PCM1863 ADC + PCM5242 DAC) via I2S
- Pedalboard MIDI controller (RP2040) via USB

## Fresh install

### 1. Install audio dependencies (once, takes ~10 min on CM5)

```bash
git clone https://github.com/pedalboard/pedalboard-os.git ~/projects/pedalboard-os
cd ~/projects/pedalboard-os
make deps
```

This installs JACK, calf-plugins, guitarix-lv2, MOD UI,
and AIDA-X via the [KXStudio repository](https://kx.studio/Repositories).

### 2. Deploy latest release

```bash
make deploy
```

This downloads and installs:
- `pedalboard-os.deb` — systemd units, udev rules, config files, AIDA-X models
- `pedalboard-bridge` — the Rust JACK MIDI + audio switching service (arm64 binary)
- `pedalboard-mod-host` — runs the audio plugins (arm64 binary)

### 3. Limit the time at full clock (CM5)

```bash
echo 'initial_turbo=10' | sudo tee -a /boot/firmware/config.txt
```

By default, the CPU runs at full clock for 60 seconds after power-on. It gets hot, and the
clock changes when you may already be playing. The rig is loaded after about 5 seconds.

### 4. Enable and start

```bash
make enable
sudo reboot
```

## Updating

```bash
cd ~/projects/pedalboard-os && git pull && make deploy
```

One command — downloads the latest release of both the OS config and bridge binary,
installs them, and restarts the bridge service.

## Packages

We build three Debian packages. CI builds them for pull requests, and every merge to
`main` updates the `latest` release that `make deploy` installs.

| Package | Contents | Repository |
|---------|----------|------------|
| `pedalboard-os` (all) | systemd units, gig and studio mode, udev rules, configuration, rig, amp models | this one |
| `pedalboard-bridge` (arm64) | The bridge binary | [pedalboard-bridge](https://github.com/pedalboard/pedalboard-bridge) |
| `pedalboard-mod-host` (arm64) | Unofficial, unmodified build of [mod-host](https://github.com/mod-audio/mod-host) (GPL-3.0-or-later). The source is in the same release | this one, `mod-host/` |

Everything else comes from `make deps`:

| Software | Source |
|----------|--------|
| JACK, Calf, Guitarix | Debian |
| AIDA-X | KXStudio |
| MOD UI | git checkout in `/opt/mod-ui`, from [MOD Audio](https://github.com/mod-audio/mod-ui) (AGPL-3.0-or-later) |

Most plugins have a plain default look in MOD UI. MOD's plugin graphics aren't installed, because
they have no license.

This project isn't affiliated with or endorsed by MOD Audio. The MOD logo in MOD UI is a registered
trademark of its owner.

Every build of `pedalboard-os` and `pedalboard-bridge` has its own version: the version in `debian/changelog`, the commit date (UTC) and the
commit, e.g. `1.0.0+git20270101.184700.a2164d4`. To see what is installed:

```bash
dpkg -l 'pedalboard-*'
```

### Build and test a package

```bash
make build    # builds dist/pedalboard-os_*.deb in a container (podman or docker)
```

To get the package of a pull request, find its run with `gh run list` and download it:

```bash
gh run download <run-id> -n pedalboard-os-deb                                       # pedalboard-os
gh run download <run-id> -n pedalboard-bridge-arm64 -R pedalboard/pedalboard-bridge # bridge
```

Copy the `.deb` to the CM5, install it with `sudo dpkg -i <file>.deb` and reboot.
`make deploy` returns to the latest release.

### Update mod-host

The package is pinned to one tested version. To change it, set `COMMIT` in `mod-host/build.sh`, add
the new version to `mod-host/debian/changelog` and run `make build-mod-host`. CI builds the package
only if something in `mod-host/` changes.

## Services

| Service | Description |
|---------|-------------|
| `pedalboard-readonly` | Makes the disk read-only in gig mode. Active: the power can be cut |
| `pedalboard-tuning` | Limits the CPU clock and sets the audio priorities before JACK starts |
| `pedalboard-jack` | JACK audio+MIDI server (48kHz, 64 frames) |
| `pedalboard-modhost` | mod-host LV2 plugin host |
| `pedalboard-bridge` | JACK MIDI + WebSocket + audio patch switching |
| `pedalboard-modui` | MOD UI web plugin editor (studio mode only) |

## Operating modes

The system supports two modes switchable at runtime without rebooting:

| Mode | Trigger | Services |
|------|---------|----------|
| **Studio** | Default / A+F 3s | Full stack — audio + SSH + WiFi + MOD UI |
| **Gig** | A+F held 3s | Audio only — SSH, WiFi, MOD UI stopped |

Switch via controller (hold buttons A+F for 3 seconds) or CLI:

```bash
pedalboard-cli mode gig
pedalboard-cli mode studio
```

The pedalboard starts in the mode it was last used in.

In gig mode the disk is read-only, so the power can be cut without a shutdown. If a program
keeps writing to the disk, gig mode still works, but the disk stays writable. To check:

```bash
systemctl is-active pedalboard-readonly   # active: the power can be cut
```

In studio mode, shut down before cutting the power. `/tmp` has to be in memory for this. The
package sets that up, and it takes effect after a reboot.

Or switch directly via HTTP (works even when WiFi is down in gig mode, use IP):

```bash
curl -X POST http://192.168.1.166:8080/mode?set=studio
```

## Configuration

```
/etc/pedalboard/
├── env                   # AUDIO_CARD, MIDI_MATCH, BRIDGE_PORT, CPU_MAX_MHZ, AUDIO_RIG
├── audio-rig.yaml        # Default rig: plugins, connections and snapshots
├── audio-patches.json    # Audio plugin chain configuration
├── mod-hardware-descriptor.json
└── models/               # AIDA-X neural amp models (.json)
```

`/etc/pedalboard/env` is a conffile — preserved on package upgrades.

### Your own rig

An update can replace `audio-rig.yaml`. To keep your own rig, save it under another name:

```bash
sudo cp /etc/pedalboard/audio-rig.yaml /etc/pedalboard/my-rig.yaml
echo 'AUDIO_RIG=/etc/pedalboard/my-rig.yaml' | sudo tee -a /etc/pedalboard/env
sudo systemctl restart pedalboard-bridge
```

Gig mode then uses this file. Studio mode uses the pedalboard that is open in MOD UI.

`CPU_MAX_MHZ` limits the CPU clock to keep the compute module cool (default 1500, 0 for no
limit). At full clock a CM5 without a heat sink reaches 86 °C and slows itself down.
The Raspberry Pi firmware ignores this limit for the first 60 seconds after power-on. See
[step 3 of the installation](#3-limit-the-time-at-full-clock-cm5) to shorten that.

MOD UI keeps its data and pedalboards in `/var/lib/pedalboard/mod-ui/`. On the first
start, the service copies existing ones from `/opt/mod-ui/data` and from `~/.pedalboards`
of the user who owns that folder. The originals stay in place.
Purging the package (`dpkg --purge`) deletes `/var/lib/pedalboard`.

The amp models can be selected in the settings of AIDA-X in MOD UI. To add your own amp
models (`.json`, `.aidax`) or speaker cabinets (`.wav`), copy them to the CM5 and then:

```bash
cd /var/lib/pedalboard/user-files                       # run as root: sudo -i
install -m 644 /home/me/my-amp.json "Aida DSP Models/"
install -m 644 /home/me/my-cab.wav "Speaker Cabinets IRs/"
```

A selection in MOD UI only applies in studio mode. Gig mode uses `audio-rig.yaml`.

## Local development

```bash
make dev
```

Starts everything in Docker:

| Service | URL |
|---------|-----|
| Bridge | http://localhost:8080 |
| Simulator | http://localhost:3001 |
| MOD UI | http://localhost:8888 |

```bash
make dev-down   # stop
make e2e        # end-to-end tests
```

## Manual checks (on CM5)

```bash
make status                        # service status
jack_lsp -c                        # JACK connections
curl http://localhost:8080/        # bridge status
```

## Serial console (CM5)

The way in when there is no network, for example in gig mode. Needs a **3.3 V** USB serial
adapter on J16 (3-pin header, not populated), 115200 baud:

| J16 | Signal | Adapter |
|---|---|---|
| 1 | GND | GND |
| 2 | GPIO 14, CM5 sends | RX |
| 3 | GPIO 15, CM5 receives | TX |

Don't connect the adapter's power pin.

The console is only on J16 with a recent bootloader (seen with 2026-09-25). With the one
from 2024-09-23, it was on the CM5's debug UART. Check with `readlink /dev/serial0`: it should be `ttyAMA0`.

The RP2040 is on the same lines (JP1 and JP2, closed by default). SysRq is off, because
interference on these lines can look like a SysRq command.

## License

[GPL-3.0](LICENSE)

Except the amp models in `audio/models/`: they are by deer ink studios, licensed under
[CC BY-NC-ND 4.0](https://creativecommons.org/licenses/by-nc-nd/4.0/). You may share them
unchanged and with this credit, but not sell them. See [audio/models](audio/models/README.md).
