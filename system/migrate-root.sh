#!/bin/sh
# Move an older ps5-llama install out of /root into the FHS layout, and leave compatibility
# symlinks behind so old paths keep working. Run it after setup-service-user.sh (which creates
# the ps5llama user and /etc/default/ps5-llama) and after cloning the repo to $PS5LLAMA_DIR.
#
#   ./system/migrate-root.sh
#
# It only moves data it recognises under $OLD_ROOT and never overwrites anything already at a
# target: conflicts are reported and left alone. Re-running is safe (idempotent).
#
# For testing, ENVFILE and OLD_ROOT can be overridden (see the top of the file).
set -e

# Target paths: /etc/default/ps5-llama wins, then the FHS defaults.
ENVFILE=${ENVFILE:-/etc/default/ps5-llama}
[ -r "$ENVFILE" ] && . "$ENVFILE"
: "${PS5LLAMA_DIR:=/opt/ps5-llama}"
: "${BIN_DIR:=/opt/ps5-llama/bin}"
: "${LOG_DIR:=/var/log/ps5-llama}"
: "${MODELS_DIR:=/var/lib/ps5-llama/models}"
: "${LLAMACPP_DIR:=/var/lib/ps5-llama/lamacpp}"
: "${DEBS_DIR:=/var/lib/ps5-llama/kernel-debs}"

# The old layout's home; /root on a real console.
OLD_ROOT=${OLD_ROOT:-/root}
SVC_USER=${SVC_USER:-ps5llama}
SVC_GROUP=${SVC_GROUP:-$SVC_USER}

moved=0 skipped=0 linked=0

# move $1 (old) to $2 (new); report, never clobber, and symlink the old path to the new one
mover() {
    old=$1 new=$2 name=$3
    if [ ! -e "$old" ]; then
        printf '  %-14s (nothing to move)\n' "$name"
        return 0
    fi
    if [ -L "$old" ]; then          # already a compat symlink from a previous run
        printf '  %-14s already a symlink -> %s\n' "$name" "$(readlink "$old")"
        linked=$((linked + 1))
        return 0
    fi
    if [ -e "$new" ]; then
        printf '  %-14s CONFLICT: %s and %s both exist; leaving both alone\n' "$name" "$old" "$new" >&2
        skipped=$((skipped + 1))
        return 0
    fi
    mkdir -p "$(dirname "$new")"
    mv "$old" "$new"
    ln -s "$new" "$old"
    printf '  %-14s moved %s -> %s (symlink left behind)\n' "$name" "$old" "$new"
    moved=$((moved + 1))
}

# chown a path to the service user if that user exists (best-effort)
fix_owner() {
    id "$SVC_USER" > /dev/null 2>&1 && chown -R "$SVC_USER:$SVC_GROUP" "$1" 2> /dev/null || true
}

echo "migrate-root.sh: $OLD_ROOT -> FHS layout"
[ "$(id -u)" = 0 ] || { echo "  run as root"; exit 1; }

# data
mover "$OLD_ROOT/models"      "$MODELS_DIR"  models
mover "$OLD_ROOT/llm/master"  "$LLAMACPP_DIR"   build
mover "$OLD_ROOT/kernel-debs" "$DEBS_DIR"    kernel-debs

# logs: merge the directory rather than moving it wholesale, so a running llama-server.log
# isn't orphaned by a symlink where a file was expected
if [ -d "$OLD_ROOT/logs" ] && [ ! -L "$OLD_ROOT/logs" ]; then
    mkdir -p "$LOG_DIR"
    for f in "$OLD_ROOT/logs"/*; do
        [ -e "$f" ] || continue
        if [ -e "$LOG_DIR/$(basename "$f")" ]; then
            printf '  logs/%-14s CONFLICT; leaving alone\n' "$(basename "$f")" >&2
            skipped=$((skipped + 1))
        else
            mv "$f" "$LOG_DIR/"
            moved=$((moved + 1))
        fi
    done
    rmdir "$OLD_ROOT/logs" 2> /dev/null && ln -s "$LOG_DIR" "$OLD_ROOT/logs" && \
        printf '  logs           merged into %s (symlink left behind)\n' "$LOG_DIR"
    fix_owner "$LOG_DIR"
fi

# scripts: the repo's bin/ is the new home; only link the old path if it is now empty
if [ -d "$OLD_ROOT/bin" ] && [ ! -L "$OLD_ROOT/bin" ]; then
    if [ -z "$(ls -A "$OLD_ROOT/bin" 2> /dev/null)" ]; then
        rmdir "$OLD_ROOT/bin" && ln -s "$BIN_DIR" "$OLD_ROOT/bin" && \
            printf '  bin            %s is empty; symlinked to %s\n' "$OLD_ROOT/bin" "$BIN_DIR"
    else
        printf '  bin            %s still has files; leaving it (scripts now live in %s)\n' "$OLD_ROOT/bin" "$BIN_DIR" >&2
    fi
fi

fix_owner "$MODELS_DIR" "$LLAMACPP_DIR" "$DEBS_DIR"

echo
if [ "$moved" -eq 0 ] && [ "$skipped" -eq 0 ] && [ "$linked" -eq 0 ]; then
    echo "Nothing to migrate: no recognisable data under $OLD_ROOT."
elif [ "$moved" -eq 0 ] && [ "$skipped" -eq 0 ]; then
    echo "Already migrated: $linked item(s) are symlinks to the new layout."
elif [ "$skipped" -gt 0 ]; then
    echo "Done with $moved moved and $skipped conflict(s) reported above — resolve those by hand."
else
    echo "Done: $moved item(s) moved. Old paths are kept as symlinks; remove them once"
    echo "you've confirmed everything works (e.g. rm $OLD_ROOT/models $OLD_ROOT/llm ...)."
fi