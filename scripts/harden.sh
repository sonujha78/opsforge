#!/usr/bin/env bash
# OpsForge hardening: SSH, firewall, fail2ban, automatic updates, kernel settings.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

SSH_PORT="${SSH_PORT:-22}"
ALL_TASKS=(ssh firewall fail2ban updates sysctl)
TASKS=("${ALL_TASKS[@]}")

usage() {
  cat << USAGE
Usage: $(basename "$0") [--apply] [--only task1,task2]

Tasks: ${ALL_TASKS[*]}
Runs in dry-run mode by default; pass --apply to make changes (needs root).

Environment:
  SSH_PORT   SSH port to rate-limit in the firewall (default: 22)
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply) DRY_RUN=0 ;;
    --only)
      [[ $# -ge 2 ]] || die "--only needs a value"
      IFS=',' read -r -a TASKS <<< "$2"
      shift
      ;;
    -h | --help) usage; exit 0 ;;
    *) die "Unknown option: $1" ;;
  esac
  shift
done

has_authorized_keys() {
  local f
  for f in /root/.ssh/authorized_keys /home/*/.ssh/authorized_keys; do
    [[ -s "$f" ]] && return 0
  done
  return 1
}

harden_ssh() {
  info "Task: SSH hardening"
  # 00- prefix: sshd uses the first value it reads, so we must load before 50-cloud-init.conf
  local conf=/etc/ssh/sshd_config.d/00-opsforge.conf

  if ! has_authorized_keys; then
    if is_dry_run; then
      warn "No authorized_keys found: --apply would refuse to continue (lock-out protection)"
    else
      die "No SSH authorized_keys found; refusing to disable password login (you would be locked out)"
    fi
  fi

  run mkdir -p /etc/ssh/sshd_config.d /run/sshd
  write_file "$conf" 0644 << 'CONF'
# Managed by OpsForge
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
X11Forwarding no
AllowAgentForwarding no
MaxAuthTries 3
LoginGraceTime 30
ClientAliveInterval 300
ClientAliveCountMax 2
CONF

  if is_dry_run; then
    info "[dry-run] would validate the config with: sshd -t"
  elif ! sshd -t; then
    rm -f "$conf"
    die "sshd config validation failed; change reverted"
  fi

  if has_systemd; then
    run systemctl reload ssh || run systemctl reload sshd
  else
    info "systemd not running; skipping SSH reload"
  fi
}

harden_firewall() {
  info "Task: firewall (UFW)"
  run ufw default deny incoming
  run ufw default allow outgoing
  run ufw limit "${SSH_PORT}/tcp"
  run ufw allow 80/tcp
  run ufw allow 443/tcp
  run ufw --force enable
  info "Note: ports published by Docker bypass UFW rules, so publish only what you intend"
}

harden_fail2ban() {
  info "Task: fail2ban"
  run mkdir -p /etc/fail2ban/jail.d
  write_file /etc/fail2ban/jail.d/opsforge.local 0644 << 'CONF'
# Managed by OpsForge
[DEFAULT]
bantime  = 1h
findtime = 10m
maxretry = 5

[sshd]
enabled = true
CONF
  if has_systemd; then
    run systemctl enable --now fail2ban
    run systemctl restart fail2ban
  else
    info "systemd not running; skipping fail2ban service start"
  fi
}

harden_updates() {
  info "Task: automatic security updates"
  write_file /etc/apt/apt.conf.d/20auto-upgrades 0644 << 'CONF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
CONF
}

harden_sysctl() {
  info "Task: kernel network hardening"
  write_file /etc/sysctl.d/99-opsforge.conf 0644 << 'CONF'
# Managed by OpsForge
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.tcp_syncookies = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.all.log_martians = 1
kernel.randomize_va_space = 2
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
CONF
  run sysctl --system
}

main() {
  local t
  for t in "${TASKS[@]}"; do
    declare -F "harden_$t" > /dev/null || die "Unknown task: $t (valid: ${ALL_TASKS[*]})"
  done

  if is_dry_run; then
    info "DRY-RUN mode: no changes will be made (use --apply to apply)"
  else
    require_root
  fi

  for t in "${TASKS[@]}"; do
    "harden_$t"
  done
  info "Hardening finished"
}

main
