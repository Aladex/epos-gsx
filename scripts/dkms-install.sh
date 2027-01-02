#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Register the module with DKMS so it is rebuilt on every kernel update.
#   scripts/dkms-install.sh            install / upgrade
#   scripts/dkms-install.sh --remove   remove from DKMS
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
NAME=epos-gsx1000
VERSION=$(cat "$ROOT/VERSION")
HOOK=/etc/pacman.d/hooks/69-epos-gsx1000-fetch.hook
RULE=/etc/udev/rules.d/91-epos-gsx1000-v2-ignore-db.rules

for old in $(dkms status -m "$NAME" 2>/dev/null | grep -oE "^$NAME/[^,:]+" | sort -u); do
    sudo dkms remove "$old" --all
done
if [ "${1:-}" = "--remove" ]; then
    sudo rm -f "$HOOK" "$RULE"
    exit 0
fi

dest=/usr/src/$NAME-$VERSION
sudo rm -rf "$dest"
sudo install -d "$dest"
sudo install -m644 "$ROOT/gsx1000-volume.patch" "$dest/"
sudo install -m755 "$ROOT/dkms/dkms-build.sh" "$dest/"
sed "s/@VERSION@/$VERSION/" "$ROOT/dkms/dkms.conf" | sudo tee "$dest/dkms.conf" >/dev/null

# A pacman that sandboxes hooks runs the DKMS hook offline; this one downloads the
# sources before it. Only libalpm builds that know NetworkAccess (e.g. CachyOS)
# sandbox hooks; stock Arch rejects the option, so drop it there.
if command -v pacman >/dev/null; then
    hook_filter=(-e "s/@VERSION@/$VERSION/")
    grep -qaF NetworkAccess /usr/lib/libalpm.so 2>/dev/null || hook_filter+=(-e '/^NetworkAccess/d')
    sudo install -d "$(dirname "$HOOK")"
    sed "${hook_filter[@]}" "$ROOT/dkms/69-epos-gsx1000-fetch.hook" | sudo tee "$HOOK" >/dev/null
fi

# PipeWire maps the volume linearly, so the device display shows the desktop percent
sudo install -m644 "$ROOT/system/91-epos-gsx1000-v2-ignore-db.rules" "$RULE"
sudo udevadm control --reload 2>/dev/null || true

sudo dkms install "$NAME/$VERSION" -k "$(uname -r)"
dkms status -m "$NAME"
