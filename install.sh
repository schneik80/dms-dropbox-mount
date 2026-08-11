#!/usr/bin/env bash
# Install the Dropbox Mount plugin into DankMaterialShell.
#
#   ./install.sh            copy the plugin into place
#   ./install.sh --link     symlink instead, so edits in this repo are live
#   ./install.sh --uninstall

set -euo pipefail

PLUGIN_ID="rcloneDropbox"
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/plugin"
DEST="${XDG_CONFIG_HOME:-$HOME/.config}/DankMaterialShell/plugins/DropboxMount"

mode="copy"
case "${1:-}" in
    --link)      mode="link" ;;
    --uninstall) mode="uninstall" ;;
    "")          ;;
    *) echo "usage: $(basename "$0") [--link|--uninstall]" >&2; exit 2 ;;
esac

if [ "$mode" = "uninstall" ]; then
    rm -rf "$DEST"
    echo "Removed $DEST"
    echo "Now disable it in DMS Settings -> Plugins, and remove it from your bar layout."
    exit 0
fi

# Fail early rather than installing a plugin that cannot work.
missing=()
command -v rclone       >/dev/null || missing+=("rclone")
command -v fusermount3  >/dev/null || missing+=("fuse3 (fusermount3)")
command -v curl         >/dev/null || missing+=("curl")
if [ ${#missing[@]} -gt 0 ]; then
    printf 'Missing dependencies: %s\n' "${missing[*]}" >&2
    exit 1
fi

if ! rclone listremotes 2>/dev/null | grep -qx 'Dropbox:'; then
    echo "No rclone remote named 'Dropbox:' found." >&2
    echo "Create one with:  rclone config" >&2
    echo "(Or edit RCLONE_REMOTE in plugin/dropbox-mount.sh to match your remote name.)" >&2
    exit 1
fi

mkdir -p "$(dirname "$DEST")"
rm -rf "$DEST"

if [ "$mode" = "link" ]; then
    ln -s "$SRC" "$DEST"
    echo "Linked $DEST -> $SRC"
else
    cp -r "$SRC" "$DEST"
    echo "Installed to $DEST"
fi

chmod +x "$DEST/dropbox-mount.sh" 2>/dev/null || true

echo
echo "Next steps:"
echo "  1. DMS Settings -> Plugins -> Scan for Plugins, then enable 'Dropbox Mount'"
echo "     (or: dms ipc call plugins enable $PLUGIN_ID)"
echo "  2. DMS Settings -> Appearance -> DankBar Layout -> add 'Dropbox Mount'"
