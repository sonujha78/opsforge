from datetime import datetime, timezone

from tools.opsforge.backup import BackupReport, Check
from tools.opsforge.health import CheckResult
from tools.opsforge.report import build_report

WHEN = datetime(2026, 12, 2, 12, 0, 0, tzinfo=timezone.utc)


def _up():
    return CheckResult("app", "http://x/health", True, 200, 4.2)


def _backup(passed=True):
    return BackupReport("backups/a.tar.gz", [Check("checksum", passed, "detail text")])


def test_report_healthy():
    text = build_report([_up()], _backup(), WHEN)
    assert "**Overall: HEALTHY**" in text
    assert "Generated: 2026-12-02 12:00:00 UTC" in text
    assert "| app | UP | 200 |" in text
    assert "| checksum | PASS |" in text


def test_report_degraded_when_service_down():
    down = CheckResult("grafana", "http://x", False, None, 0.0, "connection refused")
    text = build_report([_up(), down], _backup(), WHEN)
    assert "**Overall: DEGRADED**" in text
    assert "| grafana | DOWN | - |" in text
    assert "connection refused" in text


def test_report_degraded_when_backup_fails():
    text = build_report([_up()], _backup(passed=False), WHEN)
    assert "**Overall: DEGRADED**" in text
    assert "| checksum | FAIL |" in text


def test_report_without_backup_archive():
    empty = BackupReport(None, [Check("backup found", False, "no archives")])
    assert "none found" in build_report([_up()], empty, WHEN)
