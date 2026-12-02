#!/usr/bin/env bash
# OpsForge bootstrap: prepare a fresh Debian/Ubuntu server (tested on Ubuntu 24.04).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

DEPLOY_USER="${DEPLOY_USER:-deploy}"
SKIP_DOCKER="${SKIP_DOCKER:-0}"
PACKAGES=(openssh-server curl git ca-certificates gnupg ufw fail2ban unattended-upgrades logrotate jq htop)

usage() {
  cat << USAGE
Usage: $(basename "$0") [--apply]

Installs base packages and Docker, and creates a non-root deploy user.
Runs in dry-run mode by default; pass --apply to make changes (needs root).

Environment:
  DEPLOY_USER   name of the deploy user (default: deploy)
  SKIP_DOCKER   set to 1 to skip Docker installation
USAGE
}

for arg in "$@"; do
  case "$arg" in
    --apply) DRY_RUN=0 ;;
    -h | --help) usage; exit 0 ;;
    *) die "Unknown option: $arg" ;;
  esac
done

check_os() {
  [[ -r /etc/os-release ]] || die "Cannot detect the operating system"
  # shellcheck disable=SC1091
  . /etc/os-release
  case "${ID:-}" in
    ubuntu | debian) info "Detected ${PRETTY_NAME:-$ID}" ;;
    *) die "Unsupported OS: ${ID:-unknown} (Debian/Ubuntu only)" ;;
  esac
}

install_packages() {
  info "Installing base packages: ${PACKAGES[*]}"
  run apt-get update -qq
  run env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${PACKAGES[@]}"
}

install_docker() {
  if [[ "$SKIP_DOCKER" == "1" ]]; then
    info "SKIP_DOCKER=1, skipping Docker installation"
    return
  fi
  if cmd_exists docker; then
    info "Docker already installed: $(docker --version)"
    return
  fi
  info "Installing Docker from the distribution repositories"
  run env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker.io docker-compose-v2
  if has_systemd; then
    run systemctl enable --now docker
  fi
}

create_deploy_user() {
  if id -u "$DEPLOY_USER" > /dev/null 2>&1; then
    info "User '$DEPLOY_USER' already exists"
  else
    run useradd --create-home --shell /bin/bash "$DEPLOY_USER"
  fi
  if getent group docker > /dev/null 2>&1; then
    run usermod -aG docker "$DEPLOY_USER"
  else
    info "Group 'docker' not present; add '$DEPLOY_USER' to it after installing Docker"
  fi
}

main() {
  if is_dry_run; then
    info "DRY-RUN mode: no changes will be made (use --apply to apply)"
  else
    require_root
  fi
  check_os
  install_packages
  install_docker
  create_deploy_user
  info "Bootstrap finished"
}

main
