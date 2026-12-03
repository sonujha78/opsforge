"""Command-line interface for the OpsForge toolkit."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Optional

from . import __version__
from .backup import BackupReport, verify_backup_dir
from .health import DEFAULT_ENDPOINTS, CheckResult, check_all
from .report import build_report


def parse_endpoints(values: Optional[list[str]]) -> dict[str, str]:
    """Turn repeated NAME=URL options into a dict (defaults when none are given)."""
    if not values:
        return dict(DEFAULT_ENDPOINTS)
    endpoints: dict[str, str] = {}
    for value in values:
        name, sep, url = value.partition("=")
        if not sep or not name.strip() or not url.strip():
            raise ValueError(f"invalid --url value '{value}' (expected NAME=URL)")
        endpoints[name.strip()] = url.strip()
    return endpoints


def _add_health_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--url", action="append", metavar="NAME=URL",
                        help="endpoint to check (repeatable); defaults to the local stack")
    parser.add_argument("--timeout", type=float, default=3.0, help="seconds per request")


def _add_backup_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--backup-dir", default="backups", help="folder with backup archives")
    parser.add_argument("--max-age-hours", type=float, default=26.0,
                        help="fail if the newest backup is older than this")
    parser.add_argument("--require-volume", action="store_true",
                        help="require the Grafana volume archive inside the backup")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="opsforge", description="OpsForge operations toolkit"
    )
    parser.add_argument("--version", action="version", version=f"opsforge {__version__}")
    sub = parser.add_subparsers(dest="command", required=True)

    health = sub.add_parser("health", help="check service endpoints")
    _add_health_args(health)
    health.add_argument("--json", action="store_true", help="print JSON instead of text")

    verify = sub.add_parser("verify-backup", help="verify the newest backup archive")
    _add_backup_args(verify)
    verify.add_argument("--json", action="store_true", help="print JSON instead of text")

    report = sub.add_parser("report", help="print a Markdown status report")
    _add_health_args(report)
    _add_backup_args(report)
    report.add_argument("--output", help="write the report to this file instead of stdout")
    return parser


def _print_health(results: list[CheckResult]) -> None:
    for r in results:
        tag = " OK " if r.ok else "FAIL"
        code = r.status_code if r.status_code is not None else "-"
        extra = f"  {r.error}" if r.error else ""
        print(f"[{tag}] {r.name:<18} {code!s:>4}  {r.latency_ms:>7.1f} ms  {r.url}{extra}")


def _print_backup(report: BackupReport) -> None:
    print(f"Backup: {report.archive or 'none found'}")
    for c in report.checks:
        print(f"  [{'PASS' if c.passed else 'FAIL'}] {c.name}: {c.detail}")


def cmd_health(args: argparse.Namespace) -> int:
    results = check_all(args.endpoints, args.timeout)
    if args.json:
        print(json.dumps([r.to_dict() for r in results], indent=2))
    else:
        _print_health(results)
    return 0 if all(r.ok for r in results) else 1


def cmd_verify_backup(args: argparse.Namespace) -> int:
    report = verify_backup_dir(Path(args.backup_dir), args.max_age_hours, args.require_volume)
    if args.json:
        print(json.dumps(report.to_dict(), indent=2))
    else:
        _print_backup(report)
    return 0 if report.ok else 1


def cmd_report(args: argparse.Namespace) -> int:
    results = check_all(args.endpoints, args.timeout)
    backup = verify_backup_dir(Path(args.backup_dir), args.max_age_hours, args.require_volume)
    text = build_report(results, backup)
    if args.output:
        Path(args.output).write_text(text)
        print(f"Report written to {args.output}")
    else:
        print(text)
    return 0 if all(r.ok for r in results) and backup.ok else 1


def main(argv: Optional[list[str]] = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)

    if args.command in ("health", "report"):
        try:
            args.endpoints = parse_endpoints(args.url)
        except ValueError as exc:
            parser.error(str(exc))

    handlers = {"health": cmd_health, "verify-backup": cmd_verify_backup, "report": cmd_report}
    return handlers[args.command](args)


if __name__ == "__main__":
    sys.exit(main())
