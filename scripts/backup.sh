#!/usr/bin/env bash
# OpsForge backup: archive project configuration and the Grafana data volume.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

BACKUP_DIR="${BACKUP_DIR:-$PROJECT_DIR/backups}"
KEEP="${KEEP:-7}"
GRAFANA_VOLUME="${GRAFANA_VOLUME:-opsforge_grafana-data}"
HELPER_IMAGE="${HELPER_IMAGE:-alpine:3.20}"
INCLUDE_PATHS=(compose.yaml .env.example .env .shellcheckrc nginx monitoring scripts app systemd)

usage() {
  cat << USAGE
Usage: $(basename "$0")

Creates BACKUP_DIR/opsforge-backup-<timestamp>.tar.gz plus a .sha256 checksum,
then removes old backups so that only the newest KEEP remain.

Environment:
  BACKUP_DIR       where archives are stored (default: <project>/backups)
  KEEP             number of backups to keep (default: 7)
  GRAFANA_VOLUME   Docker volume to include (default: opsforge_grafana-data)
USAGE
}

case "${1:-}" in
  -h | --help) usage; exit 0 ;;
  "") ;;
  *) die "Unknown option: $1" ;;
esac

[[ "$KEEP" =~ ^[0-9]+$ ]] || die "KEEP must be a positive integer"
((KEEP >= 1)) || die "KEEP must be at least 1"

STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT

stage_config() {
  local p
  mkdir -p "$STAGING/config"
  for p in "${INCLUDE_PATHS[@]}"; do
    if [[ -e "$PROJECT_DIR/$p" ]]; then
      cp -a "$PROJECT_DIR/$p" "$STAGING/config/"
      info "Added config: $p"
    fi
  done
}

stage_volume() {
  if ! cmd_exists docker; then
    warn "Docker not found; skipping volume backup"
    return 0
  fi
  if ! docker volume inspect "$GRAFANA_VOLUME" > /dev/null 2>&1; then
    warn "Volume '$GRAFANA_VOLUME' not found; skipping volume backup"
    return 0
  fi
  info "Archiving Docker volume: $GRAFANA_VOLUME"
  # shellcheck disable=SC2016  # $0 and $1 are expanded by the inner sh, not by us
  docker run --rm \
    -v "$GRAFANA_VOLUME:/data:ro" \
    -v "$STAGING:/out" \
    "$HELPER_IMAGE" \
    sh -c 'tar czf /out/grafana-data.tar.gz -C /data . && chown "$0:$1" /out/grafana-data.tar.gz' \
    "$(id -u)" "$(id -g)"
}

write_manifest() {
  {
    echo "created: $(date -u '+%F %T') UTC"
    echo "host: $(hostname)"
    echo "volume: $([[ -f "$STAGING/grafana-data.tar.gz" ]] && echo "$GRAFANA_VOLUME" || echo "not included")"
  } > "$STAGING/manifest.txt"
}

prune() {
  local old f
  mapfile -t old < <(find "$BACKUP_DIR" -maxdepth 1 -name 'opsforge-backup-*.tar.gz' | sort | head -n "-$KEEP")
  for f in "${old[@]}"; do
    rm -f -- "$f" "$f.sha256"
    info "Removed old backup: $(basename "$f")"
  done
}

main() {
  local name archive
  name="opsforge-backup-$(date +%Y%m%d-%H%M%S).tar.gz"
  archive="$BACKUP_DIR/$name"

  mkdir -p "$BACKUP_DIR"
  chmod 700 "$BACKUP_DIR"

  stage_config
  stage_volume
  write_manifest

  tar czf "$archive" -C "$STAGING" .
  chmod 600 "$archive"
  (cd "$BACKUP_DIR" && sha256sum "$name" > "$name.sha256")

  info "Backup created: $archive ($(du -h "$archive" | cut -f1))"
  prune
}

main
