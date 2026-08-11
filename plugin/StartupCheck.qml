import QtQuick
import qs.Common

QtObject {
    // Gate activation on rclone being installed and the Dropbox remote configured,
    // so enabling the plugin fails with a fixable message instead of a dead widget.
    function check(done) {
        Proc.runCommand("rcloneDropbox.depCheck", ["sh", "-c", "command -v rclone >/dev/null && command -v fusermount3 >/dev/null && rclone listremotes | grep -qx 'Dropbox:'"], (stdout, exitCode) => {
            if (exitCode === 0) {
                done(null);
                return;
            }
            done({
                "title": "rclone with a 'Dropbox:' remote is required",
                "details": "This plugin needs rclone and fuse3 installed, plus a remote named exactly 'Dropbox:'.\n\nCheck with:\n    rclone listremotes\n\nIf it is missing, create it with:\n    rclone config\n\nThen re-enable this plugin."
            });
        });
    }
}
