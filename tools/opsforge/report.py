"""Markdown status report that combines health checks and backup verification."""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Optional

from .backup import BackupReport
from .health import CheckResult


def build_report(
    health: list[CheckResult],
    backup: BackupReport,
    generated_at: Optional[datetime] = None,
) -> str:
    """Return a Markdown report. Overall status is HEALTHY only if everything passed."""
    generated_at = generated_at or datetime.now(timezone.utc)
    overall = "HEALTHY" if all(r.ok for r in health) and backup.ok else "DEGRADED"

    lines = [
        "# OpsForge Status Report",
        "",
        f"Generated: {generated_at:%Y-%m-%d %H:%M:%S %Z}",
        "",
        f"**Overall: {overall}**",
        "",
        "## Services",
        "",
        "| Service | Status | HTTP | Latency | Detail |",
        "|---|---|---|---|---|",
    ]
    for r in health:
        state = "UP" if r.ok else "DOWN"
        code = r.status_code if r.status_code is not None else "-"
        detail = r.error if r.error else r.url
        lines.append(f"| {r.name} | {state} | {code} | {r.latency_ms} ms | {detail} |")

    lines += [
        "",
        "## Latest backup",
        "",
        f"Archive: `{backup.archive or 'none found'}`",
        "",
        "| Check | Result | Detail |",
        "|---|---|---|",
    ]
    for c in backup.checks:
        lines.append(f"| {c.name} | {'PASS' if c.passed else 'FAIL'} | {c.detail} |")
    lines.append("")
    return "\n".join(lines)
