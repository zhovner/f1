# provision/

Device setup steps. `../provision.sh` copies this folder to the device and runs every `NN-*.sh` script in it as root, in name order. To add a step, drop a script here; nothing else needs updating.

- Name scripts `NN-name.sh`: two digits, a dash, a name. The number sets the order.
- Files a script installs (configs, udev rules, helpers) go next to it. Only `NN-*.sh` files are run.
- Scripts run with `bash` from the folder's copy on the device, which is deleted afterwards.
- Environment: `PROVISION_DIR` (this folder's copy on the device) and `PROVISION_USER` (the SSH user).
- Scripts must be safe to run again: `provision.sh` is re-run after every flash and on devices that are already set up.
- A failing script stops the run.
- Start each script with a comment saying what it sets up and why.
