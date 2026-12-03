"""Verification of OpsForge backup archives."""

from __future__ import annotations

import hashlib
import posixpath
import tarfile
import time
import zlib
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Optional

REQUIRED_MEMBERS = ("manifest.txt", "config/compose.yaml")
VOLUME_MEMBER = "grafana-data.tar.gz"


@dataclass
class Check:
    """One verification step and its result."""

    name: str
    passed: bool
    detail: str


@dataclass
class BackupReport:
    """All checks performed on one archive (or on the backup folder)."""

    archive: Optional[str]
    checks: list[Check] = field(default_factory=list)

    @property
    def ok(self) -> bool:
        return bool(self.checks) and all(c.passed for c in self.checks)

    def to_dict(self) -> dict:
        return {"archive": self.archive, "ok": self.ok, "checks": [asdict(c) for c in self.checks]}


def find_latest_backup(backup_dir: Path) -> Optional[Path]:
    """Return the newest archive (names contain a sortable timestamp)."""
    candidates = sorted(Path(backup_dir).glob("opsforge-backup-*.tar.gz"))
    return candidates[-1] if candidates else None


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _normalize(name: str) -> str:
    return posixpath.normpath(name)


def _is_unsafe(name: str) -> bool:
    return name.startswith("/") or name == ".." or name.startswith("../")


def _check_checksum(archive: Path) -> Check:
    sidecar = archive.with_name(archive.name + ".sha256")
    if not sidecar.is_file():
        return Check("checksum", False, f"missing {sidecar.name}")
    parts = sidecar.read_text().split()
    if not parts:
        return Check("checksum", False, f"{sidecar.name} is empty")
    actual = sha256_of(archive)
    if actual != parts[0]:
        return Check("checksum", False, "SHA-256 does not match (corrupted or modified)")
    return Check("checksum", True, "SHA-256 matches")


def _read_members(archive: Path) -> tuple[Optional[set[str]], Check]:
    try:
        with tarfile.open(archive, "r:gz") as tar:
            names = [_normalize(n) for n in tar.getnames()]
    except (tarfile.TarError, OSError, EOFError, zlib.error) as exc:
        return None, Check("archive readable", False, f"cannot read archive: {exc}")
    unsafe = [n for n in names if _is_unsafe(n)]
    if unsafe:
        return None, Check("safe paths", False, f"unsafe paths found: {', '.join(unsafe[:3])}")
    return set(names), Check("archive readable", True, f"{len(names)} entries, paths are safe")


def _check_members(members: set[str], require_volume: bool) -> Check:
    required = list(REQUIRED_MEMBERS) + ([VOLUME_MEMBER] if require_volume else [])
    missing = [m for m in required if m not in members]
    if missing:
        return Check("required files", False, f"missing: {', '.join(missing)}")
    return Check("required files", True, f"found: {', '.join(required)}")


def _check_age(archive: Path, max_age_hours: float, now: float) -> Check:
    age_hours = (now - archive.stat().st_mtime) / 3600
    if age_hours > max_age_hours:
        return Check("freshness", False, f"{age_hours:.1f}h old (limit {max_age_hours:g}h)")
    return Check("freshness", True, f"{age_hours:.1f}h old (limit {max_age_hours:g}h)")


def verify_archive(
    archive: Path,
    max_age_hours: float = 26.0,
    require_volume: bool = False,
    now: Optional[float] = None,
) -> BackupReport:
    """Run all checks on a single archive."""
    archive = Path(archive)
    now = time.time() if now is None else now
    report = BackupReport(str(archive))
    report.checks.append(_check_checksum(archive))

    members, readable = _read_members(archive)
    report.checks.append(readable)
    if members is not None:
        report.checks.append(_check_members(members, require_volume))

    report.checks.append(_check_age(archive, max_age_hours, now))
    return report


def verify_backup_dir(
    backup_dir: Path,
    max_age_hours: float = 26.0,
    require_volume: bool = False,
    now: Optional[float] = None,
) -> BackupReport:
    """Verify the newest archive in a folder."""
    backup_dir = Path(backup_dir)
    if not backup_dir.is_dir():
        return BackupReport(None, [Check("backup found", False, f"no such folder: {backup_dir}")])
    latest = find_latest_backup(backup_dir)
    if latest is None:
        return BackupReport(None, [Check("backup found", False, f"no archives in {backup_dir}")])
    return verify_archive(latest, max_age_hours, require_volume, now)
