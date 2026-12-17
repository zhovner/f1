#!/bin/bash
# Prepare a Flipper One device for development.
#
#   ./provision.sh            # discover devices via mDNS and pick one
#   ./provision.sh 10.0.0.1   # use a known IP/hostname
#
# Steps:
#   1. Discover devices via mDNS (or take the host from the argument).
#   2. Point the "Host f1" entry in ~/.ssh/config at the selected device.
#   3. Install your SSH public key on the device.
#   4. Copy ./provision/ to the device and run its NN-*.sh scripts as root,
#      in name order. Scripts get PROVISION_DIR (their folder on the device)
#      and PROVISION_USER (the SSH user) in the environment, and must be
#      safe to run again.
#
# Afterwards the device is reachable as `ssh f1`. Nothing is synced: source
# stays on the Mac, the device is only a target.
set -euo pipefail
trap 'exit 0' INT

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SERVICE_TYPE="_flipper._tcp"
SSH_KEY="$HOME/.ssh/id_ed25519.pub"
SSH_CONFIG="$HOME/.ssh/config"
SSH_ALIAS="f1"
SSH_USER="user"
PROVISION_DIR="$SCRIPT_DIR/provision"
REMOTE_PROVISION_DIR="/tmp/f1-provision"
BROWSE_TIMEOUT=2      # seconds to collect mDNS responses
RESOLVE_TIMEOUT=2     # seconds to resolve hostname

if [ -n "${1:-}" ]; then
    # ── Manual mode: IP or hostname provided as argument ────────────────────
    HOST="$1"
    echo "Using provided host: $HOST"
    echo ""
