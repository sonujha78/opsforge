#!/usr/bin/env bash
# OpsForge: install the systemd backup service and timer.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

RUN_USER="${RUN_USER:-${SUDO_USER:-${USER:-root}}}"
UNIT_DIR="${UNIT_DIR:-/etc/systemd/system}"
UNITS=(opsforge-backup.service opsforge-backup.timer)

usage() {
  cat << USAGE
Usage: $(basename "$0") [--apply]

Renders the units in systemd/ for this project path and installs them.
Runs in dry-run mode by default; pass --apply to install (needs root, systemd).

Environment:
  RUN_USER   user the backup runs as; must be able to use Docker (default: current user)
  UNIT_DIR   install location (default: /etc/systemd/system)
USAGE
}

for arg in "$@"; do
  case "$arg" in
    --apply) DRY_RUN=0 ;;
    -h | --help) usage; exit 0 ;;
    *) die "Unknown option: $arg" ;;
  esac
done

render() {
  sed -e "s|@PROJECT_DIR@|$PROJECT_DIR|g" -e "s|@RUN_USER@|$RUN_USER|g" "$1"
}

main() {
  local unit
  if is_dry_run; then
    info "DRY-RUN mode: no changes will be made (use --apply to apply)"
  else
    require_root
    has_systemd || die "systemd is not running on this system"
  fi

  for unit in "${UNITS[@]}"; do
    render "$PROJECT_DIR/systemd/$unit" | write_file "$UNIT_DIR/$unit" 0644
  done
  run systemctl daemon-reload
  run systemctl enable --now opsforge-backup.timer
  info "Timer setup finished"
}

main
