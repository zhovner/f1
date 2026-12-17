#!/bin/sh
# Install the CalDigit dock USB rules on a Flipper One. Run as root by
# ../provision.sh (or from this folder), then replug the dock.
set -e
cd "$(dirname "$0")"
install -m 0755 caldigit-dock-reset /usr/local/sbin/caldigit-dock-reset
install -m 0644 90-caldigit-dock-usb.rules /etc/udev/rules.d/90-caldigit-dock-usb.rules
udevadm control --reload
# Apply the root-hub part now, without waiting for a reboot.
for r in /sys/bus/usb/devices/usb*; do
	echo 0 > "$r/authorized_default"
done
echo "Installed. Replug the CalDigit dock to apply."
