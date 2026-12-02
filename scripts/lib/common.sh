# shellcheck shell=bash
# Shared helpers for OpsForge scripts. Source this file; do not execute it.

# DRY_RUN=1 (default) only prints what would happen. Scripts set it to 0 with --apply.
DRY_RUN="${DRY_RUN:-1}"

log()  { printf '%s [%-5s] %s\n' "$(date '+%F %T')" "$1" "${*:2}"; }
info() { log INFO "$@"; }
warn() { log WARN "$@" >&2; }
err()  { log ERROR "$@" >&2; }
die()  { err "$@"; exit 1; }

is_dry_run()  { [[ "$DRY_RUN" == "1" ]]; }
has_systemd() { [[ -d /run/systemd/system ]]; }
cmd_exists()  { command -v "$1" >/dev/null 2>&1; }

require_root() {
  [[ $EUID -eq 0 ]] || die "This action must run as root (try: sudo $0 --apply)"
}

# Run a command, or only print it in dry-run mode.
run() {
  if is_dry_run; then
    info "[dry-run] $*"
  else
    info "+ $*"
    "$@"
  fi
}

# Write stdin to a file, or only show it in dry-run mode.
# Usage: write_file <path> [mode] <<'EOF' ... EOF
write_file() {
  local path="$1" mode="${2:-0644}"
  if is_dry_run; then
    info "[dry-run] would write $path (mode $mode)"
    sed 's/^/    | /'
  else
    info "writing $path (mode $mode)"
    cat > "$path"
    chmod "$mode" "$path"
  fi
}
