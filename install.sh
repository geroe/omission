#!/usr/bin/env bash
# Installs this checkout into the Omarchy shell and puts it on the bar.
# For development; to just use the plugin, see "Install" in README.md.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
id="geroe.omission"
dest="$HOME/.config/omarchy/plugins/$id"

command -v omarchy >/dev/null || { echo "omarchy not found: this plugin is for Omarchy." >&2; exit 1; }
[[ $here != "$dest" ]] || { echo "Run this from a checkout outside the plugins folder." >&2; exit 1; }

# Only ever replace a plain copy of this plugin, such as one made by this script.
if [[ -e $dest || -L $dest ]]; then
  [[ ! -L $dest && ! -e $dest/.git ]] || { echo "$dest is a link or git checkout: use 'omarchy plugin update $id', or remove it first." >&2; exit 1; }
  [[ $(jq -r '.id' "$dest/manifest.json" 2>/dev/null) == "$id" ]] || { echo "$dest is not an installed copy of $id: leaving it alone." >&2; exit 1; }
fi

# Build and check the new copy beside the old one, then swap them.
mkdir -p "$(dirname "$dest")"
work="$(mktemp -d "$(dirname "$dest")/.$id.XXXXXX")"
cleanup() {
  # Put the old copy back if the swap did not finish.
  if [[ -d $work/old && ! -e $dest ]]; then mv "$work/old" "$dest"; fi
  rm -rf "$work"
}
trap cleanup EXIT

mkdir "$work/new"
cp -r "$here"/{manifest.json,Panel.qml,Model.js,i18n,README.md,LICENSE} "$work/new"
omarchy plugin validate "$work/new"
if [[ -e $dest ]]; then mv "$dest" "$work/old"; fi
mv "$work/new" "$dest"
omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
omarchy plugin enable "$id" >/dev/null 2>&1 || true
omarchy bar put "$id" --section right
omarchy-restart-shell >/dev/null 2>&1 || true
echo "Installed. Click the new bar widget, then the gear, to enter your server address and login."