else
    # ── Discover Flipper One devices via mDNS (streaming) ───────────────────

    echo "Searching for Flipper One devices on LAN..."
    echo ""

    BROWSE_OUTPUT=$(mktemp)
    # shellcheck disable=SC2064
    trap "rm -f '$BROWSE_OUTPUT'" EXIT

    # Start dns-sd in background, stream its output
    dns-sd -B "$SERVICE_TYPE" . >"$BROWSE_OUTPUT" 2>&1 </dev/null &
    BROWSE_PID=$!

    INSTANCES=()
    SEEN_COUNT=0
    DEADLINE=$(($(date +%s) + BROWSE_TIMEOUT))

    # Poll for new Add lines until deadline
    while [ "$(date +%s)" -lt "$DEADLINE" ]; do
        while IFS= read -r instance; do
            # Skip if already seen
            found=false
            for existing in "${INSTANCES[@]+"${INSTANCES[@]}"}"; do
                [ "$existing" = "$instance" ] && found=true && break
            done
            if [ "$found" = false ] && [ -n "$instance" ]; then
                INSTANCES+=("$instance")
                SEEN_COUNT=$((SEEN_COUNT + 1))
                printf "  [%d] %s.local\n" "$SEEN_COUNT" "$instance"
            fi
        done < <(awk '$2 == "Add" {print $NF}' "$BROWSE_OUTPUT" 2>/dev/null | sort -u)
        sleep 0.1
    done

    kill "$BROWSE_PID" 2>/dev/null || true
    wait "$BROWSE_PID" 2>/dev/null || true

    if [ ${#INSTANCES[@]} -eq 0 ]; then
        echo "No Flipper One devices found on LAN."
        echo "Make sure the device is powered on and connected to the same network."
        exit 1
    fi

    echo ""
    read -rp "Select device number [1-${#INSTANCES[@]}]: " CHOICE
    if ! [[ "$CHOICE" =~ ^[0-9]+$ ]] || [ "$CHOICE" -lt 1 ] || [ "$CHOICE" -gt ${#INSTANCES[@]} ]; then
        echo "Invalid selection."
        exit 1
    fi
    IDX=$((CHOICE - 1))

    SELECTED="${INSTANCES[$IDX]}"

    # ── Resolve actual hostname via dns-sd -L ───────────────────────────────
    # Instance name != hostname (instance may include serial prefix etc.)

    echo "Resolving ${SELECTED}..."
    LOOKUP_OUTPUT=$(mktemp)
    dns-sd -L "$SELECTED" "$SERVICE_TYPE" local. >"$LOOKUP_OUTPUT" 2>&1 </dev/null &
    LOOKUP_PID=$!
    sleep "$RESOLVE_TIMEOUT"
    kill "$LOOKUP_PID" 2>/dev/null || true
    wait "$LOOKUP_PID" 2>/dev/null || true

    HOST=$(grep 'can be reached at' "$LOOKUP_OUTPUT" | head -1 | sed -E 's/.*can be reached at ([^ :]+).*/\1/' | sed 's/\.$//')
    rm -f "$LOOKUP_OUTPUT"

    if [ -z "$HOST" ]; then
        HOST="${SELECTED}.local"
    fi

    echo "Host: $HOST"
    echo ""
fi

# ── Point "Host f1" in ~/.ssh/config at the device ──────────────────────────
# The block is replaced in place if it exists, appended otherwise. Host keys
# are not remembered: they are regenerated on every flash. ServerAlive* makes a
# shared connection to a rebooted device give up within ~10 s instead of
# breaking the next `ssh f1`.

update_ssh_config() {
    local host="$1" tmp
    F1_BLOCK="Host $SSH_ALIAS
    HostName $host
    User $SSH_USER
    StrictHostKeyChecking no
    UserKnownHostsFile /dev/null
    LogLevel error
    ControlMaster auto
    ControlPath ~/.ssh/cm-%C
    ControlPersist 10m
    ServerAliveInterval 5
    ServerAliveCountMax 2"
    export F1_BLOCK SSH_ALIAS

    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    if [ -f "$SSH_CONFIG" ]; then
        cp "$SSH_CONFIG" "$SSH_CONFIG.bak"
    else
        touch "$SSH_CONFIG"
        chmod 600 "$SSH_CONFIG"
    fi

    tmp=$(mktemp)
    awk '
        BEGIN { re = "^[ \t]*[Hh][Oo][Ss][Tt][ \t]+" ENVIRON["SSH_ALIAS"] "[ \t]*$" }
        $0 ~ re { print ENVIRON["F1_BLOCK"]; print ""; skip = 1; done = 1; next }
        skip && /^[ \t]*([Hh][Oo][Ss][Tt]|[Mm][Aa][Tt][Cc][Hh])[ \t]/ { skip = 0 }
        !skip { print }
        END {
            if (!done) {
                if (NR > 0) print ""
                print ENVIRON["F1_BLOCK"]
            }
        }
    ' "$SSH_CONFIG" >"$tmp"
    # Write through the existing file to keep its permissions
    cat "$tmp" >"$SSH_CONFIG"
    rm -f "$tmp"
}

echo "Setting Host $SSH_ALIAS → $HOST in $SSH_CONFIG (backup: $SSH_CONFIG.bak)"
update_ssh_config "$HOST"
# Drop a connection kept open to a previous device or flash
ssh -O exit "$SSH_ALIAS" >/dev/null 2>&1 || true
echo ""

# ── Install SSH key ──────────────────────────────────────────────────────────

if [ ! -f "$SSH_KEY" ]; then
    echo "SSH key not found at $SSH_KEY"
    echo "Generate one with: ssh-keygen -t ed25519"
    exit 1
fi

echo "Installing SSH key to $SSH_USER@$HOST..."
ssh-copy-id -i "$SSH_KEY" "$SSH_ALIAS"
echo ""

# ── Run ./provision/ on the device ───────────────────────────────────────────

SCRIPTS=()
for s in "$PROVISION_DIR"/[0-9][0-9]-*.sh; do
    [ -f "$s" ] && SCRIPTS+=("$(basename "$s")")
done

if [ ${#SCRIPTS[@]} -eq 0 ]; then
    echo "No provisioning scripts in $PROVISION_DIR, skipping."
else
    echo "Provisioning scripts:"
    printf '  %s\n' "${SCRIPTS[@]}"
    echo ""

    echo "Copying $PROVISION_DIR to $SSH_ALIAS:$REMOTE_PROVISION_DIR..."
    COPYFILE_DISABLE=1 tar --no-xattrs --no-mac-metadata -C "$PROVISION_DIR" -czf - . |
        ssh "$SSH_ALIAS" "rm -rf '$REMOTE_PROVISION_DIR' && mkdir -p '$REMOTE_PROVISION_DIR' && tar -xzf - -C '$REMOTE_PROVISION_DIR'"

    # Runs as root on the device; sudo asks for the password if it needs one
    RUNNER='set -e
trap "rm -rf \"$PROVISION_DIR\"" EXIT
cd "$PROVISION_DIR"
for s in [0-9][0-9]-*.sh; do
    echo "==> $s"
    bash "$s"
done'
    # shellcheck disable=SC2029  # \$(id -un) is meant to expand on the device
    if ! ssh -t "$SSH_ALIAS" "sudo env PROVISION_USER=\"\$(id -un)\" PROVISION_DIR='$REMOTE_PROVISION_DIR' bash -c '$RUNNER'"; then
        echo ""
        echo "Provisioning failed."
        exit 1
    fi
    echo ""
fi

echo "Done. Connect with: ssh $SSH_ALIAS"
