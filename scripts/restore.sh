#!/usr/bin/env bash
# OpsForge restore: verify a backup archive and extract it to a separate directory.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

GRAFANA_VOLUME="${GRAFANA_VOLUME:-opsforge_grafana-data}"
HELPER_IMAGE="${HELPER_IMAGE:-alpine:3.20}"
ARCHIVE=""
TARGET=""
RESTORE_VOLUME=0
ASSUME_YES=0

usage() {
  cat << USAGE
Usage: $(basename "$0") <archive.tar.gz> [--target DIR] [--restore-volume] [--yes]

  --target DIR        extract here (default: <project>/restore/<archive name>)
  --restore-volume    also restore the Grafana data volume (asks for confirmation)
  --yes               skip the confirmation prompt

The live project directory is never overwritten.

Environment:
  GRAFANA_VOLUME   volume to restore into (default: opsforge_grafana-data)
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      [[ $# -ge 2 ]] || die "--target needs a value"
      TARGET="$2"
      shift
      ;;
    --restore-volume) RESTORE_VOLUME=1 ;;
    --yes) ASSUME_YES=1 ;;
    -h | --help) usage; exit 0 ;;
    -*) die "Unknown option: $1" ;;
    *)
      [[ -z "$ARCHIVE" ]] || die "Only one archive can be given"
      ARCHIVE="$1"
      ;;
  esac
  shift
done

[[ -n "$ARCHIVE" ]] || { usage; exit 1; }
[[ -f "$ARCHIVE" ]] || die "Archive not found: $ARCHIVE"
ARCHIVE="$(realpath "$ARCHIVE")"
[[ -n "$TARGET" ]] || TARGET="$PROJECT_DIR/restore/$(basename "$ARCHIVE" .tar.gz)"

verify_checksum() {
  local dir base
  dir="$(dirname "$ARCHIVE")"
  base="$(basename "$ARCHIVE")"
  if [[ -f "$ARCHIVE.sha256" ]]; then
    (cd "$dir" && sha256sum -c "$base.sha256" --status) || die "Checksum mismatch: archive is corrupted or modified"
    info "Checksum OK"
  else
    warn "No .sha256 file next to the archive; skipping checksum verification"
  fi
}

check_archive() {
  local listing
  listing="$(tar tzf "$ARCHIVE")" || die "Archive is not a valid tar.gz"
  if grep -qE '(^/|(^|/)\.\.(/|$))' <<< "$listing"; then
    die "Archive contains unsafe paths (absolute or '..'); refusing to extract"
  fi
  info "Archive structure OK ($(wc -l <<< "$listing") entries)"
}

extract_archive() {
  if [[ -e "$TARGET" ]] && [[ -n "$(ls -A "$TARGET" 2> /dev/null)" ]]; then
    die "Target directory is not empty: $TARGET"
  fi
  mkdir -p "$TARGET"
  tar xzf "$ARCHIVE" -C "$TARGET"
  info "Extracted to $TARGET"
  [[ -f "$TARGET/manifest.txt" ]] && sed 's/^/    | /' "$TARGET/manifest.txt"
}

restore_volume() {
  local answer
  [[ -f "$TARGET/grafana-data.tar.gz" ]] || die "This backup does not contain a Grafana volume"
  cmd_exists docker || die "Docker is not installed"
  if docker ps --format '{{.Names}}' | grep -qx opsforge-grafana; then
    die "Grafana is running; stop the stack first (bash scripts/deploy.sh down)"
  fi
  if [[ $ASSUME_YES -ne 1 ]]; then
    read -r -p "This writes into Docker volume '$GRAFANA_VOLUME'. Continue? [y/N] " answer
    [[ "$answer" =~ ^[Yy]$ ]] || die "Aborted"
  fi
  docker volume create "$GRAFANA_VOLUME" > /dev/null
  docker run --rm \
    -v "$GRAFANA_VOLUME:/data" \
    -v "$TARGET:/in:ro" \
    "$HELPER_IMAGE" \
    sh -c 'cd /data && tar xzf /in/grafana-data.tar.gz'
  info "Volume '$GRAFANA_VOLUME' restored"
}

main() {
  verify_checksum
  check_archive
  extract_archive
  if [[ $RESTORE_VOLUME -eq 1 ]]; then
    restore_volume
  fi
  info "Restore finished"
}

main
