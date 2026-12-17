#!/bin/bash
# Passwordless sudo for the dev user, so root commands can run over
# `ssh f1 sudo ...` without a password prompt.
set -euo pipefail

file=/etc/sudoers.d/90-f1-dev-nopasswd
echo "$PROVISION_USER ALL=(ALL) NOPASSWD:ALL" >"$file.tmp"
chmod 0440 "$file.tmp"
visudo -cqf "$file.tmp"
mv "$file.tmp" "$file"
echo "Passwordless sudo enabled for $PROVISION_USER"
