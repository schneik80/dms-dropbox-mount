#!/usr/bin/env bash
# Mount / unmount the Dropbox rclone remote.
# Used by the DMS "Dropbox Mount" plugin, but works standalone.
#
#   dropbox-mount.sh status            exit 0 = mounted, 1 = not mounted
#   dropbox-mount.sh mount [--wait N]  mount (idempotent); --wait polls up to N sec for connectivity
#   dropbox-mount.sh unmount           unmount
#   dropbox-mount.sh open              open the mount point in the file manager
#   dropbox-mount.sh logs [N]          tail the last N log lines (default 300)

set -uo pipefail

REMOTE="${RCLONE_REMOTE:-Dropbox:}"
MOUNT_POINT="${DROPBOX_MOUNT_POINT:-$HOME/Dropbox}"
LOG_FILE="${DROPBOX_LOG_FILE:-${XDG_STATE_HOME:-$HOME/.local/state}/dms-rclone-dropbox.log}"
LOCK_FILE="${LOG_FILE}.lock"

# Host used to confirm we actually have internet, not just a link.
PROBE_URL="${DROPBOX_PROBE_URL:-https://www.dropbox.com}"

mkdir -p "$(dirname "$LOG_FILE")"

log() {
    printf '%s dms-dropbox: %s\n' "$(date '+%Y/%m/%d %H:%M:%S')" "$*" >>"$LOG_FILE"
}

is_mounted() {
    mountpoint -q "$MOUNT_POINT"
}

# Exits 0 if the internet is reachable.
probe_online() {
    curl -sS --fail --connect-timeout 3 --max-time 6 -o /dev/null "$PROBE_URL" 2>/dev/null
}

# Wait up to $1 seconds for connectivity. 0 means a single probe, no waiting.
# The budget is wall-clock, so it also covers the time each probe itself takes.
wait_online() {
    local budget="$1"
    local deadline=$((SECONDS + budget))

    if probe_online; then
        return 0
    fi
    if [ "$budget" -le 0 ]; then
        return 1
    fi

    log "waiting up to ${budget}s for network..."
    while [ "$SECONDS" -lt "$deadline" ]; do
        sleep 3
        if probe_online; then
            log "network reachable after ${SECONDS}s"
            return 0
        fi
    done
    return 1
}

cmd_status() {
    if is_mounted; then
        echo "mounted"
        return 0
    fi
    echo "unmounted"
    return 1
}

# The real mount, run while holding the lock.
do_mount() {
    local wait_secs="$1"

    if is_mounted; then
        log "already mounted at $MOUNT_POINT"
        echo "already mounted"
        return 0
    fi

    if ! wait_online "$wait_secs"; then
        log "no internet connection ($PROBE_URL unreachable) - not mounting"
        echo "no internet connection" >&2
        return 1
    fi

    if ! mkdir -p "$MOUNT_POINT"; then
        log "could not create mount point $MOUNT_POINT"
        echo "could not create mount point $MOUNT_POINT" >&2
        return 1
    fi

    log "mounting $REMOTE at $MOUNT_POINT"
    # 9>&- closes the lock fd for the daemon. Without it the long-lived rclone
    # process inherits the lock and every later mount/unmount blocks on flock.
    if ! rclone mount "$REMOTE" "$MOUNT_POINT" \
        --vfs-cache-mode full \
        --log-file "$LOG_FILE" \
        --log-level INFO \
        --daemon 9>&-; then
        log "rclone mount failed to start"
        echo "rclone mount failed to start" >&2
        return 1
    fi

    # --daemon forks immediately; wait for the mount to actually appear.
    local i
    for i in $(seq 1 20); do
        if is_mounted; then
            log "mounted successfully"
            echo "mounted"
            return 0
        fi
        sleep 0.5
    done

    log "rclone started but $MOUNT_POINT did not become a mount point"
    echo "mount did not appear - see $LOG_FILE" >&2
    return 1
}

cmd_mount() {
    local wait_secs=0

    while [ $# -gt 0 ]; do
        case "$1" in
            --wait)
                wait_secs="${2:-0}"
                shift 2
                ;;
            *)
                echo "unknown option: $1" >&2
                return 2
                ;;
        esac
    done

    # Serialize so a double-click or a racing startup can't spawn two daemons.
    exec 9>"$LOCK_FILE"
    if ! flock -w 30 9; then
        log "timed out waiting for lock"
        echo "another mount operation is in progress" >&2
        return 1
    fi

    do_mount "$wait_secs"
}

cmd_unmount() {
    exec 9>"$LOCK_FILE"
    if ! flock -w 30 9; then
        log "timed out waiting for lock"
        echo "another mount operation is in progress" >&2
        return 1
    fi

    if ! is_mounted; then
        log "not mounted, nothing to do"
        echo "not mounted"
        return 0
    fi

    log "unmounting $MOUNT_POINT"
    local err
    err="$(fusermount3 -u "$MOUNT_POINT" 2>&1)" || err="$(umount "$MOUNT_POINT" 2>&1)"

    if is_mounted; then
        log "unmount failed: ${err:-unknown error}"
        echo "${err:-unmount failed}" >&2
        return 1
    fi

    log "unmounted"
    echo "unmounted"
    return 0
}

# Account quota as JSON: {"total":..,"used":..,"free":..}. Works without the mount,
# but needs network - the widget only calls it when the popout opens.
cmd_about() {
    rclone about "$REMOTE" --json 2>/dev/null
}

# Open the mount point in the default file manager. Lives here rather than in the
# widget so MOUNT_POINT stays the single source of truth.
cmd_open() {
    if ! is_mounted; then
        echo "not mounted" >&2
        return 1
    fi
    xdg-open "$MOUNT_POINT" >/dev/null 2>&1 &
    return 0
}

cmd_logs() {
    local lines="${1:-300}"
    if [ ! -f "$LOG_FILE" ]; then
        echo "No log file yet ($LOG_FILE)."
        return 0
    fi
    tail -n "$lines" "$LOG_FILE"
}

case "${1:-}" in
    status)  shift; cmd_status "$@" ;;
    mount)   shift; cmd_mount "$@" ;;
    unmount) shift; cmd_unmount "$@" ;;
    open)    shift; cmd_open "$@" ;;
    about)   shift; cmd_about "$@" ;;
    logs)    shift; cmd_logs "$@" ;;
    *)
        echo "usage: $(basename "$0") {status|mount [--wait N]|unmount|open|about|logs [N]}" >&2
        exit 2
        ;;
esac
