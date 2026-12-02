#!/usr/bin/env bash
# OpsForge deploy: build and start the Docker Compose stack, then wait until it is healthy.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

TIMEOUT="${DEPLOY_TIMEOUT:-90}"
NGINX_PORT="${NGINX_PORT:-8080}"

usage() {
  cat << USAGE
Usage: $(basename "$0") {up|down|status|logs}

  up      build and start the stack, wait for health checks, run a smoke test
  down    stop and remove the stack (data volumes are kept)
  status  show container status
  logs    follow container logs

Environment:
  DEPLOY_TIMEOUT   seconds to wait for healthy containers (default: 90)
  NGINX_PORT       host port used for the smoke test (default: 8080)
USAGE
}

wait_healthy() {
  local deadline=$((SECONDS + TIMEOUT)) c status all_ok
  while ((SECONDS < deadline)); do
    all_ok=1
    for c in opsforge-app opsforge-nginx; do
      status="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$c" 2> /dev/null || echo missing)"
      [[ "$status" == "healthy" ]] || all_ok=0
    done
    if ((all_ok)); then
      return 0
    fi
    sleep 3
  done
  return 1
}

cmd_up() {
  cmd_exists docker || die "Docker is not installed"
  info "Validating compose file"
  docker compose config -q
  info "Building and starting the stack"
  docker compose up -d --build
  info "Waiting up to ${TIMEOUT}s for containers to become healthy"
  if ! wait_healthy; then
    docker compose ps
    die "Stack did not become healthy in time"
  fi
  info "Smoke test: http://localhost:${NGINX_PORT}/health"
  curl -fsS "http://localhost:${NGINX_PORT}/health" > /dev/null || die "Smoke test failed"
  info "Deployment successful"
}

cd "$PROJECT_DIR"
case "${1:-}" in
  up) cmd_up ;;
  down) docker compose down ;;
  status) docker compose ps ;;
  logs) docker compose logs -f --tail=50 ;;
  -h | --help | "") usage ;;
  *) usage; exit 1 ;;
esac
