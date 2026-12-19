# ==============================================================================
# Firewall Verbose Notification Hook for Fish
# ==============================================================================
# The upstream w3cj/devcontainer-features/firewall feature only installs
# prompt hooks for bash and zsh (/etc/profile.d/firewall-verbose.sh). Because
# this container uses fish as its default shell, blocked connections would
# accumulate unread in /var/run/firewall/display-queue.
#
# Security considerations:
# - /var/run/firewall/display-queue and queue.lock are world-writable (0666),
#   and queue entries contain untrusted DNS hostnames captured by tcpdump.
# - We refuse to follow symlinks on both files, strip all non-printable/control
#   characters (blocking ANSI/OSC terminal escape injection), and cap the number
#   of printed lines per prompt to prevent terminal flooding.
# ==============================================================================

if not set -q FIREWALL_VERBOSE
    set -gx FIREWALL_VERBOSE true
end

function __firewall_display_blocks --on-event fish_prompt
    if test "$FIREWALL_VERBOSE" != "true"
        return 0
    end

    set -l runtime_dir /var/run/firewall
    if set -q FIREWALL_RUNTIME_DIR; and test -n "$FIREWALL_RUNTIME_DIR"
        set runtime_dir "$FIREWALL_RUNTIME_DIR"
    end

    set -l queue_file "$runtime_dir/display-queue"
    set -l lock_file "$runtime_dir/queue.lock"

    # Never follow symlinks on world-writable runtime files.
    if test -L "$queue_file"; or test -L "$lock_file"
        return 0
    end

    if not test -f "$queue_file"; or not test -s "$queue_file"
        return 0
    end

    # Atomically read, sanitize to printable ASCII + newline, and truncate the
    # queue under flock so concurrent writes from firewall-watcher.sh are safe.
    set -l lines (
        flock -w 1 "$lock_file" sh -c '
            queue="$1"
            if [ -f "$queue" ] && [ ! -L "$queue" ] && [ -s "$queue" ]; then
                LC_ALL=C tr -cd "\012\040-\176" < "$queue"
                : > "$queue"
            fi
        ' _ "$queue_file" 2>/dev/null
    )

    set -l total (count $lines)
    if test $total -eq 0
        return 0
    end

    set -l max_lines 20
    set -l shown 0
    for msg in $lines
        if test -z "$msg"
            continue
        end
        if test $shown -lt $max_lines
            printf '\033[1;33m%s\033[0m\n' "$msg" >&2
        end
        set shown (math "$shown + 1")
    end

    if test $shown -gt $max_lines
        set -l omitted (math "$shown - $max_lines")
        printf '\033[1;33m[FIREWALL] ... (%d weitere blockierte Eintraege gekuerzt)\033[0m\n' "$omitted" >&2
    end
end
