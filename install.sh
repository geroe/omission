#!/usr/bin/env bash
# Installs this checkout into the Omarchy shell and puts it on the bar.
# For development; to just use the plugin, see "Install" in README.md.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
id="geroe.omission"
dest="$HOME/.config/omarchy/plugins/$id"

command -v omarchy >/dev/null || { echo "omarchy not found: this plugin is for Omarchy." >&2; exit 1; }
[[ ! -e $dest/.git ]] || { echo "$dest is a git checkout: use 'omarchy plugin update $id', or remove it first." >&2; exit 1; }
[[ $here != "$dest" ]] || { echo "Run this from a checkout outside the plugins folder." >&2; exit 1; }

rm -rf "$dest"
mkdir -p "$dest"
cp -r "$here"/{manifest.json,Panel.qml,Model.js,i18n,README.md,LICENSE} "$dest"
omarchy plugin validate "$dest"
omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
omarchy plugin enable "$id" >/dev/null 2>&1 || true
omarchy bar put "$id" --section right
omarchy-restart-shell >/dev/null 2>&1 || true
echo "Installed. Click the new bar widget, then the gear, to enter your server address and login."
