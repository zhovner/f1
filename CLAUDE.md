# Flipper One

Flipper One is a portable Linux computer based on the Rockchip RK3576 SoC with an RP2350 co-processor for hardware control. This is the main working directory that contains all related repositories and tooling.

## Rules

- Never add `Co-Authored-By` lines to git commit messages.

## Development environment

Claude Code runs only on the Mac. Source repos, git and Claude sessions live here. The Flipper One is a target that gets reflashed often, so nothing on it needs to be kept.

- Run anything on the device over SSH from the Mac session: `ssh f1 <cmd>`, e.g. `ssh f1 lsusb` or `ssh f1 'dmesg | tail -50'`. `user` has passwordless sudo: `ssh f1 sudo <cmd>`.
- Commands must not wait for input: `top -bn1`, not `top`; `dmesg | tail`, not `dmesg -w`.
- Never edit files on the device. To try a system change, apply it over SSH, then make it permanent in `linux-build-scripts/overlays` (shipped in the image) or in `provision/` (applied by `provision.sh`).
- Nothing is synced between the Mac and the device. To run local code there, copy it explicitly (`scp`, or `tar … | ssh f1 tar -x …`).
- `provision.sh` sets up the `f1` host alias. If `ssh f1` fails, the device was probably reflashed or got a new name: run `./provision.sh`.

## provision.sh

Prepares a Flipper One for development. Run it after flashing a device, or to switch `f1` to another device.

Usage:
```
./provision.sh            # discover devices via mDNS and pick one
./provision.sh 10.0.0.1   # use a known IP/hostname
```

What it does:
1. Discovers devices via mDNS (`_flipper._tcp`) using `dns-sd -B`, listening for 2 seconds and listing devices as they appear. You then pick one by number, even if only one was found.
2. Resolves the actual hostname via `dns-sd -L` (instance name may differ from hostname), falling back to `<instance>.local`.
3. Points `Host f1` in `~/.ssh/config` at the device. An existing `Host f1` block is replaced where it is; otherwise one is appended. The previous file is saved as `~/.ssh/config.bak`. The block sets `User user`, skips host-key checks (`StrictHostKeyChecking no`, `UserKnownHostsFile /dev/null`: the device makes new host keys on every flash), hides the SSH banner (`LogLevel error`), and keeps one shared connection open for 10 minutes (`ControlMaster`), so repeated `ssh f1` calls are fast. Any shared connection left open to a previous device is closed.
4. Installs your public key (`~/.ssh/id_ed25519.pub`) via `ssh-copy-id f1`. This is the only step that asks for the device password.
5. Copies `provision/` to `/tmp/f1-provision` on the device (tar over SSH) and runs every `NN-*.sh` in it as root, in name order. It stops at the first script that fails, and deletes the copy afterwards.

No external dependencies: only macOS built-in tools (`dns-sd`, `ssh`, `ssh-copy-id`, `tar`).

Device setup steps live in `provision/` as `NN-*.sh` scripts: add a script there to add a step. Conventions are in `provision/README.md`.

## Repositories

### flipper-linux-kernel
Customized Linux kernel for the RK3576. Includes MCU interconnect drivers for communication between the Linux CPU and RP2350 co-processor.

### linux-build-scripts
Build system that generates the Linux firmware running on FlipperOne devices. Shell scripts to build U-Boot, mainline/BSP kernels, root filesystem, and bootable SD/eMMC images. The MOTD, overlays, and system configs shipped on the device originate from this repo. Supports Docker and Dev Containers. Avahi mDNS discovery config is on the `zhovner/avahi-discover` branch.

### mcu-firmware
Firmware for the RP2350 co-processor (FreeRTOS + Pico SDK). Controls LCD display, buttons, touchpad, LEDs, and battery/power management. Communicates with the Linux CPU via SPI/I2C/UART.

### docs
Developer documentation sources published at https://docs.flipper.net/one via Archbee. Covers hardware specs, schematics, software architecture, and testing procedures.

### testing
Hardware validation test scripts. Temperature monitoring and system logging with interactive HTML reports (Plotly). Other test modules (power, CPU, GPU, network, disk) are placeholders.

